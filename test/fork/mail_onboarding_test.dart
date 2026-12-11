import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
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
    var calls = 0;
    await pump(
      t,
      AccountAddedPage(
        accounts: const [
          'Schule 1 · Lena',
          'Schule 1 · Jonas',
          'Schule 2 · Tim',
        ],
        // Erstes Verbinden: gilt auch für das Geschwister (mail_connect_flow
        // liefert alle Adressen), zweites: abgebrochen.
        onConnectMail: (i) async => calls++ == 0
            ? const ['eltern@example.org', 'eltern@example.org', null]
            : null,
        onDisconnectMail: (i, a) async => unlinked.add(a),
      ),
    );
    final de = forkL10nFor('de');
    expect(find.text(de.mailOnbLine), findsNWidgets(3));
    expect(find.text(de.mailOnbHint), findsOneWidget);
    await t.tap(find.text('Verbinden').first);
    await t.pumpAndSettle();
    expect(find.text('eltern@example.org'), findsNWidgets(2));
    expect(find.text('Trennen'), findsNWidgets(2));
    // abgebrochen: Zeile bleibt
    await t.tap(find.text('Verbinden'));
    await t.pumpAndSettle();
    expect(find.text(de.mailOnbLine), findsOneWidget);
    await t.tap(find.text('Trennen').first);
    await t.pumpAndSettle();
    expect(unlinked, ['eltern@example.org']);
    expect(find.text('eltern@example.org'), findsOneWidget);
  });

  testWidgets('Anfangsstand, Lehrkraft ohne Zeile, Schülerkonto', (t) async {
    await pump(
      t,
      AccountAddedPage(
        accounts: const ['Schule 1 · Lena', 'Schule 2 · Tim', 'Schule 3 · L'],
        mails: const ['eltern.lena@example.org'],
        mailOffered: const [true, true, false],
        mailStudent: const [false, true, false],
        onConnectMail: (i) async => null,
      ),
    );
    final de = forkL10nFor('de');
    expect(find.text('eltern.lena@example.org'), findsOneWidget);
    // Eltern- und Schülerzeile heißen seit 9564 gleich („Schul-E-Mail“);
    // nur die unverbundene Zeile von Tim trägt den Text.
    expect(de.mailOnbLine, de.mailOnbLineStudent);
    expect(find.text(de.mailOnbLineStudent), findsOneWidget);
    expect(find.text('Verbinden'), findsOneWidget);
  });

  testWidgets('ohne Freischaltung keine Zeile', (t) async {
    await pump(t, const AccountAddedPage(accounts: ['Schule 1 · Lena']));
    expect(find.text(forkL10nFor('de').mailOnbLine), findsNothing);
  });
}
