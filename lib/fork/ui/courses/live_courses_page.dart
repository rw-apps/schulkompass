import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import 'package:lanis/applets/conversations/chat_pages.dart'
    show ConversationChatPage;
import 'package:lanis/applets/lessons/student/upload_page.dart';
import 'package:lanis/utils/file_operations.dart' as fo;
import 'package:lanis/utils/safe_launch.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../course_seen.dart';
import '../../courses_scan.dart';
import '../../homework_ledger.dart';
import '../../lessons_student.dart' show fixedLessonFileUrl;
import '../../submissions.dart';
import '../../l10n/l10n.dart';
import '../login_errors.dart';
import '../live/page_report.dart';
import '../kit.dart';
import '../nav.dart';
import '../live/live_data.dart';
import '../live/stale_notice.dart';
import '../messages/compose_model.dart';
import '../messages/compose_page.dart';
import '../plan/plan_model.dart';
import '../live/family.dart';
import '../../exams.dart';
import '../today/today_from_lanis.dart'
    show freeDaysFrom, weekItemsFromCalendar;
import '../today/today_model.dart' show WeekItem;
import 'course_detail_model.dart';
import 'course_detail_page.dart';
import 'courses_model.dart';
import 'courses_page.dart';
import 'grades_view.dart';
import 'absences_page.dart';
import 'homework_archive.dart';
import 'homework_due.dart';

/// „Unterricht“ mit echten Daten (LiveDataScope, Quelle „Mein Unterricht“).
/// Antippen öffnet die neue Kursseite ([CourseDetailPage]); sie lädt die
/// Kursmappe über denselben Parser wie die bisherige Lanis-Seite
/// (getDetailedCourseView), der auch Elternkonten liest (Kurs-ID mit
/// „&p=Kind“, parseParentLessons).
class LiveCoursesPage extends ConsumerWidget {
  const LiveCoursesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LiveGate(
      needsTimetable: false,
      builder: (context, s) {
        final t = context.t;
        // Lehrkräfte: „Mein Unterricht“ ist gesperrt (parent_support.dart
        // forkExcludedAccountTypes) – ein klarer Satz statt „Keine Kurse
        // gefunden“ (Nachprüfung 5.2).
        if (s.session.accountTypeOrNull == AccountType.teacher) {
          return LiveMessage(
            text: t.coursesTeacherNotYet,
            style: Kit.of(context).meta,
          );
        }
        if (!s.offers('meinunterricht.php')) {
          return CoursesPage(items: const [], firstName: s.firstName);
        }
        if (s.lessons.failed) {
          return LiveMessage(
            text: withReason(t, t.coursesFailed, s.lessons.error),
            style: Kit.of(context).meta,
            action: Wrap(
              children: [
                ?pageReportButton(
                  context,
                  session: s.session,
                  phpUrl: 'meinunterricht.php',
                  error: s.lessons.error,
                ),
                TextButton(
                  onPressed: s.refresh,
                  child: Text(t.retry, style: Kit.of(context).link),
                ),
              ],
            ),
          );
        }
        final live = s.offers('stundenplan.php') && s.timetable.content != null
            ? livePlanOf(s)
            : null;
        final raw = courseItemsFrom(
          s.lessons.content ?? const [],
          ownNames: s.ownNames,
          plan: live?.plan,
          kids: s.kids,
        );
        final titles = {for (final i in raw) i.id: i.title};
        final hw = homeworkLists(
          s.lessons.content ?? const <Lesson>[],
          s.homework,
          subjectOf: (l) => titles[l.courseID] ?? courseTitle(l.name),
          dueOf: liveHomeworkDue(s),
        );
        // Abgehakt in der App gilt auch für die Marke an der Kurszeile;
        // abgelaufene ebenso (zählen wie auf Heute nicht mehr als offen,
        // Prüfung 27.10.26).
        final doneKeys = {
          for (final h in [...hw.done, ...hw.expired]) h.key,
        };
        final items = [
          for (final i in raw)
            if (i.homework != null && i.entry != null)
              i.withHomeworkDone(doneKeys.contains(homeworkKey(i.id, i.entry!)))
            else
              i,
        ];
        final hwParser = ref.read(lessonsStudentParserProvider);
        void toggle(HomeworkItem h, bool done) => setHomeworkDone(
          s: s,
          parser: hwParser,
          item: h,
          done: done,
          t: context.t,
          messenger: ScaffoldMessenger.maybeOf(context),
        );
        // Parser hier lesen, nicht im späteren Abruf: Die Übersicht lädt
        // asynchron weiter, auch wenn die Seite inzwischen neu gebaut wurde
        // (ref nach dem Abbau = Absturz 9349, siehe nav.dart _once).
        final parser = ref.read(lessonsStudentParserProvider);
        return CoursesPage(
          items: items,
          homework: HomeworkBoard(
            open: hw.open,
            done: hw.done,
            doneCount: hw.done.length,
            expiredCount: hw.expired.length,
            onDone: (h) => toggle(h, true),
            onReopen: (h) => toggle(h, false),
            onOpenArchive: () => pushInTab<void>(
              context,
              (_) => const LiveHomeworkArchive(),
              kidChips: true,
            ),
          ),
          grades: GradesSource(
            account: s.accountKey,
            courses: items,
            load: (c, {required firstHalf}) => parser.getDetailedCourseView(
              courseUrl(c.id, firstHalf: firstHalf),
              force: true,
            ),
            onCurrentLoaded: (pages) {
              final save = s.setCourseScan;
              if (save == null) return;
              save(scanFrom(items, pages, DateTime.now(), old: s.courseScan));
            },
            calendar: examCalendarOf(s, DateTime.now()),
            reauth: () => s.session.authenticate(),
          ),
          firstName: s.kids.isNotEmpty ? s.firstName : null,
          className: liveClassName(s),
          loading: s.lessons.content == null && !s.lessons.failed,
          onRefresh: s.refresh,
          // Alter Stand (stale_notice.dart) wie auf Heute.
          notices: [
            ?staleNotice(
              context,
              feeds: [s.lessons],
              now: DateTime.now(),
              onRetry: s.refresh,
            ),
          ],
          submissions: liveSubmissionEntries(
            context,
            s,
            titles: titles,
            colorIndex: FamilyMember.around(context)?.colorIndex ?? 0,
            onOpenCourse: (id) {
              final i = items.where((c) => c.id == id).firstOrNull;
              if (i == null) return null;
              return () => openCourseDetail(context, s, i, live, items);
            },
          ),
          onOpen: (i) => openCourseDetail(context, s, i, live, items),
          onOpenAbsences: (id) => pushInTab<void>(
            context,
            (_) => LiveAbsencesPage(courses: items, focus: id),
            kidChips: true,
          ),
        );
      },
    );
  }
}

/// Noch mögliche Abgaben des Kontos [s] als Karten (submissions.dart), auch
/// solche mit hochgeladener Datei – HomeworkSection stellt diese unter
/// „Erledigt“ (SubEntry.handedIn, Rückmeldung 27.11.26).
///
/// „Abgeben“ nur im Schülerkonto und nur für Adressen aus „Mein Unterricht“
/// (isLessonsUploadUrl, Sicherheitsprüfung 17.10.26) – wie die Kursseite.
/// Danach liest die App neu (s.refresh), damit die Karte nach dem Hochladen
/// unter „Erledigt“ wandert. [kid] und [member] nur in „Alle“.
List<SubEntry> liveSubmissionEntries(
  BuildContext context,
  LiveSnapshot s, {
  required Map<String, String> titles,
  required int colorIndex,
  required VoidCallback? Function(String courseId) onOpenCourse,
  KidTag? kid,
  FamilyMember? member,
}) {
  final student = s.session.account.accountType == AccountType.student;
  return [
    for (final o in openSubmissionsOf(
      s.lessons.content ?? const <Lesson>[],
      subjectOf: (l) => titles[l.courseID] ?? courseTitle(l.name),
      now: DateTime.now(),
    ))
      SubEntry(
        subject: o.subject,
        name: o.submission.name,
        until: o.submission.until,
        files: o.submission.files,
        kid: kid,
        onOpen: onOpenCourse(o.courseId),
        onSubmit: !student || !isLessonsUploadUrl(o.submission.url.toString())
            ? null
            : () async {
                await pushFullScreen<void>(
                  context,
                  (_) => UploadScreen(
                    url: o.submission.url.toString(),
                    name: o.submission.name,
                    status: 'open',
                    subject: o.subject,
                    colorIndex: colorIndex,
                  ),
                  // „Alle“: im Rahmen DIESES Kindes, sonst läse die Seite die
                  // Sitzung des gerade gewählten Kontos.
                  member: member,
                );
                await s.refresh();
              },
      ),
  ];
}

/// Kursseite im Navigator des Reiters öffnen (pushInTab, mit Kind-Pillen).
///
/// [page] bekommt Context und `ref` der NEUEN Route (Consumer darin), nie
/// die der öffnenden Seite. Ursache (Fehlerbericht 23, 9565, „_TypeError“
/// 21× beim Öffnen einer Kursdatei, symbolisiert: launchFile → showDialog →
/// Navigator.of → StatefulElement.state): Die Liste „Unterricht“ gab ihren
/// eigenen Context an die Kursseite weiter. Wird die Liste abgebaut,
/// während die Kursseite darüber offen bleibt, suchten Datei öffnen,
/// teilen, speichern oder „Neueste Nachricht“ den Navigator über einen
/// abgehängten Context und stürzten ab; „Schreiben“ las `ref` der Liste
/// („Using ref when unmounted“). Belegte Auslöser (Prüfung 12.12.26):
/// Kindwahl in einem anderen Reiter (FamilySwitch baut den Baum je Kind
/// neu, family.dart; z. B. Tipp auf einen Fach-Hinweis in „Heute“, der das
/// Kind wählt, live_today_page.dart), „Alle“ in einem anderen Reiter, und
/// ein zweites Konto, das sich nach dem Start anmeldet (family.dart: ein
/// Konto → widget.child, zwei → PinnedKidChips). Der Kontowechsel ist es
/// nicht: Er schließt alle Unterseiten (preview_shell.dart
/// _closeSubpages). Grenze: Öffnen selbst braucht weiter einen
/// eingehängten [context] (Aufruf beim Tippen).
Future<void> pushCourseDetail(
  BuildContext context,
  Widget Function(BuildContext c, WidgetRef r) page, {
  FamilyMember? member,
}) => pushInTab<void>(
  context,
  (_) => Consumer(builder: (c, r, _) => page(c, r)),
  kidChips: true,
  member: member,
);

/// Kursseite des Kurses [course] im Konto [s] öffnen – der einzige Weg zu
/// [_liveCourseDetail]. Privat, damit kein Aufrufer den Context oder `ref`
/// der öffnenden Seite hineinreichen kann (Prüfbefund 12.12.26 zu
/// Fehlerbericht 23: Mit einem offenen Seiten-Builder kompilierte
/// `(c, r) => liveCourseDetail(context, ref, …)` weiter).
Future<void> openCourseDetail(
  BuildContext context,
  LiveSnapshot s,
  CourseItem course,
  ({KidPlan plan, GroupChoice auto})? live,
  List<CourseItem> items, {
  FamilyMember? member,
}) => pushCourseDetail(
  context,
  (c, r) => _liveCourseDetail(c, r, s, course, live, items),
  member: member,
);

/// Kursseite eines Kurses mit Lehrkräften, Nachrichten und Terminen des
/// Kontos [s] (auch aus der Ansicht „Alle“, im Rahmen des Kontos).
Widget _liveCourseDetail(
  BuildContext context,
  WidgetRef ref,
  LiveSnapshot s,
  CourseItem i,
  ({KidPlan plan, GroupChoice auto})? live,
  List<CourseItem> items,
) {
  final now = DateTime.now();
  final codes = {...i.teacherCodes}..remove('');
  final teachers = [
    for (var n = 0; n < i.teachers.length; n++)
      (n < i.teacherCodes.length ? i.teacherCodes[n] : '', i.teachers[n]),
  ];
  // Neueste Unterhaltung je Lehrkraft (Übersicht ist neueste zuerst).
  final last = <String, (String, VoidCallback)>{};
  for (final e in s.conversations.content ?? const <OverviewEntry>[]) {
    final kz = e.shortName ?? '';
    if (!codes.contains(kz) || last.containsKey(kz) || e.hidden) continue;
    last[kz] = (
      e.date,
      () => pushInTab<void>(
        context,
        (_) => ConversationChatPage(id: e.id, title: e.title),
      ),
    );
  }
  final student = s.session.account.accountType == AccountType.student;
  final parser = ref.read(lessonsStudentParserProvider);
  // Wie der Parser sofort lesen, nicht erst nach dem Laden der Kursmappe
  // (Nachprüfung 09.12.26, Muster von Absturz 9349: ref nach dem Abbau).
  final seen = ref.read(sharedOverAccountSettingsProvider);
  // Offene Hausaufgaben wie in der Liste (homeworkLists), nur dieses Kurses.
  final hw = homeworkLists(
    s.lessons.content ?? const <Lesson>[],
    s.homework,
    subjectOf: (_) => i.title,
    dueOf: liveHomeworkDue(s),
  );
  // Farbe des Kindes: Rahmen des Kontos (Ansicht „Alle“), sonst das
  // aktive Konto in der Familie.
  final account = s.session.account.localId;
  final kidColor =
      FamilyMember.around(context)?.colorIndex ??
      FamilyData.of(context)
          .where((m) => m.snapshot.session.account.localId == account)
          .firstOrNull
          ?.colorIndex ??
      0;
  return CourseDetailPage(
    course: CourseContext(
      kidColor: kidColor,
      // Abgelaufene sind nicht erledigt: auf der Kursseite weiter als offen
      // (nicht abgehakt), nicht mit Haken (Prüfung 27.10.26).
      openHomework: {
        for (final h in [...hw.open, ...hw.expired])
          if (h.course == i.id) h.entry,
      },
      title: i.title,
      fullName: i.fullName,
      teachers: teachers,
      // Fach ohne Kindnamen (CourseItem.subject); Kurse der Geschwister
      // haben im gezeigten Plan keine Stunde (CourseItem.inShownPlan).
      nextLesson: live == null || !i.inShownPlan
          ? null
          : nextLessonOf(
              live.plan,
              effectiveChoice(live.auto, s.userChoice),
              i.subject,
              codes,
              now,
              free: freeDaysFrom(
                s.offers('kalender.php')
                    ? s.calendar.content ?? const []
                    : const [],
                now,
                className: liveClassName(s),
                days: 22,
              ),
            ),
      calendarExams: examCalendarOf(s, now),
      lastMessages: last,
      extraOffer: i.extra,
    ),
    load: ({required bool firstHalf}) => parser.getDetailedCourseView(
      courseUrl(i.id, firstHalf: firstHalf),
      force: true,
    ),
    onOpenAbsences: () => pushInTab<void>(
      context,
      (_) => LiveAbsencesPage(courses: items, focus: i.id),
      kidChips: true,
    ),
    onWrite: s.offers('nachrichten.php')
        // Eingabe-Seiten über der ganzen App (nav.dart, pushFullScreen).
        ? (kz) => pushFullScreen<bool>(
            context,
            (_) => ComposePage(
              candidates: candidatesFrom(
                s.lessons.content ?? const [],
                ownNames: s.ownNames,
              ),
              onNameTeacher: s.nameTeacher,
              backend: portalBackend(ref),
              initialKuerzel: kz,
            ),
          )
        : null,
    onOpenFile: (f) => fo.launchFile(context, lessonFile(f), () {}),
    // Teilen und Speichern wie in der alten Dateiansicht (showFileModal):
    // Speichern nicht auf iOS (dort über „Teilen“ → In Dateien sichern).
    onShareFile: (f) => fo.shareFile(context, lessonFile(f), () {}),
    onSaveFile: Platform.isIOS
        ? null
        : (f) => fo.saveFile(context, lessonFile(f), () {}),
    onOpenLink: (u) => safeLaunchUrl(
      u,
      context: context,
      mode: LaunchMode.externalApplication,
    ),
    // Gesehen je Konto und Kurs (course_seen.dart).
    takeNew: (ids) => takeNewEntries(seen, '$account:${i.id}', ids),
    // Abgaben nur aus dem Schülerkonto und nur Adressen aus „Mein
    // Unterricht“ (isLessonsUploadUrl, Sicherheitsprüfung 17.10.26) – die
    // Seite lädt sie mit der Portal-Sitzung.
    onOpenUpload: student
        ? (u) {
            if (!isLessonsUploadUrl(u.url.toString())) return;
            pushFullScreen<void>(
              context,
              (_) => UploadScreen(
                url: u.url.toString(),
                name: u.name,
                status: u.status,
                // Fach unter dem Titel und Kinderfarbe für „erledigt“
                // (Abgabeseite Entwurf 3, Abnahme 27.10.26).
                subject: i.title,
                colorIndex: kidColor,
              ),
            );
          }
        : null,
  );
}

/// „Unterricht · Alle“ mit echten Daten aller Kinder (AllCoursesView).
///
/// Jede Aktion läuft im Rahmen des jeweiligen Kontos: Abhaken über dessen
/// Parser und Stand, Kursseite und Abwesenheiten über FamilyMember.scope.
/// Arbeiten nach der gemeinsamen Regel (exams.dart, upcomingExamsOf) bis
/// Halbjahresende – dieselben Zeilen wie beim einzelnen Kind. Grenze:
/// Kursmappen-Arbeiten sind so aktuell wie die letzte Auswertung des Kontos
/// (CourseScan).
class LiveAllCoursesPage extends ConsumerWidget {
  const LiveAllCoursesPage({super.key, required this.members});

  final List<FamilyMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    final now = DateTime.now();
    final homework = <(DateTime, AllHomework)>[];
    final submissions = <SubEntry>[];
    final doneHomework = <(DateTime, AllHomework)>[];
    final exams = <AllExam>[];
    final missing = <AllMissing>[];
    final withDone = <FamilyMember>[];
    var done = 0;
    var expired = 0;
    var loading = false;
    final shown = [
      for (final m in members)
        if (m.snapshot.offers('meinunterricht.php')) m,
    ];
    for (final m in shown) {
      final s = m.snapshot;
      if (s.lessons.content == null && !s.lessons.failed) loading = true;
      final kid = (name: kidLabel(s), color: m.colorIndex);
      final live = s.offers('stundenplan.php') && s.timetable.content != null
          ? livePlanOf(s)
          : null;
      final raw = courseItemsFrom(
        s.lessons.content ?? const [],
        ownNames: s.ownNames,
        plan: live?.plan,
        kids: s.kids,
      );
      final byId = {for (final i in raw) i.id: i};
      final hw = homeworkLists(
        s.lessons.content ?? const <Lesson>[],
        s.homework,
        subjectOf: (l) => byId[l.courseID]?.title ?? courseTitle(l.name),
        dueOf: liveHomeworkDue(s),
      );
      // Parser des Kontos lesen, solange die Seite steht (nav.dart, _once).
      final c = m.container;
      final parser = c == null
          ? ref.read(lessonsStudentParserProvider)
          : c.read(lessonsStudentParserProvider);
      void toggle(HomeworkItem h, bool d) => setHomeworkDone(
        s: s,
        parser: parser,
        item: h,
        done: d,
        t: t,
        messenger: ScaffoldMessenger.maybeOf(context),
      );
      AllHomework entry(HomeworkItem h) {
        final course = byId[h.course];
        return AllHomework(
          item: h,
          kid: kid,
          onDone: () => toggle(h, true),
          onReopen: () => toggle(h, false),
          onOpen: course == null
              ? null
              : () =>
                    openCourseDetail(context, s, course, live, raw, member: m),
        );
      }

      for (final h in hw.open) {
        homework.add((h.given ?? DateTime(2000), entry(h)));
      }
      submissions.addAll(
        liveSubmissionEntries(
          context,
          s,
          titles: {for (final i in raw) i.id: i.title},
          colorIndex: m.colorIndex,
          kid: kid,
          member: m,
          onOpenCourse: (id) {
            final course = byId[id];
            if (course == null) return null;
            return () =>
                openCourseDetail(context, s, course, live, raw, member: m);
          },
        ),
      );
      for (final h in hw.done) {
        doneHomework.add((h.done ?? h.given ?? DateTime(2000), entry(h)));
      }
      if (hw.done.isNotEmpty || hw.expired.isNotEmpty) {
        done += hw.done.length;
        expired += hw.expired.length;
        withDone.add(m);
      }
      for (final e in upcomingExamsOf(
        scan: s.courseScan?.upcoming(now) ?? const [],
        calendar: examCalendarOf(s, now),
        now: now,
        until: halfYearEnd(now),
      )) {
        exams.add(AllExam(exam: e, kid: kid));
      }
      for (final i in raw.where((i) => i.missing > 0)) {
        missing.add(
          AllMissing(
            item: i,
            kid: kid,
            onTap: () => pushInTab<void>(
              context,
              (_) => LiveAbsencesPage(courses: raw, focus: i.id),
              kidChips: true,
              member: m,
            ),
          ),
        );
      }
    }
    homework.sort((a, b) => b.$1.compareTo(a.$1));
    doneHomework.sort((a, b) => b.$1.compareTo(a.$1));
    exams.sort((a, b) => a.exam.day.compareTo(b.exam.day));
    Future<void> refreshAll() async {
      for (final m in shown) {
        await m.snapshot.refresh();
      }
    }

    // Früheste Frist zuerst über alle Kinder.
    submissions.sort(
      (a, b) =>
          (a.until ?? DateTime(9999)).compareTo(b.until ?? DateTime(9999)),
    );
    return AllCoursesView(
      now: now,
      submissions: submissions,
      homework: [for (final h in homework) h.$2],
      doneHomework: [for (final h in doneHomework) h.$2],
      exams: exams,
      missing: missing,
      doneCount: done,
      expiredCount: expired,
      loading: loading,
      onRefresh: refreshAll,
      notices: [
        ?staleNotice(
          context,
          feeds: [for (final m in shown) m.snapshot.lessons],
          now: now,
          onRetry: refreshAll,
        ),
      ],
      onOpenArchive: withDone.isEmpty
          ? null
          : () async {
              final m = withDone.length == 1
                  ? withDone.single
                  : await pickFamilyMember(
                      context,
                      withDone,
                      title: t.archiveForWhom,
                    );
              if (m == null || !context.mounted) return;
              await pushInTab<void>(
                context,
                (_) => const LiveHomeworkArchive(),
                kidChips: true,
                member: m,
              );
            },
    );
  }
}

/// Kalender des Kontos bis Halbjahresende, nach Klasse gefiltert – Quelle
/// der Kalender-Arbeiten für Unterricht (Alle und Kind gleich).
List<WeekItem> examCalendarOf(LiveSnapshot s, DateTime now) =>
    s.offers('kalender.php')
    ? weekItemsFromCalendar(
        s.calendar.content ?? const [],
        now,
        className: liveClassName(s),
        days: daysUntil(now, halfYearEnd(now)),
      )
    : const <WeekItem>[];

/// Datei aus „Mein Unterricht“ zum Laden. Dateiname in der Adresse kodiert
/// (fixedLessonFileUrl, Ursache dort: liblanis student_parser.dart:238
/// hängt ihn roh an).
fo.DownloadableFile lessonFile(FileInfo f) => fo.DownloadableFile(
  name: f.name,
  size: f.size,
  url: fixedLessonFileUrl(f.url, f.name),
);

/// Öffnet Kursseiten des Kontos [s] – für Fach-Hinweise und Arbeiten auf
/// „Heute“ sowie Stunden und Arbeiten im Kalender (Wunsch 11.12.26: „direkt
/// zum Fach“). Die Kurse werden beim ersten [open] einmal aufbereitet, nicht
/// je Zeile (das Wochenraster fragt bis zu 50 Stunden).
class CourseOpener {
  CourseOpener(this._context, this._s, {FamilyMember? member})
    : _member = member;

  final BuildContext _context;
  final LiveSnapshot _s;
  final FamilyMember? _member;

  late final ({KidPlan plan, GroupChoice auto})? _live =
      _s.offers('stundenplan.php') && _s.timetable.content != null
      ? livePlanOf(_s)
      : null;

  late final List<CourseItem>? _raw = () {
    if (!_s.offers('meinunterricht.php')) return null;
    final lessons = _s.lessons.content;
    if (lessons == null) return null;
    return courseItemsFrom(
      lessons,
      ownNames: _s.ownNames,
      plan: _live?.plan,
      kids: _s.kids,
    );
  }();

  /// Kurse für die Zuordnung nach Stunde oder Fach (matchableCourses).
  late final List<CourseItem>? _mine = () {
    final raw = _raw;
    return raw == null ? null : matchableCourses(raw, _s.kids);
  }();

  /// Zuordnung in dieser Reihenfolge: [courseId] (Arbeit aus der
  /// Kursmappe, steht fest), [lesson] (Stunde im Kalender,
  /// pickCourseForLesson), sonst [subject] (pickCourseForSubject). null =
  /// kein Kurs, ohne „Mein Unterricht“ oder solange die Kurse nicht geladen
  /// sind; der Aufrufer nimmt dann den bisherigen Weg.
  VoidCallback? open({
    String subject = '',
    String? courseId,
    PlanLesson? lesson,
  }) {
    final raw = _raw;
    if (raw == null) return null;
    CourseItem? course;
    if (courseId != null && courseId.isNotEmpty) {
      for (final c in raw) {
        if (c.id == courseId) {
          course = c;
          break;
        }
      }
    }
    final mine = _mine;
    if (course == null && mine != null) {
      course = lesson != null
          ? pickCourseForLesson(mine, lesson)
          : subject.trim().isEmpty
          ? null
          : pickCourseForSubject(mine, subject);
    }
    if (course == null) return null;
    final found = course;
    final live = _live;
    // Der Context gehört der Seite, die die Tipp-Ziele baut (LiveGate bzw.
    // State); ist sie abgehängt, gibt es nichts mehr zu öffnen.
    return () {
      if (!_context.mounted) return;
      openCourseDetail(_context, _s, found, live, raw, member: _member);
    };
  }
}

/// Kurse des Kontos [s], in denen die Lehrkraft [kuerzel] unterrichtet,
/// mit Öffnen der Kursseite – für „Zum Kurs …“ in einer Unterhaltung
/// (course_links.dart, Wunsch 09.12.26). Zuordnung über das Kürzel wie bei
/// „Neueste Nachricht“ auf der Kursseite (_liveCourseDetail, codes). Ohne
/// Kürzel oder ohne „Mein Unterricht“: leer.
List<(String, VoidCallback)> coursesOfTeacher(
  BuildContext context,
  LiveSnapshot s,
  String? kuerzel, {
  FamilyMember? member,
}) {
  final kz = (kuerzel ?? '').trim();
  if (kz.isEmpty || !s.offers('meinunterricht.php')) return const [];
  final lessons = s.lessons.content;
  if (lessons == null) return const [];
  final live = s.offers('stundenplan.php') && s.timetable.content != null
      ? livePlanOf(s)
      : null;
  final raw = courseItemsFrom(
    lessons,
    ownNames: s.ownNames,
    plan: live?.plan,
    kids: s.kids,
  );
  return [
    for (final course in raw)
      if (course.teacherCodes.contains(kz))
        (
          course.title,
          () => openCourseDetail(context, s, course, live, raw, member: member),
        ),
  ];
}
