// Leiste über eingebetteten Angeboten und Zurück in die App (Rückmeldung
// 09.12.26). Die eingebettete Ansicht gibt es im Test nicht
// (PortalAppPage.debugWebView).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/school_apps.dart';
import 'package:lanis/fork/ui/more/portal_app_page.dart';
import 'package:liblanis/liblanis.dart';

void main() {
  testWidgets('Zurück schließt sofort; Leiste zeigt Ziel, Blättern grau', (
    t,
  ) async {
    final checker = ConnectionChecker();
    addTearDown(checker.dispose);
    final session = LanisSession(
      account: ClearTextAccount(
        localId: 1,
        schoolID: 9001,
        username: 'u1',
        password: '',
        schoolName: 'Beispielschule',
        accountType: AccountType.parent,
      ),
      config: const LanisConfig(),
      connectionChecker: checker,
    );
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: Builder(
            builder: (c) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(c).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PortalAppPage(
                        app: const SchoolApp(
                          name: 'Zeitung',
                          link: 'https://zeitung.example/themen',
                          folder: 'Unterricht',
                        ),
                        session: session,
                        debugWebView: const Placeholder(),
                      ),
                    ),
                  ),
                  child: const Text('öffnen'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('öffnen'));
    await t.pumpAndSettle();
    expect(find.text('zeitung.example'), findsOneWidget);
    IconButton btn(String tip) => t.widget<IconButton>(
      find.ancestor(of: find.byTooltip(tip), matching: find.byType(IconButton)),
    );
    expect(btn('Seite zurück').onPressed, isNull);
    expect(btn('Seite vor').onPressed, isNull);
    // Ein Tipp auf den Pfeil: zurück in der App.
    await t.tap(find.byTooltip('Zurück'));
    await t.pumpAndSettle();
    expect(find.text('öffnen'), findsOneWidget);
    expect(find.byType(PortalAppPage), findsNothing);
  });
}
