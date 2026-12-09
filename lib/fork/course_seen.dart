import 'dart:convert';

import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Gesehene Einträge je Kurs („Konto:Kurs“ → Eintrags-IDs), geräteweit.
///
/// Ursache (Wunsch 09.12.26): Im Kurs war nicht zu erkennen, welche
/// Einträge und Dateien neu sind. Die Zahl am Reiter „Unterricht“ zählt
/// offene Hausaufgaben (preview_shell.dart, b.homework), nicht Neues –
/// deshalb merkt sich die App selbst, was schon gezeigt wurde.
/// Grenze: nur dieses Gerät; ein anderes Gerät zeigt eigene „Neu“.
const courseSeenKey = 'fork-courses/seen';

/// Höchstens so viele IDs je Kurs (ein Halbjahr hat rund 40–80 Stunden).
const _maxPerCourse = 300;

/// Neue Eintrags-IDs aus [ids] für [course] („Konto:Kurs“) und alle als
/// gesehen speichern. Erster Aufruf für einen Kurs: alles gilt als gesehen
/// und nichts als neu – sonst stünde nach dem Update überall „Neu“.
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
  Map<String, dynamic> all;
  try {
    final v = jsonDecode(s.getString(courseSeenKey) ?? '{}');
    all = v is Map<String, dynamic> ? v : <String, dynamic>{};
  } catch (_) {
    all = <String, dynamic>{};
  }
  final prev = all[course];
  final seen = prev is List ? {for (final x in prev) '$x'} : null;
  final fresh = seen == null ? <String>{} : {...now}.difference(seen);
  // Alte behalten (ein kurzzeitig fehlender Eintrag käme sonst als „neu“
  // zurück), neueste zuletzt, begrenzt.
  final merged = [...?seen?.where((x) => !now.contains(x)), ...now];
  all[course] = merged.length > _maxPerCourse
      ? merged.sublist(merged.length - _maxPerCourse)
      : merged;
  try {
    s.setString(courseSeenKey, jsonEncode(all));
  } catch (_) {}
  return fresh;
}
