import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import 'package:lanis/utils/applet_settings.dart';

import '../../name_repair.dart';
import '../../courses_scan.dart';
import '../../homework_ledger.dart';
import '../../login_guard.dart';
import '../../offline_store.dart';
import '../../substitution_history.dart';
import '../../plan_seen.dart';
import '../../plan_seen.dart' as plan_seen;
import '../../lessons_parent.dart';
import '../../l10n/l10n.dart';
import '../login_errors.dart';
import 'page_report.dart';
import '../kit.dart';
import 'feed_source.dart';
import 'serial_loader.dart';
import '../../mensa.dart';
import '../../mensa_catalog.dart' show mensaCatererForUrl;
import '../../mensa_login.dart' show forgetMensaLogin;
import '../../mensa_store.dart' show MealCache;
import '../plan/lesson_times.dart';
import '../../school_times_catalog.dart';
import '../plan/plan_from_lanis.dart';
import '../plan/plan_model.dart';
import '../../kid_name.dart';
export '../../kid_name.dart' show shortFirstName;
import '../../absence/absence_days.dart'
    show absenceSickDaysByKid, readSickDays, storeSickDays;
import '../../absence/absence_form.dart' show AbsenceEntry;
import '../../absence/absence_parser.dart' show loadAbsenceEntries;
import '../../class_choice.dart';
import '../../portal_extras.dart';
import '../../report_terms.dart' show noteLoadTerms;
import '../../data/portal_rules.dart';
import '../today/today_from_lanis.dart' show classFromCourses, freeDaysFrom;
import 'family.dart';

/// Schlüssel der Gruppenwahl in den Einstellungen des Kontos (unter
/// `stundenplan.php/…`, getrennt von den Lanis-Schlüsseln wie
/// `hidden-lessons`).
const groupChoiceSetting = 'fork-group-choice';

/// Von Hand eingetragene Lehrernamen (Kürzel → Name), ebenfalls je Konto.
/// Bewusst nur auf dem Gerät: Echte Namen gehören nicht ins öffentliche
/// Repository (Entscheidung 16.10.26).
const teacherNamesSetting = 'fork-teacher-names';

/// Selbst eingetragene Stundenzeiten (LessonTimes.toMap), je Konto; nur für
/// Schulen ohne Uhrzeiten im Stundenplan.
const lessonTimesSetting = 'fork-lesson-times';

/// Selbst eingetragene Zeiten, sonst die der Schule aus dem Katalog
/// (school_times_catalog.dart, Wunsch 09.11.26). Für App, Offline-Seite und
/// Hintergrund gleich, damit Benachrichtigungen dieselben Zeiten nennen.
/// [fromSchool]: Die Zeiten stammen aus dem Katalog (Hinweis im Plan,
/// livePlan). Grenze: Uhrzeiten aus dem Portal gehen beidem vor
/// (kidPlanFromTimetable).
({LessonTimes? times, bool fromSchool}) effectiveLessonTimes(
  TypedSettings s,
  String schoolId,
) {
  final own = ownLessonTimes(s, schoolId);
  if (own != null) return (times: own, fromSchool: false);
  final cat = catalogLessonTimes(schoolId);
  return (times: cat, fromSchool: cat != null);
}

/// Merker: Die eigenen Zeiten dieses Kontos sind gegen den Katalog geprüft
/// ([ownLessonTimes]) – gesetzt auch, wenn nichts zu verwerfen war. Wandert
/// mit den Zeiten beim Übertragen (settings_transfer.dart).
const lessonTimesCatalogSetting = 'fork-lesson-times-catalog';

/// Eigene Stundenzeiten eines Kontos – an einer Schule mit Katalogzeiten
/// beim ersten Lesen nach dem Update einmal verworfen.
///
/// Ursache (Rückmeldung 12.11.26): Vor dem Katalog (9505) eingetragene
/// Zeiten mit dem Vorschlagsraster waren falsch und gingen weiter vor
/// (effectiveLessonTimes) – Stundenplan, Widget und Benachrichtigungen
/// zeigten sie statt der Schulzeiten. Danach eingetragene Zeiten bleiben:
/// Der Merker [lessonTimesCatalogSetting] steht dann schon.
/// Grenzen: Auch ein vor dem Update bewusst abweichender Eintrag an einer
/// Katalogschule geht einmal verloren; er lässt sich neu eintragen. Der
/// Merker steht nur an Katalogschulen: Kommt eine Schule später in den
/// Katalog, verwirft die App dort die bis dahin eingetragenen Zeiten
/// einmal – gewollt, sie stammen aus der Zeit vor dem Eintrag.
/// Schreibt beim Lesen, auch aus build heraus (LiveData._readSettings);
/// unkritisch, weil die Einstellungen synchron in SQLite landen und kein
/// setState folgt. Aufrufer: effectiveLessonTimes (notify_task.dart,
/// offline_page.dart) und LiveData._readSettings.
LessonTimes? ownLessonTimes(TypedSettings s, String schoolId) {
  if (catalogLessonTimes(schoolId) != null &&
      s.getString(lessonTimesCatalogSetting) == null) {
    if (storedLessonTimes(s) != null) {
      persistAppletSetting(
        s,
        'stundenplan.php/$lessonTimesSetting',
        const <String, String>{},
      );
    }
    s.setString(lessonTimesCatalogSetting, '1');
  }
  return storedLessonTimes(s);
}

/// Gespeicherte Stundenzeiten eines Kontos, null = keine.
LessonTimes? storedLessonTimes(TypedSettings s) => LessonTimes.fromMap(
  settingStrings(
    resolveStoredAppletSetting(
      s,
      'stundenplan.php/$lessonTimesSetting',
      const <String, dynamic>{},
    ),
  ),
);

const _settingsApplet = 'stundenplan.php';

/// Zählt hoch, wenn Einstellungen von außen ersetzt wurden (Eingaben
/// übertragen, settings_transfer.dart) – jede LiveDataScope liest dann neu.
/// Ursache: _readSettings liest nur einmal je Konto; ohne Anstoß zeigte die
/// App die übernommenen Stundenzeiten erst nach einem Neustart.
final settingsRevision = ValueNotifier<int>(0);

/// Alte Adresse der Mensa-Bestellseite je Konto (bis 9341); gilt weiter für
/// Kinder ohne eigene Adresse (MensaAddresses.legacy).
const mensaUrlSetting = 'fork-mensa-url';

/// Adressen der Mensa-Bestellseite je Kind (MensaAddresses, JSON).
const mensaUrlsSetting = 'fork-mensa-urls';

/// Gespeicherte Map (JSON) als Kürzel → Text; Fremdes wird übergangen.
Map<String, String> settingStrings(Object? m) => <String, String>{
  if (m is Map)
    for (final e in m.entries)
      if (e.value is String) e.key.toString(): e.value as String,
};

/// Plan eines Kindes aus Stundenplan und Unterricht, dazu die automatisch
/// erkannte Gruppenwahl. Gemeinsam für alle Seiten, damit „Heute“,
/// „Kalender“ und „Unterricht“ dieselben Stunden, Gruppen und Namen zeigen.
///
/// [kids]: Kinder des Elternkontos. Bei Geschwistern zählen für Fachnamen und
/// Gruppenwahl nur die Kurse des Kindes, dessen Plan gezeigt wird
/// (shownPlanKid), ohne den vorangestellten Vornamen
/// (courseNameWithoutKid). Ursache (Prüfung 27.10.26): Sonst hieß ein Fach
/// im Plan „Lena: Mathematik“ (subjectFullName nimmt den Kursnamen), und die
/// Lehrkräfte des Geschwisterkinds entschieden über die Gruppenwahl mit.
/// Grenze: Ohne [kids] (Hintergrund, Offline-Seite) wie bei einem Kind.
({KidPlan plan, GroupChoice auto}) livePlan({
  required TimeTable tt,
  required Lessons lessons,
  required String firstName,
  int colorIndex = 0,
  LessonTimes? lessonTimes,
  bool lessonTimesFromSchool = false,
  List<ChildLessons> kids = const [],
}) {
  final planKid = shownPlanKid(kids);
  final own = <Lesson>[
    for (final l in lessons)
      if (planKid == null || kidOfCourseId(l.courseID) == planKid) l,
  ];
  String plain(Lesson l) => courseNameWithoutKid(l.name, l.courseID, kids);
  final names = <String, String>{};
  for (final l in lessons) {
    for (final t in l.teachers) {
      final kz = t.teacherKuerzel;
      final n = t.teacher;
      if (kz != null && n != null && n.isNotEmpty) {
        // „�“ vom Portal über das Kürzel reparieren (name_repair.dart).
        names[kz] = portalNameToDisplay(repairWithKuerzel(n, kz));
      }
    }
  }
  final courses = <CourseRef>[
    for (final l in own)
      (
        name: plain(l),
        teachers: {for (final t in l.teachers) ?t.teacherKuerzel},
      ),
  ];
  final plan = kidPlanFromTimetable(
    tt,
    firstName: firstName,
    colorIndex: colorIndex,
    lessonTimes: lessonTimes,
    teacherNames: names,
    courseNames: [for (final l in own) plain(l)],
    courses: courses,
  );
  final auto = autoGroupChoice(plan, courses);
  // Katalog-Zeiten markieren (KidPlan.schoolTimes) – hier, damit App,
  // Offline-Seite und Hintergrund dieselbe Regel nutzen (Prüfung 09.11.26).
  return (
    plan: lessonTimesFromSchool ? plan.withSchoolTimes() : plan,
    auto: auto,
  );
}

/// Was eine Quelle gerade hat: letzter guter Inhalt plus Zustand.
class Feed<T> {
  const Feed({
    this.content,
    this.loading = false,
    this.error,
    this.offline = false,
    this.fetchedAt,
  });

  final T? content;
  final bool loading;
  final Object? error;
  final bool offline;
  final DateTime? fetchedAt;

  bool get failed => content == null && error != null && !loading;
}

/// Alle Daten eines Kontos für die neue Oberfläche, einmal geladen.
///
/// Ursache: Vorher lud jede Seite ihre Quellen selbst (LivePlanPage und
/// LiveTodayPage je ein CombinedAppletBuilder). Mit fünf Bereichen, die sich
/// Stundenplan, Unterricht, Vertretungen und Kalender teilen, hätte das jede
/// Quelle bis zu dreimal angefragt und die Gruppenwahl an mehreren Stellen
/// gelesen. Grenze: ein Konto; die Familienansicht über mehrere Konten
/// (zweite Schule) setzt hier später eine Liste darüber.
class LiveSnapshot {
  const LiveSnapshot({
    required this.session,
    required this.supported,
    required this.timetable,
    required this.lessons,
    required this.substitutions,
    required this.calendar,
    required this.conversations,
    required this.userChoice,
    required this.ownNames,
    required this.setUserChoice,
    required this.setOwnNames,
    required this.nameTeacher,
    required this.refresh,
    required this.refreshMessages,
    required this.setMensaUrl,
    this.lessonTimes,
    this.lessonTimesFromSchool = false,
    this.setLessonTimes,
    this.courseScan,
    this.setCourseScan,
    this.homework = HomeworkLedger.empty,
    this.setHomework,
    this.mensa = const MensaAddresses({}),
    this.accountKey = '',
    this.kids = const [],
    this.classChoice,
    this.classExpired = false,
    this.setClass,
    this.photo,
    this.electionOpen = false,
    this.absences,
    this.absencesAt,
    this.storedSickDays,
    this.substitutionHistory = SubstitutionHistory.empty,
    this.planSeen,
  });

  /// Plan am letzten Schultag (plan_seen.dart) – für „Stundenplan folgt“
  /// nach den Sommerferien ([planUnknownFrom]).
  final PlanSeen? planSeen;

  /// Ab diesem Tag gilt der Plan des Portals als unbekannt; null = er gilt.
  DateTime? planUnknownFrom(DateTime now) =>
      plan_seen.planUnknownFrom(timetable.content, planSeen, now);

  /// Hinweis „Neuer Stundenplan“: Tag, seit/ab dem er gilt; null = keiner
  /// (plan_seen.dart planNewSince).
  DateTime? planNewSince(DateTime now) =>
      plan_seen.planNewSince(timetable.content, planSeen, now);

  /// Gespeicherte Vertretungen vergangener Tage (substitution_history.dart).
  final SubstitutionHistory substitutionHistory;

  /// Vertretungstage für den Kalender: gelieferte plus gespeicherte bis
  /// heute.
  List<SubstitutionDay> substitutionDaysWithPast(DateTime now) =>
      substitutionHistory.withPast(
        substitutions.content?.days ?? const [],
        now,
      );

  /// Vertretungstage für Heute und die Sammelmeldung: dieselbe Quelle wie
  /// der Kalender ([substitutionDaysWithPast]), aber erst ab heute
  /// (SubstitutionHistory.fromToday) – sonst meldeten sie alte Änderungen
  /// erneut. Der Hintergrund (notify_task.dart) liest dieselbe Ablage.
  List<SubstitutionDay> substitutionDaysFromToday(DateTime now) =>
      substitutionHistory.fromToday(
        substitutions.content?.days ?? const [],
        now,
      );

  /// Profilfoto des Schülerkontos (portal_extras.dart), null = keins.
  final Uint8List? photo;

  /// Im Wahltool ist eine Wahl offen (portal_extras.dart).
  final bool electionOpen;

  /// „Aktuelle und zukünftige Meldungen“ der Krankmeldung (Elternkonto,
  /// _loadExtras); null = nicht gelesen.
  final List<AbsenceEntry>? absences;

  /// Zeitpunkt, an dem [absences] gelesen wurde (null = nicht gelesen).
  /// Für das Widget (home_widget_data.dart, newerWidgetKid): Welche
  /// Meldungsliste neuer ist – App oder Hintergrund-Lauf – entscheidet sich
  /// daran, nicht am Vertretungsplan (Prüfung 05.11.26).
  final DateTime? absencesAt;

  /// Gemerkte Krankheitstage je Kind (absence_days.dart readSickDays), nur
  /// gesetzt, wenn der Abruf von [absences] scheiterte; null = nicht
  /// gebraucht oder noch nicht versucht.
  final Map<String, Set<DateTime>>? storedSickDays;

  /// Von Hand eingetragene Klasse (class_choice.dart), null = keine gültige.
  final ClassChoice? classChoice;

  /// Ein früherer Eintrag ist mit dem Schuljahr abgelaufen.
  final bool classExpired;

  /// Eintrag speichern; null entfernt ihn.
  final void Function(String? name)? setClass;

  final LanisSession session;
  final Set<String> supported;
  final Feed<TimeTable> timetable;
  final Feed<Lessons> lessons;
  final Feed<SubstitutionPlan> substitutions;
  final Feed<List<CalendarEvent>> calendar;
  final Feed<List<OverviewEntry>> conversations;

  /// Eigene Gruppenwahl ('' = bewusst alle zeigen) und Lehrernamen.
  final GroupChoice userChoice;
  final Map<String, String> ownNames;

  /// Stundenzeiten (null = keine): selbst eingetragen oder, ohne Eintrag,
  /// aus dem Katalog der Schule ([lessonTimesFromSchool]); Speichern
  /// (null = löschen) schreibt immer den eigenen Eintrag.
  final LessonTimes? lessonTimes;
  final bool lessonTimesFromSchool;
  final void Function(LessonTimes? times)? setLessonTimes;

  /// Letzte Auswertung aller Kursseiten (courses_scan.dart): anstehende
  /// Arbeiten für „Heute“, Notenzahl für den Hinweis im Hintergrund.
  final CourseScan? courseScan;
  final void Function(CourseScan scan)? setCourseScan;

  /// Abgehakte und wieder geöffnete Hausaufgaben (homework_ledger.dart).
  final HomeworkLedger homework;

  /// Ändert den Stand mit einer Funktion auf dem JEWEILS aktuellen Stand.
  /// Ursache: „Rückgängig“ in der Meldung hält einen älteren Stand fest; ein
  /// fertiger Wert von damals würde spätere Haken überschreiben.
  final void Function(HomeworkLedger Function(HomeworkLedger) update)?
  setHomework;

  /// Selbst eingetragene Mensa-Bestellseiten je Kind.
  final MensaAddresses mensa;

  /// Fertig, wenn auch die alte Anmeldung gelöscht ist – danach darf
  /// MensaSheet eine neue speichern (sonst könnte das Löschen sie treffen).
  final FutureOr<void> Function(MensaKidKey kid, String? url) setMensaUrl;

  /// Lokale Kontonummer (für die Zuordnung der Mensa-Anmeldung).
  final String accountKey;
  final void Function(GroupChoice) setUserChoice;
  final void Function(Map<String, String>) setOwnNames;

  /// Einen eigenen Namen setzen (leer = löschen), ohne die übrigen zu
  /// kennen: „Neue Nachricht“ hält einen Stand vom Öffnen, zwei Korrekturen
  /// nacheinander über [setOwnNames] mit [ownNames] verlören die erste.
  final void Function(String kuerzel, String name) nameTeacher;

  /// Alles neu vom Portal holen (Ziehen zum Aktualisieren).
  final Future<void> Function() refresh;

  /// Nur die Nachrichten neu holen (nach dem Lesen einer Unterhaltung).
  final Future<void> Function() refreshMessages;

  String get schoolId => session.account.schoolID.toString();
  String get schoolName => session.account.schoolName;
  bool offers(String phpUrl) => supported.contains(phpUrl);

  /// Kinder laut Eltern-Ansicht von „Mein Unterricht“ (leer bei
  /// Schülerkonten oder solange nicht geladen).
  final List<ChildLessons> kids;

  /// Vorname des Kindes; leer, solange er unbekannt ist.
  ///
  /// Ursache (Prüfbefund 17.10.26): Beim Elternkonto steht in
  /// userData['vorname'] der Name des Elternteils – „Heute“ zeigte ihn, bis
  /// „Mein Unterricht“ geladen war (bei Ladefehler dauerhaft). Nur das
  /// Schülerkonto ist selbst das Kind. Die Oberfläche setzt für leer
  /// „Dein Kind“ in der Sprache ein ([livePlanOf] fallbackName).
  ///
  /// Nur der erste Vorname („Lena Marie“ → „Lena“). Ursache
  /// (Bildschirmfoto 20.10.26): Mit Zweitnamen wurde der Kopf der Karte zu
  /// lang und die Schule abgeschnitten. Grenze: Doppelnamen mit Leerzeichen
  /// („Anna Lena“) werden gekürzt, mit Bindestrich bleiben sie ganz.
  String get firstName {
    final k = kids;
    final full = k.isNotEmpty
        ? k.first.firstName
        : session.accountTypeOrNull == AccountType.parent
        ? ''
        : (session.userData['vorname'] ?? '');
    return shortFirstName(full);
  }

  /// Kind der Karte in „Heute“ (ein Kind je Konto, siehe LiveTodayPage).
  MensaKidKey get mensaKid => kids.isEmpty ? '' : kids.first.pupilId;

  /// Bestellseite des Kindes in „Heute“.
  String? get mensaUrl => mensa.of(mensaKid);

  /// Wer auf der Bestellseite angemeldet ist (MensaPage.owner).
  String mensaOwner(MensaKidKey kid) => '$accountKey:$kid';

  List<String> get courseNames => [
    for (final l in lessons.content ?? const <Lesson>[]) l.name,
  ];
}

/// Stellt [LiveSnapshot] unterhalb bereit ([LiveData.of]).
class LiveDataScope extends ConsumerStatefulWidget {
  const LiveDataScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveDataScope> createState() => _LiveDataScopeState();
}

class _LiveDataScopeState extends ConsumerState<LiveDataScope>
    with WidgetsBindingObserver {
  final _tt = FeedSource<TimeTable>('stundenplan.php');
  final _lessons = FeedSource<Lessons>(
    'meinunterricht.php',
    store: lessonsCodec,
  );
  final _subs = FeedSource<SubstitutionPlan>('vertretungsplan.php');
  final _cal = FeedSource<List<CalendarEvent>>(
    'kalender.php',
    store: calendarCodec,
  );
  final _conv = FeedSource<List<OverviewEntry>>('nachrichten.php');

  GroupChoice _choice = const {};
  Map<String, String> _names = const {};
  LessonTimes? _times;
  CourseScan? _scan;
  HomeworkLedger _homework = HomeworkLedger.empty;
  SubstitutionHistory _subsHistory = SubstitutionHistory.empty;
  SubstitutionPlan? _subsRecorded;
  PlanSeen? _planSeen;
  // Wofür zuletzt gemerkt wurde: Plan, Kalender und Tag (_recordPlanSeen).
  (TimeTable?, List<CalendarEvent>?, int)? _planSeenFor;
  ClassChoice? _class;
  bool _classExpired = false;
  Uint8List? _photo;
  bool _electionOpen = false;

  /// Meldungsliste der Krankmeldung (Elternkonto), null = nicht gelesen.
  List<AbsenceEntry>? _absences;
  DateTime? _absencesAt;
  Map<String, Set<DateTime>>? _storedSick;
  DateTime? _electionChecked;
  MensaAddresses _mensa = const MensaAddresses({});
  int? _settingsFor;

  /// Konto, zu dem [_photo] und [_electionOpen] gehören ([_readSettings]).
  int? _extrasFor;

  /// Nächster Durchgang kommt vom Ziehen zum Aktualisieren ([_run]).
  bool _userPass = false;

  /// Zuletzt gemerkter Vorname (rememberKidName in build). Ursache (Prüfung
  /// 27.10.26): build las ihn bei jedem Aufbau synchron aus der Datenbank,
  /// um nur bei Änderung zu schreiben. Grenze: Neu gelesen nach
  /// Kontowechsel oder übernommenen Einstellungen ([_readSettings]).
  String? _namedAs;
  late final _loader = SerialLoader((force, only) async {
    await _run(_supported, force, only);
    _scheduleRetry();
  });
  Set<String> _loadedFor = const {};
  Set<String> _supported = const {};
  Timer? _timer;
  DateTime? _lastLoad;

  /// Schneller Wiederholversuch nach einem Fehler ([_scheduleRetry]).
  Timer? _retry;
  final _backoff = RetryBackoff(retryDelays);

  /// Abstände der Wiederholversuche nach einem Fehler; danach wieder der
  /// 10-Minuten-Takt ([_period]). Ursache (Rückmeldung 21.10.26, Vorschlag
  /// c): Nach einem Ausfall stand der alte Stand sonst bis zu 10 Minuten,
  /// obwohl das Portal oft nach ein, zwei Minuten wieder antwortet.
  static const retryDelays = [
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  /// Eigener Takt statt AppletParser.startAutoRefresh. Ursache: Die
  /// bisherigen Ansichten teilen dieselben Parser und schalten deren Takt
  /// beim Schließen ab (CombinedAppletBuilder.dispose → stopAutoRefresh);
  /// danach wäre „Heute“ bis zum Neustart nicht mehr nachgeladen worden
  /// (Prüfbefund 17.10.26). 10 Minuten wie refreshInterval des
  /// Vertretungsplans (applets/substitutions/definition.dart).
  static const _period = Duration(minutes: 10);

  @override
  void initState() {
    super.initState();
    settingsRevision.addListener(_onSettingsReplaced);
    WidgetsBinding.instance.addObserver(this);
    // Nur im Vordergrund und nur, was sich im Lauf des Tages ändert
    // (Vertretungen, Nachrichten). Ursache: Der Takt lief sonst auch bei
    // verdeckter App weiter und holte alle fünf Quellen (Prüfbefund
    // 17.10.26).
    _timer = Timer.periodic(_period, (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      _loader.run(
        force: true,
        only: const {'vertretungsplan.php', 'nachrichten.php'},
      );
    });
  }

  /// Zurück in die App nach mehr als 10 Minuten: neu laden, damit „Heute“
  /// nicht den Stand vom Morgen zeigt.
  ///
  /// Sonst, nach mehr als [resumeSessionCheckAfter] im Hintergrund: Vertretungen und
  /// Nachrichten neu holen – das prüft nebenbei die Anmeldung. Ist sie im
  /// Portal abgelaufen, scheitert der Abruf (Vertretungsplan über
  /// ForkSubstitutionsParser, substitutions_fix.dart – liblanis allein
  /// lieferte einen leeren Plan; Nachrichten an jsonDecode des leeren
  /// 302-Inhalts, liblanis conversations/parser.dart), und fetchData
  /// (applet_parser.dart) meldet einmal neu an und lädt erneut. Konten ohne
  /// beide Angebote prüft die Rückkehr nicht. Ursache
  /// (Entscheidung 11.12.26, Rückmeldung „Bild öffnete erst nach
  /// Neustart“): Friert Android die App im Hintergrund ein, läuft die
  /// Sitzungs-Erhaltung (90 s, session_guard.dart) nicht; meldet ein
  /// anderes Gerät dasselbe Konto ab, merkt die App es ebenso nicht. Bisher
  /// blieb die Sitzung dann tot, bis ein Abruf scheiterte oder die App neu
  /// startete. Gilt je Konto: Weitere Familienkonten haben ihr eigenes
  /// LiveDataScope (family.dart _hosts). Grenze: Eine Datei, die man direkt
  /// nach dem Zurückkehren antippt, kann vor dieser Neuanmeldung dran sein –
  /// dafür meldet der Datei-Abruf selbst neu an (file_operations.dart
  /// downloadWithRelogin).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _awaySince ??= DateTime.now();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final away = _awaySince;
    _awaySince = null;
    _rereadScan();
    switch (onResume(
      lastLoad: _lastLoad,
      awaySince: away,
      now: DateTime.now(),
      period: _period,
    )) {
      case ResumeAction.reload:
        _loader.run(force: true);
      case ResumeAction.checkSession:
        _loader.run(force: true, only: _sessionCheck);
      case ResumeAction.none:
        break;
    }
  }

  /// Wie der 10-Minuten-Takt: was sich im Lauf des Tages ändert.
  static const _sessionCheck = {'vertretungsplan.php', 'nachrichten.php'};

  DateTime? _awaySince;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    settingsRevision.removeListener(_onSettingsReplaced);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _retry?.cancel();
    for (final s in [_tt, _lessons, _subs, _cal, _conv]) {
      s.dispose();
    }
    super.dispose();
  }

  void _onSettingsReplaced() {
    final id = _settingsFor;
    if (!mounted || id == null) return;
    setState(() {
      _settingsFor = null;
      _readSettings(id);
    });
    // Fotos an/aus (Einstellungen) gilt sofort; das Wahltool bleibt getaktet.
    _loadExtras(false);
  }

  /// Auswertung der Kursseiten neu aus dem Speicher lesen. Ursache
  /// (Prüfung 20.10.26): _readSettings liest nur einmal je Konto; die
  /// tägliche Auswertung im Hintergrund (notify_task.dart) kam so erst nach
  /// einem Neustart in „Alle“, Heute und Kalender an, während die
  /// Hinweise schon den neuen Stand kannten. Grenze: nur beim Zurückkehren
  /// in die App und beim Ziehen zum Aktualisieren, nicht laufend.
  void _rereadScan() {
    if (!mounted || _settingsFor == null) return;
    final s = ref.read(accountSpecificSettingsProvider);
    if (s == null) return;
    final fresh = storedCourseScan(s);
    if (fresh == null) return;
    final old = _scan;
    if (old != null && jsonEncode(old.toJson()) == jsonEncode(fresh.toJson())) {
      return;
    }
    setState(() => _scan = fresh);
  }

  void _readSettings(int accountId) {
    if (_settingsFor == accountId) return;
    _settingsFor = accountId;
    _namedAs = null;
    // Foto und Wahltool gehören dem Konto. Ursache (Prüfung 27.10.26): Nach
    // einem Kontowechsel blieben Foto und Wahl-Hinweis des vorigen Kindes
    // stehen, bis _loadExtras etwas Neues brachte – beim Elternkonto (kein
    // Foto) dauerhaft, und das Wahltool galt bis zu electionCheckEvery als
    // schon gefragt. Grenze: Neu eingelesene Einstellungen desselben Kontos
    // (_onSettingsReplaced) behalten beides.
    if (_extrasFor != accountId) {
      _extrasFor = accountId;
      _photo = null;
      _electionOpen = false;
      _electionChecked = null;
      _absences = null;
      _absencesAt = null;
      _storedSick = null;
    }
    final s = ref.read(accountSpecificSettingsProvider);
    if (s == null) return;
    _choice = settingStrings(
      resolveStoredAppletSetting(
        s,
        '$_settingsApplet/$groupChoiceSetting',
        const <String, dynamic>{},
      ),
    );
    _names = settingStrings(
      resolveStoredAppletSetting(
        s,
        '$_settingsApplet/$teacherNamesSetting',
        const <String, dynamic>{},
      ),
    );
    final school = ref.read(activeAccountProvider)?.schoolID;
    _times = school == null
        ? storedLessonTimes(s)
        : ownLessonTimes(s, '$school');
    _scan = storedCourseScan(s);
    _homework = HomeworkLedger.decode(s.getString(homeworkLedgerSetting));
    _subsHistory = SubstitutionHistory.decode(
      s.getString(substitutionHistorySetting),
    );
    _subsRecorded = null;
    _planSeen = PlanSeen.decode(s.getString(planSeenSetting));
    _planSeenFor = null;
    _class = storedClass(s);
    _classExpired = classExpired(s);
    _mensa = MensaAddresses.decode(
      s.getString('fork/$mensaUrlsSetting'),
      legacy: s.getString('fork/$mensaUrlSetting'),
    );
  }

  /// Jeden gelieferten Vertretungsplan in die Ablage übernehmen
  /// (substitution_history.dart). Nur einmal je Plan-Objekt: Der Aufruf
  /// steht im Aufbau und läuft sonst bei jedem setState.
  void _recordSubstitutions() {
    final plan = _subs.feed.content;
    if (plan == null || identical(plan, _subsRecorded)) return;
    _subsRecorded = plan;
    final next = _subsHistory.record(plan.days, DateTime.now());
    final raw = next.encode();
    if (raw == _subsHistory.encode()) return;
    _subsHistory = next;
    ref
        .read(accountSpecificSettingsProvider)
        ?.setString(substitutionHistorySetting, raw);
  }

  /// Plan des heutigen Schultags merken (plan_seen.dart, planSeenAfter).
  /// Nur einmal je Plan, Kalender und Tag: Der Aufruf steht im Aufbau.
  /// Solange der Kalender des Kontos noch lädt, wird nicht gemerkt – ohne
  /// ihn gälte ein Ferientag als Schultag, und der Vergleich für den neuen
  /// Plan nach den Sommerferien ginge verloren. Grenze: Schlägt der
  /// Kalender dauerhaft fehl, merkt nur noch der Hintergrund-Lauf
  /// (notify_task.dart).
  void _recordPlanSeen(Set<String> supported) {
    final tt = _tt.feed.content;
    final cal = _cal.feed.content;
    final now = DateTime.now();
    final key = (tt, cal, now.day);
    if (tt == null || key == _planSeenFor) return;
    final offered = supported.contains('kalender.php');
    if (offered && cal == null) return;
    _planSeenFor = key;
    final free = freeDaysFrom(
      offered ? cal! : const [],
      now,
      className: _class?.name ?? '',
      days: 0,
    );
    final next = planSeenAfter(
      _planSeen,
      tt,
      now,
      schoolDay: !free.containsKey(DateTime(now.year, now.month, now.day)),
    );
    if (next == null || next == _planSeen) return;
    _planSeen = next;
    ref
        .read(accountSpecificSettingsProvider)
        ?.setString(planSeenSetting, next.encode());
  }

  void _write(String key, Map<String, String> value) {
    final s = ref.read(accountSpecificSettingsProvider);
    if (s == null) return;
    persistAppletSetting(s, '$_settingsApplet/$key', value);
  }

  /// Ein Durchgang: Quellen nacheinander, wichtigste zuerst (Reihenfolge
  /// und Grund bei SerialLoader). Wirft ein Parser (Neuanmeldung
  /// fehlgeschlagen), gilt das nur für diese Quelle; die übrigen werden
  /// trotzdem geladen – außer die Anmeldung selbst wurde abgelehnt.
  ///
  /// Anmeldeschutz (login_guard.dart). Ursache (Prüfung 27.10.26):
  /// AppletParser.fetchData (liblanis, applet_parser.dart) meldet sich bei
  /// JEDEM Fehler neu an (secondTry) – am Schutz vorbei. Mit einem auf der
  /// Webseite geänderten Passwort hieß das: eine falsche Anmeldung je Quelle
  /// (bis zu fünf je Durchgang), dazu die Wiederholversuche ([retryDelays])
  /// und der 10-Minuten-Takt, für jedes Konto der Familie – das Portal
  /// sperrte das Konto immer länger, auch für die Webseite. Jetzt: vor dem
  /// Durchgang [checkLoginAllowed]; lehnt das Portal ab
  /// (WrongCredentialsException) oder sperrt (LoginTimeoutException), wird
  /// das festgehalten ([noteLoginResult]) und der Durchgang endet. Grenze:
  /// Ziehen zum Aktualisieren ([_userPass]) darf ein abgelehntes Passwort
  /// noch einmal versuchen (wie „Erneut versuchen“), eine Sperre nicht.
  Future<void> _run(
    Set<String> supported,
    bool force,
    Set<String>? only,
  ) async {
    final user = _userPass;
    _userPass = false;
    if (!mounted) return;
    final sources = [
      for (final s in [_tt, _lessons, _subs, _cal, _conv])
        if (s.parser != null &&
            supported.contains(s.phpUrl) &&
            (only == null || only.contains(s.phpUrl)))
          s,
    ];
    final settings = ref.read(accountSpecificSettingsProvider);
    final password = ref.read(activeAccountProvider)?.password ?? '';
    if (settings != null && sources.isNotEmpty) {
      try {
        checkLoginAllowed(settings, password, userInitiated: user);
      } catch (e) {
        _failAll(sources, e);
        return;
      }
    }
    for (final (i, s) in sources.indexed) {
      Object? refused;
      try {
        final before = s.parser!.latestResponse;
        await s.parser!.fetchData(forceRefresh: force);
        refused = loginRefusal(before, s.parser!.latestResponse);
      } catch (e) {
        if (e is WrongCredentialsException || e is LoginTimeoutException) {
          refused = e;
        } else {
          s.fail(e);
          _changed();
        }
      }
      if (refused != null) {
        if (settings != null) noteLoginResult(settings, password, refused);
        if (mounted) _failAll(sources.skip(i), refused);
        return;
      }
      if (!mounted) return;
    }
    if (only == null) {
      _lastLoad = DateTime.now();
      // Foto nur beim Ziehen zum Aktualisieren erzwingen, sonst gilt
      // photoMaxAge. Ursache (Prüfung 27.10.26): Auch der Durchgang beim
      // Zurückkehren nach mehr als 10 Minuten lief mit force – das Foto kam
      // jedes Mal neu vom Portal.
      await _loadExtras(user);
      _noteTerms(supported);
    }
  }

  /// Kontext und unbekannte Begriffe für die Fehlerberichte
  /// (report_terms.dart); gesendet nur mit erweiterter Zustimmung.
  void _noteTerms(Set<String> supported) {
    final session = ref.read(sessionProvider).asData?.value;
    if (session == null || !mounted) return;
    final p = _lessons.parser;
    final type = session.accountTypeOrNull;
    try {
      noteLoadTerms(
        account: session.account.localId,
        type: switch (type) {
          AccountType.parent => 'Eltern',
          AccountType.student => 'Schüler',
          AccountType.teacher => 'Lehrkraft',
          null => 'unbekannt',
        },
        kids: p is LessonsParentAwareParser ? p.lastKids.length : 0,
        modules: session.travelMenu,
        schoolName: session.account.schoolName,
        categories: [
          for (final e in _cal.feed.content ?? const <CalendarEvent>[])
            ?e.category?.name,
        ],
        knownCategory: (c) =>
            PortalRules.freeCategories.any(c.contains) ||
            PortalRules.examCategories.any(c.contains) ||
            PortalRules.skipCategories.any(c.contains),
      );
    } catch (_) {
      // Nur Hilfe für Fehlerberichte; ein unerwarteter Aufbau der App-Liste
      // darf das Laden nicht stören.
    }
  }

  /// [sources] mit dem Fehler [e] markieren (Anmeldung abgelehnt/gesperrt).
  void _failAll(Iterable<FeedSource<Object?>> sources, Object e) {
    for (final s in sources) {
      s.fail(e);
    }
    _changed();
  }

  /// Nach jedem Durchgang: Sind Quellen fehlgeschlagen, nach
  /// [retryDelays] nur diese erneut holen (im Vordergrund); gelingt alles,
  /// beginnt die Folge beim nächsten Fehler wieder bei einer Minute.
  /// Grenze: Nach dem dritten Versuch übernimmt der 10-Minuten-Takt.
  void _scheduleRetry() {
    if (!mounted) return;
    final failed = {
      for (final s in [_tt, _lessons, _subs, _cal, _conv])
        if (s.parser != null &&
            _supported.contains(s.phpUrl) &&
            s.feed.error != null)
          s.phpUrl,
    };
    if (_retry?.isActive ?? false) return;
    final wait = _backoff.after(failed: failed.isNotEmpty);
    if (wait == null) {
      _retry?.cancel();
      _retry = null;
      return;
    }
    _retry = Timer(wait, () {
      _retry = null;
      if (!mounted) return;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return;
      _loader.run(force: true, only: failed);
    });
  }

  /// Wahltool und Profilfoto (portal_extras.dart), nach den Hauptquellen.
  /// Ursache für die Taktung: Beides ändert sich selten; das Wahltool wird
  /// höchstens alle [electionCheckEvery] gefragt, das Foto liegt
  /// [photoMaxAge] im Cache des Kontos.
  Future<void> _loadExtras(bool force) async {
    final session = ref.read(sessionProvider).asData?.value;
    if (session == null || !mounted) return;
    final last = _electionChecked;
    if (offersModule(session.travelMenu, electionModule) &&
        (last == null ||
            DateTime.now().difference(last) > electionCheckEvery)) {
      try {
        final open = await loadElectionOpen(session);
        _electionChecked = DateTime.now();
        if (mounted) setState(() => _electionOpen = open);
      } catch (_) {}
    }
    // Krankmeldungen für „Heute“ und „Nachrichten“ (Wunsch 05.11.26): ein
    // kurzer Abruf je Durchgang, nur Elternkonten mit dem Modul. Fehler
    // lassen den alten Stand stehen.
    if (session.accountTypeOrNull == AccountType.parent &&
        _supported.contains('abwesenheitsmeldung.php')) {
      // Konto vor dem Abruf merken: Ein Wechsel währenddessen (Prüfung
      // 05.11.26) hätte die Liste von Konto A bei Konto B abgelegt.
      final forAccount = _extrasFor;
      // Einstellungen ebenfalls vorher (Prüfung 05.11.26): Der Provider
      // liefert nach einem Kontowechsel sofort Konto B, die Prüfung
      // _extrasFor greift erst im nächsten build.
      final st = ref.read(accountSpecificSettingsProvider);
      // Zeit VOR dem Abruf (Prüfung 05.11.26): Die Liste ist mindestens so
      // neu wie ihr Start; nach dem Abruf gestempelt, gewänne eine ältere
      // Liste gegen eine, die der Hintergrund währenddessen las.
      final at = DateTime.now();
      try {
        final list = await loadAbsenceEntries(session);
        if (mounted && _extrasFor == forAccount) {
          setState(() {
            _absences = list;
            _absencesAt = at;
            // Gelesen: gemerkte Tage nicht mehr nötig (Prüfung 06.11.26 –
            // sonst umging stored den Vornamen-Riegel in live_today_page).
            _storedSick = null;
          });
          // Krankheitstage je Kind für die Sammelmeldung merken
          // (absence_days.dart): Die Essens-Zeilen entstehen im Hintergrund
          // ohne Meldungsliste. Kinder aus dem Unterricht (lastKids); ohne
          // sie bleibt die alte Ablage.
          final p = _lessons.parser;
          final kids = p is LessonsParentAwareParser
              ? p.lastKids
              : const <ChildLessons>[];
          if (st != null && kids.isNotEmpty) {
            storeSickDays(st, absenceSickDaysByKid(list, kids, DateTime.now()));
          }
        }
      } catch (_) {
        // Abruf gescheitert (Netz, Seite ohne Formular): gemerkte
        // Krankheitstage statt keiner (Prüfung 06.11.26). Ursache: Ohne
        // Liste glich die App Plan- und Essenszeilen der Sammelmeldung gar
        // nicht mehr ab (live_today_page.dart absKnown) – erledigte Zeilen
        // blieben bis zum nächsten Hintergrund-Lauf stehen.
        if (mounted && _extrasFor == forAccount && _absences == null) {
          setState(
            // Ohne Einstellungen nichts setzen: eine leere Map gäbe den
            // Abgleich frei, ohne etwas zu wissen.
            () => _storedSick = st == null
                ? null
                : readSickDays(st, DateTime.now()),
          );
        }
      }
    }
    if (!mounted) return;
    final showPhotos = showPhotoFor(
      ref.read(sharedOverAccountSettingsProvider),
      TypedSettings.account(
        ref.read(lanisDatabaseProvider),
        session.account.localId,
      ),
      session.account.localId,
    );
    if (!showPhotos) {
      if (_photo != null && mounted) setState(() => _photo = null);
      return;
    }
    if (session.accountTypeOrNull != AccountType.student) return;
    final Directory cache;
    try {
      final dir = ref.read(storageManagerProvider)?.getDocumentCacheDirectory();
      if (dir == null) return;
      cache = dir;
    } catch (_) {
      return;
    }
    final bytes = await loadProfilePhoto(session, cache, force: force);
    if (mounted) setState(() => _photo = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).asData?.value;
    final supported = ref.watch(supportedAppletPhpUrlsProvider);
    final account = ref.watch(activeAccountProvider);
    if (session == null || account == null) {
      return LiveData(snapshot: null, child: widget.child);
    }
    _readSettings(account.localId);
    _tt.attach(ref.watch(timetableParserProvider), _changed);
    _lessons.attach(ref.watch(lessonsStudentParserProvider), _changed);
    _subs.attach(ref.watch(substitutionsParserProvider), _changed);
    _recordSubstitutions();
    _cal.attach(ref.watch(calendarParserProvider), _changed);
    _recordPlanSeen(supported);
    _conv.attach(ref.watch(conversationsParserProvider), _changed);

    _supported = supported;
    final key = {'${account.localId}', ...supported};
    if (!_setEquals(key, _loadedFor)) {
      _loadedFor = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loader.run();
      });
    }

    final lessonsParser = _lessons.parser;
    final kids = lessonsParser is LessonsParentAwareParser
        ? lessonsParser.lastKids
        : const <ChildLessons>[];

    // Katalog der Schule (school_times_catalog.dart); ein const-Wert, daher
    // bleibt sameLiveData (family.dart, identical) ohne eigenes Flag stabil.
    final catalogTimes = catalogLessonTimes('${account.schoolID}');
    // Für Namen ohne Kürzel (Absender, Verlauf): aus Kursen und eigenen
    // Namen lernen (NameRepairs); gleiche Eingaben kosten nichts.
    NameRepairs.global.learnFor(
      '${account.localId}',
      _lessons.feed.content ?? const [],
      _names,
    );
    final snapshot = LiveSnapshot(
      session: session,
      supported: supported,
      timetable: _tt.feed,
      lessons: _lessons.feed,
      substitutions: _subs.feed,
      substitutionHistory: _subsHistory,
      planSeen: _planSeen,
      calendar: _cal.feed,
      conversations: _conv.feed,
      userChoice: _choice,
      ownNames: _names,
      // Alle Setter: nach dem Abbau nichts tun (wie setHomework, Absturz
      // 9349). Ursache (Prüfbefund 12.12.26): Blätter und Dialoge im
      // App-Navigator überleben den Abbau dieser Seite (Konto entfernt) und
      // riefen danach setState bzw. ref.
      setUserChoice: (c) {
        if (!mounted) return;
        setState(() => _choice = {...c});
        _write(groupChoiceSetting, c);
      },
      setOwnNames: (n) {
        if (!mounted) return;
        setState(() => _names = {...n});
        _write(teacherNamesSetting, n);
      },
      nameTeacher: (kz, name) {
        if (!mounted) return;
        final n = {..._names};
        if (name.isEmpty) {
          n.remove(kz);
        } else {
          n[kz] = name;
        }
        setState(() => _names = n);
        _write(teacherNamesSetting, n);
      },
      refresh: () {
        _rereadScan();
        _userPass = true;
        return _loader.run(force: true);
      },
      mensa: _mensa,
      lessonTimes: _times ?? catalogTimes,
      lessonTimesFromSchool: _times == null && catalogTimes != null,
      setLessonTimes: (v) {
        if (!mounted) return;
        setState(() => _times = v);
        _write(lessonTimesSetting, v?.toMap() ?? const {});
      },
      courseScan: _scan,
      // Die Notenübersicht ruft das am Ende ihres Ladens auf – dann kann
      // diese Seite schon abgebaut sein (Kontowechsel); ohne die Prüfung
      // käme ref nach dem Abbau (Absturz 9349).
      homework: _homework,
      setHomework: (update) {
        if (!mounted) return;
        final v = update(_homework);
        setState(() => _homework = v);
        ref
            .read(accountSpecificSettingsProvider)
            ?.setString(homeworkLedgerSetting, v.encode());
      },
      setCourseScan: (v) {
        if (!mounted) return;
        setState(() => _scan = v);
        final st = ref.read(accountSpecificSettingsProvider);
        if (st != null) storeCourseScan(st, v);
      },
      accountKey: '${account.localId}',
      setMensaUrl: (kid, u) async {
        if (!mounted) return;
        // Andere oder keine Adresse: gemerkte Anmeldung beim Caterer gehört
        // zur alten Seite und wird gelöscht (mensa_login.dart). Auch ein
        // anderer Mandant derselben Plattform zählt als Wechsel
        // (mensaOtherPage, mensaCatererForUrl; getrennte Kundenkonten je
        // Mandant, mensa_catalog.dart).
        final before = _mensa.of(kid);
        final next = _mensa.withUrl(kid, u);
        final after = next.of(kid);
        final changed =
            mensaOtherPage(before, after) ||
            mensaCatererForUrl(before) != mensaCatererForUrl(after);
        setState(() => _mensa = next);
        final s = ref.read(accountSpecificSettingsProvider);
        s?.setString('fork/$mensaUrlsSetting', next.encode());
        // Alte Kontoadresse nur löschen, wenn MensaAddresses sie verwirft.
        if (next.legacy == null) s?.setString('fork/$mensaUrlSetting', null);
        if (changed) {
          // Auch die gemerkten Wochen samt Wochenseite des alten Caterers
          // (MealCache.forget, mealBaseUrl – Rückmeldung 28.10.26).
          MealCache.instance.forget('${account.localId}:$kid');
          await forgetMensaLogin('${account.localId}:$kid');
        }
      },
      refreshMessages: () =>
          _loader.run(force: true, only: const {'nachrichten.php'}),
      kids: kids,
      classChoice: _class,
      classExpired: _classExpired,
      photo: _photo,
      electionOpen: _electionOpen,
      absences: _absences,
      absencesAt: _absencesAt,
      storedSickDays: _storedSick,
      setClass: (name) {
        final s = ref.read(accountSpecificSettingsProvider);
        if (s == null || !mounted) return;
        final c = storeClass(s, name);
        setState(() {
          _class = c;
          _classExpired = false;
        });
      },
    );
    // Vorname für die Hinweise im Hintergrund merken (kid_name.dart);
    // schreibt nur bei Änderung.
    final name = snapshot.firstName;
    if (name.isNotEmpty && name != _namedAs) {
      final st = ref.read(accountSpecificSettingsProvider);
      if (st != null) {
        rememberKidName(st, name);
        rememberMealKid(st, snapshot.mensaKid);
        _namedAs = name;
      }
    }
    return LiveData(snapshot: snapshot, child: widget.child);
  }
}

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

class LiveData extends InheritedWidget {
  const LiveData({super.key, required this.snapshot, required super.child});

  final LiveSnapshot? snapshot;

  static LiveSnapshot? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiveData>()?.snapshot;

  @override
  bool updateShouldNotify(LiveData oldWidget) => true;
}

/// Klasse des Kindes: der eigene Eintrag (class_choice.dart), sonst die
/// erkannte ([detectedClassName]).
String liveClassName(LiveSnapshot s) =>
    s.classChoice?.name ?? detectedClassName(s);

/// Fotos aus dem Portal zeigen – bis 9551 eine Einstellung für alle Kinder
/// (Einstellungen → Darstellung); jetzt nur noch Vorgabe für Kinder ohne
/// eigene Wahl ([showPhotoFor]).
const showPhotosSetting = 'fork/show-photos';

/// Eigene Wahl je Konto (Einstellungen → Kind, Wunsch 09.12.26) in den
/// Einstellungen des Kontos. Ursache für den Ort (Prüfung 09.12.26): In den
/// geräteweiten Einstellungen (9556–9558, [showPhotoKey]) ging die Wahl
/// beim Gerätewechsel verloren – übertragen werden nur Konto-Einstellungen
/// (settings_transfer.dart transferKeys).
const showPhotoSetting = 'fork/show-photo';

/// Frühere Ablage je Konto in den geräteweiten Einstellungen (9556–9558);
/// nur noch gelesen und beim Ändern oder Abmelden gelöscht.
String showPhotoKey(int accountId) => 'fork/show-photo/$accountId';

/// Profilfoto dieses Kontos zeigen? Eigene Wahl (Konto, sonst frühere
/// Ablage), sonst die frühere Einstellung für alle, sonst an. Ursache
/// (Wunsch 09.12.26): Ein Kind will sein Foto vielleicht nicht in der App
/// sehen, das Geschwister schon. Nur Schülerkonten haben ein Foto.
bool showPhotoFor(
  TypedSettings shared,
  TypedSettings? account,
  int accountId,
) =>
    account?.getBool(showPhotoSetting) ??
    shared.getBool(showPhotoKey(accountId)) ??
    shared.getBool(showPhotosSetting) ??
    true;

/// Wahl speichern: am Konto, die frühere Ablage weg.
void storeShowPhoto(
  TypedSettings shared,
  TypedSettings account,
  int accountId,
  bool v,
) {
  account.setBool(showPhotoSetting, v);
  shared.setBool(showPhotoKey(accountId), null);
}

/// Von der App erkannte Klasse: aus den Benutzerdaten, sonst aus den
/// Kursnamen (classFromCourses, Ursache dort); '' = unbekannt.
String detectedClassName(LiveSnapshot s) => (s.session.userData['klasse'] ?? '')
    .trim()
    .ifEmptyThen(() => classFromCourses(s.courseNames));

extension on String {
  String ifEmptyThen(String Function() other) => isEmpty ? other() : this;
}

/// Plan und automatische Gruppenwahl, sobald der Stundenplan da ist.
/// [fallbackName]: Anzeige, solange der Vorname unbekannt ist („Dein Kind“).
({KidPlan plan, GroupChoice auto})? livePlanOf(
  LiveSnapshot s, {
  String fallbackName = '',
  int colorIndex = 0,
}) {
  final tt = s.timetable.content;
  if (tt == null) return null;
  final r = livePlan(
    tt: tt,
    lessons: s.lessons.content ?? const [],
    firstName: s.firstName.isEmpty ? fallbackName : s.firstName,
    colorIndex: colorIndex,
    lessonTimes: s.lessonTimes,
    lessonTimesFromSchool: s.lessonTimesFromSchool,
    kids: s.kids,
  );
  return (plan: r.plan.withTeacherNames(s.ownNames), auto: r.auto);
}

/// Wartet auf [LiveData] und den Stundenplan; zeigt sonst Laden, Fehler mit
/// „Erneut versuchen“ oder den Hinweis, dass die Schule keinen Plan anbietet.
class LiveGate extends StatelessWidget {
  const LiveGate({
    super.key,
    required this.builder,
    this.needsTimetable = true,
  });

  final Widget Function(BuildContext context, LiveSnapshot s) builder;
  final bool needsTimetable;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final s = LiveData.of(context);
    if (s == null) return const Center(child: CircularProgressIndicator());
    if (!needsTimetable) return builder(context, s);
    // „Alle“ (kein Rahmen eines einzelnen Kontos, FamilyMember.around): Der
    // Plan muss nicht vom aktiven Konto kommen. Ursache (Rückmeldung
    // 16.12.26, Pixel): War ein Lehrerkonto aktiv, zeigte „Heute → Alle“
    // nur „Stundenplan … gibt es für Lehrkräfte noch nicht“ statt der Karten
    // der Kinder – geprüft wurde allein das aktive Konto. Jetzt prüft das
    // Tor das erste Konto, das einen Plan anbietet; die Seite selbst lässt
    // Konten ohne Plan weg (LiveTodayPage._kidOf, LiveCalendarPage). Der
    // Kalender liegt nie im Rahmen eines Kontos; für ihn gilt das immer.
    // Der Builder bekommt weiter das aktive Konto.
    // Grenze: Lädt dessen Plan noch oder scheitert er, zeigt das Tor das,
    // auch wenn ein weiteres Konto schon einen Plan hätte.
    final g =
        FamilyMember.around(context) != null || s.offers('stundenplan.php')
        ? s
        : FamilyData.of(context)
                  .map((m) => m.snapshot)
                  .where((x) => x.offers('stundenplan.php'))
                  .firstOrNull ??
              s;
    if (!g.offers('stundenplan.php')) {
      // Lehrkräfte: Die Schule bietet den Plan an, die App liest ihn nur noch
      // nicht (liblanis Applets.timetable nur Schüler; Nachprüfung 5.2).
      return LiveMessage(
        text: g.session.accountTypeOrNull == AccountType.teacher
            ? t.timetableTeacherNotYet
            : t.noTimetable,
        style: k.meta,
      );
    }
    if (g.timetable.content == null) {
      if (g.timetable.failed) {
        return LiveMessage(
          text: g.timetable.offline
              ? t.offlineNothingSaved
              : withReason(t, t.timetableFailed, g.timetable.error),
          style: k.meta,
          action: Wrap(
            children: [
              ?pageReportButton(
                context,
                session: g.session,
                phpUrl: 'stundenplan.php',
                error: g.timetable.error,
              ),
              TextButton(
                onPressed: g.refresh,
                child: Text(t.retry, style: k.link),
              ),
            ],
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    return builder(context, s);
  }
}

class LiveMessage extends StatelessWidget {
  const LiveMessage({required this.text, required this.style, this.action});

  final String text;
  final TextStyle style;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(Sp.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: style),
          ?action,
        ],
      ),
    ),
  );
}

/// Ungelesene, nicht ausgeblendete Nachrichten laut Übersicht.
int liveUnreadMessages(LiveSnapshot s) => [
  for (final e in s.conversations.content ?? const <OverviewEntry>[])
    if (e.unread && !e.hidden) e,
].length;

/// Was beim Zurückkehren in die App passiert (LiveDataScope
/// didChangeAppLifecycleState).
enum ResumeAction { none, checkSession, reload }

/// Ab dieser Zeit im Hintergrund prüft die Rückkehr die Anmeldung. Länger
/// als ein Takt der Sitzungs-Erhaltung (forkKeepAliveInterval, 90 s):
/// Kürzere Pausen hält sie selbst wach.
const resumeSessionCheckAfter = Duration(minutes: 2);

/// [ResumeAction.reload], wenn der letzte Abruf älter als [period] ist (oder
/// keiner war); sonst [ResumeAction.checkSession], wenn die App länger als
/// [resumeSessionCheckAfter] im Hintergrund war ([awaySince]).
ResumeAction onResume({
  required DateTime? lastLoad,
  required DateTime? awaySince,
  required DateTime now,
  required Duration period,
}) {
  if (lastLoad == null || now.difference(lastLoad) > period) {
    return ResumeAction.reload;
  }
  if (awaySince != null &&
      now.difference(awaySince) > resumeSessionCheckAfter) {
    return ResumeAction.checkSession;
  }
  return ResumeAction.none;
}

/// Abgelehnte Neuanmeldung aus einem Abruf: fetchData (liblanis
/// applet_parser.dart) wirft sie nicht, sondern meldet sie als Fehler-Antwort
/// (latestResponse). null = keine, oder die Antwort ist nicht neu
/// ([before] identisch – fetchData hat nichts geholt, ein alter Fehler zählt
/// nicht ein zweites Mal).
///
/// Ursache (Prüfbefund 9568): Der Zweig in _run für WrongCredentials und
/// LoginTimeout griff bei Abrufen nie. Mit der Anmeldeprüfung beim
/// Zurückkehren in die App (onResume) hätte ein anderswo geändertes
/// Passwort je Rückkehr und Konto zwei falsche Anmeldungen geschickt
/// (Vertretungsplan, dann Nachrichten) – bis zur Sperre des Portals. Jetzt
/// merkt sich login_guard.dart die Ablehnung und die übrigen Quellen
/// entfallen.
Object? loginRefusal(FetcherResponse? before, FetcherResponse? after) {
  if (after == null || identical(before, after)) return null;
  final e = after.error?.exception;
  return e is WrongCredentialsException || e is LoginTimeoutException
      ? e
      : null;
}
