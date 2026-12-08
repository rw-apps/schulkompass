import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import 'package:lanis/applets/substitutions/background.dart';
import 'package:lanis/background_service.dart';
import 'package:lanis/utils/applet_settings.dart';
import 'package:lanis/utils/logger.dart';

import '../absence/absence_days.dart';
import '../absence/absence_form.dart' show AbsenceEntry;
import '../absence/absence_parser.dart'
    show forkAbsenceApplet, loadAbsenceEntries;
import '../courses_scan.dart';
import '../kid_name.dart';
import '../exams.dart';
import '../l10n/l10n.dart';
import '../lessons_parent.dart';
import '../parent_support.dart';
import '../ui/language.dart' show languageKey;
import '../ui/live/live_data.dart';
import '../ui/courses/courses_model.dart';
import '../ui/plan/plan_from_lanis.dart' show subjectFullName;
import '../ui/plan/plan_model.dart';
import '../class_choice.dart';
import '../data_storage.dart';
import '../portal_extras.dart';
import '../substitution_history.dart';
import '../ui/today/today_from_lanis.dart'
    show classFromCourses, freeDaysAhead, freeDaysFrom, weekItemsFromCalendar;
import '../mensa.dart' show MensaAddresses;
import '../mensa_store.dart';
import '../ui/today/kid_hints.dart' show nextSchoolDayLegal;
import '../ui/today/today_from_lanis.dart' show applySubstitutions;
import '../ui/today/today_model.dart'
    show ChangeItem, DayLesson, hasTime, minutesOf;
import '../widget/home_widget_data.dart' show widgetDays, widgetFreeDays;
import '../widget/home_widget_sync.dart' show updateHomeWidgetInBackground;
import '../widget/widget_absence.dart';
import '../widget/launch_target.dart';
import '../mail/mail_graph.dart' show MailGraph;
import '../mail/mail_notify.dart';
import '../mail/mail_store.dart' show MailStore;
import '../mail/mail_access.dart' show mailPublic;
import '../mail/school_status.dart';
import 'notices.dart';
import 'notify_keys.dart';
import 'summary.dart';

/// Schlüssel der schon gemeldeten Einträge (je Konto).
const sentNoticesSetting = 'fork-notify/sent';

/// Hintergrundaufgabe für vertretungsplan.php (ersetzt die Lanis-Aufgabe).
///
/// Ursache (Konzept 17.10.26): Lanis meldete bei jeder Änderung ALLE Zeilen
/// des Vertretungsplans der Klasse, auch die der anderen Gruppen und ohne
/// Bezug zur eigenen Stunde. Jetzt: nur, was die Stunden des Kindes betrifft
/// (gleiche Zuordnung wie „Heute“, applySubstitutions), als Zeilen der
/// Sammelmeldung für heute und den nächsten Schultag (summary.dart), dazu
/// große Termine am Vorabend (buildNotices); Zeitfenster aus den
/// Einstellungen (notifyWindowAt in callbackDispatcher, background_service.dart).
///
/// Grenze: Ohne Stundenplan im Portal (z. B. Lehrkräfte) läuft die
/// bisherige Lanis-Aufgabe weiter. Android lässt die App nur etwa alle 15
/// bis 60 Minuten nachsehen (Einstellung „Benachrichtigungen“), die Meldung
/// kann also so viel später kommen.
Future<void> forkSubstitutionsTask(
  ProviderContainer container,
  AccountType accountType,
  BackgroundTaskToolkit tools,
) async {
  // Nichts darf aus dieser Aufgabe herausfallen (Prüfbefund 17.10.26): Ein
  // Fehler verlöre sonst die Meldungen dieses Kontos. Die Schleife über die
  // Konten schützt inzwischen zusätzlich jedes Konto einzeln
  // (callbackDispatcher, background_service.dart).
  try {
    await _run(container, accountType, tools);
  } catch (e, st) {
    backgroundLogger.w('Fork-Benachrichtigung übersprungen: $e');
    backgroundLogger.e(e, stackTrace: st);
  }
}

Future<void> _run(
  ProviderContainer container,
  AccountType accountType,
  BackgroundTaskToolkit tools,
) async {
  final session = container.read(sessionProvider).asData?.value;
  if (session == null) return;
  bool offers(AppletMeta a) =>
      forkSupportsApplet(a, accountType, session.travelMenu);
  final timetableMeta = Applets.byPhpUrl('stundenplan.php');
  if (!offers(timetableMeta)) {
    // Ohne Stundenplan meldet die Lanis-Aufgabe Vertretungen einzeln – nur,
    // wenn deren Schalter an ist. Seit 9429 läuft diese Aufgabe auch für
    // „Große Termine“ allein (notify_keys.dart); dann sonst Vertretungen
    // trotz Schalter „aus“ (Prüfung 27.10.26).
    if (tools.settings.getBool('notification-vertretungsplan.php') ?? true) {
      await substitutionsBackgroundTask(container, accountType, tools);
    }
    return;
  }
  final now = DateTime.now();

  // Ein Fehler hier soll nur diesen Teil treffen, nicht die übrigen
  // Meldungen des Kontos (Prüfbefund 17.10.26).
  final TimeTable tt;
  final SubstitutionPlan subs;
  try {
    tt = await container.read(timetableParserProvider).getHome();
    subs = await container.read(substitutionsParserProvider).getHome();
  } catch (e, st) {
    backgroundLogger.w('Fork-Benachrichtigung übersprungen: $e');
    backgroundLogger.e(e, stackTrace: st);
    return;
  }
  Lessons lessons = const [];
  try {
    if (offers(Applets.byPhpUrl('meinunterricht.php'))) {
      lessons = await container.read(lessonsStudentParserProvider).getHome();
    }
  } catch (_) {
    // Ohne Namen geht es auch (Kürzel statt Namen).
  }
  final parser = container.read(lessonsStudentParserProvider);
  final kids = parser is LessonsParentAwareParser
      ? parser.lastKids
      : const <ChildLessons>[];
  // Ohne Namen: Schülerkonto „Heute in der Schule“, Elternkonto ohne
  // geladene Kinder (Unterricht fehlgeschlagen) „bei deinem Kind“
  // (buildNotices, parent).
  // Nur der erste Vorname, wie in der App (kid_name.dart). Ohne geladene
  // Kinder (Schülerkonto, Unterricht fehlgeschlagen) der gemerkte Name –
  // beim Schülerkonto nur, wenn mehrere Konten auf dem Gerät sind; allein
  // auf dem eigenen Handy bleibt „Heute in der Schule“.
  final loadedName = kids.isNotEmpty
      ? shortFirstName(kids.first.firstName)
      : '';
  rememberKidName(tools.settings, loadedName);
  if (kids.isNotEmpty) rememberMealKid(tools.settings, kids.first.pupilId);
  final firstName = loadedName.isNotEmpty
      ? loadedName
      : (accountType == AccountType.parent || tools.multiAccount)
      ? storedKidName(tools.settings)
      : '';
  // Sprache wie in der App (Einstellungen → Darstellung → Sprache); im
  // Hintergrund gibt es keinen Widget-Baum, daher direkt aus der Einstellung.
  String? chosen;
  try {
    chosen = container
        .read(sharedOverAccountSettingsProvider)
        .getString(languageKey);
  } catch (_) {}
  final t = forkL10nFor(
    resolveLanguage(chosen, PlatformDispatcher.instance.locale.languageCode),
  );

  // Kalender: am Vorabend für die großen Termine (buildNotices), sonst nur,
  // wenn es Änderungen gibt – für die schulfreien Tage (freeDaysFrom), wie
  // in der App. Ursache (Prüfung 27.10.26): Ohne freie Tage kam eine
  // Änderung am freien Tag in die Sammelmeldung, die offene App nahm sie
  // heraus, der nächste Lauf meldete sie mit Ton erneut. Grenze: Ohne
  // Kalender (Fehler, nicht angeboten) bleiben die Änderungen an Ferien-
  // und Studientagen; die an gesetzlichen Feiertagen fallen immer heraus
  // (freeDaysFrom, holidays_hessen.dart).
  List<CalendarEvent>? events;
  Future<List<CalendarEvent>> loadEvents() async {
    if (events != null) return events!;
    var out = const <CalendarEvent>[];
    try {
      if (offers(Applets.byPhpUrl('kalender.php'))) {
        out = await container
            .read(calendarParserProvider)
            .getCalendar(
              startDate: now,
              endDate: now.add(const Duration(days: freeDaysAhead)),
            );
      }
    } catch (_) {
      // Ohne Kalender bleiben die Vertretungen.
    }
    return events = out;
  }

  if (now.hour >= eveningHour) await loadEvents();

  final s = tools.settings;
  final userChoice = settingStrings(
    resolveStoredAppletSetting(
      s,
      'stundenplan.php/$groupChoiceSetting',
      const <String, dynamic>{},
    ),
  );
  final ownNames = settingStrings(
    resolveStoredAppletSetting(
      s,
      'stundenplan.php/$teacherNamesSetting',
      const <String, dynamic>{},
    ),
  );
  final (:plan, :auto) = livePlan(
    tt: tt,
    lessons: lessons,
    firstName: firstName,
    lessonTimes: effectiveLessonTimes(s, '${session.account.schoolID}').times,
  );
  final courses = [for (final l in lessons) l.name];
  final className = storedClass(s)?.name ?? classFromCourses(courses);

  // Dieselbe Quelle wie Heute und Kalender (substitution_history.dart):
  // gelieferte Tage, dazu der gespeicherte heutige Tag, falls das Portal ihn
  // nicht mehr liefert. Ursache (Prüfung 27.10.26): Nahm das Portal den
  // Tag nachmittags heraus, fiel die Änderung hier aus der Sammelmeldung.
  // Gelieferte Tage kommen in die Ablage, wie in der App
  // (LiveData._recordSubstitutions). Grenze: Schreibt die offene App
  // gleichzeitig, gilt der letzte Stand.
  var history = SubstitutionHistory.decode(
    s.getString(substitutionHistorySetting),
  );
  final recorded = history.record(subs.days, now);
  if (recorded.encode() != history.encode()) {
    history = recorded;
    s.setString(substitutionHistorySetting, history.encode());
  }
  final subDays = history.fromToday(subs.days, now);

  // Krankmeldungen (Elternkonto mit Modul): für die Sammelmeldung (keine
  // Ausfälle/Vertretungen/Essens-Erinnerungen an Krankheitstagen,
  // absence_days.dart; Wunsch 05.11.26) und das Widget (weiter unten). Ein
  // Abruf je Lauf. Ohne Vornamen trifft keine Meldung zu (absenceIsFor) –
  // dann gilt die Liste als nicht gelesen, sonst löschte ein frischer
  // Stempel die Meldungen der Widget-Datei (Prüfung 05.11.26). Zeit vor dem
  // Abruf wie in live_data.dart _loadExtras. Grenze: Schlägt er fehl, gelten
  // die zuletzt gemerkten Krankheitstage (readSickDays).
  var entries = const <AbsenceEntry>[];
  DateTime? absStand;
  if (accountType == AccountType.parent &&
      firstName.trim().isNotEmpty &&
      offers(forkAbsenceApplet)) {
    final at = DateTime.now();
    try {
      entries = await loadAbsenceEntries(session);
      absStand = at;
      // Je Kind gemerkt (für die Essens-Zeilen in showForkSummary); ohne
      // geladene Kinder (Unterricht fehlgeschlagen) bleibt die alte Ablage.
      if (kids.isNotEmpty) {
        storeSickDays(s, absenceSickDaysByKid(entries, kids, now));
      }
    } catch (e) {
      backgroundLogger.w('Krankmeldungen übersprungen: ${e.runtimeType}');
    }
  }
  // Tage des Kindes, dessen Plan dieses Konto zeigt (plan.firstName =
  // kids.first): frisch gelesen nach Name, sonst die gemerkten.
  final sickDays = absStand != null
      ? absenceSickDays(entries, firstName, now).toSet()
      : readSickDays(s, now)[kids.isEmpty
                ? absencePlanKidKey
                : kids.first.pupilId] ??
            const <DateTime>{};
  bool sick(DateTime d) => sickDays.contains(DateTime(d.year, d.month, d.day));

  // Sammel-Benachrichtigung (summary.dart, Wunsch 27.10.26): Ausfälle und
  // Vertretungen von heute und dem nächsten Schultag als aktueller Stand
  // dieses Kontos. Die Einzelmeldungen zu Änderungen entfallen dafür
  // (buildNotices meldet nur noch große Termine am Vorabend). Essen:
  // showForkSummary (je Konto, unabhängig vom Vertretungsplan).
  try {
    final shared = container.read(sharedOverAccountSettingsProvider);
    ({List<ChangeItem> changes, List<DayLesson> today}) apply(
      List<CalendarEvent> cal,
    ) => applySubstitutions(
      plan: plan.withTeacherNames(ownNames),
      choice: effectiveChoice(auto, userChoice),
      days: subDays,
      now: now,
      t: t,
      subjectName: (c) => subjectFullName(c, courses),
      free: freeDaysFrom(cal, now, className: className, days: freeDaysAhead),
      className: className,
    );
    var r = apply(events ?? const []);
    if (r.changes.isNotEmpty && events == null) {
      r = apply(await loadEvents());
    }
    // Läuft die Aufgabe nur für die großen Termine (notify_keys.dart),
    // bleiben Ausfälle und Vertretungen aus der Sammelmeldung.
    final subsOn = s.getBool('notification-vertretungsplan.php') ?? true;
    putSummaryItems(
      shared,
      '${tools.accountId}/plan',
      !subsOn
          ? const []
          : changeSummaryItems(
              scope: '${tools.accountId}',
              name: summaryName(
                firstName,
                multiAccount: tools.multiAccount,
                parent: accountType == AccountType.parent,
              ),
              // Krank gemeldet: Ausfälle und Vertretungen betreffen das
              // Kind an dem Tag nicht (Wunsch 05.11.26).
              changes: [
                for (final c in r.changes)
                  if (!sick(c.day)) c,
              ],
              now: now,
              next: nextSchoolDayLegal(now),
              t: t,
              endOf: {
                for (final l in r.today)
                  l.slot: hasTime(l) ? minutesOf(l.end).minutes : 24 * 60,
              },
            ),
    );
  } catch (e) {
    backgroundLogger.w('Sammelmeldung übersprungen: ${e.runtimeType}');
  }

  // Startbildschirm-Widget (lib/fork/widget, Abnahme 28.10.26) mit dem eben
  // geladenen Vertretungsplan – dieselben Eingaben wie die Sammelmeldung,
  // nur der Eintrag dieses Kontos, die Geschwister bleiben (Entwurf 5,
  // updateHomeWidgetInBackground → mergeWidgetKid). Eigenes try: Ein Fehler
  // hier darf weder Meldungen noch die folgenden Abrufe dieses Kontos
  // verhindern. Grenze: Der Lauf kommt nur bei eingeschalteten
  // Benachrichtigungen und im Zeitfenster (background_service.dart); sonst
  // erneuert nur die offene App das Widget.
  try {
    // Krank gemeldet und Kalender noch nicht geladen: jetzt laden (Prüfung
    // 06.11.26). Ursache: Ohne freie Tage endet „krank bis …“ vor einem
    // Studientag (widget_absence.dart _nextSchoolDay), und weil die Liste
    // des Laufs neuer ist, überschrieb sie den richtigen Text der App bei
    // jedem Lauf. Grenze: eine Anfrage mehr, nur an Krankheitstagen.
    if (events == null && sickDays.isNotEmpty) await loadEvents();
    final planned = widgetDays(
      plan: plan.withTeacherNames(ownNames),
      choice: effectiveChoice(auto, userChoice),
      days: subDays,
      now: now,
      t: t,
      free: widgetFreeDays(events ?? const [], now, className: className),
      className: className,
    );
    // Gemeldete Abwesenheit (widget_absence.dart, Abnahme 05.11.26): die
    // oben gelesene Liste. Ursache: Ohne sie schriebe der Lauf die Tage ohne
    // Krankmeldung über die der App (mergeWidgetKid ersetzt `days`). Schlug
    // der Abruf fehl, bleiben die Meldungen der Datei (absStand null →
    // mergeWidgetKid übernimmt sie).
    await updateHomeWidgetInBackground(
      account: s,
      accountId: tools.accountId,
      t: t,
      days: widgetDaysWithAbsences(
        planned,
        entries: entries,
        firstName: plan.firstName,
        t: t,
      ),
      now: now,
      absStand: absStand,
    );
  } catch (e) {
    backgroundLogger.w('Widget übersprungen: ${e.runtimeType}');
  }

  final sent = [
    for (final k in s.getJsonList(sentNoticesSetting) ?? const []) '$k',
  ];
  // Große Termine am Vorabend: eigener Schalter (notify_keys.dart).
  final notices = !notifyEventsOn(s)
      ? const <Notice>[]
      : buildNotices(
          events: events ?? const [],
          now: now,
          t: t,
          name: firstName,
          parent: accountType == AccountType.parent,
          // Eigener Eintrag (class_choice.dart), sonst nur aus den Kursnamen: Die
          // Anmeldung im Hintergrund lädt keine Benutzerdaten
          // (authenticate(withoutData: true), background_service).
          className: className,
          sent: sent.toSet(),
        );
  var remembered = sent;
  for (final n in notices) {
    await tools.sendMessage(
      title: n.title,
      message: n.lines.join('\n'),
      id: n.id,
      importance: Importance.high,
      // Vorabend: Arbeiten, freie Tage, Termine – alle aus dem Kalender.
      target: WidgetTarget.calendar,
    );
    remembered = rememberKeys(remembered, n.keys);
  }
  if (notices.isNotEmpty) s.setJsonList(sentNoticesSetting, remembered);

  // Weniger Dringendes in den zweiten Durchgang (callbackDispatcher,
  // Entscheidung 04.12.26): erst Sammelmeldung, dann das hier.
  await tools.later(() async {
    if (offersStorage(session.travelMenu)) {
      await _storageNews(
        session: session,
        s: s,
        firstName: firstName,
        t: t,
        tools: tools,
        now: now,
      );
    }

    if (offersModule(session.travelMenu, electionModule)) {
      await _electionNews(
        session: session,
        s: s,
        firstName: firstName,
        t: t,
        tools: tools,
        now: now,
      );
    }

    if (offers(Applets.byPhpUrl('meinunterricht.php')) && lessons.isNotEmpty) {
      await _courseNews(
        container: container,
        s: s,
        items: courseItemsFrom(lessons, ownNames: ownNames, plan: plan),
        firstName: firstName,
        t: t,
        tools: tools,
        now: now,
        withCalendar: offers(Applets.byPhpUrl('kalender.php')),
        className: className,
      );
    }
  });
}

/// Ab dieser Stunde sieht der Hintergrund einmal täglich in die Kursmappen.
/// Ursache: Lehrkräfte tragen Noten und Arbeitstermine meist nach dem
/// Unterricht ein; ein Abruf am Morgen fände den Vortag, der Hinweis käme
/// einen Tag zu spät.
const courseScanHour = 15;

/// Fester Versatz je Konto und Gerät (0–239 Minuten) auf [courseScanHour].
///
/// Ursache (Prüfung auf Massentauglichkeit 03.11.26): Alle Geräte sahen ab
/// 15:00 in alle Kursmappen (etwa 15 Seiten je Konto) – bei vielen Nutzern
/// eine Lastspitze am Nachmittag. Jetzt verteilt zwischen 15 und 19 Uhr,
/// je Konto einmal zufällig gewählt und gemerkt. Grenze: Der Hintergrund
/// läuft nur etwa stündlich; der Abruf kommt beim ersten Lauf nach dem
/// Versatz.
int courseScanOffset(TypedSettings s, [math.Random? random]) {
  const key = 'fork-notify/scan-offset';
  final old = s.getInt(key);
  if (old != null && old >= 0 && old < 240) return old;
  final v = (random ?? math.Random()).nextInt(240);
  s.setInt(key, v);
  return v;
}

/// Kennung der Meldung „Neu im Unterricht“ (notices.dart nutzt 2, 1 war
/// die frühere Tagesmeldung; sendMessage verlangt 0–10000).
const courseNewsId = 3;

/// Kennung der Meldung „Wahl offen“.
const electionNewsId = 5;

/// Eine neu geöffnete Wahl im Wahltool melden (portal_extras.dart, Wunsch
/// 20.10.26) – höchstens alle [electionCheckEvery], einmal je Wahl.
///
/// Ursache für das Merken des Stands: Eine Wahl läuft oft Tage; gemeldet
/// wird nur der Wechsel von „keine“ zu „offen“. Grenze: Folgen zwei Wahlen
/// ohne Pause aufeinander, meldet die App nur die erste.
Future<void> _electionNews({
  required LanisSession session,
  required TypedSettings s,
  required String firstName,
  required ForkL10n t,
  required BackgroundTaskToolkit tools,
  required DateTime now,
}) async {
  final last = DateTime.tryParse(s.getString(electionCheckedSetting) ?? '');
  if (last != null && now.difference(last) < electionCheckEvery) return;
  final bool open;
  try {
    open = await loadElectionOpen(session);
  } catch (e) {
    backgroundLogger.w('Wahltool übersprungen: ${e.runtimeType}');
    return;
  }
  s.setString(electionCheckedSetting, now.toIso8601String());
  final before = s.getBool(electionOpenSetting) ?? false;
  s.setBool(electionOpenSetting, open);
  if (!open || before) return;
  await tools.sendMessage(
    title: firstName.isEmpty
        ? t.electionTitlePlain
        : t.electionTitle(firstName),
    message: t.electionText,
    id: electionNewsId,
    importance: Importance.defaultImportance,
    // Antippen: gleich das Wahltool (preview_shell.dart, Wunsch 08.12.26).
    target: WidgetTarget.election,
  );
}

/// Kennung der Meldung „Neue Datei der Schule“.
const storageNewsId = 4;

/// Neue Dateien im Dateispeicher melden (data_storage.dart, Wunsch
/// 20.10.26) – höchstens alle [storageCheckEvery].
///
/// Ursache für das Merken der Kennungen: Der Kasten „Neue Dateien“ zeigt
/// eine Datei, bis sie heruntergeladen ist; ohne Merken käme dieselbe
/// Meldung bei jedem Lauf. Beim ersten Lauf wird nur gemerkt
/// (unseenFiles). Grenze: Dateien, die nur in Unterordnern liegen und nicht
/// im Kasten erscheinen, meldet die App nicht.
Future<void> _storageNews({
  required LanisSession session,
  required TypedSettings s,
  required String firstName,
  required ForkL10n t,
  required BackgroundTaskToolkit tools,
  required DateTime now,
}) async {
  final last = DateTime.tryParse(s.getString(storageCheckedSetting) ?? '');
  if (last != null && now.difference(last) < storageCheckEvery) return;
  final StorageView home;
  try {
    home = await loadStorage(session, 0);
  } catch (e) {
    backgroundLogger.w('Dateispeicher übersprungen: ${e.runtimeType}');
    return;
  }
  s.setString(storageCheckedSetting, now.toIso8601String());
  final raw = s.getString(storageSeenSetting);
  final seen = raw == null ? null : decodeSeen(raw);
  final fresh = unseenFiles(home, seen);
  s.setString(
    storageSeenSetting,
    encodeSeen({...?seen, for (final f in home.newFiles) f.id}),
  );
  if (fresh.isEmpty) return;
  await tools.sendMessage(
    title: firstName.isEmpty
        ? t.storageNoticeTitle
        : t.storageNoticeTitleFor(firstName),
    message: [for (final f in fresh) f.name].join('\n'),
    id: storageNewsId,
    importance: Importance.defaultImportance,
    target: WidgetTarget.storage,
  );
}

/// Neue Noten und Arbeitstermine melden – höchstens einmal am Tag.
///
/// Lädt jede Kursseite des laufenden Halbjahrs (nacheinander, wie
/// GradesView) und vergleicht mit der gespeicherten Auswertung
/// (courses_scan.dart, newsSince). Die Meldung nennt nur das Fach, nie die
/// Note. Ursache: Hinweise stehen auch auf dem Sperrbildschirm. Grenze: rund
/// 15 Abrufe je Konto und Tag; schlagen alle fehl, versucht es der nächste
/// Lauf erneut, schlagen einzelne fehl, behalten diese Kurse ihren alten
/// Stand (scanFrom).
Future<void> _courseNews({
  required ProviderContainer container,
  required TypedSettings s,
  required List<CourseItem> items,
  required String firstName,
  required ForkL10n t,
  required BackgroundTaskToolkit tools,
  required DateTime now,
  bool withCalendar = false,
  String className = '',
}) async {
  final old = storedCourseScan(s);
  final today = DateTime(now.year, now.month, now.day);
  if (now.hour * 60 + now.minute < courseScanHour * 60 + courseScanOffset(s)) {
    return;
  }
  if (old != null && !old.day.isBefore(today)) return;
  final parser = container.read(lessonsStudentParserProvider);
  final pages = <String, DetailedLesson>{};
  for (final c in items) {
    // Frist des zweiten Durchgangs (background_service.dart _extrasUntil):
    // lieber abbrechen und beim nächsten Lauf ganz neu als eine halbe
    // Übersicht speichern (fehlende Seiten sähen wie Änderungen aus).
    if (tools.pastDeadline) return;
    try {
      pages[c.id] = await parser.getDetailedCourseView(
        courseUrl(c.id, firstHalf: false),
        force: true,
      );
    } catch (e) {
      backgroundLogger.w('Kursseite übersprungen: ${e.runtimeType}');
    }
  }
  if (pages.isEmpty) return;
  final fresh = scanFrom(items, pages, now, old: old);
  final news = newsSince(old, fresh, {for (final c in items) c.id: c.title});
  storeCourseScan(s, fresh);

  // Arbeiten, die nur im Schulkalender stehen (exams.dart, gemeinsame
  // Regel). Ursache (Prüfung 20.10.26): Gemeldet wurden bisher nur
  // Kursmappen-Arbeiten. Gemerkt wird, was schon gemeldet ist; der erste
  // Lauf merkt nur (sonst käme jede vorhandene Arbeit als „neu“). Eine schon
  // gemeldete Kalender-Arbeit, die später in der Kursmappe auftaucht, gilt
  // dort nicht noch einmal als neu.
  var calendarExams = const <UpcomingExam>[];
  if (withCalendar) {
    try {
      final events = await container
          .read(calendarParserProvider)
          .getCalendar(startDate: now, endDate: halfYearEnd(now));
      calendarExams = upcomingExamsOf(
        scan: fresh.upcoming(now),
        calendar: weekItemsFromCalendar(
          events,
          now,
          className: className,
          days: daysUntil(now, halfYearEnd(now)),
        ),
        now: now,
        until: halfYearEnd(now),
      ).where((e) => e.fromCalendar).toList();
    } catch (e) {
      backgroundLogger.w('Kalender für Arbeiten: ${e.runtimeType}');
    }
  }
  final known = s.getJsonList(calendarExamsSeenSetting);
  final ex = examNews(
    scanNews: news.exams,
    calendarOnly: calendarExams,
    known: known == null ? null : [for (final k in known) '$k'],
    now: now,
  );
  if (withCalendar) s.setJsonList(calendarExamsSeenSetting, ex.remember);
  final lines = [
    for (final subject in news.marks) t.noticeNewMark(subject),
    for (final e in ex.scan)
      t.noticeNewExam(e.subject, e.kind, formatDate(t, t.dateShort, e.day)),
    for (final e in ex.calendar)
      t.noticeNewExam(e.subject, e.kind, formatDate(t, t.dateShort, e.day)),
  ];
  if (lines.isEmpty) return;
  await tools.sendMessage(
    title: firstName.isEmpty
        ? t.courseNewsTitle
        : t.courseNewsTitleFor(firstName),
    message: lines.join('\n'),
    id: courseNewsId,
    importance: Importance.defaultImportance,
    // Neue Noten und Arbeiten: „Arbeiten & Noten“ (Wunsch 06.11.26).
    target: WidgetTarget.exams,
  );
}

/// Gemeldete Kalender-Arbeiten (Schlüssel [calendarExamKey]), je Konto.
const calendarExamsSeenSetting = 'fork-notify/calendar-exams';

/// „2026-11-02|Physik“ – Tag und Fach; die Art zählt nicht (sie ändert sich
/// eher als das Fach, etwa „Test“ → „Lernkontrolle“).
String calendarExamKey(UpcomingExam e) =>
    '${e.day.year.toString().padLeft(4, '0')}-'
    '${e.day.month.toString().padLeft(2, '0')}-'
    '${e.day.day.toString().padLeft(2, '0')}|${e.subject}';

/// Welche Arbeiten melden? [scanNews]: neu in der Kursmappe (newsSince);
/// [calendarOnly]: Kalender-Arbeiten ohne Kursmappen-Eintrag; [known]:
/// schon gemeldete Kalender-Arbeiten (null = erster Lauf, nur merken).
/// Kursmappen-Arbeiten, die schon als Kalender-Arbeit gemeldet wurden,
/// entfallen. [remember]: neuer Merkzettel ohne vergangene Tage.
({List<ScanExam> scan, List<UpcomingExam> calendar, List<String> remember})
examNews({
  required List<ScanExam> scanNews,
  required List<UpcomingExam> calendarOnly,
  required List<String>? known,
  required DateTime now,
}) {
  final seen = {...?known};
  final announced = [
    for (final k in seen)
      UpcomingExam(day: _keyDay(k), subject: _keySubject(k), kind: ''),
  ];
  final today = DateTime(now.year, now.month, now.day);
  return (
    scan: [
      for (final e in scanNews)
        if (!announced.any((c) => sameExam(e, c))) e,
    ],
    calendar: known == null
        ? const []
        : [
            for (final e in calendarOnly)
              if (!seen.contains(calendarExamKey(e))) e,
          ],
    remember: [
      for (final k in {...seen, ...calendarOnly.map(calendarExamKey)})
        if (!_keyDay(k).isBefore(today)) k,
    ],
  );
}

DateTime _keyDay(String k) =>
    DateTime.tryParse(k.split('|').first) ?? DateTime(2000);

String _keySubject(String k) {
  final i = k.indexOf('|');
  return i < 0 ? '' : k.substring(i + 1);
}

/// Themen der Sammelmeldung, die für ein Konto erlaubt sind: Konto
/// nicht abgeschaltet (`notifications-allow`), „plan“ und „messages“ nur
/// mit eingeschalteter Applet-Benachrichtigung, „mail“ wie „messages“,
/// „meals“ immer.
Set<String> summaryTopicsFor(TypedSettings account) {
  if (account.getBool('notifications-allow') == false) return const {};
  return {
    if (account.getBool('notification-vertretungsplan.php') ?? true) 'plan',
    if (account.getBool('notification-nachrichten.php') ?? true) 'messages',
    // Elternadressen (Quelle `<Konto>/mail`, mail_notify.dart) folgen dem
    // Schalter für Nachrichten: Für Eltern ist beides „Post von der Schule“,
    // ein eigener Schalter wäre eine Zeile mehr ohne Nutzen (03.12.26).
    if (account.getBool('notification-nachrichten.php') ?? true) 'mail',
    // „E-Mails der Schule jetzt verfügbar“ (Quelle `<Konto>/school`,
    // forkSchoolReady): derselbe Schalter. Ohne Eintrag hier räumte
    // pruneSummarySources die Zeile vor dem Zeigen wieder ab (Prüfbefund
    // 06.12.26).
    if (account.getBool('notification-nachrichten.php') ?? true) 'school',
    'meals',
  };
}

/// Neue Mails der Elternadressen in die Sammelmeldung (mail_notify.dart).
/// Startet vor der Kontenschleife und wird vor [showForkSummary]
/// abgewartet (background_service.dart): eigene Verbindung zu Microsoft,
/// keine Portalsitzung – so läuft sie neben den Portal-Anmeldungen statt
/// danach (Prüfbefund 03.12.26, Zeitbudget des Hintergrundlaufs). Ohne
/// verbundene Adresse: keine Abfrage, aber alte Mail-Zeilen leeren – nach
/// dem Trennen der letzten Adresse blieben sie sonst für immer stehen
/// (Prüfbefund 03.12.26). Fehler bleiben hier; die Sammelmeldung danach
/// soll trotzdem erscheinen.
Future<void> forkMailSummary(
  ProviderContainer container,
  List<int> accounts, {
  Set<int> parents = const {},
  Set<int> offered = const {},
  Map<int, String> schools = const {},
}) async {
  try {
    final shared = container.read(sharedOverAccountSettingsProvider);
    final store = MailStore(shared);
    // Gleichzeitig mit dem Mailabruf, eigenes Zeitlimit und eigener
    // Fehlerfang: Der Statusdienst ist Komfort und darf weder das
    // Zeitbudget (iOS 30 s) noch die Mail-Zeilen kosten (Prüfbefund
    // 06.12.26).
    final ready = mailPublic
        ? forkSchoolReady(
            container,
            accounts,
            parents: parents,
            offered: offered,
            schools: schools,
          ).timeout(const Duration(seconds: 6)).catchError((Object e) {
            backgroundLogger.w('Schulstatus: ${e.runtimeType}');
          })
        : Future<void>.value();
    if (store.accounts().isEmpty) {
      for (final id in accounts) {
        putSummaryItems(shared, '$id/mail', const []);
      }
      await ready;
      return;
    }
    final db = container.read(lanisDatabaseProvider);
    final owners = <int, String>{
      for (final id in accounts)
        if (summaryTopicsFor(TypedSettings.account(db, id)).contains('mail'))
          id: summaryName(
            storedKidName(TypedSettings.account(db, id)),
            multiAccount: accounts.length > 1,
            parent: parents.contains(id),
          ),
    };
    if (owners.isEmpty) {
      await ready;
      return;
    }
    String? chosen;
    try {
      chosen = shared.getString(languageKey);
    } catch (_) {}
    final t = forkL10nFor(
      resolveLanguage(chosen, PlatformDispatcher.instance.locale.languageCode),
    );
    final r = await buildMailSummary(
      store: store,
      graph: MailGraph(store),
      owners: owners,
      t: t,
      now: DateTime.now(),
      previous: (id) => summaryItemsOf(shared, '$id/mail'),
    );
    for (final e in r.entries) {
      putSummaryItems(shared, '${e.key}/mail', e.value);
    }
    await ready;
  } catch (e) {
    backgroundLogger.w('Elternadressen: ${e.runtimeType}');
  }
}

/// Zeile „E-Mails der Schule jetzt verfügbar“ (Konzept 06.12.26): Für
/// Konten, die eine Elternadresse tragen können ([offered]: alle außer
/// Lehrkräften, mail_access.dart mailOffered), ohne verbundene Adresse den
/// Schulstatus beim Dienst
/// nachsehen (school_status.dart); ist die Schule seit höchstens
/// [schoolReadyDays] Tagen freigegeben, eine Zeile unter `<Konto>/school`.
/// Klingelt einmal (fester Schlüssel, summary.dart); fällt nach den Tagen
/// oder mit dem Verbinden weg (connectMailbox räumt sie sofort ab).
/// Grenze: Bei ausgeschalteten Nachrichten-Benachrichtigungen keine Zeile;
/// dann zeigt nur das Kindblatt „Verbinden“.
Future<void> forkSchoolReady(
  ProviderContainer container,
  List<int> accounts, {
  Set<int> parents = const {},
  Set<int> offered = const {},
  Map<int, String> schools = const {},
  SchoolStatusService? service,
  DateTime? now,
}) async {
  final shared = container.read(sharedOverAccountSettingsProvider);
  final store = MailStore(shared);
  final status = service ?? SchoolStatusService(SchoolStatusStore(shared));
  final db = container.read(lanisDatabaseProvider);
  final at = now ?? DateTime.now();
  String? chosen;
  try {
    chosen = shared.getString(languageKey);
  } catch (_) {}
  final t = forkL10nFor(
    resolveLanguage(chosen, PlatformDispatcher.instance.locale.languageCode),
  );
  // Je Schule einmal abfragen, gleichzeitig.
  final wanted = {
    for (final id in accounts)
      if (offered.contains(id) && store.of(id).isEmpty)
        if (schools[id] case final s? when s.isNotEmpty) s,
  };
  await Future.wait([for (final s in wanted) status.refresh(s)]);
  final items = schoolReadyItems(
    accounts: accounts,
    offered: offered,
    schools: schools,
    mail: store,
    status: status.store,
    wantsMail: (id) =>
        summaryTopicsFor(TypedSettings.account(db, id)).contains('mail'),
    nameOf: (id) => summaryName(
      storedKidName(TypedSettings.account(db, id)),
      multiAccount: accounts.length > 1,
      parent: parents.contains(id),
    ),
    t: t,
    now: at,
  );
  for (final e in items.entries) {
    putSummaryItems(shared, '${e.key}/school', e.value);
  }
}

/// Kern von [forkSchoolReady] ohne Datenbank und Netz: je Konto die Zeile
/// oder leer (leer räumt eine alte Zeile ab).
Map<int, List<SummaryItem>> schoolReadyItems({
  required List<int> accounts,
  required Set<int> offered,
  required Map<int, String> schools,
  required MailStore mail,
  required SchoolStatusStore status,
  required bool Function(int id) wantsMail,
  required String Function(int id) nameOf,
  required ForkL10n t,
  required DateTime now,
}) => {
  for (final id in accounts)
    id: [
      if (schools[id] case final school?)
        if (status.releasedSince(school) case final since?)
          if (offered.contains(id) &&
              mail.of(id).isEmpty &&
              now.difference(since).inDays < schoolReadyDays &&
              wantsMail(id))
            SummaryItem(
              key: 'm|school-ready:$id',
              kind: SummaryKind.message,
              name: nameOf(id),
              text: t.summarySchoolReady,
            ),
    ],
};

/// Welche gespeicherte Essenswoche (Schlüssel `<Konto>:<Kind>`) der
/// Hintergrund für Konto [id] meldet: die des Kindes, dessen Essen die App
/// zeigt ([mealKid], kid_name.dart mealKidSetting). Ohne gemerktes Kind
/// (App noch nie geöffnet) nur bei genau einer Woche des Kontos, sonst
/// keine – lieber keine Erinnerung als eine mit falschem Namen, die nach
/// jedem Öffnen der App erneut klingelt (Gesamtprüfung Bereich 3,
/// 04.12.26).
String? mealOwnerFor(Iterable<String> keys, int id, String? mealKid) {
  final own = [
    for (final k in keys)
      if (k.startsWith('$id:')) k,
  ];
  if (mealKid != null) {
    return own.contains('$id:$mealKid') ? '$id:$mealKid' : null;
  }
  return own.length == 1 ? own.single : null;
}

/// Nach allen Konten (bzw. bei einem abgebrochenen Lauf mit [alert]
/// false): Essens-Einträge bilden, Erlaubtes merken, Sammel-Benachrichtigung
/// zeigen bzw. entfernen (summary.dart).
///
/// Essen (Prüfung 27.10.26): direkt aus den gespeicherten Wochen
/// (readMealEntries, MealCache bleibt ungebunden); nur Kinder mit
/// eingetragener Bestellseite und frischem Stand (mealStaleAfter, geprüft in
/// mealReminderDays über MealEntry.readAt) – ein
/// verwaister oder alter Eintrag erinnert sonst ewig.
///
/// [parents]: Elternkonten unter [accounts] – für den Namen in den Zeilen
/// (summaryName, dieselbe Regel wie App und Vertretungen).
Future<void> showForkSummary(
  ProviderContainer container,
  List<int> accounts, {
  bool alert = true,
  Set<int> parents = const {},
}) async {
  try {
    final shared = container.read(sharedOverAccountSettingsProvider);
    final db = container.read(lanisDatabaseProvider);
    String? chosen;
    try {
      chosen = shared.getString(languageKey);
    } catch (_) {}
    final t = forkL10nFor(
      resolveLanguage(chosen, PlatformDispatcher.instance.locale.languageCode),
    );
    final now = DateTime.now();
    final meals = readMealEntries(shared);
    // Nur Konten, die noch bestehen: Wurde eins während des Laufs entfernt
    // (account_removal.dart), läse summaryTopicsFor für es den Standard
    // „alles erlaubt“, und seine Zeilen kämen zurück (Gesamtprüfung
    // Bereich 3, 04.12.26).
    final existing = {for (final a in await db.listAccounts()) a.localId};
    final allowed = <String, Set<String>>{};
    for (final id in accounts) {
      if (!existing.contains(id)) continue;
      final acc = TypedSettings.account(db, id);
      final topics = summaryTopicsFor(acc);
      if (topics.isEmpty) continue;
      allowed['$id'] = topics;
      final mensa = MensaAddresses.decode(
        acc.getString('fork/$mensaUrlsSetting'),
        legacy: acc.getString('fork/$mensaUrlSetting'),
      );
      final items = <SummaryItem>[];
      // Krankheitstage je Kind (absence_days.dart), Schlüssel wie e.key.
      final sickByKid = readSickDays(acc, now);
      // Nur das Kind, dessen Essen die App zeigt (mealKidSetting): sonst
      // trüge die Zeile des zweiten Kindes den Namen des ersten und kehrte
      // nach jedem Öffnen der App als „neu“ zurück. Ohne gemerktes Kind
      // (App noch nie geöffnet) nur bei genau einer Woche des Kontos.
      final pick = mealOwnerFor(meals.keys, id, storedMealKid(acc));
      for (final e in meals.entries) {
        if (e.key != pick) continue;
        final kid = e.key.substring('$id:'.length);
        final address = mensa.of(kid);
        if (address == null) continue;
        // Alter prüft mealReminderDays selbst (MealEntry.readAt).
        items.addAll(
          mealSummaryItems(
            name: summaryName(
              storedKidName(acc),
              multiAccount: accounts.length > 1,
              parent: parents.contains(id),
            ),
            owner: e.key,
            // Kein „Essen bestellen“ für krank gemeldete Tage
            // (absence_days.dart, Wunsch 05.11.26).
            days: [
              for (final d in mealReminderDays(
                mealEntryFor(e.value, address),
                now,
                weekdays: mealRemindDays(shared, e.key),
              ))
                if (!(sickByKid[kid]?.contains(
                      DateTime(d.year, d.month, d.day),
                    ) ??
                    false))
                  d,
            ],
            t: t,
          ),
        );
      }
      putSummaryItems(shared, '$id/meals', items);
    }
    writeSummaryAllowed(shared, allowed);
    pruneSummarySources(shared, allowed);
    await showSummary(shared, t, alert: alert);
  } catch (e) {
    backgroundLogger.w('Sammelmeldung: ${e.runtimeType}');
  }
}
