import 'dart:convert';

import 'package:dio/dio.dart' show Options;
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
/// Offen/zu: Das Portal traut der ausgelieferten Tabelle selbst nicht. Sein
/// Skript (module/videokonferenz/js/sus_start.js, öffentlich, gelesen
/// 07.12.26) fragt alle 10 s `videokonferenz.php?a=sus_start&b=update` –
/// Antwort: JSON-Liste der offenen `data-room` – schaltet danach
/// joinroom/closedroom um und lädt die Seite neu, wenn ein offener Raum in
/// der Tabelle fehlt. Die App macht es ebenso ([loadVideoOpen],
/// [applyVideoOpen]). Grenze: an einer laufenden Konferenz noch nicht am
/// Gerät gesehen.
const videoModule = 'videokonferenz.php';

class VideoRoom {
  const VideoRoom({
    this.id = '',
    required this.course,
    required this.teachers,
    required this.open,
    this.join,
  });

  /// Kennung `data-room` – so nennt sie die Liste der offenen Räume.
  final String id;

  /// Lerngruppe, wie im Portal.
  final String course;

  /// Namen der Lehrkräfte; ohne Namen das Kürzel vom Knopf.
  final List<String> teachers;

  /// Raum offen (Knopf „Raum betreten“ sichtbar).
  final bool open;

  /// Adresse zum Betreten, relativ zum Portal
  /// („videokonferenz.php?a=goto&b=join&room=…“); null = keine.
  final String? join;

  VideoRoom withOpen(bool o) => VideoRoom(
    id: id,
    course: course,
    teachers: teachers,
    open: o,
    join: join,
  );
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
        id: tr.attributes['data-room']?.trim() ?? '',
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

/// Offene Räume laut Portal (Liste der `data-room`); null = nicht lesbar.
List<String>? parseVideoOpen(String body) {
  try {
    final v = jsonDecode(body);
    if (v is! List) return null;
    return [for (final e in v) '$e'];
  } catch (_) {
    return null;
  }
}

Future<List<String>?> loadVideoOpen(LanisSession session) async {
  final r = await session.dio.get(
    'https://start.schulportal.hessen.de/$videoModule',
    queryParameters: const {'a': 'sus_start', 'b': 'update'},
  );
  // Als JSON ausgeliefert, hat dio die Liste schon entschlüsselt.
  final d = r.data;
  if (d is List) return [for (final e in d) '$e'];
  return parseVideoOpen(d.toString());
}

/// Räume mit offen/zu laut [open]; null, wenn ein offener Raum in der
/// Tabelle fehlt – dann wie das Portal die Seite neu laden.
List<VideoRoom>? applyVideoOpen(List<VideoRoom> rooms, List<String> open) {
  final ids = {for (final r in rooms) r.id};
  if (open.any((o) => !ids.contains(o))) return null;
  return [for (final r in rooms) r.withOpen(open.contains(r.id))];
}

/// Abmelden beendet alle Sitzungen des Kontos, auch die der App – nie
/// ansteuern (wie portalNavigation, portal_app_page.dart).
bool _logout(Uri u) =>
    u.queryParameters.containsKey('logout') || u.path == '/login/logout.php';

/// Ziel von „Raum betreten“: Das Portal leitet [join] zur Konferenz weiter;
/// die App folgt der Weiterleitung selbst (höchstens drei Schritte, mit der
/// Anmeldung der Sitzung) und gibt die erste Adresse außerhalb von
/// start.schulportal.hessen.de zurück – die öffnet der Browser, wo Kamera
/// und Mikrofon zuverlässig laufen (Entwurf abgenommen 07.12.26: „Öffnet die
/// Konferenz im Browser“).
///
/// Nur https (sonst ginge das Sitzungs-Cookie unverschlüsselt hinaus), nie
/// Abmelden. Die Seite selbst wird nur bei kleinen Antworten (unter 4000
/// Zeichen, reine Weiterleitungsseite) nach einer Adresse durchsucht – eine
/// normale Portalseite enthält eigene Skript-Adressen (Nachprüfung
/// 07.12.26). Grenze: Wie das Portal weiterleitet, ist ohne laufende
/// Konferenz nicht belegt; sonst null – dann öffnet die Seite das Portal in
/// der App (VideoConferencePage._join).
Future<Uri?> videoJoinTarget(LanisSession session, String join) async {
  var at = Uri.parse('https://start.schulportal.hessen.de/').resolve(join);
  for (var hop = 0; hop < 3; hop++) {
    final r = await session.dio.getUri(
      at,
      options: Options(
        followRedirects: false,
        validateStatus: (c) => c != null && c < 400,
      ),
    );
    final body = r.data?.toString() ?? '';
    final next = videoNextHop(
      r.headers.value('location'),
      body.length < 4000 ? body : '',
    );
    if (next == null) return null;
    at = at.resolve(next);
    if (at.scheme != 'https' || _logout(at)) return null;
    // Zur Anmeldung umgeleitet (Sitzung abgelaufen): nicht im Browser
    // anmelden lassen, sondern das Portal in der App nehmen (null).
    if (at.host == 'login.schulportal.hessen.de') return null;
    if (at.host != 'start.schulportal.hessen.de') return at;
  }
  return null;
}

/// Nächste Adresse aus Weiterleitungs-Kopf oder Seite; null = keine.
String? videoNextHop(String? location, String body) {
  if (location != null && location.trim().isNotEmpty) return location.trim();
  final meta = RegExp(
    r'''<meta[^>]+http-equiv=["']?refresh["']?[^>]+content=["'][^"']*url=([^"'>]+)''',
    caseSensitive: false,
  ).firstMatch(body);
  if (meta != null) return meta.group(1)!.trim().replaceAll('&amp;', '&');
  final js = RegExp(
    r'''location(?:\.href)?\s*=\s*["']([^"']+)["']''',
  ).firstMatch(body);
  return js?.group(1)?.trim().replaceAll('&amp;', '&');
}
