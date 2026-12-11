import 'package:liblanis/liblanis.dart';

import '../../exams.dart' show UpcomingExam, sameSubject, subjectLongName;
import '../../name_repair.dart' show repairWithKuerzel;
import '../../lessons_parent.dart';
import '../plan/plan_model.dart';
import 'course_detail_model.dart';

/// Ein Kurs aus „Mein Unterricht“, aufbereitet für den Bereich „Unterricht“.
class CourseItem {
  const CourseItem({
    required this.id,
    required this.title,
    required this.fullName,
    this.teachers = const [],
    this.teacherCodes = const [],
    this.topic,
    this.date,
    this.homework,
    this.homeworkDone = false,
    this.attendance,
    this.missing = 0,
    this.files = 0,
    this.planOrder,
    this.extra = false,
    this.entry,
    String? subject,
    this.inShownPlan = true,
  }) : subject = subject ?? title;

  /// Kopie mit anderem Erledigt-Stand (Protokoll der App, homework_ledger).
  CourseItem withHomeworkDone(bool done) => CourseItem(
    id: id,
    title: title,
    fullName: fullName,
    teachers: teachers,
    teacherCodes: teacherCodes,
    topic: topic,
    date: date,
    homework: homework,
    homeworkDone: done,
    attendance: attendance,
    missing: missing,
    files: files,
    planOrder: planOrder,
    extra: extra,
    entry: entry,
    subject: subject,
    inShownPlan: inShownPlan,
  );

  /// Neuester Eintrag (CurrentEntry.entryID) – Schlüssel der Hausaufgabe.
  final String? entry;

  /// Kurs-ID wie im Portal (bei Eltern mit „&p=Kind-ID“, siehe
  /// parseParentLessons) – für die Kursseite.
  final String id;

  /// „Naturwissenschaften“ statt „Naturwissenschaften 06 xy (061BSP05-XYZ)“.
  final String title;

  /// Fach für den Abgleich mit dem Stundenplan (nextLessonOf,
  /// lessonBelongsTo): [title] ohne vorangestellten Kindnamen
  /// (courseNameWithoutKid). Bei einem Kind gleich [title].
  final String subject;

  /// Gehört der Kurs zum Kind, dessen Stundenplan die App zeigt
  /// (shownPlanKid)? false bei Geschwisterkursen im Elternkonto – dann
  /// gibt es für ihn keine „nächste Stunde“ aus diesem Plan.
  final bool inShownPlan;
  final String fullName;

  /// Ausgeschrieben („Anna Alt“), sonst das Kürzel.
  final List<String> teachers;

  /// Kürzel in derselben Reihenfolge wie [teachers] (leer, wo das Portal
  /// keins nennt) – für „Schreiben“ und die Zuordnung zum Stundenplan.
  final List<String> teacherCodes;

  /// Neuester Eintrag der Kursmappe.
  final String? topic;
  final DateTime? date;
  final String? homework;
  final bool homeworkDone;

  /// „Fehlstunden 2 · entschuldigt 2“; null, wenn nichts eingetragen ist.
  final String? attendance;

  /// Fehlstunden laut Anwesenheit (attendanceCounts.missing).
  final int missing;
  final int files;

  /// Platz in der Reihenfolge des Wochenplans (subjectPlanOrder); null, wenn
  /// der Kurs nicht im Plan steht. Bis 9392 hieß das Feld colorSlot und
  /// wählte auch die Fachfarbe.
  final int? planOrder;

  /// Weiteres Angebot (Ganztag, Training …), siehe isExtraOffer.
  final bool extra;

  bool get hasOpenHomework => homework != null && !homeworkDone;
}

/// Wörter bis zum ersten mit Ziffer oder Klammer („Projekt Text 6 …“ →
/// „Projekt Text“). Ursache: Die Kursnamen tragen Klasse und Kurscode; als
/// Überschrift reicht das Fach.
String courseTitle(String name) {
  final words = <String>[];
  for (final w in name.split(RegExp(r'\s+'))) {
    if (w.isEmpty) continue;
    if (RegExp(r'[\d(]').hasMatch(w)) break;
    words.add(w);
  }
  return words.isEmpty ? name.trim() : words.join(' ');
}

/// Anwesenheit als kurze Zeile: nur Fehlzeiten ungleich 0, Spaltennamen wie
/// im Portal („Fehlend“, „Entschuldigt“ …). „Anwesend“ entfällt – an Schule A
/// stand dort bei jedem Kurs eine Zahl (Export 16.10.26), ohne Aussage.
String? attendanceLine(Map<String, String>? a) {
  if (a == null) return null;
  final parts = [
    for (final e in a.entries)
      if (e.value.trim().isNotEmpty &&
          e.value.trim() != '0' &&
          !e.key.toLowerCase().startsWith('anwesend'))
        '${e.key.isEmpty ? '' : e.key[0].toUpperCase()}${e.key.length > 1 ? e.key.substring(1) : ''} ${e.value.trim()}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Kurse für den Bereich „Unterricht“, neueste Einträge zuerst.
///
/// Gleiche Überschriften mit verschiedenen Kursnamen bekommen den vollen
/// Namen, sonst wären sie nicht zu unterscheiden. Mit [plan] bekommt jeder
/// Kurs seine Fachfarbe; Kurse ohne Platz im Plan gelten als weiteres
/// Angebot. Eine Hausaufgabe ohne Text hat [CourseItem.homework] = '' (die
/// Oberfläche schreibt dann „Hausaufgabe eingetragen“ in der Sprache).
///
/// [kids]: Kinder des Elternkontos (LiveSnapshot.kids). Ursache (Prüfung
/// 27.10.26): Bei zwei Kindern trägt jeder Kursname den Vornamen
/// (flattenChildLessons); ohne ihn zu entfernen traf kein Kurs den Plan.
/// Abgeglichen werden nur die Kurse des Kindes, dessen Plan gezeigt wird
/// (shownPlanKid) – Kurse der Geschwister bekommen keinen Platz im Plan,
/// gelten aber auch nicht deshalb als weiteres Angebot (nur nach
/// CourseRules.extraOfferMarkers). Grenze: Ohne [kids] (Hintergrund,
/// notify_task.dart) bleibt alles wie bei einem Kind.
List<CourseItem> courseItemsFrom(
  Lessons lessons, {
  Map<String, String> ownNames = const {},
  KidPlan? plan,
  List<ChildLessons> kids = const [],
}) {
  final slots = plan == null ? const <String, int>{} : subjectPlanOrder(plan);
  final planKid = shownPlanKid(kids);
  // Überschriften, die mehrere Kurse mit VERSCHIEDENEN vollen Namen teilen.
  // Sind auch die vollen Namen gleich (Schule A: zweimal „Ganztagsangebot 06 …“),
  // hilft der volle Name nicht – dann bleibt die kurze Überschrift.
  final fullByTitle = <String, Set<String>>{};
  for (final l in lessons) {
    (fullByTitle[courseTitle(l.name)] ??= {}).add(l.name.trim());
  }
  CourseItem item(Lesson l) {
    // Name und Kürzel als PAAR filtern. Ursache (Prüfbefund 17.10.26): Die
    // Namen wurden einzeln um leere Einträge gekürzt, die Kürzel nicht – die
    // Kursseite ordnete dann „Schreiben“ der falschen Lehrkraft zu. Ein leer
    // gespeicherter eigener Name gilt als „nicht gesetzt“ (wie
    // KidPlan.withTeacherNames).
    final pairs = <(String, String)>[];
    for (final t in l.teachers) {
      final kz = t.teacherKuerzel ?? '';
      final own = ownNames[kz]?.trim() ?? '';
      final name = own.isNotEmpty
          ? own
          : (t.teacher != null && t.teacher!.trim().isNotEmpty
                ? portalNameToDisplay(repairWithKuerzel(t.teacher!, kz))
                : kz);
      if (name.isNotEmpty) pairs.add((kz, name));
    }
    final codes = [for (final p in pairs) p.$1];
    final plain = courseNameWithoutKid(l.name, l.courseID, kids);
    final subject = courseTitle(plain);
    final mine = planKid == null || kidOfCourseId(l.courseID) == planKid;
    final short = plan == null || !mine
        ? null
        : courseShortIn(plan, subject, codes.toSet()..remove(''));
    return CourseItem(
      id: l.courseID,
      entry: l.currentEntry?.entryID,
      title: (fullByTitle[courseTitle(l.name)]?.length ?? 0) > 1
          ? l.name.trim()
          : courseTitle(l.name),
      teacherCodes: codes,
      subject: subject,
      inShownPlan: mine,
      planOrder: short == null ? null : slots[short],
      extra:
          plan != null && isExtraOffer(plain, inPlan: !mine || short != null),
      missing: attendanceCounts(l.attendances ?? const {})?.missing ?? 0,
      fullName: l.name.trim(),
      teachers: [for (final p in pairs) p.$2],
      topic: _blank(l.currentEntry?.topicTitle),
      date: l.currentEntry?.topicDate,
      homework: l.currentEntry?.homework == null
          ? null
          : (_blank(l.currentEntry?.homework?.description) ?? ''),
      homeworkDone: l.currentEntry?.homework?.homeWorkDone ?? false,
      attendance: attendanceLine(l.attendances),
      files: l.currentEntry?.files.length ?? 0,
    );
  }

  final items = [for (final l in lessons) item(l)];
  items.sort((a, b) {
    final da = a.date;
    final db = b.date;
    if (da == null && db == null) return a.title.compareTo(b.title);
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return items;
}

String? _blank(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// Kursseite in „Mein Unterricht“; ohne [firstHalf] das laufende Halbjahr.
/// [id] trägt bei Elternkonten schon „&p=Kind“ (CourseItem.id). Hier statt
/// in der Seite, weil auch der Abruf im Hintergrund sie braucht
/// (notify_task.dart).
String courseUrl(String id, {required bool firstHalf}) =>
    'meinunterricht.php?a=sus_view&id=$id${firstHalf ? '&halb=1' : ''}';

/// Kurs zum Fach [subject] eines Hinweises auf „Heute“ (Wunsch 11.12.26:
/// „direkt zum Fach“); null = keiner passt.
///
/// Rangfolge (Prüfbefund 9564: vorher gewann bei mehreren Treffern der Kurs
/// mit dem neuesten Eintrag, „Sport“ öffnete so „Sport AG“):
/// 1. gleicher Name, auch über Kürzel oder Kurzform (subjectLongName:
///    „M“, „Mathe“ → „Mathematik“);
/// 2. Kursname beginnt mit dem Fach („Mathematik“ für „Mathe“);
/// 3. sonst eine Zuordnung nach sameSubject (exams.dart), nur für Kurse im
///    Stundenplan (planOrder) – etwa „Englisch“ für „Englisch LK“.
/// Innerhalb einer Stufe zuerst Kurse aus dem Plan, sonst die Reihenfolge
/// von [courses]. Grenze: Stufe 3 kann bei einem Fach, das selbst keinen
/// Kurs hat („Deutsch als Zweitsprache“), den Kurs „Deutsch“ treffen.
CourseItem? pickCourseForSubject(Iterable<CourseItem> courses, String subject) {
  final name = subject.trim();
  if (name.isEmpty) return null;
  String norm(String s) => s.trim().toLowerCase();
  final want = norm(name);
  final long = subjectLongName(name);
  final wantLong = long == null ? null : norm(long);
  final probe = UpcomingExam(day: DateTime(0), subject: name, kind: '');
  int tier(CourseItem c) {
    final have = norm(c.subject);
    final haveLong = subjectLongName(c.subject);
    if (have == want ||
        (wantLong != null && have == wantLong) ||
        (haveLong != null && norm(haveLong) == want)) {
      return 3;
    }
    if (want.length >= 4 && have.startsWith(want)) return 2;
    if (c.planOrder != null && sameSubject(c.subject, probe)) return 1;
    return 0;
  }

  CourseItem? best;
  var bestTier = 0;
  for (final c in courses) {
    final r = tier(c);
    if (r == 0) continue;
    final better =
        r > bestTier ||
        (r == bestTier && best!.planOrder == null && c.planOrder != null);
    if (better) {
      best = c;
      bestTier = r;
    }
  }
  return best;
}
