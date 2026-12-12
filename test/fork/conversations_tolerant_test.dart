import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';

/// Nachrichten-Übersicht liest abweichende Typen (Prüfbefund 12.12.26):
/// Zahl als Text oder fehlende Felder kippen nicht die ganze Liste.
void main() {
  test('unread als Text, Felder fehlen oder sind Zahlen', () {
    final e = OverviewEntry.fromJson({
      'Uniquid': 42,
      'Betreff': 'Ausflug',
      'unread': '1',
      'Datum': null,
    });
    expect(e.id, '42');
    expect(e.title, 'Ausflug');
    expect(e.unread, isTrue);
    expect(e.date, '');
    expect(e.hidden, isFalse);
    expect(OverviewEntry.fromJson({'unread': 1}).unread, isTrue);
    expect(OverviewEntry.fromJson({'unread': 0}).unread, isFalse);
  });
}
