import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/bridge/login_telemetry.dart';
import 'package:lanis/fork/error_log.dart';
import 'package:lanis/fork/login_guard.dart';
import 'package:lanis/fork/portal_fault.dart';
import 'package:lanis/utils/privacy_policy.dart';

enum AuthPhase { unauthenticated, authenticating, authenticated, error }

class AuthState {
  final AuthPhase phase;
  final LanisException? exception;

  const AuthState({required this.phase, this.exception});

  const AuthState.unauthenticated()
    : phase = AuthPhase.unauthenticated,
      exception = null;

  const AuthState.authenticating()
    : phase = AuthPhase.authenticating,
      exception = null;

  const AuthState.authenticated()
    : phase = AuthPhase.authenticated,
      exception = null;

  AuthState.error(this.exception) : phase = AuthPhase.error;
}

class AuthController extends Notifier<AuthState> {
  /// Prevents [StartupScreen] from calling [bootstrap] while a login/switch
  /// is already in flight (redirect to `/startup` would otherwise race).
  bool _authDrivenExternally = false;

  /// Fork: Anmeldung auf ausdrücklichen Wunsch (Erneut versuchen, Konto
  /// anmelden/wechseln) – darf ein schon abgelehntes Passwort noch einmal
  /// versuchen (login_guard.dart); der Start der App nicht.
  bool _userInitiated = false;

  /// Test-only: when set, replaces [sessionProvider.notifier.authenticate].
  @visibleForTesting
  static Future<void> Function(Ref ref)? debugAuthenticate;

  /// Test-only: when set, replaces [sessionProvider.notifier.deAuthenticate].
  @visibleForTesting
  static Future<void> Function(Ref ref)? debugDeauthenticate;

  /// Whether the last [bootstrap]/[loginWithAccount] used the network/fake auth.
  @visibleForTesting
  static int authenticateCallCount = 0;

  /// Fork: Login-Link, mit dem die letzte Anmeldung lief (null = eigene
  /// Anmeldung mit Benutzer/Passwort) – siehe [_authenticate].
  @visibleForTesting
  static String? lastLoginUrl;

  @visibleForTesting
  static void resetDebugAuth() {
    debugAuthenticate = null;
    debugDeauthenticate = null;
    authenticateCallCount = 0;
    lastLoginUrl = null;
  }

  @override
  AuthState build() => const AuthState.authenticating();

  Future<void> _authenticate() async {
    authenticateCallCount++;
    final account = ref.read(activeAccountProvider);
    // Fork: Login-Link einer eben erfolgreichen Passwort-Prüfung desselben
    // Kontos einlösen statt erneut anzumelden. Ursache (Prüfung 27.10.26,
    // Befund 9): Neues Konto (view/login/auth.dart) und neues Passwort
    // (changeAccountPassword) meldeten sich sonst zweimal beim Portal an.
    // Grenze: nur einmal, nur kurz danach (takeLoginUrl, login_guard.dart);
    // die Wiederanmeldung des vorigen Kontos in [loginWithAccount] findet
    // keinen Link und meldet sich wie bisher selbst an.
    final url = account == null ? null : takeLoginUrl(account.localId);
    lastLoginUrl = url;
    final override = debugAuthenticate;
    if (override != null) {
      await override(ref);
      return;
    }
    // Fork: Schutz vor Anmelde-Schleifen, die das Konto im Portal sperren
    // (login_guard.dart).
    if (account == null) {
      await authenticateWithLoginTelemetry(ref.read(sessionProvider.notifier));
      return;
    }
    final user = _userInitiated;
    _userInitiated = false;
    await guardedLogin(
      TypedSettings.account(ref.read(lanisDatabaseProvider), account.localId),
      account.password,
      () => authenticateWithLoginTelemetry(
        ref.read(sessionProvider.notifier),
        withLoginUrl: url,
      ),
      userInitiated: user,
    );
  }

  Future<void> _deauthenticate() async {
    final override = debugDeauthenticate;
    if (override != null) {
      await override(ref);
      return;
    }
    await ref.read(sessionProvider.notifier).deAuthenticate();
  }

  /// Cold-start entry from [StartupScreen] only.
  Future<void> bootstrapIfNeeded() async {
    if (state.phase == AuthPhase.authenticated) return;
    if (state.phase == AuthPhase.error) return;
    if (_authDrivenExternally) return;
    await bootstrap();
  }

  /// Select preferred account (if any) and authenticate.
  Future<void> bootstrap() async {
    _authDrivenExternally = true;
    state = const AuthState.authenticating();
    try {
      final db = ref.read(lanisDatabaseProvider);
      final accounts = await db.listAccounts();
      if (accounts.isEmpty) {
        await ref.read(activeAccountProvider.notifier).clear();
        state = const AuthState.unauthenticated();
        return;
      }

      final shared = ref.read(sharedOverAccountSettingsProvider);
      if (!isPrivacyPolicyAccepted(shared)) {
        // Returning users must accept the update gate before auth continues.
        state = const AuthState.unauthenticated();
        return;
      }

      await ref.read(activeAccountProvider.notifier).selectPreferred();
      if (ref.read(activeAccountProvider) == null) {
        state = const AuthState.unauthenticated();
        return;
      }

      await _authenticate();
      state = const AuthState.authenticated();
    } on WrongCredentialsException catch (e) {
      // Keep the failed account selected so the error sheet can fix credentials
      // (Fork: changeAccountPassword in startup.dart).
      state = AuthState.error(e);
    } on CredentialsIncompleteException catch (e) {
      state = AuthState.error(e);
    } on LanisException catch (e, st) {
      _recordUnexpected(e, st);
      state = AuthState.error(e);
    } catch (e, st) {
      _recordUnexpected(e, st);
      state = AuthState.error(UnknownException(e.toString()));
    }
  }

  /// Fork (22.10.26): Unerwartete Anmeldefehler ins Fehlerprotokoll, damit
  /// „Fehler melden“ auf der Fehlerseite einen Bericht hat. Ursache: Bisher
  /// landete nur die Anmeldung weiterer Konten dort (family.dart), die des
  /// Hauptkontos nicht. Bewusst nicht: falsches Passwort, Sperre, Störung
  /// des Portals – sie sind kein Fehler der App (portalFault).
  void _recordUnexpected(Object e, StackTrace st) {
    if (portalFault(e).kind == FaultKind.other) {
      ErrorLog.instance.record('anmeldung', e, st);
    }
  }

  /// Returns whether authentication succeeded.
  ///
  /// When [removeAccountOnFailure] is true (new account add), the account is
  /// deleted if login fails — even if the login UI was unmounted by redirect.
  Future<bool> loginWithAccount(
    int accountId, {
    bool removeAccountOnFailure = false,
  }) async {
    final shared = ref.read(sharedOverAccountSettingsProvider);
    if (!isPrivacyPolicyAccepted(shared)) {
      state = const AuthState.unauthenticated();
      return false;
    }

    _authDrivenExternally = true;
    _userInitiated = true;
    final previousId = ref.read(activeAccountProvider)?.localId;
    state = const AuthState.authenticating();
    try {
      // [ActiveAccount.select] invalidates account-scoped providers (parsers,
      // settings, feature set). Fork (11.12.26): it no longer logs the
      // previous account out (packages/liblanis core_providers.dart).
      await ref.read(activeAccountProvider.notifier).select(accountId);
      await _authenticate();
      state = const AuthState.authenticated();
      return true;
    } catch (e) {
      if (removeAccountOnFailure) {
        try {
          await ref.read(accountsProvider.notifier).remove(accountId);
        } catch (_) {}
      }
      // Restore the previous account so a failed switch doesn't leave the user
      // logged out of a working session.
      if (previousId != null && previousId != accountId) {
        try {
          await ref.read(activeAccountProvider.notifier).select(previousId);
          await _authenticate();
          state = const AuthState.authenticated();
        } catch (_) {
          // Fall through to surface the original failure below.
        }
      }

      if (e is WrongCredentialsException ||
          e is CredentialsIncompleteException) {
        if (state.phase != AuthPhase.authenticated) {
          // Keep the selected account so ResetAccount / retry stay usable.
          state = AuthState.error(e as LanisException);
        }
        return false;
      }
      if (e is LanisException) {
        if (state.phase != AuthPhase.authenticated) {
          state = AuthState.error(e);
        }
        return false;
      }
      if (state.phase != AuthPhase.authenticated) {
        state = AuthState.error(UnknownException(e.toString()));
      }
      return false;
    }
  }

  Future<void> logout() async {
    await _deauthenticate();
    await ref
        .read(activeAccountProvider.notifier)
        .clear(skipDeauthenticate: true);
    state = const AuthState.unauthenticated();
  }

  /// Remove an account; bootstrap another if any remain, else log out.
  Future<void> removeAccountAndContinue(int accountId) async {
    final wasActive = ref.read(activeAccountProvider)?.localId == accountId;
    if (wasActive) {
      _authDrivenExternally = true;
      state = const AuthState.authenticating();
    }
    await ref.read(accountsProvider.notifier).remove(accountId);
    if (!wasActive) return;

    final remaining = await ref.read(accountsProvider.future);
    if (remaining.isEmpty) {
      state = const AuthState.unauthenticated();
      return;
    }
    await bootstrap();
  }

  Future<void> retry() {
    _userInitiated = true;
    return bootstrap();
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
