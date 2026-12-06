import 'package:dio/dio.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

/// Eltern-E-Mail über Microsoft 365 (Wunsch 03.12.26): Anmeldung, Token,
/// Anmeldetest.
///
/// Ursache: Eine Schule verschickt zusätzliche Informationen an je Kind
/// eingerichtete Eltern-Adressen. Deren Postfächer liegen bei Microsoft 365
/// (Exchange Online; die automatische Konfiguration der Domain zeigt auf
/// autodiscover.outlook.com, geprüft 03.12.26). Microsoft lässt fremde
/// Apps nicht mit Passwort in solche Postfächer (keine Basis-Anmeldung per
/// IMAP); nötig ist eine Anmeldung über die Microsoft-Seite (OAuth mit PKCE)
/// und Zugriff über Microsoft Graph.
///
/// Die App ist bei Microsoft als „Schulkompass“ registriert (Verzeichnis des
/// Entwicklers, mehrinstanzenfähig, öffentlicher Client ohne Geheimnis).
/// Grenze: Ob Eltern selbst zustimmen dürfen oder die Schul-IT die App
/// freigeben muss, legt jede Schule fest – genau das soll der Test zeigen.
/// Anmeldetest (MailTestPage) und Verbinden (MsMail.connect) teilen die
/// Anmeldung. Der Test bewahrt nichts auf. Beim Verbinden merkt sich die
/// App das Erneuerungstoken im geschützten Speicher (mail_store.dart),
/// das Zugriffstoken nur im Speicher (mail_graph.dart); die
/// Microsoft-Anmeldung selbst bleibt zusätzlich als Cookie im Browser
/// (Custom Tabs teilen Chromes Cookies).
/// Datenschutz: PRIVACY.md nennt Microsoft noch nicht – nötig, bevor die
/// Funktion außerhalb der Entwickler-Freischaltung sichtbar wird (Prüfbefund
/// 03.12.26; gemeinsam mit der Überarbeitung für den Play Store,
/// mail_access.dart mailPublic).
class MsMail {
  /// Anwendungs-ID (Client) der Registrierung vom 03.12.26. Nicht geheim:
  /// Sie steht bei jeder Anmeldung in der Adresse.
  static const clientId = '182620c5-1ba6-4b80-9b61-a83984702303';

  /// Muss exakt so als „Öffentlicher Client/nativ“ in der Registrierung
  /// stehen; das Schema kommt aus android/app/build.gradle
  /// (manifestPlaceholders appAuthRedirectScheme).
  static const redirectUri = 'io.github.rwapps.sph://oauth';

  /// „organizations“: nur Schul- und Arbeitskonten (mehrere Mandanten), keine
  /// privaten Microsoft-Konten. Endpunkte fest statt Discovery – dessen
  /// „issuer“ enthält bei „organizations“ einen Platzhalter, und ohne
  /// openid-Bereich liefert Microsoft kein id_token, und AppAuth prüft nur ein
  /// vorhandenes (Prüfbefund 03.12.26).
  static const _base =
      'https://login.microsoftonline.com/organizations/oauth2/v2.0';

  /// Alle später gebrauchten Rechte auf einmal (Rückfrage 03.12.26): Jede
  /// neue Berechtigung bräuchte sonst eine neue Freigabe der Schule.
  /// Mail.ReadWrite statt Mail.Read, weil „als gelesen markieren“ sonst
  /// nicht geht; Mail.Send für Stufe 2 (Antworten).
  static const scopes = [
    'offline_access',
    'User.Read',
    'Mail.ReadWrite',
    'Mail.Send',
  ];

  /// Nur lesen – zum Vergleich im Test. Grenze von [scopes]: Microsoft stuft
  /// Mail.ReadWrite/Mail.Send als riskanter ein; bei nicht verifizierten
  /// Herausgebern kann Entra dafür eine Administratorfreigabe verlangen
  /// („risk-based step-up consent“), auch wo Eltern sonst selbst zustimmen
  /// dürften. Der zweite Knopf zeigt, ob es am Umfang liegt (Prüfbefund
  /// 03.12.26).
  static const readScopes = ['offline_access', 'User.Read', 'Mail.Read'];

  static const graph = 'https://graph.microsoft.com/v1.0';

  /// Anmelden im Browser-Tab (Custom Tab); liefert das Zugriffstoken oder
  /// null bei Abbruch durch den Nutzer.
  static Future<String?> signIn({
    FlutterAppAuth? appAuth,
    List<String> scopes = MsMail.scopes,
  }) async {
    final auth = appAuth ?? const FlutterAppAuth();
    try {
      final r = await auth.authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          clientId,
          redirectUri,
          serviceConfiguration: const AuthorizationServiceConfiguration(
            authorizationEndpoint: '$_base/authorize',
            tokenEndpoint: '$_base/token',
          ),
          scopes: scopes,
          promptValues: const ['select_account'],
        ),
      );
      return r.accessToken;
    } on FlutterAppAuthUserCancelledException {
      return null;
    }
  }

  /// Anmelden zum Verbinden einer Elternadresse: wie [signIn], liefert aber
  /// auch das Erneuerungstoken und die Adresse des Kontos; null bei
  /// Abbruch.
  ///
  /// [loginHint]: im Prüfen-Blatt eingegebene Adresse – Microsoft füllt sie
  /// vor, Eltern tippen sie nicht zweimal (Entwurf status-2, 06.12.26).
  static Future<MsConnected?> connect({
    FlutterAppAuth? appAuth,
    Dio? dio,
    String? loginHint,
  }) async {
    final auth = appAuth ?? const FlutterAppAuth();
    final AuthorizationTokenResponse r;
    try {
      r = await auth.authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          clientId,
          redirectUri,
          serviceConfiguration: const AuthorizationServiceConfiguration(
            authorizationEndpoint: '$_base/authorize',
            tokenEndpoint: '$_base/token',
          ),
          scopes: scopes,
          // Mit Hinweis kein Kontowahl-Blatt: Die Adresse steht schon fest.
          loginHint: loginHint,
          promptValues: loginHint == null ? const ['select_account'] : null,
        ),
      );
    } on FlutterAppAuthUserCancelledException {
      return null;
    }
    final access = r.accessToken;
    final refresh = r.refreshToken;
    // Ohne Erneuerungstoken (offline_access verweigert) müsste man sich
    // stündlich neu anmelden – das ist kein Verbinden.
    if (access == null || refresh == null) {
      throw const MsLoginRejected('no_refresh_token');
    }
    final d =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
    try {
      final me = await d.get<Map<String, dynamic>>(
        '$graph/me',
        queryParameters: {r'$select': 'mail,userPrincipalName'},
        options: Options(headers: {'Authorization': 'Bearer $access'}),
      );
      final address = parseProbe(me.data ?? const {}, const {}).account;
      if (address.isEmpty) throw const MsLoginRejected('no_address');
      return MsConnected(
        address: address.toLowerCase(),
        accessToken: access,
        refreshToken: refresh,
        until:
            (r.accessTokenExpirationDateTime ??
                    DateTime.now().add(const Duration(minutes: 30)))
                .subtract(const Duration(minutes: 1)),
      );
    } finally {
      if (dio == null) d.close();
    }
  }

  /// Neues Zugriffstoken mit dem Erneuerungstoken – als einfache Abfrage an
  /// den Token-Endpunkt statt über AppAuth, damit es ohne Oberfläche geht
  /// (später auch im Hintergrundabruf). Öffentlicher Client: kein Geheimnis.
  /// Lehnt Microsoft ab (invalid_grant: Passwort geändert, Token entzogen;
  /// interaction_required: Freigabe fehlt), wirft es [MsLoginRejected];
  /// Netzfehler gehen unverändert durch (dann später erneut versuchen).
  static Future<MsTokens> refresh(String refreshToken, {Dio? dio}) async {
    final d =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
    try {
      final r = await d.post<Map<String, dynamic>>(
        '$_base/token',
        data: {
          'client_id': clientId,
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
          'scope': scopes.join(' '),
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      return parseTokens(r.data ?? const {});
    } on DioException catch (e) {
      final data = e.response?.data;
      final code = data is Map ? data['error'] as String? : null;
      // Jede OAuth-Fehlerantwort mit 400/401 gilt als Ablehnung (neu
      // anmelden), nicht nur invalid_grant/interaction_required: Bei
      // gesperrter oder aus dem Schulkonto entfernter App kommen
      // unauthorized_client/invalid_client – sonst stünde dauerhaft
      // „gerade nicht erreichbar“ ohne Hinweis (Gesamtprüfung 04.12.26).
      // Grenze: temporarily_unavailable und 5xx bleiben vorübergehend.
      final status = e.response?.statusCode;
      if (code != null &&
          code != 'temporarily_unavailable' &&
          (status == 400 || status == 401)) {
        throw MsLoginRejected(code);
      }
      rethrow;
    } finally {
      if (dio == null) d.close();
    }
  }

  /// Konto und die letzten [top] Mails des Posteingangs (nur lesen).
  static Future<MsMailProbe> probe(
    String token, {
    Dio? dio,
    int top = 5,
  }) async {
    final d =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
    final h = Options(headers: {'Authorization': 'Bearer $token'});
    try {
      final me = await d.get<Map<String, dynamic>>(
        '$graph/me',
        queryParameters: {r'$select': 'mail,userPrincipalName'},
        options: h,
      );
      final inbox = await d.get<Map<String, dynamic>>(
        '$graph/me/mailFolders/inbox/messages',
        queryParameters: {
          r'$top': '$top',
          r'$select': 'subject,receivedDateTime,isRead',
          r'$orderby': 'receivedDateTime desc',
        },
        options: h,
      );
      return parseProbe(me.data ?? const {}, inbox.data ?? const {});
    } finally {
      if (dio == null) d.close();
    }
  }
}

/// Ergebnis von [MsMail.connect].
class MsConnected {
  const MsConnected({
    required this.address,
    required this.accessToken,
    required this.refreshToken,
    required this.until,
  });
  final String address;
  final String accessToken;
  final String refreshToken;
  final DateTime until;
}

class MsTokens {
  const MsTokens({
    required this.accessToken,
    required this.expiresIn,
    this.refreshToken,
  });
  final String accessToken;
  final Duration expiresIn;

  /// Neues Erneuerungstoken, falls Microsoft eines mitschickt.
  final String? refreshToken;
}

/// Antwort des Token-Endpunkts lesen; ohne access_token ist sie unbrauchbar.
MsTokens parseTokens(Map<String, dynamic> j) {
  final a = j['access_token'];
  if (a is! String || a.isEmpty) throw const MsLoginRejected('no_access_token');
  final e = j['expires_in'];
  final secs = e is int ? e : int.tryParse('$e') ?? 3600;
  return MsTokens(
    accessToken: a,
    expiresIn: Duration(seconds: secs),
    refreshToken: j['refresh_token'] as String?,
  );
}

/// Microsoft lehnt die Anmeldung ab; neu anmelden nötig.
class MsLoginRejected implements Exception {
  const MsLoginRejected(this.code);
  final String code;
  @override
  String toString() => 'MsLoginRejected($code)';
}

/// Ergebnis des Tests.
class MsMailProbe {
  const MsMailProbe({required this.account, required this.messages});

  /// Adresse des angemeldeten Kontos.
  final String account;

  final List<({String subject, DateTime? received, bool read})> messages;
}

/// Liest die Graph-Antworten (/me und /messages); unbekannte Felder werden
/// ignoriert, fehlende Betreffs als leerer Text geführt.
MsMailProbe parseProbe(Map<String, dynamic> me, Map<String, dynamic> inbox) {
  final account =
      (me['mail'] as String?) ?? (me['userPrincipalName'] as String?) ?? '';
  final list = inbox['value'];
  return MsMailProbe(
    account: account,
    messages: [
      if (list is List)
        for (final m in list.whereType<Map<String, dynamic>>())
          (
            subject: (m['subject'] as String?) ?? '',
            received: DateTime.tryParse(
              (m['receivedDateTime'] as String?) ?? '',
            )?.toLocal(),
            read: m['isRead'] == true,
          ),
    ],
  );
}

/// Kurze Fehlerbeschreibung für die Testseite: Microsoft-Fehlercode (z. B.
/// AADSTS65001 – Zustimmung fehlt, ErrorAccessDenied) statt Stapelspur,
/// damit man sie weitergeben kann.
String describeMsError(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['error'] is Map) {
      final err = data['error'] as Map;
      return '${e.response?.statusCode} · ${err['code']}: ${err['message']}';
    }
    return [
      '${e.response?.statusCode ?? e.type.name}',
      if (e.message != null) e.message!,
    ].join(' · ');
  }
  if (e is FlutterAppAuthPlatformException) {
    final d = e.platformErrorDetails;
    return [
      d.error,
      d.errorDescription,
    ].whereType<String>().where((s) => s.isNotEmpty).join(': ');
  }
  return e.toString();
}
