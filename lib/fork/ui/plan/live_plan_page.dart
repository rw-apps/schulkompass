import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../courses/live_courses_page.dart' show CourseOpener;
import '../live/family.dart';
import '../live/live_data.dart';
import '../live/stale_notice.dart';
import '../today/today_from_lanis.dart'
    show
        freeDaysFrom,
        planWithSubstitutions,
        schoolInfosByDay,
        weekItemsFromCalendar,
        withCourseExams;
import '../today/today_page.dart' show schoolWeek;
import '../../exams.dart' show examFromCalendar;
import 'lesson_times_dialog.dart';
import 'plan_page.dart';

/// Bereich „Kalender“ mit echten Daten: Stunden je Kind (Gruppenwahl und
/// eigene Lehrernamen je Konto gespeichert, siehe LiveDataScope) und die
/// Termine der Schulen für die nächsten vier Monate.
///
/// Mehrere Konten ([FamilyData]): ein Plan je Konto, Auswahl oben wie im
/// Entwurf (KidChips in PlanPage); Termine aller Schulen zusammen, je Kind
/// gefärbt. Grenze: Bei mehreren Kindern an EINER Schule zeigt das Portal
/// unter stundenplan.php nur ein Kind.
class LiveCalendarPage extends StatelessWidget {
  const LiveCalendarPage({super.key, this.viewRequest, this.dayRequest});

  /// Siehe PlanPage.viewRequest.
  final ValueNotifier<PlanView?>? viewRequest;

  /// Siehe PlanPage.dayRequest.
  final ValueNotifier<DateTime?>? dayRequest;

  @override
  Widget build(BuildContext context) {
    return LiveGate(
      builder: (context, active) {
        final now = DateTime.now();
        final family = FamilyData.of(context);
        final members = family.isEmpty
            ? [FamilyMember(accountId: -1, snapshot: active, colorIndex: 0)]
            : family;
        final shown = [
          for (final m in members)
            if (m.snapshot.offers('stundenplan.php'))
              if (livePlanOf(
                    m.snapshot,
                    fallbackName: context.t.yourChild,
                    colorIndex: m.colorIndex,
                  )
                  case final live?)
                (m, live),
        ];
        // Schulfreie Tage ab Montag dieser Woche (freeDaysFrom): Plan an
        // diesen Tagen leer, Tagesansicht nennt den Grund.
        final free = [
          for (final (m, _) in shown)
            freeDaysFrom(
              m.snapshot.offers('kalender.php')
                  ? m.snapshot.calendar.content ?? const []
                  : const [],
              schoolWeek(now).first,
              className: liveClassName(m.snapshot),
            ),
        ];
        final plans = [
          for (final (i, (m, live)) in shown.indexed)
            planWithSubstitutions(
              plan: live.plan,
              days: m.snapshot.substitutionDaysWithPast(now),
              week: schoolWeek(now),
              t: context.t,
              free: free[i],
              className: liveClassName(m.snapshot),
            ),
        ];
        final anyEvents = shown.any(
          (x) => x.$1.snapshot.offers('kalender.php'),
        );
        final merged =
            [
              for (final (i, (m, _)) in shown.indexed)
                // Arbeiten nach derselben Regel wie Heute und Unterricht
                // (exams.dart): auch die nur in der Kursmappe stehen.
                // Ursache (Prüfung 20.10.26): Hier fehlten sie bisher.
                if (m.snapshot.offers('kalender.php'))
                  ...withCourseExams(
                    weekItemsFromCalendar(
                      m.snapshot.calendar.content ?? const [],
                      now,
                      childIndex: i,
                      className: liveClassName(m.snapshot),
                      days: 120,
                      includeMeals: true,
                    ),
                    m.snapshot.courseScan,
                    now,
                    childIndex: i,
                    days: 120,
                  ),
            ].indexed.toList()..sort((a, b) {
              final d = a.$2.day.compareTo(b.$2.day);
              return d != 0 ? d : a.$1.compareTo(b.$1);
            });
        // Kursseiten je Kind (Wunsch 11.12.26): Stunde in Tag und Woche,
        // Arbeit in „Termine“. Ein CourseOpener je Konto und Aufbau, die
        // Kurse werden erst beim ersten Treffer aufbereitet.
        final openers = [
          for (final (m, _) in shown)
            CourseOpener(context, m.snapshot, member: m),
        ];
        return PlanPage(
          courseOfLesson: (i, l) =>
              i < openers.length ? openers[i].open(lesson: l) : null,
          courseOfEvent: (w) {
            final i = w.childIndex;
            if (i == null || i < 0 || i >= openers.length) return null;
            return openers[i].open(
              subject: w.subject ?? examFromCalendar(w).subject,
              courseId: w.courseId,
            );
          },
          viewRequest: viewRequest,
          dayRequest: dayRequest,
          key: ValueKey(
            'plan-${[for (final (m, _) in shown) m.snapshot.session.account.localId].join('-')}',
          ),
          plans: plans,
          // Andere Wochen: derselbe Plan mit den Vertretungen jener Tage.
          plansForWeek: (w) => [
            for (final (i, (m, live)) in shown.indexed)
              planWithSubstitutions(
                plan: live.plan,
                days: m.snapshot.substitutionDaysWithPast(now),
                week: w,
                t: context.t,
                free: free[i],
                className: liveClassName(m.snapshot),
              ),
          ],
          freeDays: {for (var i = 0; i < free.length; i++) i: free[i]},
          dayNotes: {
            for (final (i, (m, _)) in shown.indexed)
              i: schoolInfosByDay(m.snapshot.substitutionDaysWithPast(now)),
          },
          now: now,
          // Gemeinsame Kindwahl aller Reiter (FamilyData.selectedAccount).
          selectedKid: () {
            final id = FamilyData.scopeOf(context)?.selectedAccount;
            final i = shown.indexWhere((x) => x.$1.accountId == id);
            return i < 0 ? null : i;
          }(),
          onSelectKid: (i) => FamilyData.scopeOf(
            context,
          )?.onSelect?.call(shown[i].$1.accountId),
          showAll: FamilyData.scopeOf(context)?.showAll ?? false,
          onSelectAll: FamilyData.scopeOf(context)?.onSelectAll,
          onEditTimes: (i) async {
            final m = shown[i].$1.snapshot;
            final save = m.setLessonTimes;
            if (save == null) return;
            // So viele Zeilen, wie der Plan Stunden hat, mindestens zehn.
            final slots = shown[i].$2.plan.slots.length;
            final r = await askLessonTimes(
              context,
              m.lessonTimes,
              count: slots > 10 ? slots : 10,
              deletable: !m.lessonTimesFromSchool,
            );
            if (r == null) return;
            // Katalog-Zeiten unverändert übernommen: nichts speichern, sonst
            // fröre der Eintrag sie ein und spätere Korrekturen im Katalog
            // kämen auf diesem Gerät nie an (Prüfung 09.11.26).
            final same =
                m.lessonTimesFromSchool &&
                r.times != null &&
                mapEquals(r.times!.toMap(), m.lessonTimes?.toMap());
            if (!same) save(r.times);
          },
          initialChoices: {
            for (final (i, (m, _)) in shown.indexed) i: m.snapshot.userChoice,
          },
          onChoicesChanged: (c) {
            for (final (i, (m, _)) in shown.indexed) {
              if (c[i] case final v?) m.snapshot.setUserChoice(v);
            }
          },
          autoChoices: {
            for (final (i, (_, live)) in shown.indexed) i: live.auto,
          },
          initialNames: {
            for (final (i, (m, _)) in shown.indexed) i: m.snapshot.ownNames,
          },
          onNamesChanged: (n) {
            for (final (i, (m, _)) in shown.indexed) {
              if (n[i] case final v?) m.snapshot.setOwnNames(v);
            }
          },
          events: anyEvents ? [for (final x in merged) x.$2] : null,
          onRefresh: () async {
            await Future.wait([for (final m in members) m.snapshot.refresh()]);
          },
          // Alter Stand (stale_notice.dart) wie auf Heute.
          notices: [
            ?staleNotice(
              context,
              feeds: [
                for (final (m, _) in shown) ...[
                  m.snapshot.timetable,
                  m.snapshot.substitutions,
                  m.snapshot.calendar,
                ],
              ],
              now: now,
              onRetry: () {
                for (final m in members) {
                  m.snapshot.refresh();
                }
              },
            ),
          ],
        );
      },
    );
  }
}
