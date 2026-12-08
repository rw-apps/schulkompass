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

  test('Zahlungsfrist führt zu Zahlungen, „verbinden“ ohne Gewicht', () {
    final pay = item(
      'm|mail:a|due:1',
      SummaryKind.message,
      day: DateTime(2026, 12, 9),
    );
    expect(summaryTarget([pay], {pay.key}), WidgetTarget.payments);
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

  // Wunsch 08.12.26: Zahlungsfristen und Essen führen an ihre Seite.
  test('Fristen, gemischt mit Nachrichten, Essen je Kind', () {
    final pay = item(
      'm|mail:a|due:1',
      SummaryKind.message,
      day: DateTime(2026, 12, 9),
    );
    final msg = item('m|1|2', SummaryKind.message);
    expect(
      summaryTarget([pay, msg], {pay.key, msg.key}),
      WidgetTarget.messages,
    );
    final m1 = item('e|1:11|a', SummaryKind.meal, day: DateTime(2026, 12, 9));
    final m2 = item('e|1:11|b', SummaryKind.meal, day: DateTime(2026, 12, 10));
    final m3 = item('e|2:22|a', SummaryKind.meal, day: DateTime(2026, 12, 9));
    final one = summaryLaunch(
      [m1, m2],
      {m1.key, m2.key},
      accounts: {m1.key: 7, m2.key: 7},
    );
    expect(one.target, WidgetTarget.meal);
    expect(one.account, 7);
    final two = summaryLaunch(
      [m1, m3],
      {m1.key, m3.key},
      accounts: {m1.key: 7, m3.key: 8},
    );
    expect(two.target, WidgetTarget.today);
    // Ohne bekanntes Konto: Heute.
    expect(summaryLaunch([m1], {m1.key}).target, WidgetTarget.today);
  });
}
