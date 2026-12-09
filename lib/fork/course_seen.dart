import 'dart:convert';

import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Gesehene Einträge und Dateien je Kurs („Konto:Kurs“ → IDs), geräteweit.
///
/// Ursache (Wunsch 09.12.26): Im Kurs war nicht zu erkennen, welche
/// Einträge und Dateien neu sind. Die Zahl am Reiter „Unterricht“ zählt
/// offene Hausaufgaben (preview_shell.dart, b.homework), nicht Neues –
/// deshalb merkt sich die App selbst, was schon gezeigt wurde.
/// IDs: Eintrag = CurrentEntry.entryID, Datei = [fileSeenId]. So gilt
/// auch eine Datei als neu, die eine Lehrkraft nachträglich an einen alten
/// Eintrag hängt (Nachprüfung 09.12.26).
/// Grenzen: nur dieses Gerät; ein nachträglich geänderter Text oder eine
/// später eingetragene Hausaufgabe am alten Eintrag gilt nicht als neu.
const courseSeenKey = 'fork-courses/seen';

/// Höchstens so viele IDs je Kurs (ein Halbjahr hat rund 40–80 Stunden mit
/// ihren Dateien).
const _maxPerCourse = 400;

/// Höchstens so viele Kurse; zuletzt geöffnete bleiben (Nachprüfung
/// 09.12.26: Kurse alter Schuljahre wuchsen sonst unbegrenzt mit).
const _maxCourses = 80;

/// ID einer Datei an einem Eintrag.
String fileSeenId(String entryId, String? fileName) =>
    '$entryId|${fileName ?? ''}';

Map<String, dynamic> _read(TypedSettings s) {
  try {
    final v = jsonDecode(s.getString(courseSeenKey) ?? '{}');
    return v is Map<String, dynamic> ? v : <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}

/// Neue IDs aus [ids] für [course] („Konto:Kurs“) und alle als gesehen
/// speichern. Erster Aufruf für einen Kurs: alles gilt als gesehen und
/// nichts als neu – sonst stünde nach dem Update überall „Neu“.
Set<String> takeNewEntries(
  TypedSettings? s,
  String course,
  Iterable<String> ids,
) {
  if (s == null) return const {};
  final now = [
    for (final id in ids)
      if (id.isNotEmpty) id,
  ];
  final all = _read(s);
  final prev = all.remove(course);
  final seen = prev is List ? {for (final x in prev) '$x'} : null;
  final fresh = seen == null ? <String>{} : {...now}.difference(seen);
  // Alte behalten (ein kurzzeitig fehlender Eintrag käme sonst als „neu“
  // zurück), begrenzt. Gekürzt werden nur alte, nicht mehr gelieferte IDs – nie unter die
  // aktuelle Liste. Ursache (Nachprüfung 09.12.26): Das Portal liefert die
  // neueste Stunde zuerst; „die letzten 400“ warf bei langen Kursen gerade
  // die neuesten weg, die dann bei jedem Besuch wieder „neu“ waren.
  final old = [...?seen?.where((x) => !now.contains(x))];
  final room = _maxPerCourse - now.length;
  final keptOld = room <= 0
      ? const <String>[]
      : old.sublist(old.length > room ? old.length - room : 0);
  // Zuletzt geöffneter Kurs ans Ende; die ältesten fallen heraus.
  all[course] = [...keptOld, ...now];
  while (all.length > _maxCourses) {
    all.remove(all.keys.first);
  }
  try {
    s.setString(courseSeenKey, jsonEncode(all));
  } catch (_) {}
  return fresh;
}

/// Stand eines abgemeldeten Kontos löschen (account_removal.dart):
/// Ein später unter derselben Nummer angelegtes Konto erbte ihn sonst.
void forgetCourseSeen(TypedSettings? s, int localId) {
  if (s == null) return;
  final all = _read(s);
  final before = all.length;
  all.removeWhere((k, _) => k.startsWith('$localId:'));
  if (all.length == before) return;
  try {
    s.setString(courseSeenKey, jsonEncode(all));
  } catch (_) {}
}
