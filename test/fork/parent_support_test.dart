import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/absence/absence_parser.dart';
import 'package:lanis/fork/parent_support.dart';
import 'package:liblanis/liblanis.dart';

void main() {
  // App-Liste von Schule A (nur Modulnamen, keine Personendaten).
  const schoolA = [
    {'link': 'abwesenheitsmeldung.php'},
    {'link': 'kalender.php'},
    {'link': 'meinunterricht.php'},
    {'link': 'nachrichten.php'},
    {'link': 'stundenplan.php'},
    {'link': 'vertretungsplan.php'},
  ];

  test('Eltern: Stundenplan freigegeben, nicht angebotene Module nicht', () {
    expect(
      forkSupportsApplet(Applets.timetable, AccountType.parent, schoolA),
      isTrue,
    );
    expect(
      forkSupportsApplet(Applets.dataStorage, AccountType.parent, schoolA),
      isFalse,
    );
    expect(
      forkSupportsApplet(Applets.studyGroups, AccountType.parent, schoolA),
      isFalse,
    );
  });

  test('Krankmeldung: nur Eltern und nur, wenn die Schule sie anbietet', () {
    expect(
      forkSupportsApplet(forkAbsenceApplet, AccountType.parent, schoolA),
      isTrue,
    );
    expect(
      forkSupportsApplet(forkAbsenceApplet, AccountType.student, schoolA),
      isFalse,
    );
    expect(
      forkSupportsApplet(forkAbsenceApplet, AccountType.parent, const [
        {'link': 'stundenplan.php'},
      ]),
      isFalse,
    );
  });

  test('Schüler unverändert, Lehrkraft bekommt keinen Stundenplan dazu', () {
    expect(
      forkSupportsApplet(Applets.timetable, AccountType.student, schoolA),
      isTrue,
    );
    expect(
      forkSupportsApplet(Applets.timetable, AccountType.teacher, schoolA),
      isFalse,
    );
  });

  test('Lehrkraft: kein „Mein Unterricht“ über den Schülerparser', () {
    // Fehlerbericht 16.12.26: sonst UnknownException mit Neuanmeldung.
    expect(
      forkSupportsApplet(Applets.lessons, AccountType.teacher, schoolA),
      isFalse,
    );
    expect(
      forkSupportsApplet(Applets.lessons, AccountType.student, schoolA),
      isTrue,
    );
    expect(
      forkSupportsApplet(Applets.lessons, AccountType.parent, schoolA),
      isTrue,
    );
    // Vertretungsplan: für Lehrkräfte der ganzen Schule (Export 16.12.26).
    expect(
      forkSupportsApplet(Applets.substitutions, AccountType.teacher, schoolA),
      isFalse,
    );
    expect(
      forkSupportsApplet(Applets.substitutions, AccountType.student, schoolA),
      isTrue,
    );
  });
}
