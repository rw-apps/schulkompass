import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (Prüfung 22.12.26): Der Hintergrund-Lauf schreibt die
/// Widget-Datei nie ohne die freien Tage des Kalenders. Ursache: Vor 19 Uhr
/// lud er den Kalender nicht und überschrieb an Ferientagen den richtigen
/// Stand der App mit einem normalen Schultag (encodeWidgetFree,
/// home_widget_data.dart).
void main() {
  final src = File('lib/fork/notify/notify_task.dart').readAsStringSync();

  test('erster Lauf des Tages lädt den Kalender, die übrigen nehmen '
      'die gemerkten Tage', () {
    expect(
      src,
      contains('if (events == null && !memo.today) await loadEvents();'),
    );
    expect(src, contains('...memo.days}'));
    // Nie wieder direkt ohne Kalender in die Datei.
    expect(src, isNot(contains('widgetFreeDays(events ?? const []')));
  });

  test('gemerkt wird nur ein gelungener Abruf', () {
    expect(src, contains('if (events case final loaded? when eventsOk)'));
  });

  test('Abruf reicht so weit wie die Widget-Datei', () {
    expect(src, contains('days: widgetDaysAhead + 1'));
  });
}
