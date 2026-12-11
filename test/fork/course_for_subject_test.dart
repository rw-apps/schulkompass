import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/exams.dart' show subjectLongName;
import 'package:lanis/fork/ui/courses/courses_model.dart';

CourseItem _c(String title, {int? plan}) =>
    CourseItem(id: title, title: title, fullName: title, planOrder: plan);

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

    test('Teiltreffer nur für Kurse im Plan', () {
      expect(pickCourseForSubject([_c('Englisch')], 'Englisch LK'), isNull);
      expect(
        pickCourseForSubject([_c('Englisch', plan: 1)], 'Englisch LK')?.title,
        'Englisch',
      );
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
}
