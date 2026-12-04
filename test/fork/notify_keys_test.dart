import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/notify/notify_keys.dart';
import 'package:liblanis/liblanis.dart';

TypedSettings _mem() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

void main() {
  test('Große Termine: ohne eigenen Eintrag wie der Vertretungsplan', () {
    final a = _mem();
    expect(notifyEventsOn(a), isTrue);
    a.setBool('notification-vertretungsplan.php', false);
    expect(notifyEventsOn(a), isFalse, reason: 'bisher gemeinsam aus');
    a.setBool(notifyEventsKey, true);
    expect(notifyEventsOn(a), isTrue, reason: 'eigener Schalter gewinnt');
  });

  test('Nachrichten auch nachts: Standard aus', () {
    final s = _mem();
    expect(notifyNightMessages(s), isFalse);
    s.setBool(notifyNightMessagesKey, true);
    expect(notifyNightMessages(s), isTrue);
  });

  test(
    'Turnus: morgens stündlich, sonst alle 2 Stunden (Entscheidung 04.12.26)',
    () {
      expect(fullRunInterval(DateTime(2026, 12, 7, 6, 30)).inMinutes, 55);
      expect(fullRunInterval(DateTime(2026, 12, 7, 7, 59)).inMinutes, 55);
      expect(fullRunInterval(DateTime(2026, 12, 7, 8)).inMinutes, 115);
      expect(fullRunInterval(DateTime(2026, 12, 7, 23)).inMinutes, 115);
      final last = DateTime(2026, 12, 7, 9);
      final noon = DateTime(2026, 12, 7, 10, 50);
      expect(startRunDue(last, noon, fullRunInterval(noon)), isFalse);
      final later = DateTime(2026, 12, 7, 11);
      expect(startRunDue(last, later, fullRunInterval(later)), isTrue);
    },
  );

  test('Einmal-Lauf: zufällig 10 s bis 3 min verzögert', () {
    final r = math.Random(1);
    for (var i = 0; i < 500; i++) {
      final d = startRunDelay(r).inSeconds;
      expect(d, inInclusiveRange(10, 180));
    }
  });
}
