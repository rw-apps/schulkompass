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

  hops();

  test('offene Räume laut Portal: umschalten, fehlender Raum = neu laden', () {
    final rooms = parseVideoRooms(html)!;
    expect(rooms.map((r) => r.id), ['r0', 'r1', 'r2', 'r3']);
    expect(parseVideoOpen('["r2"]'), ['r2']);
    expect(parseVideoOpen('<html>'), isNull);
    final next = applyVideoOpen(rooms, ['r2'])!;
    expect([for (final r in next) r.open], [false, false, true, false]);
    expect(applyVideoOpen(rooms, ['r9']), isNull);
  });

  test('ohne Tabelle (abgemeldet, Fehlerseite): null', () {
    expect(parseVideoRooms('<html><body>Anmelden</body></html>'), isNull);
  });
}

void hops() {
  test('Weiterleitung: Kopf, meta refresh, location.href', () {
    expect(
      videoNextHop(' https://konf.example/j?x=1 ', ''),
      'https://konf.example/j?x=1',
    );
    expect(
      videoNextHop(
        null,
        '<meta http-equiv="refresh" content="0; url=https://konf.example/a?b=1&amp;c=2">',
      ),
      'https://konf.example/a?b=1&c=2',
    );
    expect(
      videoNextHop(
        null,
        "<script>window.location.href = 'https://konf.example/z';</script>",
      ),
      'https://konf.example/z',
    );
    expect(videoNextHop(null, '<html>nichts</html>'), isNull);
  });
}
