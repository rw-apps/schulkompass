import 'dart:io' show Platform;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart'
    show AccountType, sharedOverAccountSettingsProvider;

import 'package:lanis/fork/absence/absence_days.dart'
    show absencePlanKidKey, absenceSickDays, absenceSickOn;
import 'package:lanis/fork/absence/absence_form.dart' show AbsenceEntry;
import 'package:lanis/fork/absence/absence_view.dart';

import '../../data/portal_rules.dart';
import '../../plan_seen.dart' show planKnownOn;
import '../../l10n/l10n.dart';
import '../live/family.dart';
import '../live/absence_live.dart';
import '../live/live_data.dart';
import '../live/stale_notice.dart';
import '../plan/plan_from_lanis.dart' show subjectFullName;
import '../plan/lesson_times_dialog.dart' show askLessonTimes;
import '../plan/plan_model.dart';
import 'today_from_lanis.dart';
import 'today_model.dart';
import '../settings/class_sheet.dart';
import 'class_prompt_card.dart';
import 'auto_report_prompt.dart';
import '../../demo/demo_entry.dart';
import 'hint_card.dart';
import 'update_card.dart';
import '../../notify/consent_reminder.dart' show clearPrivacyReminder;
import '../../update_check.dart';
import '../../error_log.dart';
import '../portal_link.dart';
import 'login_failure_card.dart';
import '../mensa/meal_cancel.dart';
import '../../mensa_store.dart';
import '../../demo/demo_mode.dart' show demoActive;
import '../../notify/summary.dart';
import '../mensa/meal_refresh.dart';
import '../courses/homework_due.dart'
    show liveOpenHomework, liveOpenSubmissions;
import '../mensa/meal_hub_page.dart' show editMensa;
import '../mensa/meal_week_page.dart';
import 'kid_hints.dart'
    show nextSchoolDay, nextSchoolDayFree, nextSchoolDayLegal;
import 'today_page.dart';
import '../nav.dart';
import '../../mail/mail_access.dart' show mailGraphIn, mailStoreIn;
import '../../mail/payment_request.dart' show paymentRevision;
import '../messages/payments_route.dart';
import '../courses/live_courses_page.dart' show CourseOpener;

/// Essen des Kindes in der App öffnen. Ohne Adresse
/// geschieht nichts – die Oberfläche bietet dann „eintragen“ an.
///
/// Öffnet immer die eigene Ansicht „Essen“ (MealWeekPage). Bis 9420 ging
/// es bei MealEntry.unreadable gleich zur Seite des Caterers; dann war der
/// Abrufverlauf (MealTrace, „Details zum Abruf“) nicht erreichbar und ein
/// einmal gescheiterter Abruf wurde nie wieder versucht (Bildschirmfoto
/// 27.10.26). Grenze: Für einen unbekannten Caterer ein Tipp mehr
/// („Beim Caterer bestellen“).
Future<void> openMensa(
  BuildContext context,
  LiveSnapshot s,
  String kid, {
  String? name,
  int colorIndex = 0,
  Future<bool> Function(BuildContext context)? onSettings,
  DateTime? cancelDay,
}) async {
  final url = s.mensa.of(kid);
  if (url == null) return;
  final owner = s.mensaOwner(kid);
  await pushFullScreen<void>(
    context,
    (c) => MealWeekPage(
      url: url,
      owner: owner,
      childName: name,
      colorIndex: colorIndex,
      cancelDay: cancelDay,
      // Zahnrad: Blatt dieses Kindes (meal_hub_page.dart, editMensa).
      // Mit dem Context der Wochen-Route, nicht dem der öffnenden Seite:
      // Wird die im Hintergrund neu gebaut (Kindwahl, zweites Konto meldet
      // sich an – wie Fehlerbericht 23), fände das Blatt keinen Navigator
      // (Prüfung 12.12.26, Wächter no_foreign_context_test.dart).
      onSettings: () =>
          onSettings != null ? onSettings(c) : editMensa(c, s, kid, name: name),
    ),
  );
}

/// Was zwischen [now] und dem nächsten Schultag [next] frei ist, für den
/// Kopf „Nächster Schultag“ (Wunsch 06.11.26): „Herbstferien bis Fr
/// 23.10.“, ein Tag „Studientag am Mo 9.11.“, verschiedene Gründe mit „·“.
/// null, wenn kein Schultag übersprungen wurde. Grenze: Namen wie im
/// Kalender der Schule (bzw. holidays_hessen.dart), höchstens zwei.
///
/// [skip]: Grund von heute (ChildToday.freeLabel), steht schon bei „Heute“.
/// Nur diese Tage fallen heraus (Prüfung 06.11.26: ganz unterdrückt fehlte
/// an Himmelfahrt der Brückentag danach).
String? freeNote(
  ForkL10n t,
  Map<DateTime, String> free,
  DateTime now,
  DateTime next, {
  String? skip,
}) {
  final skipped = [
    for (final e in free.entries)
      if (e.key.isAfter(now) && e.key.isBefore(next) && e.value != skip) e,
  ]..sort((a, b) => a.key.compareTo(b.key));
  if (skipped.isEmpty) return null;
  final names = <String>[];
  for (final e in skipped) {
    if (!names.contains(e.value)) names.add(e.value);
  }
  final label = names.take(2).join(' · ');
  final last = skipped.last.key;
  final date = formatDate(t, t.dateShort, last);
  return skipped.length == 1
      ? t.nextFreeOn(label, date)
      : t.widgetFreeUntil(label, date);
}

/// Letzter freier Tag vor dem nächsten Schultag [next], wenn zwischen [now]
/// und [next] Ferien liegen (PortalRules.schoolBreak) – für den Ferienkopf
/// der Karte (KidCard.breakEnd); null = keine Ferien, dann bleibt es beim
/// Kopf „Nächster Schultag“ mit [freeNote]. Ein Studientag oder Feiertag
/// direkt nach den Ferien zählt mit („Ferien bis Montag“, Schule wieder
/// Dienstag): Für Eltern zählt der letzte freie Tag; das Widget rechnet
/// genauso (widgetDays, letzter freier Tag am Stück).
///
/// Ursache (Rückmeldung 22.12.26): Am letzten Schultag stand groß
/// „Nächster Schultag Mittwoch, 13. Januar“ und nur klein „Ferien bis Di
/// 12.1.“; an den Ferientagen selbst fehlte das Ende ganz, weil [freeNote]
/// den Grund von heute auslässt (skip). Grenze: Am letzten freien Tag liegt
/// kein freier Schultag mehr dazwischen – null, die Karte zeigt dann wieder
/// den vollen Plan des ersten Schultags. Einzelne freie Tage („Studientag“,
/// „Beweglicher Ferientag“) sind keine Ferien.
DateTime? schoolBreakEnd(
  Map<DateTime, String> free,
  DateTime now,
  DateTime next,
) {
  final days = [
    for (final e in free.entries)
      if (e.key.isAfter(now) && e.key.isBefore(next)) e,
  ]..sort((a, b) => a.key.compareTo(b.key));
  if (!days.any((e) => PortalRules.schoolBreak.hasMatch(e.value))) return null;
  return days.last.key;
}

/// Erster Tag, an den jetzt erinnert wird (mealReminderDays, mit den
/// eingeschalteten Wochentagen); null sonst oder wenn das Kind nie bestellt.
///
/// [skip]: krank gemeldete Tage (Prüfung 05.11.26). Ursache: War der erste
/// Erinnerungstag ein Krankheitstag, nahm kidHints den ganzen Hinweis
/// heraus – die Erinnerung für den gesunden Folgetag fehlte, während die
/// Benachrichtigung (notify_task.dart) je Tag filtert und an ihn erinnerte.
DateTime? mealUnorderedDay(
  MealEntry? e,
  DateTime now, {
  Set<int> weekdays = const {1, 2, 3, 4, 5},
  Set<DateTime> skip = const {},
}) {
  for (final d in mealReminderDays(e, now, weekdays: weekdays)) {
    if (!skip.contains(DateTime(d.year, d.month, d.day))) return d;
  }
  return null;
}

/// Krankmeldung über der neuen Oberfläche öffnen.
Future<void> openAbsence(BuildContext context) =>
    pushFullScreen<void>(context, (_) => const AbsencePage());

/// „Heute“ mit echten Daten des angemeldeten Kontos (LiveDataScope).
///
/// Fehlt Vertretungsplan oder Kalender (nicht freigeschaltet, offline,
/// Fehler), zeigt die Seite den Rest – der Stundenplan allein ist schon
/// nützlich. Mehrere Konten (zweite Schule): eine Karte je Konto
/// ([FamilyData]). Grenze: Im Elternkonto erscheint wie bisher nur das Kind,
/// dessen Stundenplan das Portal liefert.
class LiveTodayPage extends StatefulWidget {
  const LiveTodayPage({
    super.key,
    this.onOpenCalendar,
    this.onOpenHomework,
    this.onOpenExams,
    this.onOpenMessages,
    this.onOpenDay,
    this.onlyAccount,
  });

  /// Nur dieses Konto zeigen (Kind oben gewählt, FamilySwitch); null =
  /// alle Kinder. Ursache (Rückmeldung 20.10.26): Heute hatte als einziger
  /// Reiter keine Auswahl „Alle | Kind“.
  final int? onlyAccount;

  /// Kalender in der Ansicht „Tag“ für diesen Tag (Tagesleiste angetippt;
  /// nach Schulschluss der nächste Schultag); das Kind ist dann schon
  /// gewählt (FamilyData.onSelect).
  final ValueChanged<DateTime>? onOpenDay;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenHomework;

  /// „Unterricht · Arbeiten & Noten“ (Arbeits-Hinweis, 30.10.26).
  final VoidCallback? onOpenExams;
  final VoidCallback? onOpenMessages;

  @override
  State<LiveTodayPage> createState() => _LiveTodayPageState();
}

class _LiveTodayPageState extends State<LiveTodayPage> {
  Timer? _tick;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    // Zahlung erkannt oder als bezahlt markiert: Zeile auf der Karte
    // anpassen (payments_route.dart todayPayments).
    paymentRevision.addListener(_onPayments);
    // „Jetzt“ und Restminuten werden aus der Uhrzeit berechnet
    // (today_model.dayStatus); ohne Takt stünde „noch 30 Min.“ still.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // Neue Version (update_check.dart): nur außerhalb der Demo – dort darf
    // keine Anfrage das Gerät verlassen (demo_mode.dart; Prüfbefund
    // 19.11.26). Heute ist erst nach der Datenschutz-Zustimmung erreichbar
    // (auth_redirect.dart).
    UpdateCheck.instance.addListener(_onUpdate);
    // Heute ist erst nach der Zustimmung erreichbar: eine Erinnerung daran
    // (consent_reminder.dart) ist damit erledigt.
    clearPrivacyReminder();
    // Zahlungen der Elternadressen einmal je App-Lauf neu suchen
    // (payments_route.dart syncPaymentsOnce), nicht erst beim Öffnen der
    // Übersicht. Ursache (Rückmeldung 09.12.26): Nach dem Update auf 9550
    // stand eine längst bestätigte Zahlung weiter auf „Heute“, bis man die
    // Übersicht öffnete – erst dort lief die Suche, die die Kopie erkennt.
    // Neue Treffer zeichnen die Karte über paymentRevision neu. Nicht in
    // der Demo (keine Anfrage darf das Gerät verlassen).
    // Auch bei jeder Rückkehr in die App: Ursache (Nachprüfung 09.12.26) –
    // scheiterte der erste Lauf (kein Netz beim Start), suchte „Heute“ im
    // selben Lauf nie wieder, weil die Seite nicht neu eingehängt wird.
    // Nur Abrufe, keine Sendung; erfolgreiche Adressen überspringt
    // syncPaymentsOnce.
    if (!demoActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !demoActive) syncPaymentsOnce(mailGraphIn(context));
      });
      _life = AppLifecycleListener(
        onResume: () {
          if (mounted && !demoActive) syncPaymentsOnce(mailGraphIn(context));
        },
      );
    }
    // Nur Android: Die Karte bietet eine APK an.
    if (!demoActive && Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || demoActive) return;
        UpdateCheck.instance.attach(
          ProviderScope.containerOf(
            context,
          ).read(sharedOverAccountSettingsProvider),
        );
      });
    }
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  void _onPayments() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    paymentRevision.removeListener(_onPayments);
    _life?.dispose();
    _tick?.cancel();
    UpdateCheck.instance.removeListener(_onUpdate);
    super.dispose();
  }

  /// Karte eines Kontos; null, solange dessen Stundenplan fehlt.
  ///
  /// [day] statt heute: Karte für den nächsten Schultag dieses Kontos (ohne
  /// Ferien und Feiertage, nextSchoolDayFree mit absenceFreeDays), die die
  /// Kinderkarte nach Schulschluss zeigt (Abnahme 26.10.26). Grenze: Bietet
  /// das Konto kalender.php nicht an, nimmt die Karte den Kalender nicht
  /// (unten `free:`), absenceFreeDays aber schon – ist der Tag dann laut
  /// Kalender frei, trägt die Karte freeLabel nicht, sondern den Plan.
  ///
  /// [nextDay]: nächster Schultag dieses Kontos (wie [day]) für die Tage, an
  /// denen „Essen abbestellen“ gilt.
  ChildToday? _kidOf(
    FamilyMember m,
    DateTime now, {
    DateTime? day,
    DateTime? nextDay,
  }) {
    final at = day ?? now;
    final s = m.snapshot;
    if (!s.offers('stundenplan.php')) return null;
    final live = livePlanOf(
      s,
      fallbackName: context.t.yourChild,
      colorIndex: m.colorIndex,
    );
    if (live == null) return null;
    final className = liveClassName(s);
    final meals = MealCache.instance.ofSite(
      s.mensaOwner(s.mensaKid),
      s.mensaUrl,
    );
    final courses = s.courseNames;
    final events = s.calendar.content ?? const [];
    final absences = s.absences ?? const <AbsenceEntry>[];
    final sick = absenceSickDays(absences, live.plan.firstName, now).toSet();
    return childTodayFromLanis(
      plan: live.plan,
      choice: effectiveChoice(live.auto, s.userChoice),
      // Dieselbe Quelle wie der Kalender, ab heute (Prüfung 27.10.26).
      substitutions: s.substitutionDaysFromToday(now),
      now: at,
      school: shortSchoolName(s.schoolName),
      t: context.t,
      className: className,
      canReportAbsence: s.offers('abwesenheitsmeldung.php'),
      subjectName: (code) => subjectFullName(code, courses),
      mealHint: mealHintFor(events, at, t: context.t, className: className),
      mensaUrl: s.mensaUrl,
      openHomework: liveOpenHomework(s),
      submissions: liveOpenSubmissions(s),
      unreadMessages: liveUnreadMessages(s),
      photo: s.photo,
      free: freeDaysFrom(
        s.offers('kalender.php') ? events : const [],
        at,
        className: className,
        days: freeDaysAhead,
      ),
      lunch: meals?.dayOf(at)?.ordered?.name,
      mealUnordered: day == null
          ? mealUnorderedDay(
              meals,
              now,
              weekdays: mealRemindDays(
                MealCache.instance.settings,
                s.mensaOwner(s.mensaKid),
              ),
              skip: sick,
            )
          : null,
      lowBalance: day == null ? lowMealBalance(meals) : null,
      // Zahlungen der Elternadresse (payments_route.dart todayPayments);
      // nur auf der Karte von heute, wie das Guthaben.
      payments: day == null
          ? todayPayments(mailStoreIn(context), m.accountId, now)
          : const [],
      // Meldung des Tages dieser Karte – auch für die Karte des nächsten
      // Schultags (Vorschlag 4, 05.11.26: nach Schulschluss zeigt KidCard
      // deren Band und dämpft deren Plan).
      reportedAbsence: reportedAbsenceFor(
        absences,
        live.plan.firstName,
        at,
        context.t,
      ),
      sickDays: day == null ? sick : const {},
      mealCancel: day == null
          ? [
              for (final d in [now, nextDay ?? nextSchoolDay(now)])
                if (sick.contains(DateTime(d.year, d.month, d.day)))
                  if (cancellableMeal(meals, d, now) case final m?)
                    (
                      day: d,
                      until: mealCancelLabel(context.t, m.cancelUntil, d),
                    ),
            ]
          : const [],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Neu gelesene Essenswochen (MealCache) erneuern die Karten.
    return ValueListenableBuilder(
      valueListenable: MealCache.instance.notifier,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    return LiveGate(
      builder: (context, active) {
        final now = DateTime.now();
        // Familienansicht (family.dart): eine Karte je Konto mit Plan. Ohne
        // FamilyScope (Tests) nur das aktive Konto.
        final family = FamilyData.of(context);
        final members = family.isEmpty
            ? [FamilyMember(accountId: -1, snapshot: active, colorIndex: 0)]
            : [
                for (final m in family)
                  if (widget.onlyAccount == null ||
                      m.accountId == widget.onlyAccount)
                    m,
              ];
        // Nächster Schultag je Konto, ohne die freien Tage seiner Schule
        // (Wunsch 06.11.26). Vorher stand am Freitag vor Ferien der
        // Ferien-Montag hier; die Karte blieb bei „Unterricht vorbei“,
        // Band und „Gemeldet“ kannten den ersten Schultag danach nicht.
        // Ohne geladenen Kalender zählen nur die gesetzlichen Feiertage
        // (holidays_hessen.dart). Grenze: nur, was der Kalender und die
        // Feiertage kennen.
        final freeOf = {
          for (final m in members)
            m.accountId: absenceFreeDays(m.snapshot, now: now),
        };
        DateTime nextOf(FamilyMember m) =>
            nextSchoolDayFree(now, freeOf[m.accountId] ?? const {});
        final shown = <(FamilyMember, ChildToday)>[
          for (final m in members)
            if (_kidOf(m, now, nextDay: nextOf(m)) case final kid?) (m, kid),
        ];
        final kids = [for (final x in shown) x.$2];
        FamilyMember memberOf(ChildToday c) =>
            shown[kids.indexOf(c).clamp(0, shown.length - 1)].$1;
        // Nach Tag zusammenführen; innerhalb eines Tages bleibt die
        // Reihenfolge je Konto (Uhrzeit) erhalten – Dart sortiert nicht
        // stabil, daher die Position als zweiter Schlüssel.
        // Mindestens bis zum nächsten Schultag (Prüfung 06.11.26): Nach
        // Herbst- oder Osterferien liegt er 16–17 Tage entfernt, die
        // Arbeit dieses Tages fehlte sonst auf der Karte bis wenige Tage
        // vorher.
        final horizon = [
          14,
          for (final (m, _) in shown) dayDiff(now, nextOf(m)) + 1,
        ].reduce(math.max);
        final merged =
            [
              for (final (i, (m, _)) in shown.indexed)
                ...withCourseExams(
                  weekItemsFromCalendar(
                    m.snapshot.calendar.content ?? const [],
                    now,
                    childIndex: i,
                    className: liveClassName(m.snapshot),
                    skipHolidays: true,
                    days: horizon,
                  ),
                  m.snapshot.courseScan,
                  now,
                  childIndex: i,
                  days: horizon,
                ),
            ].indexed.toList()..sort((a, b) {
              final d = a.$2.day.compareTo(b.$2.day);
              return d != 0 ? d : a.$1.compareTo(b.$1);
            });
        final week = [for (final x in merged) x.$2];
        // Ältester Stand der angezeigten Pläne – ehrlicher als der neueste.
        DateTime? updated;
        for (final (m, _) in shown) {
          for (final at in [
            m.snapshot.timetable.fetchedAt,
            m.snapshot.substitutions.fetchedAt,
          ]) {
            if (at != null && (updated == null || at.isBefore(updated))) {
              updated = at;
            }
          }
        }
        // Vor dem Wechsel in einen anderen Reiter das Kind der Karte wählen
        // (gemeinsame Kindwahl), damit dort gleich das richtige Kind steht.
        // Kurse je Konto einmal je Aufbau aufbereiten (CourseOpener).
        final openers = <int, CourseOpener>{};
        void select(ChildToday c) =>
            FamilyData.scopeOf(context)?.onSelect?.call(memberOf(c).accountId);
        final scope = FamilyData.scopeOf(context);
        // Alter Stand (stale_notice.dart): Hinweis oben.
        final stale = staleNotice(
          context,
          feeds: [
            for (final (m, _) in shown) ...[
              m.snapshot.timetable,
              m.snapshot.substitutions,
            ],
          ],
          now: now,
          onRetry: () {
            for (final (m, _) in shown) {
              m.snapshot.refresh();
            }
          },
        );
        final missing = substitutionsMissingNotice(
          context,
          substitutions: [
            for (final (m, _) in shown)
              if (m.snapshot.offers('vertretungsplan.php'))
                m.snapshot.substitutions,
          ],
          onRetry: () {
            for (final (m, _) in shown) {
              m.snapshot.refresh();
            }
          },
        );
        final page = TodayPage(
          notices: [
            ?demoNotice(context),
            // Neue Version (update_check.dart, Wunsch 19.11.26). Nur in der
            // Liste, wenn sie etwas zeigt: Jeder Eintrag bekommt oben
            // Abstand (TodayPage), eine leere Karte gäbe 8 px Leerraum
            // (Prüfbefund 19.11.26).
            if (!demoActive &&
                UpdateCheck.instance.offer(ErrorLog.instance.version) != null)
              const UpdateCard(),
            ?stale,
            ?missing,
            // Zustimmung zum automatischen Melden (auto_report_prompt.dart).
            if (autoReportPromptDue(
              ProviderScope.containerOf(
                context,
              ).read(sharedOverAccountSettingsProvider),
            ))
              const AutoReportPrompt(),
            for (final f in scope?.failures ?? const <FamilyFailure>[])
              LoginFailureCard(
                failure: f,
                onRetry: scope?.onRetry == null
                    ? null
                    : () => scope!.onRetry!(f.account.localId),
              ),
            for (final (m, kid) in shown)
              if (m.snapshot.classExpired &&
                  m.snapshot.classChoice == null &&
                  detectedClassName(m.snapshot).isEmpty)
                ClassPromptCard(
                  kidName: kid.firstName,
                  onEnter: m.snapshot.setClass == null
                      ? null
                      : () async {
                          final r = await showClassSheet(
                            context,
                            kidName: kid.firstName,
                            school: shortSchoolName(m.snapshot.schoolName),
                            colorIndex: m.colorIndex,
                            hasEntry: true,
                          );
                          if (r != null) m.snapshot.setClass!(r.name);
                        },
                ),
            // Elternkonto mit mehreren Kindern (Prüfung auf Massentauglichkeit
            // 03.11.26): Heute, Plan und Meldungen folgen derzeit nur dem
            // ersten Kind (mensaKid, lessons_parent.dart) – sonst still
            // falsche Daten beim zweiten. Grenze: nur ein Hinweis, die
            // getrennte Darstellung je Kind steht noch aus.
            for (final (m, kid) in shown)
              if (m.snapshot.kids.length > 1)
                HintCard(
                  icon: Icons.family_restroom_outlined,
                  title: context.t.severalKidsTitle,
                  text: context.t.severalKidsText(
                    kid.firstName,
                    m.snapshot.kids.skip(1).map((k) => k.firstName).join(', '),
                  ),
                ),
            // Offene Wahl im Wahltool (portal_extras.dart, Wunsch 20.10.26).
            for (final (m, kid) in shown)
              if (m.snapshot.electionOpen)
                HintCard(
                  icon: Icons.how_to_vote_outlined,
                  title: kid.firstName.isEmpty
                      ? context.t.electionTitlePlain
                      : context.t.electionTitle(kid.firstName),
                  text: context.t.electionText,
                  action: context.t.electionAction,
                  onAction: () => openPortalFor(context, m.snapshot.session),
                ),
          ],
          data: FamilyToday(
            now: now,
            kids: kids,
            week: week,
            updatedAt: updated,
            next: [for (final (m, _) in shown) _kidOf(m, now, day: nextOf(m))],
            nextDate: nextSchoolDay(now),
            nextDates: [for (final (m, _) in shown) nextOf(m)],
            nextNotes: [
              for (final (m, kid) in shown)
                freeNote(
                  context.t,
                  freeOf[m.accountId] ?? const {},
                  now,
                  nextOf(m),
                  skip: kid.freeLabel,
                ),
            ],
            breaks: [
              for (final (m, _) in shown)
                schoolBreakEnd(freeOf[m.accountId] ?? const {}, now, nextOf(m)),
            ],
            nextPlanKnown: [
              for (final (m, _) in shown)
                planKnownOn(nextOf(m), m.snapshot.planUnknownFrom(now)),
            ],
            planNew: [for (final (m, _) in shown) m.snapshot.planNewSince(now)],
          ),
          onOpenDay: widget.onOpenDay == null
              ? null
              : (c, day) {
                  select(c);
                  widget.onOpenDay!(day);
                },
          onReportAbsence: kids.any((k) => k.canReportAbsence)
              ? (c) {
                  final m = memberOf(c);
                  // Nach Schulschluss meint „Krank melden“ fast immer den
                  // nächsten Schultag (Vorschlag 4, 05.11.26) – vorbelegt,
                  // das Formular hält ihn im erlaubten Bereich (_clampToForm).
                  // „Ohne Unterricht“ nur am Wochenende oder an freien Tagen
                  // (Prüfung 06.11.26): An einem Schultag ohne geladene
                  // oder mit ganz ausgefallenen Stunden hieß es um 7:15
                  // sonst „morgen“ – wer nicht aufs Datum schaut, meldet
                  // den falschen Tag.
                  final phase = dayStatus(c.lessons, now).phase;
                  final over =
                      phase == DayPhase.over ||
                      (phase == DayPhase.noLessons &&
                          (now.weekday > 5 || c.freeLabel != null));
                  pushFullScreen<void>(
                    context,
                    (_) => m.scope(
                      AbsencePage(
                        suggestDay: over
                            ? nextSchoolDayFree(
                                now,
                                absenceFreeDays(m.snapshot, now: now),
                              )
                            : null,
                      ),
                    ),
                  );
                }
              : null,
          onOrderMeal: kids.any((k) => k.mensaUrl != null)
              ? (c) {
                  final s = memberOf(c).snapshot;
                  openMensa(
                    context,
                    s,
                    s.mensaKid,
                    name: kids.length > 1 || s.kids.length > 1
                        ? c.firstName
                        : null,
                    colorIndex: c.colorIndex,
                  );
                }
              : null,
          // „Essen abbestellen“ an einem Krankheitstag: dieselbe Seite, gleich
          // mit der Rückfrage für den Tag (MealWeekPage.cancelDay).
          onCancelMeal: kids.any((k) => k.mensaUrl != null)
              ? (c, day) {
                  final s = memberOf(c).snapshot;
                  openMensa(
                    context,
                    s,
                    s.mensaKid,
                    name: kids.length > 1 || s.kids.length > 1
                        ? c.firstName
                        : null,
                    colorIndex: c.colorIndex,
                    cancelDay: day,
                  );
                }
              : null,
          // Wie im Kalender (live_plan_page, onEditTimes); die Karte baut
          // danach mit den Zeiten neu (livePlanOf, lessonTimes).
          onEnterTimes: (c) async {
            final s = memberOf(c).snapshot;
            final save = s.setLessonTimes;
            if (save == null) return;
            final r = await askLessonTimes(context, s.lessonTimes, count: 10);
            if (r != null) save(r.times);
          },
          onOpenCalendar: widget.onOpenCalendar,
          onOpenPayments: (_) => openPayments(context, members),
          onOpenHomework: widget.onOpenHomework == null
              ? null
              : (c) {
                  select(c);
                  widget.onOpenHomework!();
                },
          onOpenExams: widget.onOpenExams == null
              ? null
              : (c) {
                  select(c);
                  widget.onOpenExams!();
                },
          // Fach-Hinweis oder Arbeit: Kursseite des Fachs (Wunsch 11.12.26,
          // live_courses_page.dart CourseOpener); null = kein Kurs.
          courseFor: (c, subject, {courseId}) {
            final m = memberOf(c);
            final open = (openers[m.accountId] ??= CourseOpener(
              context,
              m.snapshot,
              member: m,
            )).open(subject: subject, courseId: courseId);
            if (open == null) return null;
            return () {
              select(c);
              open();
            };
          },
          onOpenMessages: widget.onOpenMessages == null
              ? null
              : (c) {
                  select(c);
                  widget.onOpenMessages!();
                },
          onRefresh: () async {
            await Future.wait([for (final m in members) m.snapshot.refresh()]);
          },
        );
        // Sammel-Benachrichtigung mit dem Stand der offenen App abgleichen
        // (summary.dart). Nur Geladenes (Prüfung 27.10.26: sonst leerte ein
        // App-Start die Zeilen, und der nächste Hintergrundlauf meldete sie
        // mit Ton als neu). Name nach summaryName (mehrere Konten oder
        // Elternkonto) – dieselbe Regel wie im Hintergrund.
        final shared = MealCache.instance.settings;
        if (shared != null && !demoActive) {
          final t = context.t;
          // Bewusst ohne Ferien wie der Hintergrund (notify_task.dart `next:`):
          // Sonst meldeten App und Lauf verschiedene Tage, mit Ton im
          // Wechsel. Feiertage zählen beide (nextSchoolDayLegal). Grenze:
          // Vor einem Ferien- oder Studientag-Montag zeigt die Karte eine
          // Änderung vom Dienstag, die Benachrichtigung nicht.
          final next = nextSchoolDayLegal(now);
          final sources = <String, List<SummaryItem>>{};
          for (final (m, kid) in shown) {
            if (m.accountId < 0) continue;
            final s = m.snapshot;
            final name = summaryName(
              kid.firstName,
              multiAccount: family.length > 1,
              parent: s.session.accountTypeOrNull == AccountType.parent,
            );
            // Krank gemeldete Tage: keine Ausfälle/Vertretungen und kein
            // „Essen bestellen“ – wie der Hintergrund (absence_days.dart,
            // Wunsch 05.11.26). Liste noch nicht geladen (Start,
            // Kontowechsel): Plan und Essen dieses Kontos noch nicht
            // abgleichen – „nur Geladenes“ wie oben. Ursache (Prüfung
            // 05.11.26): Sonst kämen die Zeilen der Krankheitstage kurz
            // zurück, nach dem Wegwischen sogar als neue Meldung.
            // Abruf gescheitert: gemerkte Tage je Kind (storedSickDays,
            // Prüfung 06.11.26). Ohne bekannten Vornamen (Ersatz „Dein
            // Kind“, Unterricht nicht geladen) gleicht die App nicht ab –
            // sonst kämen Zeilen zurück, die der Hintergrund über
            // storedKidName herausnimmt (Prüfung 06.11.26).
            final stored = s.storedSickDays;
            final absKnown =
                !s.offers('abwesenheitsmeldung.php') ||
                (s.absences != null && s.firstName.trim().isNotEmpty) ||
                stored != null;
            bool sick(DateTime d, String pupil, String name) =>
                s.absences != null
                ? absenceSickOn(s.absences!, name, d)
                : stored?[pupil]?.contains(DateTime(d.year, d.month, d.day)) ??
                      false;
            // Ohne geladene Kinder die Tage des Plan-Kindes wie im Hintergrund
            // (absencePlanKidKey, notify_task.dart).
            final planPupil = s.kids.firstOrNull?.pupilId ?? absencePlanKidKey;
            if (s.substitutions.content != null && absKnown) {
              sources['${m.accountId}/plan'] = changeSummaryItems(
                scope: '${m.accountId}',
                name: name,
                changes: [
                  for (final c in kid.changes)
                    if (!sick(c.day, planPupil, kid.firstName)) c,
                ],
                now: now,
                next: next,
                t: t,
                endOf: {
                  for (final l in kid.lessons)
                    l.slot: hasTime(l) ? minutesOf(l.end).minutes : 24 * 60,
                },
              );
            }
            if (s.mensaUrl != null && absKnown) {
              final owner = s.mensaOwner(s.mensaKid);
              // Name des Essens-Kindes (mensaKid), nicht des Plan-Kindes.
              final mealName = shortFirstName(
                s.kids
                        .where((k) => k.pupilId == s.mensaKid)
                        .firstOrNull
                        ?.firstName ??
                    kid.firstName,
              );
              sources['${m.accountId}/meals'] = mealSummaryItems(
                name: name,
                owner: owner,
                days: [
                  for (final d in mealReminderDays(
                    MealCache.instance.ofSite(owner, s.mensaUrl),
                    now,
                    weekdays: mealRemindDays(shared, owner),
                  ))
                    if (!sick(d, s.mensaKid, mealName)) d,
                ],
                t: t,
              );
            }
            if (s.conversations.content != null && liveUnreadMessages(s) == 0) {
              sources['${m.accountId}/messages'] = const [];
            }
          }
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => syncSummaryFromApp(shared, t, sources),
          );
        }
        // Essen im Hintergrund lesen (meal_refresh.dart).
        return MealRefresh(
          targets: [
            for (final (m, _) in shown)
              if (m.snapshot.mensaUrl case final url?)
                (owner: m.snapshot.mensaOwner(m.snapshot.mensaKid), url: url),
          ],
          now: now,
          child: page,
        );
      },
    );
  }
}
