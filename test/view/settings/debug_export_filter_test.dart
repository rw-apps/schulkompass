import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/view/settings/subsettings/debug_export.dart';
import 'package:lanis/view/settings/subsettings/debug_export_presets.dart';

void main() {
  // App-Liste von Schule A (Elternkonto) laut Export 16.10.26,
  // nur die link-Felder; Namen der Module sind öffentlich, keine Personendaten.
  const jtsMenu = [
    {'link': 'abwesenheitsmeldung.php'},
    {'link': 'dateiverteilung.php'},
    {'link': 'kalender.php'},
    {'link': 'meinunterricht.php'},
    {'link': 'nachrichten.php'},
    {'link': 'index.php?a=f&e=l11'},
    {'link': 'schulradeln.php'},
    {'link': 'stundenplan.php'},
    {'link': 'vertretungsplan.php'},
    {'link': 'videokonferenz.php'},
  ];

  test(
    'Schule A: Dateispeicher, Lerngruppen, Wahltool und Kurswahl werden übersprungen',
    () {
      final r = filterPresetsForSchool(
        selected: DebugExportPresetId.values.toSet(),
        travelMenu: jtsMenu,
      );
      expect(
        r.skipped.map((p) => p.id),
        unorderedEquals([
          DebugExportPresetId.dataStorage,
          DebugExportPresetId.dataStorageFolders,
          DebugExportPresetId.studyGroups,
          DebugExportPresetId.elections,
          // Keine Oberstufe an Schule A.
          DebugExportPresetId.courseChoice,
          // „Mein Tag“ gibt es nur für Lehrkräfte (Elternkonto).
          DebugExportPresetId.myDay,
        ]),
      );
      expect(
        r.kept.map((p) => p.id),
        contains(DebugExportPresetId.videoConference),
      );
      final kept = r.kept.map((p) => p.id).toSet();
      expect(kept, contains(DebugExportPresetId.absences));
      expect(kept, contains(DebugExportPresetId.conversations));
      expect(kept, contains(DebugExportPresetId.appOverview));
      expect(kept, contains(DebugExportPresetId.profile));
    },
  );

  test('ohne App-Liste wird nichts gefiltert', () {
    final r = filterPresetsForSchool(
      selected: DebugExportPresetId.values.toSet(),
      travelMenu: const [],
    );
    expect(r.skipped, isEmpty);
  });

  test('Kurs-Links: zwei verschiedene, ohne Halbjahres-Varianten', () {
    // Muster wie im Eltern-Export (Ziffern ersetzt).
    const html =
        '<a href="meinunterricht.php?a=sus_view&amp;id=11&amp;p=7&amp;halb=1">'
        '<a href="meinunterricht.php?a=sus_view&amp;id=11&amp;p=7">'
        '<a href="meinunterricht.php?a=sus_view&amp;id=11&amp;p=7">'
        '<a href="meinunterricht.php?a=sus_view&amp;id=22&amp;p=7">'
        '<a href="meinunterricht.php?a=sus_view&amp;id=33&amp;p=7">';
    expect(parseCourseDetailLinks(html), [
      'meinunterricht.php?a=sus_view&id=11&p=7',
      'meinunterricht.php?a=sus_view&id=22&p=7',
    ]);
    expect(parseCourseDetailLinks(''), isEmpty);
  });

  test('Dateispeicher-Ordner aus dem Startordner', () {
    const html =
        '<a href="#" data-dir="0">Start</a><a data-dir="6"></a>'
        '<a data-dir="6"></a><a data-dir="2"></a>';
    expect(parseDataStorageFolders(html), [6, 2]);
  });

  test('Kinder-Kennungen und Stundenplan je Kind', () {
    const html =
        '<h2 data-pupil="7">A</h2><h2 data-pupil="7">A</h2>'
        '<h2 data-pupil="8">B</h2>';
    expect(parsePupilIds(html), ['7', '8']);
    final p = debugExportPresets.firstWhere(
      (p) => p.id == DebugExportPresetId.timetableKids,
    );
    final ctx = DebugExportPresetContext()..lessonsHtml = html;
    expect(
      [for (final s in p.buildSections(ctx)) s.request.url],
      [
        for (final id in ['7', '8']) ...[
          '$sphBase/stundenplan.php?p=$id',
          '$sphBase/stundenplan.php?a=detail_klasse&e=1&p=$id',
        ],
        '$sphBase/stundenplan.php',
        '$sphBase/stundenplan.php?p=7',
      ],
    );
    expect(p.buildSections(DebugExportPresetContext()), isEmpty);
    // Nach lessonsStudent und als letztes Preset (Sitzungsrisiko).
    final ids = [for (final p in debugExportPresets) p.id];
    expect(
      ids.indexOf(DebugExportPresetId.lessonsStudent),
      lessThan(ids.indexOf(DebugExportPresetId.timetableKids)),
    );
    expect(ids.last, DebugExportPresetId.timetableKids);
    expect(parsePupilIds('<div data-pupil-id="9"></div>'), isEmpty);
  });

  test('Lehrer-Stundenplan: eigener Plan, Aufsichten, freie Räume', () {
    // Muster wie im anonymen Lehrer-Export 16.12.26 (Kürzel erfunden).
    const html =
        '<a href="stundenplan.php?e=1&amp;a=detail&amp;t=Wyv&amp;date=2026-12-14">'
        '<a href="stundenplan.php?a=detail&amp;e=1&amp;t=Zqx&amp;date=2026-12-14">'
        '<a href="stundenplan.php?e=1&amp;a=detail_pause&amp;p=Hof&amp;date=2026-12-14">'
        '<a href="stundenplan.php?a=detail_pause&amp;e=1&amp;date=2026-12-14">'
        '<a href="stundenplan.php?a=freeRoom">'
        '<a href="stundenplan.php?a=freeRoom&amp;e=1&amp;date=2026-12-14">';
    expect(parseTeacherTimetableLinks(html), [
      ('eigenerPlan', 'stundenplan.php?a=detail&e=1&t=Zqx&date=2026-12-14'),
      ('aufsichten', 'stundenplan.php?a=detail_pause&e=1&date=2026-12-14'),
      ('freieRaeume', 'stundenplan.php?a=freeRoom&e=1&date=2026-12-14'),
    ]);
    // Schüler-Plan (keine Übersicht): nichts.
    expect(parseTeacherTimetableLinks('<table></table>'), isEmpty);
    final p = debugExportPresets.firstWhere(
      (p) => p.id == DebugExportPresetId.timetableTeacher,
    );
    expect(p.buildSections(DebugExportPresetContext()), isEmpty);
    expect(
      p.buildSections(DebugExportPresetContext()..timetableHtml = html),
      hasLength(3),
    );
  });

  test('Lehrer-Seiten laufen nach dem Stundenplan', () {
    final ids = debugExportPresets.map((p) => p.id).toList();
    expect(
      ids.indexOf(DebugExportPresetId.timetable),
      lessThan(ids.indexOf(DebugExportPresetId.timetableTeacher)),
    );
  });

  test('Lehrer-Stundenplan: kein eigener Plan, wenn unklar', () {
    const list =
        '<a href="stundenplan.php?e=1&amp;a=detail&amp;t=Wyv&amp;date=2026-12-14">';
    // Nur die Liste aller Lehrkräfte: kein eigener Plan.
    expect(parseTeacherTimetableLinks(list), isEmpty);
    // Zwei verschiedene Kürzel in Menü-Reihenfolge: keins.
    const two =
        '<a href="stundenplan.php?a=detail&amp;e=1&amp;t=Zqx&amp;date=2026-12-14">'
        '<a href="stundenplan.php?a=detail&amp;e=1&amp;t=Wyv&amp;date=2026-12-14">';
    expect(parseTeacherTimetableLinks(two), isEmpty);
    // Gleiches Kürzel zweimal (Menü und Untermenü): eigener Plan.
    const same =
        '<a href="stundenplan.php?a=detail&amp;e=1&amp;t=Zqx&amp;date=2026-12-14">'
        '<a href="stundenplan.php?a=detail&amp;e=1&amp;t=Zqx&amp;date=2026-12-14">';
    expect(parseTeacherTimetableLinks(same).single.$1, 'eigenerPlan');
    // Ähnlich benannte Seiten zählen nicht.
    const similar =
        '<a href="stundenplan.php?a=freeRoomBuchen&amp;e=1">'
        '<a href="stundenplan.php?a=detail_pause&amp;e=1&amp;p=Hof">'
        '<a href="stundenplan.php?a=freeRoom&amp;e=1&amp;a=buchen">';
    expect(parseTeacherTimetableLinks(similar), isEmpty);
  });

  test('Lehrer-Vertretungen nur, wenn die Übersicht sie verlinkt', () {
    const html =
        '<a href="meinunterricht.php?a=vertretung_lul_start#history">'
        '<a href="meinunterricht.php?a=vertretung_lul_takeovers">'
        '<a href="meinunterricht.php?a=vertretung_lul_anforderung">';
    expect(parseTeacherSubstitutionLinks(html), [
      ('start', 'meinunterricht.php?a=vertretung_lul_start'),
      ('uebernahmen', 'meinunterricht.php?a=vertretung_lul_takeovers'),
    ]);
    // Schüler- oder Elternansicht: nichts.
    expect(parseTeacherSubstitutionLinks('<h2 data-pupil="7">A</h2>'), isEmpty);
    final p = debugExportPresets.firstWhere(
      (p) => p.id == DebugExportPresetId.substitutionsTeacher,
    );
    expect(p.buildSections(DebugExportPresetContext()), isEmpty);
  });

  test('Lehrer-Seiten am Ende (Sitzungsrisiko)', () {
    final ids = debugExportPresets.map((p) => p.id).toList();
    for (final id in [
      DebugExportPresetId.timetableTeacher,
      DebugExportPresetId.myDay,
      DebugExportPresetId.substitutionsTeacher,
    ]) {
      expect(
        ids.indexOf(id),
        greaterThan(ids.indexOf(DebugExportPresetId.profile)),
      );
      expect(
        ids.indexOf(id),
        greaterThan(ids.indexOf(DebugExportPresetId.lessonsTeacher)),
      );
    }
  });
}
