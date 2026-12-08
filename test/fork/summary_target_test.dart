import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/notify/summary.dart';
import 'package:lanis/fork/widget/launch_target.dart';
import 'package:lanis/fork/widget/widget_launch.dart';

SummaryItem item(String key, SummaryKind kind) =>
    SummaryItem(key: key, kind: kind, name: 'Kind', text: 'x');

void main() {
  // Rückmeldung 08.12.26: „Nachricht von …“ öffnete Heute.
  test('nur neue Nachrichten: Reiter Nachrichten', () {
    final items = [
      item('c|1', SummaryKind.cancelled),
      item('m|1', SummaryKind.message),
    ];
    expect(summaryTarget(items, {'c|1'}), WidgetTarget.messages);
  });

  test('Neues gemischt oder ohne Nachricht: Heute', () {
    final items = [
      item('c|1', SummaryKind.cancelled),
      item('m|1', SummaryKind.message),
    ];
    expect(summaryTarget(items, const {}), WidgetTarget.today);
    expect(summaryTarget(items, {'m|1'}), WidgetTarget.today);
  });

  test('nichts Neues: alle Zeilen zählen', () {
    final items = [item('m|1', SummaryKind.message)];
    expect(summaryTarget(items, {'m|1'}), WidgetTarget.messages);
  });

  test('Adresse mit Ziel Nachrichten wird gelesen', () {
    final l = WidgetLaunch.parse(
      Uri.parse('$widgetLaunchScheme://open?target=messages'),
    );
    expect(l?.target, WidgetTarget.messages);
  });
}
