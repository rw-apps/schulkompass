import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/anon/anon_export.dart';
import 'package:lanis/view/settings/subsettings/debug_export_presets.dart';

/// Erfundenes Portal: antwortet je Pfad mit synthetischen Seiten und merkt
/// sich alle Abrufe.
class _FakePortal implements HttpClientAdapter {
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add('${o.method} ${o.uri.path}?${o.uri.query}');
    final path = o.uri.path;
    final (String body, String type) = switch (path) {
      '/vertretungsplan.php' when o.method == 'GET' => (
        '<html><body><div data-tag="27.10.2026"></div>'
            '<p>Schule 9999 · Frau Sommer</p></body></html>',
        'text/html',
      ),
      '/vertretungsplan.php' => (
        '<table><tr><th>Vertreter</th></tr><tr><td>Tim Muster</td></tr></table>',
        'text/html',
      ),
      '/kalender.php' when o.method == 'POST' => (
        jsonEncode([
          {'title': 'Elternabend', 'Verantwortlich': 'Herr Sommer'},
        ]),
        'application/json',
      ),
      '/videokonferenz.php' => (
        '<html><body><table><tr><td>Musik 07Q</td><td>Xy</td>'
            '<td><a href="https://konferenz.example.org/r/48151623">Raum</a>'
            ' PIN 7342</td></tr></table></body></html>',
        'text/html',
      ),
      // Lehrer-Übersicht „Mein Unterricht“ wie im anonymen Export 16.12.26.
      '/meinunterricht.php' when o.uri.query == 'jump=no' => (
        '<html><body>'
            '<a href="meinunterricht.php?a=vertretung_lul_start#history">V</a>'
            '<a href="meinunterricht.php?a=vertretung_lul_takeovers">Ü</a>'
            '<a href="meinunterricht.php?a=vertretung_lul_anforderung">A</a>'
            '<h1>Anna Beispiel</h1></body></html>',
        'text/html',
      ),
      // Lehrer-Übersicht wie im anonymen Export 16.12.26 (Kürzel erfunden).
      '/stundenplan.php' when o.uri.query.isEmpty => (
        '<html><body><ul>'
            '<li><a href="stundenplan.php?a=detail&amp;e=1&amp;t=Zqx&amp;date=2026-12-14">Mein Plan</a></li>'
            '<li><a href="stundenplan.php?a=detail_pause&amp;e=1&amp;date=2026-12-14">Aufsichten</a></li>'
            '<li><a href="stundenplan.php?a=freeRoom&amp;e=1&amp;date=2026-12-14">Freie Räume</a></li>'
            '</ul><a href="stundenplan.php?e=1&amp;a=detail&amp;t=Wyv&amp;date=2026-12-14">Herr Sommer</a>'
            '<a href="stundenplan.php?e=1&amp;a=detail_pause&amp;p=Hof&amp;date=2026-12-14">Hof</a>'
            '</body></html>',
        'text/html',
      ),
      '/wahl.php' => (
        '<html><body><form><input type="radio" name="w" value="1" checked>'
            '<select><option selected>Ja</option></select></form>'
            '</body></html>',
        'text/html',
      ),
      _ => ('<html><body><h1>Anna Beispiel</h1></body></html>', 'text/html'),
    };
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [type],
        'set-cookie': ['sid=GEHEIM; i=9999'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Elternkonto mit zwei Kindern: „mein Unterricht“ nennt beide, der Plan
/// für Kind 2 leitet auf Kind 1 um (so könnte das Portal antworten).
class _ParentPortal implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final q = o.uri.query;
    if (o.uri.path == '/meinunterricht.php') {
      return ResponseBody.fromString(
        '<h2 data-pupil="555111">Lena</h2><h2 data-pupil="555222">Jonas</h2>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    if (o.uri.path == '/stundenplan.php' && q == 'p=555222') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['stundenplan.php?a=detail_klasse&k=G5bQxz&p=555111'],
        },
      );
    }
    return ResponseBody.fromString(
      '<html><body><h1>Plan</h1></body></html>',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Lehrkraft: nur lesende Seiten, alles anonym, nichts doppelt', () async {
    final portal = _FakePortal();
    final dio = Dio()..httpClientAdapter = portal;
    final r = await runAnonExport(
      dio: dio,
      type: AccountType.teacher,
      schoolId: 9999,
      travelMenu: const [],
      version: '4.1.0+1',
      now: DateTime(2026, 10, 26),
    );
    for (final real in [
      'Anna',
      'Beispiel',
      'Sommer',
      'Muster',
      'Elternabend',
      '9999',
      'GEHEIM',
      'sid=',
    ]) {
      expect(r.text, isNot(contains(real)), reason: real);
    }
    expect(r.text, contains('Konto: Lehrkraft'));
    expect(r.text, contains('<th>Vertreter</th>'));
    expect(r.text, contains('=== substitutionsAjax@27.10.2026'));
    // Lehrkraft: Übersicht und eigene Vertretungen ja, Schülerkursseiten,
    // Anforderungsformular und Nachrichten nein.
    expect(portal.calls.where((c) => c.contains('meinunterricht.php')), [
      'GET /meinunterricht.php?jump=no',
      'GET /meinunterricht.php?a=vertretung_lul_start',
      'GET /meinunterricht.php?a=vertretung_lul_takeovers',
    ]);
    // Eigener Plan, Aufsichten, freie Räume – keine fremden Pläne; die
    // Übersicht nur einmal abgerufen.
    expect(portal.calls.where((c) => c.contains('stundenplan.php')), [
      'GET /stundenplan.php?',
      'GET /stundenplan.php?a=detail&e=1&t=Zqx&date=2026-12-14',
      'GET /stundenplan.php?a=detail_pause&e=1&date=2026-12-14',
      'GET /stundenplan.php?a=freeRoom&e=1&date=2026-12-14',
    ]);
    expect(portal.calls, contains('GET /meintag.php?'));
    expect(r.text, contains('=== timetableTeacher#eigenerPlan:'));
    expect(r.text, contains('=== substitutionsTeacher#start:'));
    expect(r.text, isNot(contains('Zqx')));
    expect(portal.calls.any((c) => c.contains('nachrichten')), isFalse);
    // Vertretungsplan nur einmal abgerufen, obwohl zwei Abschnitte ihn
    // brauchen.
    expect(
      portal.calls.where((c) => c == 'GET /vertretungsplan.php?'),
      hasLength(1),
    );
    expect(r.kept, contains('vertreter'));
  });

  test(
    'Organisation: dabei, ohne Auswahl und lange Zahlen (05.12.26)',
    () async {
      for (final id in [
        DebugExportPresetId.elections,
        DebugExportPresetId.videoConference,
        DebugExportPresetId.courseChoice,
      ]) {
        expect(anonPresetsFor(AccountType.student), contains(id));
      }
      final dio = Dio()..httpClientAdapter = _FakePortal();
      final r = await runAnonExport(
        dio: dio,
        type: AccountType.student,
        schoolId: 9999,
        travelMenu: const [
          {'link': 'wahl.php'},
          {'link': 'videokonferenz.php'},
        ],
        version: '4.1.0+1',
        now: DateTime(2026, 12, 5),
      );
      final video = r.text
          .split('=== videoConference')
          .last
          .split('\n===')
          .first;
      expect(video, isNot(contains('48151623')));
      expect(video, isNot(contains('7342')));
      expect(video, contains('07')); // kurze Zahlen bleiben
      final wahl = r.text.split('=== elections').last.split('\n===').first;
      expect(wahl, isNot(contains('checked')));
      expect(wahl, isNot(contains('selected')));
      expect(r.text, isNot(contains('=== courseChoice'))); // nicht angeboten
    },
  );

  test('Lehrer-Seiten nur im Lehrerkonto (16.12.26)', () {
    const teacherOnly = [
      DebugExportPresetId.timetableTeacher,
      DebugExportPresetId.myDay,
      DebugExportPresetId.substitutionsTeacher,
    ];
    for (final id in teacherOnly) {
      expect(anonPresetsFor(AccountType.teacher), contains(id));
      expect(anonPresetsFor(AccountType.student), isNot(contains(id)));
      expect(anonPresetsFor(AccountType.parent), isNot(contains(id)));
    }
  });

  test('Lehrkraft ohne Links im Stundenplan: vermerkt statt leer', () async {
    final dio = Dio()..httpClientAdapter = _ParentPortal();
    final r = await runAnonExport(
      dio: dio,
      type: AccountType.teacher,
      schoolId: 9999,
      travelMenu: const [],
      version: '5.2.0+1',
      now: DateTime(2026, 12, 16),
    );
    expect(r.text, contains('=== timetableTeacher: übersprungen ==='));
    expect(r.text, contains('=== substitutionsTeacher: übersprungen ==='));
    expect(r.text, isNot(contains('=== timetableTeacher#')));
  });

  test('Schülerkonto: Kursseiten aus der Übersicht', () {
    expect(
      anonPresetsFor(AccountType.student),
      contains(DebugExportPresetId.lessonsCourseDetail),
    );
    expect(
      anonPresetsFor(AccountType.teacher),
      isNot(contains(DebugExportPresetId.lessonsCourseDetail)),
    );
  });

  test('Elternkonto: Stundenplan je Kind dabei, sonst nicht', () {
    // Die Reihenfolge des Abrufs prüft debug_export_filter_test (zuletzt).
    expect(
      anonPresetsFor(AccountType.parent),
      contains(DebugExportPresetId.timetableKids),
    );
    expect(
      anonPresetsFor(AccountType.student),
      isNot(contains(DebugExportPresetId.timetableKids)),
    );
  });

  test(
    'Elternkonto: Plan je Kind mit Weiterleitung, Kennungen ersetzt',
    () async {
      final dio = Dio()..httpClientAdapter = _ParentPortal();
      final r = await runAnonExport(
        dio: dio,
        type: AccountType.parent,
        schoolId: 9999,
        travelMenu: const [
          {'link': 'meinunterricht.php'},
          {'link': 'stundenplan.php'},
        ],
        version: '4.1.0+1',
        now: DateTime(2026, 11, 5),
      );
      expect(r.text, contains('=== timetableKids#2:'));
      // Kind 2 wird auf Kind 1 umgeleitet – der Pfeil zeigt es.
      final kid2 = r.text.split('=== timetableKids#2:')[1].split('\n===')[0];
      expect(kid2, contains('→ '));
      expect(kid2, contains('KIND1'));
      // Ohne Weiterleitung kein Pfeil, Kennungen nirgends im Klartext.
      final kid1 = r.text.split('=== timetableKids#1:')[1].split('\n===')[0];
      expect(kid1, isNot(contains('→ ')));
      expect(r.text, isNot(contains('555111')));
      expect(r.text, isNot(contains('555222')));
      // Längerer Wert: Die Verwürfelung nutzt einen Zufallsschlüssel; bei
      // „G5b“ ergab sie mit 1:676 wieder „G5b“ (Release-Lauf 09.12.26 rot).
      // Bei fünf Buchstaben 1:26⁵.
      expect(r.text, isNot(contains('G5bQxz')));
    },
  );
}
