// Blatt „Startbildschirm-Widget“ (Rückmeldung 09.12.26): Schalter je Kind,
// das letzte gezeigte bleibt an; Foto je Kind mit Vorgabe aus der früheren
// Einstellung für alle.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/live/live_data.dart';
import 'package:lanis/fork/ui/settings/widget_kids_sheet.dart';

import 'mail_data_test.dart' show memSettings;

void main() {
  Future<void> pump(
    WidgetTester t,
    Set<int> shown,
    void Function(Set<int>) changed, {
    int kids = 2,
  }) => t.pumpWidget(
    MaterialApp(
      localizationsDelegates: ForkL10n.localizationsDelegates,
      supportedLocales: ForkL10n.supportedLocales,
      locale: const Locale('de'),
      home: Scaffold(
        body: WidgetKidsSheet(
          kids: [
            for (var i = 1; i <= kids; i++)
              (id: i, name: 'Kind $i', avatar: const SizedBox()),
          ],
          shown: shown,
          onChanged: changed,
        ),
      ),
    ),
  );

  testWidgets('Schalter je Kind, letztes bleibt an', (t) async {
    Set<int>? got;
    await pump(t, {1, 2}, (s) => got = s);
    expect(find.byType(Switch), findsNWidgets(2));
    await t.tap(find.byType(Switch).last);
    expect(got, {1});
    await pump(t, {1}, (s) => got = s);
    final last = t.widget<Switch>(find.byType(Switch).first);
    expect(last.onChanged, isNull);
    await t.tap(find.byType(Switch).last);
    expect(got, {1, 2});
  });

  testWidgets('Ein Kind: keine Schalter', (t) async {
    await pump(t, {1}, (_) {}, kids: 1);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Startbildschirm-Widget'), findsOneWidget);
  });

  test('Foto je Kind: eigene Wahl, sonst frühere Vorgabe, sonst an', () {
    final s = memSettings();
    expect(showPhotoFor(s, null, 1), isTrue);
    s.setBool(showPhotosSetting, false);
    expect(showPhotoFor(s, null, 1), isFalse);
    s.setBool(showPhotoKey(1), true);
    expect(showPhotoFor(s, null, 1), isTrue);
    expect(showPhotoFor(s, null, 2), isFalse);
  });
}
