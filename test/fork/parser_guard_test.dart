import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter für Parser-Muster (Prüfbefund 12.12.26).
void main() {
  Iterable<(String, String)> sources(List<String> dirs) sync* {
    for (final d in dirs) {
      for (final f in Directory(d).listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          // Kommentare zählen nicht (dort steht das Muster als Beleg).
          yield (
            f.path,
            f.readAsStringSync().replaceAll(RegExp(r'//[^\n]*'), ''),
          );
        }
      }
    }
  }

  test('Kurs-IDs nie per Teilstring vergleichen', () {
    // Ursache: `courseUrl.contains(lesson.courseID)` ließ Kurs 12 die
    // Anwesenheit von Kurs 123 nehmen (lessons_student.dart).
    final bad = RegExp(r'\.contains\([\w.]*[cC]ourseI[dD]\)');
    final found = [
      for (final (p, s) in sources(['lib', 'packages/liblanis/lib']))
        if (bad.hasMatch(s)) p,
    ];
    expect(found, isEmpty);
  });

  test('Kursparser lesen Links mit Uri.tryParse', () {
    // Ursache: Ein kaputter Link („%zz“) warf in Uri.parse und kippte die
    // ganze Eltern-Übersicht (lessons_parent.dart).
    final found = [
      for (final (p, s) in sources(['lib/fork']))
        if (RegExp(r'lessons_(parent|student)\.dart$').hasMatch(p) &&
            s.contains('Uri.parse('))
          p,
    ];
    expect(found, isEmpty);
  });
}
