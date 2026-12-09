// Kopfzeile von „Mehr“ (Wunsch 09.12.26): Schulportal mit Wort, Zahnrad.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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
    expect(find.byTooltip('Schulportal im Browser'), findsOneWidget);
    await t.tap(find.text('Schulportal'));
    await t.tap(find.byTooltip('Einstellungen'));
    expect(tapped, ['portal', 'settings']);
    // Bedienungshilfen (Schalterbedienung, Voice Access) lösen über die
    // Tipp-Aktion aus (Nachprüfung 09.12.26: excludeSemantics verwarf sie).
    final sem = t.ensureSemantics();
    final owner = t.binding.pipelineOwner.semanticsOwner!;
    for (final label in ['Schulportal', 'Einstellungen']) {
      final node = t.getSemantics(find.bySemanticsLabel(label).first);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      owner.performAction(node.id, SemanticsAction.tap);
    }
    expect(tapped, ['portal', 'settings', 'portal', 'settings']);
    sem.dispose();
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

  for (final width in [320.0, 360.0]) {
    testWidgets('Große Schrift ×1,8 auf $width dp: kein Überlauf', (t) async {
      t.view.physicalSize = Size(width * 2, 1400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: MorePage(onPortal: () {}, onSettings: () {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // Ab großer Schrift nur das Symbol, Name im Tooltip.
      expect(find.text('Schulportal'), findsNothing);
      expect(find.byTooltip('Schulportal im Browser'), findsOneWidget);
    });
  }
}
