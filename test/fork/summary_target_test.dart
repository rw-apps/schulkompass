import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/notify/summary.dart';
import 'package:lanis/fork/widget/launch_target.dart';
import 'package:lanis/fork/widget/widget_launch.dart';

SummaryItem item(String key, SummaryKind kind, {DateTime? day}) =>
    SummaryItem(key: key, kind: kind, name: 'Kind', text: 'x', day: day);

void main() {
  // Rückmeldung 08.12.26: „Nachricht von …“ öffnete Heute.
  test('nur neue Nachrichten: Reiter Nachrichten', () {
    final items = [
      item('c|1', SummaryKind.cancelled),
      item('m|1', SummaryKind.message),
    ];
    expect(summaryTarget(items, {'m|1'}), WidgetTarget.messages);
  });

  test('Neues gemischt oder ohne Nachricht: Heute', () {
    final items = [
      item('c|1', SummaryKind.cancelled),
      item('m|1', SummaryKind.message),
    ];
    expect(summaryTarget(items, {'c|1', 'm|1'}), WidgetTarget.today);
    expect(summaryTarget(items, {'c|1'}), WidgetTarget.today);
    // Keine bekannten neuen Zeilen: alle zählen.
    expect(summaryTarget(items, const {}), WidgetTarget.today);
  });

  test('nichts Neues: alle Zeilen zählen', () {
    final items = [item('m|1', SummaryKind.message)];
    expect(summaryTarget(items, const {}), WidgetTarget.messages);
  });

  test('Zahlungsfrist zählt nicht als Nachricht, „verbinden“ ohne Gewicht', () {
    final pay = item(
      'm|mail:a|due:1',
      SummaryKind.message,
      day: DateTime(2026, 12, 9),
    );
    expect(summaryTarget([pay], {pay.key}), WidgetTarget.today);
    final ready = item('m|school-ready:1', SummaryKind.message);
    final msg = item('m|2', SummaryKind.message);
    expect(
      summaryTarget([ready, msg], {ready.key, msg.key}),
      WidgetTarget.messages,
    );
    expect(summaryTarget([ready], {ready.key}), WidgetTarget.today);
  });

  test('Adresse mit Ziel Nachrichten wird gelesen', () {
    final l = WidgetLaunch.parse(
      Uri.parse('$widgetLaunchScheme://open?target=messages'),
    );
    expect(l?.target, WidgetTarget.messages);
  });

  test('neue „verbinden“-Zeile ersetzt das Neue nicht', () {
    expect(summaryTargetNeutral('m|school-ready:1'), isTrue);
    expect(summaryTargetNeutral('m|1|2'), isFalse);
  });
}
