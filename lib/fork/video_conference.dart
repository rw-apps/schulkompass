import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:liblanis/liblanis.dart';

/// Videokonferenz der Schule (videokonferenz.php) als eigene Ansicht.
///
/// Aufbau laut Export einer Schule (06.12.26, an einem Sonntag – alle Räume
/// geschlossen): Tabelle `#lgroomtab`, je Lerngruppe eine Zeile
/// `tr[data-room]` mit Kursname, Lehrkräften (Knopf mit Kürzel, darunter
/// die Namen als `li span`), „Raum betreten“ (`a.joinroom`, mit `hidden`
/// solange zu) bzw. „Raum nicht offen“ (`a.closedroom`) und einem Link auf
/// den Kurs. Darüber „Laufende Videokonferenzen“ mit einem Hinweis, wenn
/// keine läuft.
///
/// Grenzen: Wie die Seite bei laufender Konferenz aussieht, ist nicht
/// belegt – offen gilt, was `a.joinroom` ohne `hidden` zeigt. Die Seite
/// selbst frischt per Skript (sus_start.js) auf; die App lädt sie neu.
const videoModule = 'videokonferenz.php';

class VideoRoom {
  const VideoRoom({
    required this.course,
    required this.teachers,
    required this.open,
    this.join,
  });

  /// Lerngruppe, wie im Portal.
  final String course;

  /// Namen der Lehrkräfte; ohne Namen das Kürzel vom Knopf.
  final List<String> teachers;

  /// Raum offen (Knopf „Raum betreten“ sichtbar).
  final bool open;

  /// Adresse zum Betreten, relativ zum Portal
  /// („videokonferenz.php?a=goto&b=join&room=…“); null = keine.
  final String? join;
}

String _text(Element? e) => (e?.text ?? '')
    .replaceAll('\u00a0', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Räume aus der Seite; null, wenn die Tabelle fehlt (abgemeldet,
/// Fehlerseite, anderer Aufbau).
List<VideoRoom>? parseVideoRooms(String html) {
  final table = parse(html).querySelector('#lgroomtab');
  if (table == null) return null;
  final out = <VideoRoom>[];
  for (final tr in table.querySelectorAll('tr[data-room]')) {
    final tds = tr.querySelectorAll('td');
    if (tds.length < 3) continue;
    final course = _text(tds[0]);
    if (course.isEmpty) continue;
    final names = [
      for (final s in tds[1].querySelectorAll('li span'))
        if (_text(s).isNotEmpty) _text(s),
    ];
    final short = _text(tds[1].querySelector('button'));
    final join = tds[2].querySelector('a.joinroom');
    final href = join?.attributes['href']?.trim();
    out.add(
      VideoRoom(
        course: course,
        teachers: names.isNotEmpty ? names : [if (short.isNotEmpty) short],
        open: join != null && !join.classes.contains('hidden'),
        join: href == null || href.isEmpty ? null : href,
      ),
    );
  }
  return out;
}

Future<List<VideoRoom>?> loadVideoRooms(LanisSession session) async {
  final r = await session.dio.get(
    'https://start.schulportal.hessen.de/$videoModule',
  );
  return parseVideoRooms(r.data.toString());
}
