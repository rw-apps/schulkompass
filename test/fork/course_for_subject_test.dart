import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/exams.dart' show subjectLongName;
import 'package:lanis/fork/lessons_parent.dart' show ChildLessons;
import 'package:lanis/fork/ui/courses/courses_model.dart';
import 'package:lanis/fork/ui/plan/plan_model.dart';

CourseItem _c(
  String title, {
  int? plan,
  String? short,
  List<String> codes = const [],
  bool extra = false,
  String? id,
  String? full,
  bool inPlan = true,
}) => CourseItem(
  id: id ?? title,
  title: full ?? title,
  subject: title,
  fullName: full ?? title,
  planOrder: plan,
  planShort: short,
  teacherCodes: codes,
  extra: extra,
  inShownPlan: inPlan,
);

void main() {
  group('pickCourseForSubject (Wunsch 11.12.26, Prüfbefund 9564)', () {
    test('gleicher Name vor Teiltreffer', () {
      final cs = [_c('Sport AG'), _c('Sport', plan: 3)];
      expect(pickCourseForSubject(cs, 'Sport')?.title, 'Sport');
      final ds = [_c('Deutsch als Zweitsprache'), _c('Deutsch', plan: 1)];
      expect(pickCourseForSubject(ds, 'Deutsch')?.title, 'Deutsch');
    });

    test('Kurzform trifft den langen Kursnamen', () {
      final cs = [_c('Mathematik', plan: 1), _c('Englisch', plan: 2)];
      expect(pickCourseForSubject(cs, 'Mathe')?.title, 'Mathematik');
    });

    test('Fachkürzel über subjectLongName', () {
      final long = subjectLongName('M');
      expect(long, isNotNull);
      final cs = [_c(long!, plan: 1), _c('Musik', plan: 2)];
      expect(pickCourseForSubject(cs, 'M')?.title, long);
    });

    test('Kursname als ganze Wörter im Titel, auch ohne Plan '
        '(Rückmeldung 11.12.26)', () {
      expect(
        pickCourseForSubject([_c('Englisch')], 'Englisch LK')?.title,
        'Englisch',
      );
      expect(
        pickCourseForSubject([
          _c('Mathematik'),
          _c('Deutsch'),
        ], 'Q2 Deutsch LK')?.title,
        'Deutsch',
      );
      // Nur ganze Wörter: „Kunst“ steckt nicht in „Kunstgeschichte“.
      expect(pickCourseForSubject([_c('Kunst')], 'Kunstgeschichte'), isNull);
    });

    test('gleiche Stufe: längerer Kursname gewinnt', () {
      final cs = [_c('Englisch'), _c('Englisch bilingual')];
      expect(
        pickCourseForSubject(cs, 'Englisch bilingual Test')?.title,
        'Englisch bilingual',
      );
    });

    test('Teiltreffer nach sameSubject nur für Kurse im Plan', () {
      expect(pickCourseForSubject([_c('Bio')], 'Biologie-LK'), isNull);
      expect(
        pickCourseForSubject([_c('Bio', plan: 1)], 'Biologie-LK')?.title,
        'Bio',
      );
    });

    test('„Sport AG“ ist nicht „Sport“, Langform vor AG (Prüfbefund 9565)', () {
      expect(pickCourseForSubject([_c('Sport AG')], 'Sport'), isNull);
      final cs = [_c('Physik AG'), _c('Physik')];
      expect(pickCourseForSubject(cs, 'Physi')?.title, 'Physik');
    });

    test('kein passender Kurs, leeres Fach', () {
      final cs = [_c('Mathematik', plan: 1)];
      expect(pickCourseForSubject(cs, 'Chor'), isNull);
      expect(pickCourseForSubject(cs, '  '), isNull);
    });

    test('gleiche Stufe: Kurs aus dem Plan vor dem ersten', () {
      // Beide nur Stufe 2 (beginnen mit dem Fach).
      final cs = [_c('Englisch AG'), _c('Englisch bilingual', plan: 2)];
      expect(pickCourseForSubject(cs, 'Englisch')?.title, 'Englisch bilingual');
    });
  });

  group('pickCourseForLesson (Wunsch 11.12.26)', () {
    const english = PlanLesson(subject: 'Englisch', short: 'E', teacher: 'MAY');

    test('Plankürzel vor Fachname, Lehrkraft entscheidet bei Gleichstand', () {
      final cs = [
        _c('Englisch AG', short: 'E'),
        _c('Englisch', short: 'E', codes: ['MAY']),
        _c('Mathematik', short: 'M'),
      ];
      expect(pickCourseForLesson(cs, english)?.title, 'Englisch');
    });

    test('gleiche Lehrkraft für Fach und AG: das Fach gewinnt '
        '(Prüfbefund 9565)', () {
      const sport = PlanLesson(subject: 'Sport', short: 'SP', teacher: 'ABC');
      final cs = [
        _c('Sport AG', short: 'SP', codes: ['ABC'], extra: true),
        _c('Sport', short: 'SP', codes: ['ABC']),
      ];
      expect(pickCourseForLesson(cs, sport)?.title, 'Sport');
    });

    test('ohne Plankürzel: lessonBelongsTo, sonst das Fach', () {
      expect(
        pickCourseForLesson([_c('Mathematik'), _c('Englisch')], english)?.title,
        'Englisch',
      );
      const bio = PlanLesson(subject: 'Biologie', short: 'Bio');
      expect(pickCourseForLesson([_c('Mathematik')], bio), isNull);
    });
  });

  group('matchableCourses (Rückmeldung 11.12.26)', () {
    test('Schülerkonto mit zwei gleichnamigen Kursen: alle Kurse', () {
      // courseItemsFrom: bei gleichem Titel steht der volle Name im Titel.
      final raw = [
        _c('Sport', id: 's1', full: 'Sport 07a'),
        _c('Sport', id: 's2', full: 'Sport 07 Schwimmen'),
        _c('Mathematik', id: 'm'),
      ];
      expect(matchableCourses(raw, const []), hasLength(3));
      expect(
        pickCourseForSubject(matchableCourses(raw, const [])!, 'Mathe')?.id,
        'm',
      );
    });

    test('Elternkonto beim Kaltstart (Kinder unbekannt): keine Zuordnung', () {
      final raw = [
        _c('Mathematik', id: '1&p=a'),
        _c('Mathematik', id: '2&p=b'),
      ];
      expect(matchableCourses(raw, const []), isNull);
      // Ein Kind: eindeutig.
      expect(matchableCourses([_c('Mathematik', id: '1&p=a')], const []), [
        isA<CourseItem>(),
      ]);
    });

    test('Elternkonto mit zwei Kindern: nur Kurse des gezeigten Plans', () {
      ChildLessons kid(String id) => ChildLessons(
        pupilId: id,
        pupilName: 'Muster, $id',
        lessons: const [],
      );
      final raw = [
        _c('Mathematik', id: '1&p=a'),
        _c('Mathematik', id: '2&p=b', inPlan: false),
      ];
      expect(
        [
          for (final c in matchableCourses(raw, [kid('a'), kid('b')])!) c.id,
        ],
        ['1&p=a'],
      );
    });
  });
}
