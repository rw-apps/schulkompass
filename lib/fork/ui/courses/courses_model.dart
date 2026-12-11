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
    this.planShort,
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
    planShort: planShort,
  );

  /// Kürzel des Kurses im angezeigten Stundenplan (PlanLesson.short,
  /// courseShortIn); null = nicht im Plan oder kein Plan. Für das Antippen
  /// einer Stunde im Kalender (Wunsch 11.12.26): Kürzel und Lehrkraft legen
  /// den Kurs fest, auch wenn zwei Kurse dasselbe Fach haben.
  final String? planShort;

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
      planShort: short,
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

/// Kurse, unter denen „Heute“ und der Kalender nach Stunde oder Fach einen
/// Kurs suchen dürfen (CourseOpener, live_courses_page.dart); null = keine
/// sichere Zuordnung.
///
/// Im Elternkonto mit mehreren Kindern ([kids]) nur Kurse des Kindes, dessen
/// Plan die App zeigt (inShownPlan). Sind die Kinder noch unbekannt
/// (Kaltstart, [kids] leer) und gehören die Kurse mehreren Kindern (Kurs-ID
/// mit „&p=“, kidOfCourseId), null – sonst könnte der Kurs eines
/// Geschwisters aufgehen (Prüfbefund 9564). Ursache der engeren Prüfung
/// (Rückmeldung 11.12.26): Vorher galt jeder Kurs mit Titel ungleich Fach
/// als Kindvorsatz – auch zwei gleichnamige Kurse im Schülerkonto (Titel
/// dann der volle Name, courseItemsFrom); dann öffnete nirgends ein Kurs.
List<CourseItem>? matchableCourses(
  List<CourseItem> raw,
  List<ChildLessons> kids,
) {
  final owners = {for (final c in raw) ?kidOfCourseId(c.id)};
  if (kids.isEmpty && owners.length > 1) return null;
  return kids.length > 1
      ? [
          for (final c in raw)
            if (c.inShownPlan) c,
        ]
      : raw;
}

/// Kurs zum Fach [subject] einer Arbeit oder eines Hinweises (Wunsch
/// 11.12.26: „direkt zum Fach“); null = keiner passt.
///
/// Rangfolge (Prüfbefund 9564: vorher gewann bei mehreren Treffern der Kurs
/// mit dem neuesten Eintrag, „Sport“ öffnete so „Sport AG“):
/// 4. gleicher Name, auch über Kürzel oder Kurzform (subjectLongName:
///    „M“, „Mathe“ → „Mathematik“);
/// 3. Kursname steht als ganze Wörter im Fach („Deutsch“ in „Q2 Deutsch
///    LK“, Kalendertitel mit Stufe und Kursart); bei mehreren gewinnt der
///    längere Name („Englisch bilingual“ vor „Englisch“). Ursache
///    (Rückmeldung 11.12.26): Solche Titel trafen bisher nur Kurse aus dem
///    Stundenplan, ohne Plan gar keinen; „Demnächst“ öffnete keine Kursseite;
/// 2. Kursname ist die Langform des Fachs („Mathematik“ für „Mathe“): Er
///    beginnt mit dem Fach, und direkt danach folgt ein Buchstabe. Nach
///    einer Wortgrenze zählt es nicht – „Sport AG“ ist nicht „Sport“
///    (Prüfbefund 9565); bei mehreren gewinnt der kürzere Name;
/// 1. sonst eine Zuordnung nach sameSubject (exams.dart), nur für Kurse im
///    Stundenplan (planOrder).
/// Innerhalb einer Stufe zuerst Kurse aus dem Plan, sonst die Reihenfolge
/// von [courses]. Grenze: Stufe 3 trifft für ein Fach ohne eigenen Kurs
/// („Deutsch als Zweitsprache“) den Kurs „Deutsch“.
CourseItem? pickCourseForSubject(Iterable<CourseItem> courses, String subject) {
  final name = subject.trim();
  if (name.isEmpty) return null;
  final want = _norm(name);
  final wantWords = _words(name);
  final long = subjectLongName(name);
  final wantLong = long == null ? null : _norm(long);
  final probe = UpcomingExam(day: DateTime(0), subject: name, kind: '');
  int tier(CourseItem c) {
    final have = _norm(c.subject);
    final haveLong = subjectLongName(c.subject);
    if (have == want ||
        (wantLong != null && have == wantLong) ||
        (haveLong != null && _norm(haveLong) == want)) {
      return 4;
    }
    final haveWords = _words(c.subject);
    if (haveWords.trim().length >= 4 && wantWords.contains(haveWords)) {
      return 3;
    }
    if (want.length >= 4 &&
        have.length > want.length &&
        have.startsWith(want) &&
        _letter.hasMatch(have[want.length])) {
      return 2;
    }
    if (c.planOrder != null && sameSubject(c.subject, probe)) return 1;
    return 0;
  }

  CourseItem? best;
  var bestTier = 0;
  for (final c in courses) {
    final r = tier(c);
    if (r == 0) continue;
    final b = best;
    var better = b == null || r > bestTier;
    if (!better && r == bestTier) {
      final bPlan = b.planOrder != null;
      final cPlan = c.planOrder != null;
      if (bPlan != cPlan) {
        better = cPlan;
      } else if (r == 3) {
        better = c.subject.length > b.subject.length;
      } else if (r == 2) {
        better = c.subject.length < b.subject.length;
      }
    }
    if (better) {
      best = c;
      bestTier = r;
    }
  }
  return best;
}

String _norm(String s) => s.trim().toLowerCase();

final _letter = RegExp(r'[a-zäöüß]');
final _nonWord = RegExp(r'[^a-zäöüß0-9]+');

/// „Q2 Deutsch-LK“ → „ q2 deutsch lk “: ganze Wörter mit Leerzeichen
/// außen, damit `contains` nur ganze Wortfolgen trifft.
String _words(String s) =>
    ' ${_norm(s).split(_nonWord).where((w) => w.isNotEmpty).join(' ')} ';

/// Kurs zu einer Stunde im Kalender (Wunsch 11.12.26: Tag und Woche
/// antippen öffnet die Kursseite); null = keiner passt.
///
/// Zuerst das Plankürzel des Kurses (CourseItem.planShort, dieselbe
/// Zuordnung wie Fachfarbe und „Als Nächstes“), dann lessonBelongsTo, sonst
/// das Fach wie bei einer Arbeit ([pickCourseForSubject]). Bei mehreren
/// Treffern gewinnt der Kurs mit einer Lehrkraft der Stunde, dann der mit
/// dem Fach der Stunde als Namen, dann einer, der kein weiteres Angebot ist
/// (extra). Ursache (Prüfbefund 9565): Unterrichtet dieselbe Lehrkraft
/// „Sport“ und „Sport AG“, bekamen beide über lessonBelongsTo dasselbe
/// Kürzel, und die AG stand vorn. Grenze: Bei einer Vertretung durch eine
/// fremde Lehrkraft entscheidet allein das Kürzel.
CourseItem? pickCourseForLesson(Iterable<CourseItem> courses, PlanLesson l) {
  final codes = KidPlan.kuerzelOf(l.teacher).toSet();
  final named = pickCourseForSubject(courses, l.subject);
  CourseItem? best;
  var bestScore = 0;
  for (final c in courses) {
    final base = c.planShort != null && c.planShort == l.short
        ? 4
        : lessonBelongsTo(l, c.subject, c.teacherCodes.toSet())
        ? 2
        : 0;
    if (base == 0) continue;
    final score = base + (c.teacherCodes.any(codes.contains) ? 1 : 0);
    final b = best;
    final better =
        b == null ||
        score > bestScore ||
        (score == bestScore &&
            (identical(c, named) && !identical(b, named) ||
                (!identical(b, named) && b.extra && !c.extra)));
    if (better) {
      best = c;
      bestScore = score;
    }
  }
  return best ?? named;
}
