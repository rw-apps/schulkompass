import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:lanis/fork/onboarding/onboarding_pages.dart';

// Erfundene Konten und Adressen (example.org).
void main() {
  Future<void> pump(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: page,
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('Erstanmeldung: Elternadresse je Konto verbinden und trennen', (
    t,
  ) async {
    final unlinked = <String>[];
    await pump(
      t,
      AccountAddedPage(
        accounts: const ['Schule 1 · Lena', 'Schule 2 · Tim'],
        onConnectMail: (i) async => i == 0 ? 'eltern.lena@example.org' : null,
        onDisconnectMail: (i, a) async => unlinked.add(a),
      ),
    );
    expect(find.text('Elternadresse der Schule'), findsNWidgets(2));
    expect(
      find.textContaining('„In Vorbereitung“: Schulkompass klärt'),
      findsOneWidget,
    );
    await t.tap(find.text('Verbinden').first);
    await t.pumpAndSettle();
    expect(find.text('eltern.lena@example.org'), findsOneWidget);
    expect(find.text('Trennen'), findsOneWidget);
    // abgebrochen: Zeile bleibt
    await t.tap(find.text('Verbinden'));
    await t.pumpAndSettle();
    expect(find.text('Elternadresse der Schule'), findsOneWidget);
    await t.tap(find.text('Trennen'));
    await t.pumpAndSettle();
    expect(unlinked, ['eltern.lena@example.org']);
    expect(find.text('Elternadresse der Schule'), findsNWidgets(2));
  });

  testWidgets('Anfangsstand, Lehrkraft ohne Zeile, fehlende Freigabe', (
    t,
  ) async {
    await pump(
      t,
      AccountAddedPage(
        accounts: const ['Schule 1 · Lena', 'Schule 2 · Tim', 'Schule 3 · L'],
        mails: const ['eltern.lena@example.org'],
        mailOffered: const [true, true, false],
        onConnectMail: (i) async => throw FlutterAppAuthPlatformException(
          code: 'x',
          message: 'x',
          platformErrorDetails: FlutterAppAuthPlatformErrorDetails(
            errorDescription: 'AADSTS90094: Admin approval required.',
          ),
        ),
      ),
    );
    expect(find.text('eltern.lena@example.org'), findsOneWidget);
    expect(find.text('Elternadresse der Schule'), findsOneWidget);
    await t.tap(find.text('Verbinden'));
    await t.pumpAndSettle();
    // Freigabe fehlt (Konzept 06.12.26): kein Fehlertext mit „IT
    // anschreiben“, sondern „in Vorbereitung“ ohne Link.
    expect(find.text(forkL10nFor('de').mailNeedsAdmin), findsNothing);
    expect(find.text(forkL10nFor('de').mailOnbPending), findsOneWidget);
    expect(find.text('Verbinden'), findsNothing);
  });

  testWidgets('ohne Freischaltung keine Zeile', (t) async {
    await pump(t, const AccountAddedPage(accounts: ['Schule 1 · Lena']));
    expect(find.text('Elternadresse der Schule'), findsNothing);
  });

  test('fehlende Freigabe der Schule: verständlicher Satz', () {
    final t = forkL10nFor('de');
    final e = FlutterAppAuthPlatformException(
      code: 'authorize_and_exchange_code_failed',
      message: 'x',
      platformErrorDetails: FlutterAppAuthPlatformErrorDetails(
        error: 'access_denied',
        errorDescription: 'AADSTS90094: Admin approval required.',
      ),
    );
    expect(mailConnectError(t, e), t.mailNeedsAdmin);
    expect(
      mailConnectError(t, StateError('x')),
      startsWith(t.mailConnectFailed),
    );
  });
}
