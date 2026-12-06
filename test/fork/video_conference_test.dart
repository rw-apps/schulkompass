import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/video_conference.dart';

void main() {
  final html = File(
    'test/fork/fixtures/video_conference.html',
  ).readAsStringSync();

  test('Räume, Lehrkräfte und offen/zu aus der Tabelle', () {
    final rooms = parseVideoRooms(html)!;
    expect(rooms.map((r) => r.course), [
      'Mathematik 9b',
      'Deutsch 9b',
      'Englisch E1',
      'Physik 9',
    ]);
    expect(rooms[0].open, isFalse);
    expect(rooms[1].open, isTrue);
    expect(rooms[1].join, 'videokonferenz.php?a=goto&b=join&room=abc123');
    expect(rooms[1].teachers, ['Frau Muster']);
    expect(rooms[3].teachers, ['Herr Test', 'Frau Demo']);
  });

  test('ohne Tabelle (abgemeldet, Fehlerseite): null', () {
    expect(parseVideoRooms('<html><body>Anmelden</body></html>'), isNull);
  });
}
