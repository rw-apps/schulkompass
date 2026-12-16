import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../../../generated/l10n.dart';

const sphBase = 'https://start.schulportal.hessen.de';

const _xhrFormHeaders = <String, String>{
  'Accept': '*/*',
  'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
  'Sec-Fetch-Dest': 'empty',
  'Sec-Fetch-Mode': 'cors',
  'Sec-Fetch-Site': 'same-origin',
};

const _conversationsXhrHeaders = <String, String>{
  ..._xhrFormHeaders,
  'X-Requested-With': 'XMLHttpRequest',
};

enum DebugExportPresetId {
  appOverview,
  absences,
  substitutionsMain,
  timetable,
  calendarMain,
  lessonsStudent,
  lessonsCourseDetail,
  timetableKids,
  lessonsTeacher,
  timetableTeacher,
  myDay,
  substitutionsTeacher,
  dataStorage,
  dataStorageFolders,
  studyGroups,
  substitutionsAjax,
  calendarEvents,
  conversations,
  elections,
  videoConference,
  courseChoice,
  profile,
  submissions,
}

/// Built request ready for [Dio.request].
class DebugExportHttpRequest {
  final String method;
  final String url;
  final Map<String, dynamic>? queryParameters;
  final Object? data;
  final Map<String, String> headers;
  final String? contentType;

  const DebugExportHttpRequest({
    required this.method,
    required this.url,
    this.queryParameters,
    this.data,
    this.headers = const {},
    this.contentType,
  });

  DebugExportHttpRequest copyWith({
    String? method,
    String? url,
    Map<String, dynamic>? queryParameters,
    Object? data,
    Map<String, String>? headers,
    String? contentType,
  }) {
    return DebugExportHttpRequest(
      method: method ?? this.method,
      url: url ?? this.url,
      queryParameters: queryParameters ?? this.queryParameters,
      data: data ?? this.data,
      headers: headers ?? this.headers,
      contentType: contentType ?? this.contentType,
    );
  }
}

/// One logged subsection produced by a preset (e.g. one AJAX date).
class DebugExportSection {
  final String name;
  final DebugExportHttpRequest request;
  final String? note;

  const DebugExportSection({
    required this.name,
    required this.request,
    this.note,
  });
}

/// Shared state while expanding selected presets into HTTP sections.
class DebugExportPresetContext {
  String? substitutionsHtml;

  /// Fork: Antwort von meinunterricht.php (gesetzt im Runner nach dem Preset
  /// lessonsStudent), Quelle der Kurs-Links für [parseCourseDetailLinks] und
  /// der Kinder-Kennungen für [parsePupilIds] (timetableKids).
  String? lessonsHtml;

  /// Fork: Antwort von dateispeicher.php (Startordner), Quelle der Ordner für
  /// [parseDataStorageFolders].
  String? dataStorageHtml;

  /// Fork: Antwort von stundenplan.php (gesetzt im Runner nach dem Preset
  /// timetable), Quelle der Links für [parseTeacherTimetableLinks].
  String? timetableHtml;

  /// Fork: Antwort von `meinunterricht.php?jump=no` (gesetzt im Runner nach
  /// dem Preset lessonsTeacher), Quelle für [parseTeacherSubstitutionLinks].
  String? lessonsTeacherHtml;
}

/// Fork: Lesende Unterseiten der Stundenplan-Übersicht einer Lehrkraft, in
/// der Form (Abschnittsname, Link).
///
/// Ursache (Lehrer-Testkonto, anonymer Export 16.12.26): `stundenplan.php`
/// ist für Lehrkräfte nur eine Übersicht. Den eigenen Plan, die Aufsichten
/// und die freien Räume gibt es nur über Links darin; der eigene Plan trägt
/// das eigene Kürzel (`t=`), das die App sonst nicht kennt.
/// Beleg: Im Menü steht der eigene Plan als `a=detail&e=1&t=…` (ein Kürzel,
/// zweimal verlinkt), die Liste aller Lehrkräfte dagegen als
/// `e=1&a=detail&t=…` – daran wird er erkannt.
/// Grenze: Stehen in Menü-Reihenfolge ZWEI verschiedene Kürzel, ist nicht
/// klar, welches das eigene ist – dann kein eigener Plan (lieber keiner als
/// ein fremder). Ändert das Portal die Reihenfolge der Parameter, fehlt er
/// ebenso. Pläne anderer Lehrkräfte, Klassen und Räume werden bewusst nicht
/// abgerufen.
List<(String, String)> parseTeacherTimetableLinks(String html) {
  // Ende des Werts von `a=`: `&amp;` oder Linkende, damit z. B. ein
  // späteres `a=freeRoomBuchen` nicht als `a=freeRoom` gilt. Ein zweites
  // `a=` im Rest ist ausgeschlossen (PHP nähme den letzten Wert).
  List<String> all(String pattern) => [
    for (final m in RegExp(
      'href="(stundenplan\\.php\\?$pattern)"',
    ).allMatches(html))
      m.group(1)!.replaceAll('&amp;', '&'),
  ];

  final own = all('a=detail&amp;e=1&amp;t=[^"&]+(?:&amp;(?![^"]*a=)[^"]*)?');
  final ownCodes = {
    for (final l in own) RegExp(r'[?&]t=([^&]*)').firstMatch(l)!.group(1),
  };
  final breaks = all('a=detail_pause&amp;e=1(?:&amp;date=[^"&]*)?');
  final free = [
    ...all('a=freeRoom&amp;e=1(?:&amp;(?![^"]*a=)[^"]*)?'),
    ...all('a=freeRoom'),
  ];
  return [
    if (ownCodes.length == 1) ('eigenerPlan', own.first),
    if (breaks.isNotEmpty) ('aufsichten', breaks.first),
    if (free.isNotEmpty) ('freieRaeume', free.first),
  ];
}

/// Fork: Lesende Vertretungsseiten aus der Lehrer-Übersicht von
/// meinunterricht.php, in der Form (Abschnittsname, Link).
///
/// Ursache (Lehrer-Testkonto 16.12.26): Der Vertretungsplan zeigt Lehrkräften
/// die ganze Schule; die eigenen Vertretungen stehen nur hier.
/// Beleg: Links `a=vertretung_lul_start#history` und
/// `a=vertretung_lul_takeovers` in der Lehrer-Übersicht.
/// Grenze: Nur diese beiden Seiten und nur, wenn die Übersicht sie verlinkt
/// (sonst kann eine Fehlerseite die Sitzung beenden, s.
/// [DebugExportPreset.modulePhp]). Das Formular zum Anfordern
/// (`vertretung_lul_anforderung`) und Links in den Seiten bleiben aus – dort
/// stehen auch ändernde Aktionen.
List<(String, String)> parseTeacherSubstitutionLinks(String html) {
  bool has(String a) =>
      RegExp('href="meinunterricht\\.php\\?a=$a(?:[#&"])').hasMatch(html);
  return [
    if (has('vertretung_lul_start'))
      ('start', 'meinunterricht.php?a=vertretung_lul_start'),
    if (has('vertretung_lul_takeovers'))
      ('uebernahmen', 'meinunterricht.php?a=vertretung_lul_takeovers'),
  ];
}

/// Fork: bis zu [max] Ordnernummern aus dem Startordner des Dateispeichers
/// (`data-dir="6"`). Ursache (Wunsch 20.10.26, Dateispeicher in der App):
/// Der Export enthielt nur den Startordner; wie ein Ordner mit Dateien
/// aussieht (table#files, liblanis DataStorageParser.getNode), war an
/// echten Daten nicht prüfbar.
List<int> parseDataStorageFolders(String html, {int max = 3}) {
  final ids = <int>[];
  for (final m in RegExp(r'data-dir="(\d+)"').allMatches(html)) {
    final id = int.parse(m.group(1)!);
    if (id == 0 || ids.contains(id)) continue;
    ids.add(id);
    if (ids.length >= max) break;
  }
  return ids;
}

/// Fork: Kinder-Kennungen der Eltern-Ansicht von meinunterricht.php
/// (`h2[data-pupil="…"]`, parseParentLessons in lib/fork/lessons_parent.dart),
/// in der Reihenfolge der Seite. Grenze: höchstens [max]; `data-pupil-id`
/// (Krankmelde-Formular) zählt nicht.
List<String> parsePupilIds(String html, {int max = 4}) {
  final ids = <String>[];
  for (final m in RegExp(r'data-pupil="(\d+)"').allMatches(html)) {
    final id = m.group(1)!;
    if (ids.contains(id)) continue;
    ids.add(id);
    if (ids.length >= max) break;
  }
  return ids;
}

/// Fork: bis zu [max] verschiedene Kurs-Detail-Links aus meinunterricht.php.
///
/// Ursache: Für Elternkonten fehlte eine echte Antwort der Kursseite
/// (`meinunterricht.php?a=sus_view&id=…&p=<Kind>`, Export Schule A 16.10.26); ohne
/// sie lässt sich die Detailansicht für Eltern nicht bauen. Grenze: Links mit
/// `halb=` (Halbjahres-Varianten derselben Mappe) werden ausgelassen, damit
/// zwei VERSCHIEDENE Kurse kommen.
List<String> parseCourseDetailLinks(String html, {int max = 2}) {
  final links = <String>[];
  for (final m in RegExp(
    r'href="(meinunterricht\.php\?a=sus_view[^"]*)"',
  ).allMatches(html)) {
    final link = m.group(1)!.replaceAll('&amp;', '&');
    if (link.contains('halb=') || links.contains(link)) continue;
    links.add(link);
    if (links.length >= max) break;
  }
  return links;
}

typedef DebugExportSectionBuilder =
    List<DebugExportSection> Function(DebugExportPresetContext ctx);

class DebugExportPreset {
  final DebugExportPresetId id;
  final String Function(AppLocalizations l10n) label;

  /// Needs the substitutions main HTML (for `data-tag` date discovery).
  final bool needsSubstitutionHtml;

  final DebugExportSectionBuilder buildSections;

  /// Fork: Modul-Datei laut App-Liste der Schule (`link` in
  /// startseite.php?a=ajax&f=apps), null = immer abfragen.
  ///
  /// Ursache: Export Schule A/Eltern 16.10.26 10:19 — `dateispeicher.php` gibt es
  /// an der Schule nicht; das Portal antwortete mit einer Fehlerseite, setzte
  /// einen neuen, NICHT angemeldeten sid und alle folgenden Presets liefen auf
  /// „Login nötig“. Nicht freigeschaltete Module werden daher übersprungen.
  final String? modulePhp;

  const DebugExportPreset({
    required this.id,
    required this.label,
    this.modulePhp,
    required this.buildSections,
    this.needsSubstitutionHtml = false,
  });
}

DebugExportHttpRequest _get(String path) =>
    DebugExportHttpRequest(method: 'GET', url: '$sphBase/$path');

DebugExportHttpRequest substitutionsMainRequest() =>
    _get('vertretungsplan.php');

/// [tag] must be `dd.MM.yyyy` as used by the substitutions parser.
DebugExportHttpRequest substitutionsAjaxRequest(String tag) =>
    DebugExportHttpRequest(
      method: 'POST',
      url: '$sphBase/vertretungsplan.php',
      queryParameters: const {'a': 'my'},
      data: {'tag': tag, 'ganzerPlan': 'true'},
      headers: _xhrFormHeaders,
      contentType: Headers.formUrlEncodedContentType,
    );

DebugExportHttpRequest calendarEventsRequest({
  required DateTime startDate,
  required DateTime endDate,
  String searchQuery = '',
}) {
  final formatter = DateFormat('yyyy-MM-dd');
  final start = formatter.format(startDate);
  final end = formatter.format(endDate);
  return DebugExportHttpRequest(
    method: 'POST',
    url: '$sphBase/kalender.php',
    queryParameters: {
      'f': 'getEvents',
      's': searchQuery,
      'start': start,
      'end': end,
    },
    data: 'f=getEvents&start=$start&end=$end&s=$searchQuery',
    headers: _xhrFormHeaders,
    contentType: Headers.formUrlEncodedContentType,
  );
}

/// Default calendar XHR range: first day of this month through last day of next.
({DateTime start, DateTime end}) defaultCalendarExportRange([DateTime? now]) {
  final n = now ?? DateTime.now();
  final start = DateTime(n.year, n.month, 1);
  final end = DateTime(n.year, n.month + 2, 0);
  return (start: start, end: end);
}

/// Same date discovery idea as [SubstitutionsParser.getSubstitutionDates].
List<String> parseSubstitutionPlanDates(String document) {
  final datePattern = RegExp(r'data-tag="(\d{2})\.(\d{2})\.(\d{4})"');
  final matches = datePattern.allMatches(document);
  final uniqueDates = <String>[];
  for (final match in matches) {
    final day = int.parse(match.group(1) ?? '00');
    final month = int.parse(match.group(2) ?? '00');
    final year = int.parse(match.group(3) ?? '00');
    final dateString = DateFormat(
      'dd.MM.yyyy',
    ).format(DateTime(year, month, day));
    if (!uniqueDates.contains(dateString)) {
      uniqueDates.add(dateString);
    }
  }
  return uniqueDates;
}

List<DebugExportSection> _single(
  DebugExportPresetId id,
  DebugExportHttpRequest request,
) => [DebugExportSection(name: id.name, request: request)];

List<DebugExportSection> _buildSubstitutionsAjax(DebugExportPresetContext ctx) {
  final html = ctx.substitutionsHtml;
  final dates = html != null ? parseSubstitutionPlanDates(html) : <String>[];
  if (dates.isEmpty) {
    final today = DateFormat('dd.MM.yyyy').format(DateTime.now());
    return [
      DebugExportSection(
        name: '${DebugExportPresetId.substitutionsAjax.name}@$today',
        request: substitutionsAjaxRequest(today),
        note:
            'No substitution dates found in main HTML; '
            'using today ($today) for AJAX.',
      ),
    ];
  }
  return [
    for (final date in dates)
      DebugExportSection(
        name: '${DebugExportPresetId.substitutionsAjax.name}@$date',
        request: substitutionsAjaxRequest(date),
        note: dates.first == date
            ? 'Substitution dates: ${dates.join(', ')}'
            : null,
      ),
  ];
}

List<DebugExportSection> _buildCalendarEvents(DebugExportPresetContext ctx) {
  final range = defaultCalendarExportRange();
  return _single(
    DebugExportPresetId.calendarEvents,
    calendarEventsRequest(startDate: range.start, endDate: range.end),
  );
}

/// Ordered list used by the picker and the export runner.
final debugExportPresets = <DebugExportPreset>[
  // Fork: App-Übersicht der Schule. Ursache: Die übrigen Presets decken nur
  // Applets ab, die liblanis schon kennt; welche Module eine Schule darüber
  // hinaus freigeschaltet hat (z. B. Krankmeldung/Abwesenheit, Elternbriefe),
  // zeigt nur diese Liste — dieselbe Quelle wie Session.getFastTravelMenu()
  // in liblanis (session.dart). Grenze: liefert nur Namen/Links, keine Inhalte.
  DebugExportPreset(
    id: DebugExportPresetId.appOverview,
    label: (l) => l.debugExportPresetAppOverview,
    buildSections: (_) => _single(
      DebugExportPresetId.appOverview,
      _get('startseite.php?a=ajax&f=apps'),
    ),
  ),
  // Fork: Krankmeldung. Ursache: Schule A führt das Modul „Abwesenheiten“
  // (abwesenheitsmeldung.php, App-Liste 16.10.26); liblanis kennt es nicht.
  // Grenze: nur GET der Übersichtsseite — es wird nichts abgeschickt.
  DebugExportPreset(
    id: DebugExportPresetId.absences,
    label: (l) => l.debugExportPresetAbsences,
    modulePhp: 'abwesenheitsmeldung.php',
    // Fork: dazu das Portal-Skript der Seite (statische Datei, nur lesen).
    // Ursache: Wie es `selectedPupils` befüllt, abschickt und die Liste
    // `#liste` nachlädt, steht nur dort; ohne das lässt sich das Absenden
    // der Krankmeldung nicht sicher nachbauen.
    buildSections: (_) => [
      ..._single(DebugExportPresetId.absences, _get('abwesenheitsmeldung.php')),
      DebugExportSection(
        name: '${DebugExportPresetId.absences.name}Script',
        request: _get('module/abwesenheitsmeldung/js/meldungEltern.js'),
      ),
    ],
  ),
  DebugExportPreset(
    id: DebugExportPresetId.substitutionsMain,
    modulePhp: 'vertretungsplan.php',
    label: (l) => l.debugExportPresetSubstitutionsMain,
    needsSubstitutionHtml: true,
    buildSections: (_) => _single(
      DebugExportPresetId.substitutionsMain,
      substitutionsMainRequest(),
    ),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.timetable,
    modulePhp: 'stundenplan.php',
    label: (l) => l.debugExportPresetTimetable,
    buildSections: (_) =>
        _single(DebugExportPresetId.timetable, _get('stundenplan.php')),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.calendarMain,
    modulePhp: 'kalender.php',
    label: (l) => l.debugExportPresetCalendarMain,
    buildSections: (_) =>
        _single(DebugExportPresetId.calendarMain, _get('kalender.php')),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.lessonsStudent,
    modulePhp: 'meinunterricht.php',
    label: (l) => l.debugExportPresetLessonsStudent,
    buildSections: (_) =>
        _single(DebugExportPresetId.lessonsStudent, _get('meinunterricht.php')),
  ),
  // Fork: Kurs-Detailseiten (nur GET). Braucht lessonsStudent davor; ohne
  // dessen Antwort entstehen keine Abschnitte.
  DebugExportPreset(
    id: DebugExportPresetId.lessonsCourseDetail,
    modulePhp: 'meinunterricht.php',
    label: (l) => l.debugExportPresetLessonsCourseDetail,
    buildSections: (ctx) => [
      for (final (i, link) in parseCourseDetailLinks(
        ctx.lessonsHtml ?? '',
      ).indexed)
        DebugExportSection(
          name: '${DebugExportPresetId.lessonsCourseDetail.name}#${i + 1}',
          request: _get(link),
        ),
    ],
  ),
  DebugExportPreset(
    id: DebugExportPresetId.lessonsTeacher,
    modulePhp: 'meinunterricht.php',
    label: (l) => l.debugExportPresetLessonsTeacher,
    buildSections: (_) => _single(
      DebugExportPresetId.lessonsTeacher,
      _get('meinunterricht.php?jump=no'),
    ),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.dataStorage,
    modulePhp: 'dateispeicher.php',
    label: (l) => l.debugExportPresetDataStorage,
    buildSections: (_) => _single(
      DebugExportPresetId.dataStorage,
      _get('dateispeicher.php?a=view&folder=0'),
    ),
  ),
  // Fork: Ordner des Dateispeichers (nur GET), braucht dataStorage davor.
  DebugExportPreset(
    id: DebugExportPresetId.dataStorageFolders,
    modulePhp: 'dateispeicher.php',
    label: (l) => l.debugExportPresetDataStorageFolders,
    buildSections: (ctx) => [
      for (final id in parseDataStorageFolders(ctx.dataStorageHtml ?? ''))
        DebugExportSection(
          name: '${DebugExportPresetId.dataStorageFolders.name}#$id',
          request: _get('dateispeicher.php?a=view&folder=$id'),
        ),
    ],
  ),
  DebugExportPreset(
    id: DebugExportPresetId.studyGroups,
    modulePhp: 'lerngruppen.php',
    label: (l) => l.debugExportPresetStudyGroups,
    buildSections: (_) =>
        _single(DebugExportPresetId.studyGroups, _get('lerngruppen.php')),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.substitutionsAjax,
    modulePhp: 'vertretungsplan.php',
    label: (l) => l.debugExportPresetSubstitutionsAjax,
    needsSubstitutionHtml: true,
    buildSections: _buildSubstitutionsAjax,
  ),
  DebugExportPreset(
    id: DebugExportPresetId.calendarEvents,
    modulePhp: 'kalender.php',
    label: (l) => l.debugExportPresetCalendarEvents,
    buildSections: _buildCalendarEvents,
  ),
  DebugExportPreset(
    id: DebugExportPresetId.conversations,
    modulePhp: 'nachrichten.php',
    label: (l) => l.debugExportPresetConversations,
    buildSections: (_) => _single(
      DebugExportPresetId.conversations,
      const DebugExportHttpRequest(
        method: 'POST',
        url: '$sphBase/nachrichten.php',
        data: {'a': 'headers', 'getType': 'All', 'last': '0'},
        headers: _conversationsXhrHeaders,
        contentType: Headers.formUrlEncodedContentType,
      ),
    ),
  ),
  // Fork (Wunsch 20.10.26): Wahltool und Profilseiten, nur GET. Ursache:
  // Für den Hinweis auf offene Wahlen und das Kinderfoto fehlte die echte
  // Seitenstruktur. Grenze: Eine Wahl, die gerade nicht läuft, zeigt nur die
  // leere Seite; das Foto steht als Bildadresse darin, nicht als Bild.
  DebugExportPreset(
    id: DebugExportPresetId.elections,
    modulePhp: 'wahl.php',
    label: (l) => l.debugExportPresetElections,
    buildSections: (_) =>
        _single(DebugExportPresetId.elections, _get('wahl.php')),
  ),
  // Fork (Wunsch 05.12.26, Angebote unter „Organisation“ als App-Seiten):
  // Videokonferenz und Oberstufenkurswahl, nur GET – Aufbau für eigene
  // Ansichten (Videokonferenz) bzw. das Aufräumen der Portalseite
  // (Kurswahl). Grenze: Nur der Stand beim Abruf; eine laufende Konferenz
  // bzw. eine offene Wahl fehlt, wenn gerade keine ist.
  DebugExportPreset(
    id: DebugExportPresetId.videoConference,
    modulePhp: 'videokonferenz.php',
    label: (l) => l.debugExportPresetVideoConference,
    buildSections: (_) => _single(
      DebugExportPresetId.videoConference,
      _get('videokonferenz.php'),
    ),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.courseChoice,
    modulePhp: 'oberstufenwahl.php',
    label: (l) => l.debugExportPresetCourseChoice,
    buildSections: (_) =>
        _single(DebugExportPresetId.courseChoice, _get('oberstufenwahl.php')),
  ),
  // Fork (Wunsch 20.10.26, Abgaben in der App): Seite „Abgaben“ von Mein
  // Unterricht, nur GET. Ursache: Die Übersicht liefert keine Abgaben
  // (liblanis: uploads: const []), die Kursseiten nur die an einzelnen
  // Einträgen; der Aufbau der Sammelseite fehlte. Grenze: Ohne offene Abgabe
  // zeigt sie nur die leere Liste.
  DebugExportPreset(
    id: DebugExportPresetId.submissions,
    modulePhp: 'meinunterricht.php',
    label: (l) => l.debugExportPresetSubmissions,
    buildSections: (_) => _single(
      DebugExportPresetId.submissions,
      _get('meinunterricht.php?a=sus_abgaben'),
    ),
  ),
  DebugExportPreset(
    id: DebugExportPresetId.profile,
    label: (l) => l.debugExportPresetProfile,
    buildSections: (_) => [
      DebugExportSection(
        name: '${DebugExportPresetId.profile.name}Foto',
        request: _get('benutzerverwaltung.php?a=userFoto'),
      ),
      DebugExportSection(
        name: '${DebugExportPresetId.profile.name}Autologins',
        request: _get('benutzerverwaltung.php?a=userAutologins'),
      ),
    ],
  ),
  // Fork (Lehrer-Testkonto 16.12.26): Seiten für einen späteren Lehrer-
  // Stundenplan, nur GET. Braucht timetable davor (Links, s.
  // [parseTeacherTimetableLinks]); ohne dessen Antwort keine Abschnitte.
  DebugExportPreset(
    id: DebugExportPresetId.timetableTeacher,
    modulePhp: 'stundenplan.php',
    label: (l) => l.debugExportPresetTimetableTeacher,
    buildSections: (ctx) => [
      for (final (name, link) in parseTeacherTimetableLinks(
        ctx.timetableHtml ?? '',
      ))
        DebugExportSection(
          name: '${DebugExportPresetId.timetableTeacher.name}#$name',
          request: _get(link),
        ),
    ],
  ),
  // Fork (Lehrer-Testkonto 16.12.26): Modul „Mein Tag“, nur GET. Ursache:
  // steht in der App-Liste der Lehrkraft, Aufbau unbekannt. Grenze: Bei
  // leerer App-Liste (keine Sitzung) filtert filterPresetsForSchool nicht;
  // dann käme der Abruf auch an Schulen ohne das Modul.
  DebugExportPreset(
    id: DebugExportPresetId.myDay,
    modulePhp: 'meintag.php',
    label: (l) => l.debugExportPresetMyDay,
    buildSections: (_) =>
        _single(DebugExportPresetId.myDay, _get('meintag.php')),
  ),
  // Fork (Lehrer-Testkonto 16.12.26): eigene Vertretungen der Lehrkraft, nur
  // GET, nur verlinkte Seiten ([parseTeacherSubstitutionLinks]). Braucht
  // lessonsTeacher davor; ohne dessen Antwort (auch in Schüler- und
  // Elternkonten) keine Abschnitte. Die Lehrer-Presets stehen am Ende der
  // Liste: Kippt eine unbekannte Seite die Sitzung, gehen keine anderen
  // Abschnitte verloren.
  DebugExportPreset(
    id: DebugExportPresetId.substitutionsTeacher,
    modulePhp: 'meinunterricht.php',
    label: (l) => l.debugExportPresetSubstitutionsTeacher,
    buildSections: (ctx) => [
      for (final (name, link) in parseTeacherSubstitutionLinks(
        ctx.lessonsTeacherHtml ?? '',
      ))
        DebugExportSection(
          name: '${DebugExportPresetId.substitutionsTeacher.name}#$name',
          request: _get(link),
        ),
    ],
  ),
  // Fork: Stundenplan je Kind eines Elternkontos (nur GET). Ursache (Frage
  // 05.11.26, Geschwister an einer Schule): `stundenplan.php` leitet Eltern
  // auf `?a=detail_klasse&e=1&k=<Klasse>&p=<Kind>` des ERSTEN Kindes um
  // (Export Schule A 16.10.26); ob das Portal den Plan eines zweiten Kindes
  // über `p=` liefert, umleitet oder eine Auswahl zeigt, ist unbelegt – die
  // Klasse des zweiten Kindes kennt die App nicht. Darum je Kind zwei
  // Varianten ohne Klasse; die Umleitungen hält der Export fest. Ab zwei
  // Kindern zum Schluss `stundenplan.php` ohne `p=` (#nachher: merkt sich
  // das Portal ein per `p=` gewähltes Kind?) und `?p=<erstes Kind>`
  // (#zurueck: stellt es wieder zurück). Braucht lessonsStudent
  // (Kinder-Kennungen, ctx.lessonsHtml); ohne Kinder keine Abschnitte, der
  // Runner vermerkt das (debug_export.dart). Grenze: Steht am ENDE der
  // Liste – `detail_klasse` ohne `k=` erzeugt das Portal selbst nie; kippt
  // eine Fehlerseite die Sitzung (wie beim Dateispeicher, oben), gehen so
  // keine anderen Abschnitte verloren.
  DebugExportPreset(
    id: DebugExportPresetId.timetableKids,
    modulePhp: 'stundenplan.php',
    label: (l) => l.debugExportPresetTimetableKids,
    buildSections: (ctx) => [
      for (final (i, id) in parsePupilIds(ctx.lessonsHtml ?? '').indexed) ...[
        DebugExportSection(
          name: '${DebugExportPresetId.timetableKids.name}#${i + 1}',
          request: _get('stundenplan.php?p=$id'),
        ),
        DebugExportSection(
          name: '${DebugExportPresetId.timetableKids.name}#${i + 1}detail',
          request: _get('stundenplan.php?a=detail_klasse&e=1&p=$id'),
        ),
      ],
      if (parsePupilIds(ctx.lessonsHtml ?? '') case [final first, _, ...]) ...[
        DebugExportSection(
          name: '${DebugExportPresetId.timetableKids.name}#nachher',
          request: _get('stundenplan.php'),
        ),
        // Zurück auf das erste Kind (Prüfung 06.11.26): Merkt sich das
        // Portal das zuletzt per `p=` gewählte Kind, zeigte die App danach
        // bis zur nächsten Anmeldung den Plan des zweiten Kindes unter dem
        // Namen des ersten. Grenze: hilft nur, wenn `p=` das Kind wirklich
        // wählt – genau das soll der Export klären.
        DebugExportSection(
          name: '${DebugExportPresetId.timetableKids.name}#zurueck',
          request: _get('stundenplan.php?p=$first'),
        ),
      ],
    ],
  ),
];
