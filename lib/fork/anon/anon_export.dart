import 'package:dio/dio.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork_identity.dart' show forkAppName;

import 'package:lanis/view/settings/subsettings/debug_export.dart'
    show filterPresetsForSchool;
import 'package:lanis/view/settings/subsettings/debug_export_presets.dart';

import 'anonymizer.dart';

/// Ergebnis des anonymen Exports: der Text zum Teilen und die Wörter, die
/// unverändert blieben (zur Prüfung vor dem Teilen).
class AnonExport {
  const AnonExport({required this.text, required this.kept});

  final String text;
  final List<String> kept;
}

/// Seiten des anonymen Exports je Kontoart – nur lesende Abrufe (GET bzw.
/// die POST-Abfragen, mit denen auch die App liest).
///
/// Bewusst NICHT dabei:
/// - Nachrichten, Profil, Abgaben, Krankmeldung: persönlicher als der
///   Aufbau wert ist; ihr Aufbau ist aus Schülerkonten bekannt.
///
/// Wahltool, Videokonferenz und Oberstufenkurswahl sind seit 05.12.26 dabei
/// (Wunsch: App-Ansichten unter „Organisation“) – mit zusätzlicher
/// Bereinigung ([_sensitiveSections]): ohne angehakte Auswahl, Ziffernfolgen
/// ab vier Stellen maskiert.
/// - Kursseiten von Lehrkräften: Ursache (liblanis LessonsTeacherParser,
///   'deleteBookEntry'/'newBookEntry'): Auf der Lehrerseite stehen auch
///   ändernde Links. Welche nur lesen, zeigt erst die Übersicht; daher
///   folgt der Export dort keinem Kurslink.
///
/// Ausnahmen für Lehrkräfte (16.12.26), nur lesend und nur, wenn die Seite
/// sie verlinkt: aus stundenplan.php eigener Plan, Aufsichten und freie
/// Räume ([parseTeacherTimetableLinks]), aus meinunterricht.php die zwei
/// Vertretungsseiten ([parseTeacherSubstitutionLinks]).
List<DebugExportPresetId> anonPresetsFor(AccountType? type) => [
  DebugExportPresetId.appOverview,
  DebugExportPresetId.substitutionsMain,
  DebugExportPresetId.substitutionsAjax,
  DebugExportPresetId.timetable,
  DebugExportPresetId.calendarMain,
  DebugExportPresetId.calendarEvents,
  if (type == AccountType.teacher) ...[
    DebugExportPresetId.lessonsTeacher,
    // Lehrer-Testkonto 16.12.26: eigener Plan, Aufsichten, freie Räume,
    // „Mein Tag“ und eigene Vertretungen – nur lesend, Grundlage für
    // spätere Lehrer-Ansichten.
    DebugExportPresetId.timetableTeacher,
    DebugExportPresetId.myDay,
    DebugExportPresetId.substitutionsTeacher,
  ] else ...[
    DebugExportPresetId.lessonsStudent,
    DebugExportPresetId.lessonsCourseDetail,
  ],
  DebugExportPresetId.studyGroups,
  DebugExportPresetId.dataStorage,
  // Angebote unter „Organisation“ (Wunsch 05.12.26); nur wenn die Schule
  // sie anbietet (filterPresetsForSchool).
  DebugExportPresetId.elections,
  DebugExportPresetId.videoConference,
  DebugExportPresetId.courseChoice,
  // Stundenplan je Kind (Geschwister im Elternkonto, 05.11.26): klärt, ob
  // das Portal den Plan eines zweiten Kindes über `p=` liefert. Gleiche
  // Wörter bleiben gleich verwürfelt, die Pläne der Kinder lassen sich also
  // vergleichen. Die Reihenfolge des Abrufs gibt debugExportPresets vor
  // (dort zuletzt, Sitzungsrisiko), nicht diese Liste.
  if (type == AccountType.parent) DebugExportPresetId.timetableKids,
];

String _typeName(AccountType? t) => switch (t) {
  AccountType.teacher => 'Lehrkraft',
  AccountType.parent => 'Eltern',
  AccountType.student => 'Schüler',
  null => 'unbekannt',
};

/// Ruft die Seiten aus [anonPresetsFor] ab und gibt sie nur anonymisiert
/// zurück (Anonymizer). Die Rohantworten bleiben im Speicher; gebraucht
/// werden sie nur, um Folgeseiten zu finden (Kurslinks, Plan-Tage,
/// Lehrer-Unterseiten).
///
/// Ausgegeben werden je Seite: Methode, Pfad mit verwürfelten Werten,
/// Status, Inhaltstyp und der anonymisierte Inhalt. Keine Kopfzeilen und
/// keine Cookies (darin Sitzung und Schulnummer). Die Schulnummer ist
/// außerdem in [Anonymizer.secretNumbers] und verschwindet aus allen Zahlen.
Future<AnonExport> runAnonExport({
  required Dio dio,
  required AccountType? type,
  required int schoolId,
  required List<dynamic> travelMenu,
  required String version,
  DateTime? now,
  void Function(int done, int total)? onProgress,
  Anonymizer? anonymizer,
}) async {
  final a = anonymizer ?? Anonymizer(secretNumbers: ['$schoolId']);
  final wanted = anonPresetsFor(type).toSet();
  final presets = filterPresetsForSchool(
    selected: wanted,
    travelMenu: travelMenu,
  ).kept;

  final ctx = DebugExportPresetContext();
  final out = StringBuffer();
  final day = (now ?? DateTime.now()).toIso8601String().substring(0, 10);

  // Antworten, die Folgeseiten brauchen, werden vorab geholt und unten
  // wiederverwendet (kein zweiter Abruf): der Vertretungsplan (seine Tage
  // braucht substitutionsAjax) und die Kursübersicht (Kurslinks für
  // lessonsCourseDetail).
  final fetched = <String, Response<dynamic>?>{};
  Future<Response<dynamic>?> get(String name, DebugExportHttpRequest r) async =>
      fetched[name] ??= await _tryRequest(dio, r);

  if (presets.any((p) => p.needsSubstitutionHtml)) {
    final r = await get(
      DebugExportPresetId.substitutionsMain.name,
      substitutionsMainRequest(),
    );
    ctx.substitutionsHtml = _asString(r?.data);
  }
  final sections = <(String, DebugExportHttpRequest)>[];
  for (final p in presets) {
    for (final s in p.buildSections(ctx)) {
      sections.add((s.name, s.request));
      if (p.id == DebugExportPresetId.lessonsStudent) {
        ctx.lessonsHtml = _asString((await get(s.name, s.request))?.data);
      }
      // Lehrkraft: Links für timetableTeacher und substitutionsTeacher
      // (beide weiter hinten). Die Antwort landet im Zwischenspeicher
      // `fetched`, unten wird sie nicht erneut abgerufen.
      if (p.id == DebugExportPresetId.timetable &&
          presets.any((x) => x.id == DebugExportPresetId.timetableTeacher)) {
        ctx.timetableHtml = _asString((await get(s.name, s.request))?.data);
      }
      if (p.id == DebugExportPresetId.lessonsTeacher &&
          presets.any(
            (x) => x.id == DebugExportPresetId.substitutionsTeacher,
          )) {
        ctx.lessonsTeacherHtml = _asString(
          (await get(s.name, s.request))?.data,
        );
      }
    }
  }

  final body = StringBuffer();
  if (presets.any((p) => p.id == DebugExportPresetId.timetableKids) &&
      !sections.any((x) => x.$1.startsWith('timetableKids'))) {
    body
      ..writeln('=== timetableKids: übersprungen ===')
      ..writeln('Keine Kinder in „mein Unterricht“ gefunden (data-pupil).')
      ..writeln();
  }
  if (presets.any((p) => p.id == DebugExportPresetId.timetableTeacher) &&
      !sections.any((x) => x.$1.startsWith('timetableTeacher'))) {
    body
      ..writeln('=== timetableTeacher: übersprungen ===')
      ..writeln('Keine Links zum eigenen Plan in stundenplan.php gefunden.')
      ..writeln();
  }
  if (presets.any((p) => p.id == DebugExportPresetId.substitutionsTeacher) &&
      !sections.any((x) => x.$1.startsWith('substitutionsTeacher'))) {
    body
      ..writeln('=== substitutionsTeacher: übersprungen ===')
      ..writeln('Keine Vertretungsseiten in „Mein Unterricht“ verlinkt.')
      ..writeln();
  }
  for (final (i, (name, request)) in sections.indexed) {
    onProgress?.call(i, sections.length);
    body.writeln('=== $name: ${request.method} ${_shortUrl(a, request)} ===');
    final r = await get(name, request);
    if (r == null) {
      body.writeln('Fehler beim Abruf');
    } else {
      final ct = r.headers.value('content-type') ?? '';
      // Weitergeleitet: Ziel (verwürfelt) nennen – bei timetableKids die
      // eigentliche Antwort auf die Frage (Kind 2 oder zurück zu Kind 1).
      // requestOptions.path ist die an dio übergebene Adresse, ohne
      // queryParameters (Prüfung 05.11.26: uri enthielt sie, der Pfeil stand
      // dann auch ohne Weiterleitung). Grenze: höchstens zwei Sprünge
      // (_request); beim dritten 302 zeigt der Pfeil den zweiten.
      final to = r.requestOptions.path;
      if (to != request.url) {
        final shown = a.url(to.replaceFirst('$sphBase/', ''));
        body.writeln(
          '→ ${_sensitiveSections.contains(name) ? _sensitiveClean(shown) : shown}',
        );
      }
      final loc = r.headers.value('location') ?? '';
      if (r.statusCode == 302 &&
          !Uri.parse(
            to,
          ).resolve(loc.trim()).toString().startsWith('$sphBase/')) {
        body.writeln('→ extern (nicht gefolgt)');
      }
      body.writeln('Status ${r.statusCode} · $ct');
      final anon = a.body(_asString(r.data), contentType: ct);
      body.writeln(
        _sensitiveSections.contains(name) ? _sensitiveClean(anon) : anon,
      );
    }
    body.writeln();
  }
  onProgress?.call(sections.length, sections.length);
  // Kinder-Kennungen durch „KIND1“, „KIND2“ ersetzen (Prüfung 05.11.26):
  // Zahlen bleiben sonst unverändert (Anonymizer); für die Frage zählt nur,
  // welches Kind, nicht seine Kennung. Grenze: nur Kennungen ab vier
  // Ziffern, damit keine Stunden- oder Datumszahl getroffen wird.
  var text = body.toString();
  for (final (i, id) in parsePupilIds(ctx.lessonsHtml ?? '').indexed) {
    if (id.length < 4) continue;
    text = text.replaceAll(RegExp('(?<!\\d)$id(?!\\d)'), 'KIND${i + 1}');
  }

  out
    ..writeln('$forkAppName-App – anonymer Export')
    ..writeln('Version $version · Konto: ${_typeName(type)} · $day')
    ..writeln(
      'Verwürfelt: alle Wörter außer Beschriftungen (gleiche Wörter gleich), '
      'Noten und Punkte zufällig, Schulnummer entfernt, keine Bilder, '
      'Skripte, Cookies oder Kopfzeilen.',
    )
    ..writeln(
      'Unverändert: Seitenaufbau, Zahlen (Kinder-Kennungen ab vier Ziffern '
      'als KIND1, KIND2 …), Uhrzeiten, Daten und:',
    )
    ..writeln(a.kept.join(', '))
    ..writeln()
    ..write(text);
  return AnonExport(text: out.toString(), kept: a.kept.toList());
}

/// Abschnitte mit eigener Bereinigung (Nachprüfung 05.12.26).
const _sensitiveSections = {'elections', 'videoConference', 'courseChoice'};

/// Ohne `checked`/`selected` (sonst stünden die eigene Stimme bzw. die
/// gewählten Kurse über die Position im Export) und mit maskierten
/// Ziffernfolgen ab vier Stellen (Einwahlnummern, PINs, Raum-IDs einer
/// laufenden Konferenz – Zahlen verwürfelt der Anonymizer nicht).
/// Grenze: Kürzere Zahlen (Stunden, Klassenstufen) bleiben.
String _sensitiveClean(String s) => s
    .replaceAll(
      RegExp(
        r'''\s(checked|selected)(=("[^"]*"|'[^']*'|\S+))?''',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAllMapped(RegExp(r'\d{4,}'), (m) => '#' * m[0]!.length);

String _shortUrl(Anonymizer a, DebugExportHttpRequest r) {
  final u = r.url.replaceFirst('$sphBase/', '');
  final q = r.queryParameters;
  if (q == null || q.isEmpty) return a.url(u);
  final s = q.entries.map((e) => '${e.key}=${e.value}').join('&');
  return a.url(u.contains('?') ? '$u&$s' : '$u?$s');
}

String _asString(Object? d) => d is String ? d : '${d ?? ''}';

Future<Response<dynamic>?> _tryRequest(
  Dio dio,
  DebugExportHttpRequest r,
) async {
  try {
    return await _request(dio, r);
  } catch (_) {
    return null;
  }
}

/// Wie runDebugExportPresets: Weiterleitungen (302) höchstens zweimal, als
/// GET ohne Inhalt.
Future<Response<dynamic>> _request(Dio dio, DebugExportHttpRequest r) async {
  var current = r;
  for (var hop = 0; ; hop++) {
    final res = await dio.request<dynamic>(
      current.url,
      options: Options(
        method: current.method,
        headers: current.headers,
        contentType: current.contentType,
        followRedirects: false,
        validateStatus: (_) => true,
      ),
      data: current.data,
      queryParameters: current.queryParameters,
    );
    final loc = res.headers.value('location');
    if (res.statusCode != 302 || loc == null || hop >= 2) return res;
    final next = Uri.parse(current.url).resolve(loc.trim()).toString();
    // Nur innerhalb des Portals folgen (Nachprüfung 05.12.26): Eine
    // Weiterleitung ins Videokonferenzsystem o. ä. könnte selbst etwas
    // auslösen (Beitritt); dann bleibt die 302-Antwort stehen.
    if (!next.startsWith('$sphBase/')) return res;
    current = DebugExportHttpRequest(
      method: 'GET',
      url: next,
      headers: current.headers,
    );
  }
}

/// Eine einzelne Seite abrufen und anonymisieren – für „Anonym senden“ bei
/// einer Seite, die die App nicht lesen konnte (page_report.dart).
/// Ursache (Entwurf 26.10.26): Statt des ganzen Exports nur die Seite, an
/// der es scheiterte – kleiner und genau passend zum Fehler.
Future<AnonExport> anonPage({
  required Dio dio,
  required DebugExportHttpRequest request,
  required int schoolId,
  required String version,
  required String label,
  Anonymizer? anonymizer,
}) async {
  final a = anonymizer ?? Anonymizer(secretNumbers: ['$schoolId']);
  final r = await _request(dio, request);
  final ct = r.headers.value('content-type') ?? '';
  final page = a.body(_asString(r.data), contentType: ct);
  final text = StringBuffer()
    ..writeln('$forkAppName-App – anonyme Seite: $label')
    ..writeln('Version $version · ${request.method} ${_shortUrl(a, request)}')
    ..writeln('Status ${r.statusCode} · $ct')
    ..writeln('Unverändert: ${a.kept.join(', ')}')
    ..writeln()
    ..write(page);
  return AnonExport(text: text.toString(), kept: a.kept.toList());
}
