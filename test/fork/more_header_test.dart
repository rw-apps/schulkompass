// Kopfzeile von „Mehr“ (Wunsch 09.12.26): Schulportal mit Wort, Zahnrad.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/more/more_page.dart';

void main() {
  testWidgets('Schulportal und Einstellungen in der Kopfzeile', (t) async {
    final tapped = <String>[];
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: MorePage(
            onPortal: () => tapped.add('portal'),
            onSettings: () => tapped.add('settings'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Schulportal'), findsOneWidget);
    expect(find.byTooltip('Einstellungen'), findsOneWidget);
    await t.tap(find.text('Schulportal'));
    await t.tap(find.byTooltip('Einstellungen'));
    expect(tapped, ['portal', 'settings']);
    // Ohne Rückrufe (Demo): keine Knöpfe.
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: const Scaffold(body: MorePage()),
      ),
    );
    expect(find.text('Schulportal'), findsNothing);
  });
}
