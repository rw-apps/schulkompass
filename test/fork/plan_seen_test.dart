import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parse;
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/plan_seen.dart';
import 'package:lanis/fork/ui/plan/plan_model.dart';
import 'package:lanis/fork/widget/home_widget_data.dart';
import 'package:liblanis/liblanis.dart';

/// Neuer Stundenplan nach den Sommerferien (plan_seen.dart, Wunsch
/// 22.12.26): „gültig ab“ der Seite, Prüfzahl des Plans, gemerkter Stand des
/// letzten Schultags und die Regel [planUnknownFrom].
TimetableSubject _s(String name, {String room = 'R1'}) => TimetableSubject(
  id: name,
  name: name,
  raum: room,
  lehrer: 'AAA',
  badge: null,
  duration: 1,
  startTime: SphTimeOfDay(hour: 8, minute: 0),
  endTime: SphTimeOfDay(hour: 8, minute: 45),
  stunde: 1,
);

TimeTable _tt({String first = 'Mathe', DateTime? validFrom, String? week}) =>
    TimeTable(
      planForAll: [
        [_s(first)],
        [_s('Deutsch')],
      ],
      planForOwn: [
        [_s(first)],
        [_s('Deutsch')],
      ],
      hours: const [],
      weekBadge: week,
      validFrom: validFrom,
    );

String _page(String body) =>
    '<html><body><div id="all"><div class="plan">$body'
    '<table><tbody></tbody></table></div></div></body></html>';

void main() {
  group('„gültig ab“ der Seite', () {
    DateTime? from(String body) =>
        TimetableStudentParser.parseValidFrom(parse(_page(body)));

    test('Datum aus dem Satz, auch einstellig', () {
      expect(from('Stundenplan gültig ab 17.08.2026'), DateTime(2026, 8, 17));
      expect(from('Stundenplan gültig ab 9.8.2027'), DateTime(2027, 8, 9));
      expect(from('Gültig ab  01.02.2027 '), DateTime(2027, 2, 1));
    });

    test('mehrere Angaben: die späteste; ohne Satz oder unmöglich: null', () {
      expect(
        from('gültig ab 17.08.2026 … gültig ab 01.02.2027'),
        DateTime(2027, 2, 1),
      );
      expect(from('Diese Woche ist eine A-Woche.'), isNull);
      expect(from('gültig ab 31.02.2027'), isNull);
      // Das Attribut allein zählt nicht (Wochen- oder Gültigkeitsdatum?).
      expect(
        TimetableStudentParser.parseValidFrom(
          parse(
            '<div id="all"><div class="plan" data-date="2027-08-09"></div>',
          ),
        ),
        isNull,
      );
    });

    test('steht im Plan und übersteht das Speichern', () {
      final tt = TimetableStudentParser.parseDocumentHtml(
        parse(_page('Stundenplan gültig ab 09.08.2027')),
      );
      expect(tt.validFrom, DateTime(2027, 8, 9));
      expect(TimeTable.fromJson(tt.toJson()).validFrom, DateTime(2027, 8, 9));
      expect(TimeTable.fromJson(_tt().toJson()).validFrom, isNull);
    });
  });

  group('Prüfzahl und gemerkter Stand', () {
    test('gleich für gleichen Plan – auch nach dem Speichern, bei anderer '
        'A/B-Woche und anderem „gültig ab“', () {
      final a = planMark(_tt(week: 'A'));
      expect(planMark(_tt(week: 'B', validFrom: DateTime(2027, 8, 9))), a);
      expect(planMark(TimeTable.fromJson(_tt().toJson())), a);
      expect(planMark(_tt(first: 'Physik')), isNot(a));
    });

    test('gemerkt wird nur an Schultagen und nur ein Plan mit Einträgen', () {
      final fri = DateTime(2027, 6, 25, 14);
      final seen = planSeenAfter(null, _tt(), fri, schoolDay: true)!;
      expect(seen.day, DateTime(2027, 6, 25));
      expect(PlanSeen.decode(seen.encode()), seen);
      // Ferientag, Wochenende, leerer Plan: der Stand bleibt.
      final mon = DateTime(2027, 6, 28, 9);
      expect(planSeenAfter(seen, _tt(), mon, schoolDay: false), same(seen));
      expect(
        planSeenAfter(seen, _tt(), DateTime(2027, 6, 26), schoolDay: true),
        same(seen),
      );
      expect(
        planSeenAfter(
          seen,
          TimeTable(planForAll: const [], hours: const []),
          DateTime(2027, 8, 9, 8),
          schoolDay: true,
        ),
        same(seen),
      );
      // Unverändert am selben Tag: kein neuer Eintrag (kein Schreiben).
      expect(planSeenAfter(seen, _tt(), fri, schoolDay: true), same(seen));
      expect(PlanSeen.decode('kaputt'), isNull);
      expect(PlanSeen.decode(null), isNull);
    });
  });

  group('Hinweis „Neuer Stundenplan“ (planNewSince, Wunsch 23.12.26)', () {
    // Fr. 29.1.2027 letzter Tag des alten Plans, Mo. 1.2. der neue.
    final fri = DateTime(2027, 1, 29, 14);
    final mon = DateTime(2027, 2, 1, 7);
    final old = planSeenAfter(null, _tt(), fri, schoolDay: true)!;

    test('Wächter: Prüfzahl bleibt – sonst stünde der Hinweis nach einem '
        'Update einmal bei allen', () {
      // Ändert sich diese Zahl, liest planMark etwas anderes als bisher
      // (TimeTable.toJson). Dann hier nicht einfach anpassen: Der gemerkte
      // Stand aller Geräte passt nicht mehr.
      expect(planMark(_tt()), 'af67300d');
    });

    test('erstes Merken und unveränderter Plan: kein Hinweis', () {
      expect(old.changed, isNull);
      expect(planNewSince(_tt(), old, fri), isNull);
      expect(planNewSince(_tt(), null, fri), isNull);
      final same = planSeenAfter(old, _tt(), mon, schoolDay: true)!;
      expect(same.day, DateTime(2027, 2, 1));
      expect(same.changed, isNull);
    });

    test('geänderter Plan: seit dem Schultag, an dem er auffiel – sieben '
        'Tage lang, auch über das Speichern', () {
      final tt = _tt(first: 'Physik');
      final seen = planSeenAfter(old, tt, mon, schoolDay: true)!;
      expect(seen.changed, DateTime(2027, 2, 1));
      expect(PlanSeen.decode(seen.encode()), seen);
      expect(planNewSince(tt, seen, mon), DateTime(2027, 2, 1));
      // Folgetage merken neu, der Tag der Änderung bleibt.
      final tue = planSeenAfter(
        seen,
        tt,
        DateTime(2027, 2, 2),
        schoolDay: true,
      )!;
      expect(tue.day, DateTime(2027, 2, 2));
      expect(tue.changed, DateTime(2027, 2, 1));
      expect(
        planNewSince(tt, tue, DateTime(2027, 2, 7, 23)),
        DateTime(2027, 2, 1),
      );
      expect(planNewSince(tt, tue, DateTime(2027, 2, 8)), isNull);
    });

    test('in den Ferien eingestellt: fällt am ersten Schultag danach auf', () {
      final tt = _tt(first: 'Physik');
      // Ferientag: nichts gemerkt, kein Hinweis.
      final off = planSeenAfter(
        old,
        tt,
        DateTime(2027, 1, 30),
        schoolDay: false,
      );
      expect(off, same(old));
      expect(planNewSince(tt, off, DateTime(2027, 1, 30)), isNull);
      final back = planSeenAfter(old, tt, mon, schoolDay: true)!;
      expect(planNewSince(tt, back, mon), DateTime(2027, 2, 1));
    });

    test('„gültig ab“ des Portals geht vor: in der Zukunft („ab“) und kurz '
        'vor dem Auffallen; ein altes Datum zählt nicht', () {
      // Donnerstag eingestellt, gilt ab Montag.
      final thu = DateTime(2027, 1, 28, 15);
      final early = _tt(first: 'Physik', validFrom: DateTime(2027, 2, 1));
      final a = planSeenAfter(
        planSeenAfter(null, _tt(), DateTime(2027, 1, 27), schoolDay: true),
        early,
        thu,
        schoolDay: true,
      )!;
      expect(a.changed, DateTime(2027, 1, 28));
      expect(planNewSince(early, a, thu), DateTime(2027, 2, 1));
      // Sieben Tage ab „gültig ab“, nicht ab dem Auffallen.
      expect(
        planNewSince(early, a, DateTime(2027, 2, 7)),
        DateTime(2027, 2, 1),
      );
      expect(planNewSince(early, a, DateTime(2027, 2, 8)), isNull);
      // „gültig ab“ zwei Tage vor dem Auffallen (App lief nicht): das Datum
      // des Portals, sichtbar sieben Tage ab dem Auffallen.
      final late = _tt(first: 'Physik', validFrom: DateTime(2027, 1, 30));
      final b = planSeenAfter(old, late, mon, schoolDay: true)!;
      expect(planNewSince(late, b, mon), DateTime(2027, 1, 30));
      expect(
        planNewSince(late, b, DateTime(2027, 2, 7)),
        DateTime(2027, 1, 30),
      );
      expect(planNewSince(late, b, DateTime(2027, 2, 8)), isNull);
      // „gültig ab 17.8.“ vom Schuljahresbeginn: gehört nicht zu dieser
      // Änderung.
      final stale = _tt(first: 'Physik', validFrom: DateTime(2026, 8, 17));
      final c = planSeenAfter(old, stale, mon, schoolDay: true)!;
      expect(planNewSince(stale, c, mon), DateTime(2027, 2, 1));
    });

    test('Eintrag vor 5.8 (ohne „changed“) wird gelesen', () {
      final seen = PlanSeen.decode('{"day":"2026-12-22","mark":"abc"}')!;
      expect(seen.changed, isNull);
      expect(seen.mark, 'abc');
    });
  });

  group('Gilt der Plan? (planUnknownFrom)', () {
    final lastDay = DateTime(2027, 6, 25);
    final seen = PlanSeen(lastDay, planMark(_tt()));
    final back = DateTime(2027, 8, 9);
    final aug = DateTime(2027, 8, 1);

    test('im Schuljahr: gilt für alle nahen Tage, auch über Weihnachten', () {
      final dec = PlanSeen(DateTime(2026, 12, 22), planMark(_tt()));
      final from = planUnknownFrom(_tt(), dec, DateTime(2026, 12, 28));
      expect(from, DateTime(2027, 8, 1));
      expect(planKnownOn(DateTime(2027, 1, 13), from), isTrue);
    });

    test('Sommerferien, Plan unverändert: ab 1. August unbekannt – vom '
        'letzten Schultag bis zum Wochenende vor Schulbeginn', () {
      for (final now in [
        DateTime(2027, 6, 25, 16),
        DateTime(2027, 7, 20),
        DateTime(2027, 8, 3),
        DateTime(2027, 8, 8, 20),
      ]) {
        final from = planUnknownFrom(_tt(), seen, now);
        expect(from, aug, reason: '$now');
        expect(planKnownOn(back, from), isFalse);
        // Ein Schultag vor den Ferien bleibt bekannt.
        expect(planKnownOn(lastDay, from), isTrue);
      }
    });

    test('neuer Plan: „gültig ab“ nach dem letzten Schultag oder anderer '
        'Inhalt', () {
      final now = DateTime(2027, 8, 3);
      expect(planUnknownFrom(_tt(validFrom: back), seen, now), isNull);
      expect(planUnknownFrom(_tt(first: 'Physik'), seen, now), isNull);
      // Altes „gültig ab“ (vor dem letzten Schultag) ist kein neuer Plan.
      expect(
        planUnknownFrom(_tt(validFrom: DateTime(2026, 8, 17)), seen, now),
        aug,
      );
    });

    test('Plan in der letzten Schulwoche geändert: kein neuer Plan', () {
      // Montag alter Plan, Mittwoch geänderter – jeder Schultag merkt neu.
      var s = planSeenAfter(
        null,
        _tt(),
        DateTime(2027, 6, 21),
        schoolDay: true,
      );
      final changed = _tt(first: 'Projektwoche');
      s = planSeenAfter(s, changed, DateTime(2027, 6, 23), schoolDay: true);
      s = planSeenAfter(s, changed, DateTime(2027, 6, 25), schoolDay: true);
      expect(planUnknownFrom(changed, s, DateTime(2027, 7, 10)), aug);
    });

    test('leerer Plan ist kein neuer; ohne Plan ebenso', () {
      final now = DateTime(2027, 7, 20);
      final empty = TimeTable(planForAll: const [], hours: const []);
      expect(planUnknownFrom(empty, seen, now), aug);
      expect(planUnknownFrom(null, seen, now), aug);
    });

    test('ohne gemerkten Stand: im Juli unbekannt, im August gilt er '
        '(Grenze)', () {
      expect(planUnknownFrom(_tt(), null, DateTime(2027, 7, 20)), aug);
      expect(
        planUnknownFrom(_tt(), null, DateTime(2027, 8, 3)),
        DateTime(2028, 8, 1),
      );
    });

    test('erster Schultag merkt den Plan: danach gilt er wieder', () {
      final s = planSeenAfter(
        seen,
        _tt(),
        DateTime(2027, 8, 9, 8),
        schoolDay: true,
      );
      final from = planUnknownFrom(_tt(), s, DateTime(2027, 8, 9, 16));
      expect(planKnownOn(DateTime(2027, 8, 10), from), isTrue);
    });
  });

  test('Widget-Datei: Schultage ab dem unbekannten Tag ohne Zeiten, mit '
      '„Stundenplan folgt“', () {
    final de = forkL10nFor('de');
    const slots = [PlanSlot(label: '1.', start: '08:00', end: '08:45')];
    final plan = KidPlan(
      firstName: 'Lena',
      colorIndex: 0,
      slots: slots,
      days: [
        for (var i = 0; i < 5; i++)
          [
            PlanCell([
              const PlanLesson(
                subject: 'M',
                short: 'M',
                room: 'R1',
                teacher: 'A',
              ),
            ]),
          ],
      ],
    );
    // Mittwoch, 4.8.: Ferien bis Freitag, Schule ab Montag, 9.8.
    final now = DateTime(2027, 8, 4, 10);
    final free = {
      for (var d = 4; d <= 6; d++) DateTime(2027, 8, d): 'Sommerferien',
    };
    List<Map<String, Object?>> days(DateTime? from) => widgetDays(
      plan: plan,
      choice: const {},
      days: const [],
      now: now,
      t: de,
      free: free,
      planUnknownFrom: from,
    );
    final unknown = days(DateTime(2027, 8, 1));
    expect(unknown.map((d) => d['date']), [
      '2027-08-04',
      '2027-08-05',
      '2027-08-06',
      '2027-08-09',
      '2027-08-10',
      '2027-08-11',
    ]);
    expect(unknown[2]['free'], 'Ferien bis Fr. 6.8.');
    for (final d in unknown.skip(3)) {
      expect(d, {'date': d['date'], 'note': 'Stundenplan folgt'});
    }
    // Plan bekannt: wie bisher mit Zeiten, ohne „note“.
    final known = days(null);
    expect(known[3]['planStart'], '08:00');
    expect(known[3].containsKey('note'), isFalse);
  });
}
