import '../../data_storage.dart' show offersStorage;
import '../storage/storage_page.dart';
import '../nav.dart' show pushInTab;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liblanis/liblanis.dart'
    show
        accountsProvider,
        activeAccountProvider,
        sharedOverAccountSettingsProvider;

import 'package:lanis/applets/external_definitions.dart';
import 'package:lanis/fork/start.dart';
import 'package:lanis/utils/deep_link.dart';

import '../../l10n/l10n.dart';
import '../../report_relay.dart';
import '../today/auto_report_prompt.dart' show reportOs;
import '../../school_apps.dart';
import '../../school_links.dart';
import '../courses/grades_request.dart';
import '../courses/course_detail_page.dart';
import '../courses/courses_page.dart';
import '../courses/homework_due.dart'
    show liveOpenHomework, liveOpenSubmissions;
import '../courses/live_courses_page.dart';
import '../kit.dart';
import '../live/family.dart';
import '../../widget/home_widget_sync.dart' show HomeWidgetSync;
import '../../widget/widget_launch.dart';
import '../live/live_data.dart';
import '../messages/live_messages_page.dart';
import '../messages/messages_page.dart';
import '../mensa/meal_hub_page.dart';
import '../more/more_page.dart';
import '../more/video_conference_page.dart';
import '../../video_conference.dart' show videoModule;
import '../more/portal_app_page.dart';
import '../plan/live_plan_page.dart';
import '../settings/settings_page.dart';
import '../plan/plan_model.dart' show GroupChoice, effectiveChoice;
import '../today/today_from_lanis.dart'
    show applySubstitutions, shortSchoolName;
import '../plan/plan_page.dart';
import '../today/live_today_page.dart';
import '../today/today_model.dart';
import '../today/today_page.dart';
import 'demo_courses.dart';
import 'demo_family.dart';
import 'demo_plan.dart';
import '../../mail/mail_access.dart' show mailStoreIn;
import '../../mail/mail_store.dart' show mailRevision;
import '../../mail/payment_request.dart' show paymentRevision;
import 'package:lanis/utils/safe_launch.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../messages/messages_request.dart';
import '../messages/payments_page.dart' show paymentsSummary;
import '../messages/payments_route.dart' show livePaymentEntries, openPayments;
import '../../portal_extras.dart' show electionModule;

/// Bereiche der Leiste (Konzept 17.10.26, Variante A): jedes Ding hat genau
/// eine Heimat – Kalender (alles mit Datum: Stunden, Vertretungen, Termine),
/// Unterricht (alles am Kurs), Nachrichten, Mehr (Dienste). „Heute“ besitzt
/// nichts Eigenes, es zeigt nur Auszüge, die in ihre Heimat führen.
enum ShellTab { today, calendar, courses, messages, more }

/// Neue Oberfläche.
///
/// Ursache: Gestaltung braucht Abnahme auf dem Gerät (Pixel 9a). Grenze: Aus
/// den Einstellungen geöffnet zeigt sie echte Daten ([LiveDataScope]), in
/// Tests erfundene ([demoFamily], [demoPlans]).
class PreviewShell extends StatefulWidget {
  const PreviewShell({super.key, this.liveData = false, this.asRoot = false});

  /// Echte Daten des angemeldeten Kontos. Tests und Bildschirmfotos: false
  /// (Beispieldaten, ohne Portal und ohne ProviderScope).
  final bool liveData;

  /// Als Startseite (Route [forkHomePath]) statt über den Einstellungen
  /// geöffnet: bisherige Bereiche werden darüber gelegt (push), statt die
  /// neue Oberfläche zu schließen.
  final bool asRoot;

  @override
  State<PreviewShell> createState() => _PreviewShellState();
}

class _PreviewShellState extends State<PreviewShell> {
  ShellTab _tab = ShellTab.today;

  @override
  void initState() {
    super.initState();
    // Fork (26.10.26): neue Fehler melden, falls zugestimmt
    // (report_relay.dart). Nach dem ersten Bild, damit der Start nicht
    // wartet; ohne Dienst oder Zustimmung tut es nichts.
    if (widget.liveData) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          flushErrorReports(
            ProviderScope.containerOf(
              context,
            ).read(sharedOverAccountSettingsProvider),
            os: reportOs(),
          );
        } catch (_) {}
      });
    }
  }

  /// Ein Navigator je Reiter (Entscheidung 17.10.26: Leiste auch auf
  /// Unterseiten). Ursache: Mit einem gemeinsamen Navigator lag jede
  /// Unterseite über der Leiste. Jetzt öffnen Lese-Seiten im Reiter, der sich
  /// seinen Verlauf merkt; Eingabe-Seiten gehen über die ganze App
  /// (nav.dart, pushFullScreen). Grenze: Ein Reiter wird erst beim ersten
  /// Besuch gebaut ([_visited]), damit der Start nicht alle Bereiche lädt.
  final _navKeys = {
    for (final t in ShellTab.values) t: GlobalKey<NavigatorState>(),
  };
  final _visited = <ShellTab>{ShellTab.today};
  int _revision = 0;

  /// „Alle Termine“ auf Heute: Kalender in der Ansicht „Termine“ öffnen
  /// (PlanPage.viewRequest).
  final _calendarView = ValueNotifier<PlanView?>(null);
  final _calendarDay = ValueNotifier<DateTime?>(null);

  @override
  void dispose() {
    _calendarView.dispose();
    _calendarDay.dispose();
    super.dispose();
  }

  /// Kalender „Tag“ für [day] (null = heute).
  void _openDay([DateTime? day]) {
    _calendarDay.value = day;
    _calendarView.value = PlanView.day;
    _navKeys[ShellTab.calendar]!.currentState?.popUntil((r) => r.isFirst);
    _select(ShellTab.calendar);
  }

  /// „Unterricht · Arbeiten & Noten“ (grades_request.dart).
  void _openExams() {
    gradesRequest.value = true;
    _navKeys[ShellTab.courses]!.currentState?.popUntil((r) => r.isFirst);
    _select(ShellTab.courses);
  }

  /// Tipp im Startbildschirm-Widget (widget_launch.dart, Entwurf 10) oder
  /// auf eine Benachrichtigung (notify_launch.dart, Wunsch 06.11.26): das
  /// Kind ist schon gewählt, hier nur Reiter bzw. Seite. Essen ohne
  /// eingetragene Mensa führt nach Heute (dort steht, wie man sie einträgt);
  /// Dateispeicher ohne bekanntes Konto (nach der Wartezeit in
  /// widget_launch.dart, _waitForKid) oder ohne das Modul nach „Mehr“.
  void _onWidgetTarget(BuildContext context, WidgetLaunch l) {
    switch (l.target) {
      case WidgetTarget.calendar:
        _openEvents();
      case WidgetTarget.storage:
        final m = FamilyData.of(
          context,
        ).where((x) => x.accountId == l.account).firstOrNull;
        final s = m?.snapshot;
        _navKeys[ShellTab.more]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.more);
        if (m == null || s == null) return;
        if (!offersStorage(s.session.travelMenu)) return;
        // Nach dem nächsten Bild: Ein noch nie geöffneter Reiter baut seinen
        // Navigator erst jetzt (_visited). Navigator des Reiters „Mehr“ wie
        // der Eintrag dort (_liveEntries), mit dem Konto ausdrücklich: Sein
        // eigener Kontext liegt über FamilySwitch und kennt kein Kind.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final nav = _navKeys[ShellTab.more]!.currentState;
          if (!mounted || nav == null) return;
          pushInTab<void>(
            nav.context,
            (_) => LiveStoragePage(subtitle: shortSchoolName(s.schoolName)),
            kidChips: true,
            member: m,
          );
        });
      case WidgetTarget.today:
        _navKeys[ShellTab.today]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.today);
      case WidgetTarget.messages:
        // Sammelmeldung nur mit neuen Nachrichten (summary.dart,
        // summaryLaunch; Rückmeldung 08.12.26).
        _navKeys[ShellTab.messages]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.messages);
        // Erst nach dem nächsten Bild: Die Kindwahl „Alle“ (widget_launch.dart)
        // baut die Liste neu auf; früher gesetzt, nähme die alte Liste des
        // einen Kindes den Auftrag (Nachprüfung 08.12.26).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) messagesRequest.value = true;
        });
      case WidgetTarget.payments:
        // Sammelmeldung nur mit Zahlungen: gleich die Übersicht, unter
        // „Mehr“ wie der Eintrag dort (Abnahme 09.12.26: der Reiter
        // „Zahlungen“ in „Post“ entfiel). Alle Kinder der Familie – die
        // Übersicht nennt je Zahlung das Kind. Nach dem nächsten Bild wie
        // beim Dateispeicher: Ein noch nie geöffneter Reiter baut seinen
        // Navigator erst jetzt (_visited).
        final members = FamilyData.of(context);
        _navKeys[ShellTab.more]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.more);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final nav = _navKeys[ShellTab.more]!.currentState;
          if (!mounted || nav == null) return;
          openPayments(nav.context, members);
        });
        // Ist „Mehr“ schon offen, baut _select nichts neu auf; ohne Bild
        // wartete der Rückruf (Nachprüfung 09.12.26).
        WidgetsBinding.instance.scheduleFrame();
      case WidgetTarget.election:
        // „Wahl offen“ (notify_task.dart _electionNews, Wunsch 08.12.26):
        // das Wahltool des Kindes als Portalseite in der App, unter „Mehr“
        // wie dort. Grenze: Führt das Portal kein Wahltool (mehr) im Menü
        // oder ist das Kind unbekannt, bleibt es bei „Mehr“.
        final m = FamilyData.of(
          context,
        ).where((x) => x.accountId == l.account).firstOrNull;
        final s = m?.snapshot;
        _navKeys[ShellTab.more]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.more);
        if (m == null || s == null) return;
        final app = schoolApps(s.session.travelMenu).values
            .expand((x) => x)
            .where((a) => a.module == electionModule)
            .firstOrNull;
        if (app == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final nav = _navKeys[ShellTab.more]!.currentState;
          if (!mounted || nav == null) return;
          pushInTab<void>(
            nav.context,
            (_) => PortalAppPage(app: app, session: s.session),
            kidChips: true,
            member: m,
          );
        });
      case WidgetTarget.exams:
        _openExams();
      case WidgetTarget.homework:
        _navKeys[ShellTab.courses]!.currentState?.popUntil((r) => r.isFirst);
        _select(ShellTab.courses);
      case WidgetTarget.meal:
        final members = FamilyData.of(context);
        final m = members.where((x) => x.accountId == l.account).firstOrNull;
        final s = m?.snapshot;
        _select(ShellTab.today);
        if (m == null || s == null || s.mensaUrl == null) return;
        openMensa(
          context,
          s,
          s.mensaKid,
          name: members.length > 1 ? s.firstName : null,
          colorIndex: m.colorIndex,
        );
    }
  }

  void _openEvents() {
    _calendarView.value = PlanView.events;
    _navKeys[ShellTab.calendar]!.currentState?.popUntil((r) => r.isFirst);
    _select(ShellTab.calendar);
  }

  /// Nur Tests/Beispieldaten: eigene Schriftstufe. Mit echten Daten setzt
  /// sie die App für alle Seiten (fork/ui/font_step.dart).
  final KitFontStep _font = KitFontStep.normal;

  final FamilyToday _data = demoFamily();
  final _plans = demoPlans();
  Map<int, GroupChoice> _choices = {};

  void _notYet(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$what – in der Vorschau noch ohne Funktion')),
      );
  }

  /// In eine bisherige Lanis-Ansicht wechseln. Als Startseite: darüber
  /// legen, „Zurück“ führt hierher. Aus den Einstellungen geöffnet (eigene
  /// Seite über dem Router): erst schließen, dann dorthin.
  void _goOld(String path) {
    final router = GoRouter.maybeOf(context);
    if (widget.asRoot) {
      router?.push(path);
      return;
    }
    Navigator.of(context).maybePop();
    router?.go(path);
  }

  /// Unterseiten aller Reiter außer dem gezeigten schließen – ein weiteres
  /// Konto wurde entfernt ([_AccountSwitchWatch.onRemoved]).
  ///
  /// Ursache (Prüfbefund 12.12.26): Eine offene Kursseite des entfernten
  /// Kindes blieb mit dessen Daten stehen und hing an seinem schon
  /// entsorgten Container – „Nachricht schreiben“ zeigte einen
  /// Fehlerbildschirm. Grenze: Der gezeigte Reiter bleibt (dort liegt die
  /// Kontenliste, aus der entfernt wurde); welche Seite zu welchem Konto
  /// gehört, wissen die Navigatoren nicht – deshalb alle übrigen.
  void _closeOtherSubpages() {
    for (final e in _navKeys.entries) {
      if (e.key != _tab) e.value.currentState?.popUntil((r) => r.isFirst);
    }
  }

  /// Alle Unterseiten der Reiter schließen (Kontowechsel, siehe
  /// [_AccountSwitchWatch]).
  void _closeSubpages() {
    for (final k in _navKeys.values) {
      k.currentState?.popUntil((r) => r.isFirst);
    }
  }

  /// Reiter wählen; erneutes Antippen des aktiven führt an seinen Anfang.
  void _select(ShellTab t) {
    if (t == _tab) {
      _navKeys[t]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _tab = t;
      _visited.add(t);
    });
  }

  /// Android-Zurück: erst im Reiter zurück, dann nach „Heute“, dann aus der
  /// App. Ursache: Als Startseite gibt es darunter nichts; ein Zurück aus
  /// „Kalender“ hätte die App sonst sofort geschlossen.
  void _back() {
    final nav = _navKeys[_tab]!.currentState;
    if (nav != null && nav.canPop()) {
      nav.maybePop();
    } else if (_tab != ShellTab.today) {
      _select(ShellTab.today);
    } else if (widget.asRoot) {
      SystemNavigator.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Widget _tabNavigator(ShellTab t) => _TabNavigator(
    navKey: _navKeys[t]!,
    // Builder mit Abhängigkeit von _ShellRevision: Die Startseite des
    // Reiters wird bei jedem Neuaufbau der Leiste neu gebaut. Ursache: Eine
    // Route baut ihren Inhalt sonst nur einmal – „Mehr“ und die Beispiel-
    // daten hingen dann am ersten Stand.
    root: Builder(
      builder: (c) {
        _ShellRevision.watch(c);
        return widget.liveData ? _liveBody(c, t) : _demoBody(t);
      },
    ),
  );

  static List<NavDest> _dest(ForkL10n t, [NavBadges b = const NavBadges()]) => [
    NavDest(Icons.home_outlined, Icons.home, t.navToday, alert: b.todayAlert),
    NavDest(Icons.calendar_month_outlined, Icons.calendar_month, t.navCalendar),
    NavDest(
      Icons.menu_book_outlined,
      Icons.menu_book,
      t.navCourses,
      count: b.homework,
    ),
    NavDest(
      Icons.chat_bubble_outline,
      Icons.chat_bubble,
      // Kurz „Post“ in der Leiste (Entscheidung 04.12.26): Mit
      // „Nachrichten“ bestimmte das längste Wort die gemeinsame Größe
      // (_labelScale) – alle Beschriftungen wurden kleiner und wuchsen bei
      // großer Schrift nicht mehr mit. Die Seite heißt weiter „Nachrichten“.
      t.navMessagesShort,
      count: b.unread,
      semanticLabel: t.navMessages,
    ),
    NavDest(Icons.more_horiz, Icons.more_horiz, t.navMore),
  ];

  /// Familie für „Essen und Caterer“; ohne FamilyData das aktive Konto.
  List<FamilyMember> _familyOr(BuildContext context, LiveSnapshot s) {
    final f = FamilyData.of(context);
    return f.isNotEmpty
        ? f
        : [FamilyMember(accountId: -1, snapshot: s, colorIndex: 0)];
  }

  /// Angebote der Schule je Rubrik aus der App-Liste des Portals
  /// (school_apps.dart), geöffnet angemeldet mit dem Konto des gewählten
  /// Kindes (PortalAppPage, Wunsch 14.11.26).
  List<MoreSection> _schoolSections(BuildContext context, LiveSnapshot? s) {
    if (s == null) return const [];
    return [
      for (final MapEntry(key: folder, value: apps) in schoolApps(
        s.session.travelMenu,
        otherFolder: context.t.otherFolder,
        shown: s.supported,
      ).entries)
        MoreSection(folder, schoolFolderIcon(folder), [
          for (final a in apps)
            MoreEntry(
              icon: schoolAppIcon(a),
              label: a.name,
              external: a.external,
              onTap: () {},
              // Mit dem Kontext der Unterseite öffnen (MoreEntry.open), über
              // pushInTab im Rahmen desselben Kindes.
              open: (ctx) {
                // Absolute https-Links der Schule öffnen seit 09.12.26
                // ebenfalls angemeldet in der App (PortalAppPage): Auch sie
                // können über die Anmeldung des Schulportals laufen, die in
                // Chrome beim falschen Kind landete (Rückmeldung 09.12.26).
                // Unverschlüsselte gehen an den Browser (schoolAppInApp).
                if (!schoolAppInApp(a)) {
                  final u = a.uri;
                  if (u != null) {
                    safeLaunchUrl(
                      u,
                      context: ctx,
                      mode: LaunchMode.externalApplication,
                    );
                  }
                  return;
                }
                // Videokonferenz als eigene Ansicht (Entwurf abgenommen
                // 07.12.26); alles andere als Portalseite in der App.
                if (a.module == videoModule) {
                  pushInTab<void>(
                    ctx,
                    (_) => VideoConferencePage(app: a, session: s.session),
                    kidChips: true,
                  );
                  return;
                }
                pushInTab<void>(
                  ctx,
                  (_) => PortalAppPage(app: a, session: s.session),
                  // Pillen oben: zeigt, welches Kind angemeldet ist; ein
                  // anderes Kind führt zurück (Nachprüfung 14.11.26).
                  kidChips: true,
                );
              },
            ),
        ]),
    ];
  }

  List<MoreEntry> _liveEntries(BuildContext context, LiveSnapshot? s) {
    if (s == null) return const [];
    final t = context.t;
    final store = mailStoreIn(context);
    final family = _familyOr(context, s);
    return [
      // „Zahlungen“ ganz oben (Abnahme 09.12.26): ein fester Ort, den auch
      // Eltern finden, die die App selten öffnen – mit Stand („2 ohne
      // Bestätigung · 3 bestätigt“) und allen früheren Zahlungen. Sobald
      // eine Adresse verbunden ist (MailStore.takesPayments, seit 9563 auch
      // an einem Schülerkonto), auch
      // ohne erkannte Zahlung: Dann sagt die Zeile „Noch keine Zahlung
      // erkannt“. Alle Kinder, nicht nur das gewählte – wie auf „Heute“.
      if (store.accounts().any((a) => store.takesPayments(a.address)))
        MoreEntry(
          icon: Icons.euro_symbol,
          label: t.payOverviewTitle,
          detail: paymentsSummary(t, livePaymentEntries(t, store, family)),
          onTap: () => openPayments(context, family),
        ),
      if (s.offers('abwesenheitsmeldung.php'))
        MoreEntry(
          icon: Icons.thermostat,
          label: t.reportSick,
          detail: t.reportSickDetail,
          onTap: () => openAbsence(context),
        ),
      // Alles zum Essen an einer Stelle (meal_hub_page.dart, Entwurf
      // 02.11.26 abgenommen) statt je Kind „Essen bestellen“ und „Mensa-
      // Adresse ändern“.
      MoreEntry(
        icon: Icons.restaurant_menu,
        label: t.mealHubTitle,
        detail: mealHubSummary(
          t,
          mealKids(_familyOr(context, s)),
          DateTime.now(),
        ),
        onTap: () => pushInTab<void>(context, (_) => const MealHubPage()),
      ),
      // Dateispeicher der Schule (data_storage.dart); öffnet im Rahmen des
      // gewählten Kontos (pushInTab), also auch für weitere Kinder.
      if (offersStorage(s.session.travelMenu))
        MoreEntry(
          icon: Icons.folder_copy_outlined,
          label: t.storageTitle,
          detail: t.storageDetail,
          onTap: () => pushInTab<void>(
            context,
            (_) => LiveStoragePage(subtitle: shortSchoolName(s.schoolName)),
            kidChips: true,
          ),
        ),
      // Moodle öffnet über den Router, also immer im aktiven Konto.
      if (offersMoodle(s.session.travelMenu) &&
          (FamilyMember.around(context)?.active ?? true))
        MoreEntry(
          icon: Icons.school_outlined,
          label: t.learningPlatform,
          onTap: () => _goOld(SettingsDeepLinks.moodle),
        ),
      // Schulportal im Browser und Einstellungen stehen seit 9553 in der
      // Kopfzeile (MorePage.onPortal/onSettings, Wunsch 09.12.26).
    ];
  }

  Widget _today(int? only) => LiveTodayPage(
    onlyAccount: only,
    onOpenCalendar: _openEvents,
    onOpenDay: _openDay,
    onOpenHomework: () => _select(ShellTab.courses),
    onOpenExams: _openExams,
    onOpenMessages: () => _select(ShellTab.messages),
  );

  Widget _liveBody(BuildContext context, ShellTab tab) {
    return switch (tab) {
      // „Alle“ vorn wie in Unterricht und Nachrichten (Rückmeldung
      // 20.10.26); ein Kind gewählt: nur dessen Karte und Termine.
      ShellTab.today => FamilySwitch(
        all: (_, _) => _today(null),
        child: Builder(
          builder: (c) => _today(FamilyMember.around(c)?.accountId),
        ),
      ),
      ShellTab.calendar => LiveCalendarPage(
        viewRequest: _calendarView,
        dayRequest: _calendarDay,
      ),
      // Je Kind getrennt; bei mehreren Konten mit Auswahl oben (family.dart).
      // „Alle“ vorn (Entwurf 20.10.26): Hausaufgaben, Arbeiten, Fehlstunden
      // aller Kinder; Fächer und Noten je Kind.
      ShellTab.courses => FamilySwitch(
        all: (context, members) => LiveAllCoursesPage(members: members),
        child: const LiveCoursesPage(),
      ),
      // „Alle“ vorn: Nachrichten aller Kinder in einer Liste (Wunsch 18.10.26).
      ShellTab.messages => FamilySwitch(
        all: (_, members) => LiveAllMessagesPage(members: members),
        child: const LiveMessagesPage(),
      ),
      ShellTab.more => FamilySwitch(
        // Neu aufbauen bei neuer Zahlung, Bestätigung oder Marke
        // (paymentRevision) und beim Verbinden oder Trennen einer Adresse
        // (mailRevision): die Zeile „Zahlungen“ nennt den Stand und steht
        // nur mit Elternadresse (Nachprüfung 09.12.26).
        child: ListenableBuilder(
          listenable: Listenable.merge([paymentRevision, mailRevision]),
          builder: (c, _) => MorePage(
            onPortal: () => openLanisDefinition.action?.call(c),
            onSettings: () => Navigator.of(c).push(
              MaterialPageRoute<void>(builder: (_) => const ForkSettingsPage()),
            ),
            entries: _liveEntries(c, LiveData.of(c)),
            sections: _schoolSections(c, LiveData.of(c)),
          ),
        ),
      ),
    };
  }

  Widget _demoBody(ShellTab tab) => switch (tab) {
    ShellTab.today => TodayPage(
      data: _data,
      onReportAbsence: (c) => _notYet('Krankmeldung für ${c.firstName}'),
      onOpenHomework: (_) => _select(ShellTab.courses),
      onOpenMessages: (_) => _select(ShellTab.messages),
      onOpenCalendar: _openEvents,
    ),
    ShellTab.calendar => PlanPage(
      plans: _plans,
      now: _data.now,
      initialChoices: _choices,
      onChoicesChanged: (c) => _choices = {
        for (final e in c.entries) e.key: {...e.value},
      },
      events: _data.week,
      viewRequest: _calendarView,
      dayRequest: _calendarDay,
    ),
    ShellTab.courses => Builder(
      builder: (c) => CoursesPage(
        items: demoCourses(),
        firstName: 'Lena',
        onOpen: (i) => Navigator.of(c).push(
          MaterialPageRoute<void>(
            builder: (_) => CourseDetailPage(
              course: CourseContext(
                title: i.title,
                fullName: i.fullName,
                teachers: [for (final n in i.teachers) ('', n)],
              ),
              load: ({required bool firstHalf}) async => demoDetailedLesson(i),
              onWrite: (_) {},
            ),
          ),
        ),
      ),
    ),
    ShellTab.messages => MessagesPage(
      items: demoMessages(),
      onCompose: () => _notYet('Neue Nachricht'),
    ),
    ShellTab.more => const MorePage(),
  };

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    // Schrift des Kits auch für Material-Bausteine (SnackBar, Knöpfe).
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    final system = mq.textScaler.scale(14) / 14;
    // Quer: Leiste links statt unten (Entwurf 14.11.26). Ursache: Unten
    // nahm sie mit Rand rund 120 von 411 dp Höhe (Pixel 9a). Auch auf dem
    // Tablet quer (Wunsch 14.11.26: „auf dem Tablet ebenfalls“); hoch bleibt
    // sie unten.
    final rail = isLandscape(context);
    final body = _ShellRevision(
      revision: ++_revision,
      child: IndexedStack(
        index: _tab.index,
        children: [
          for (final t in ShellTab.values)
            _visited.contains(t) ? _tabNavigator(t) : const SizedBox.shrink(),
        ],
      ),
    );
    Widget nav(Axis axis) => Builder(
      builder: (c) => FloatingNavBar(
        axis: axis,
        selected: _tab.index,
        items: _dest(
          c.t,
          widget.liveData ? familyBadges(c) : const NavBadges(),
        ),
        onSelect: (i) => _select(ShellTab.values[i]),
      ),
    );
    final scaffold = Scaffold(
      backgroundColor: k.p.bg,
      // Inhalt endet ÜBER der Leiste (kein extendBody). Ursache: Lief er
      // darunter weiter, schnitt die Pille beim Scrollen Stunden an
      // (Rückmeldung 16.10.26 zur Tagesansicht).
      extendBody: false,
      // _SideInset hält die Kameraaussparung frei (quer links oder
      // rechts); die Seiten selbst kennen keinen seitlichen Rand. Quer liegt
      // links die Leiste über dem Kamerarand.
      body: _SideInset(left: !rail, child: body),
      // Builder: liegt unter LiveDataScope (siehe unten), damit die Marken
      // die geladenen Daten lesen können.
      bottomNavigationBar: rail ? null : nav(Axis.horizontal),
    );
    // Quer: Leiste links AUSSERHALB des Scaffold. Ursache (Prüfbefund
    // 14.11.26): Im body schrumpfte sie mit der Tastatur
    // (resizeToAvoidBottomInset) und lief bis 31 px über; so überdeckt die
    // Tastatur sie wie unten die Pille. Immer dieselbe Row (Platzhalter
    // statt Leiste), damit beim Drehen nichts zwischen IndexedStack und
    // Navigator neu entsteht.
    final shell = Row(
      children: [
        if (rail)
          Material(color: k.p.bg, child: nav(Axis.vertical))
        else
          const SizedBox.shrink(),
        Expanded(
          // Die Seiten sehen als Bildschirmbreite nur ihren Platz neben der
          // Leiste (MediaQuery.size). Ursache (Nachprüfung 14.11.26,
          // Probebild 740 × 360 dp quer): Heute, Kalender und Kopfzeile
          // rechneten mit der vollen Breite – auf kleinen Handys standen
          // zwei Karten in ~290 dp, Text wurde abgeschnitten. EINE Stelle
          // statt LayoutBuilder in jeder Seite (ein LayoutBuilder um die
          // Kind-Pillen kam nicht zur Ruhe: ClaimedChips meldet sich nach
          // dem Bild an). Grenze: isLandscape liest deshalb die Größe des
          // Fensters (View), nicht MediaQuery.
          // Builder: die MediaQuery darunter (Schriftstufe der Vorschau),
          // nicht [mq] von oben – sonst ginge die Schriftstufe verloren.
          // Immer eingehängt, hoch nur ohne Abzug: Wechselte der Aufbau beim
          // Drehen, entstanden Scaffold, IndexedStack und die Navigatoren
          // der Reiter neu (Prüfbefund 14.11.26).
          child: Builder(
            builder: (c) {
              final m = MediaQuery.of(c);
              final w = rail
                  ? (m.size.width - FloatingNavBar.railExtent(m)).clamp(
                      0.0,
                      m.size.width,
                    )
                  : m.size.width;
              return MediaQuery(
                data: m.copyWith(size: Size(w, m.size.height)),
                child: scaffold,
              );
            },
          ),
        ),
      ],
    );
    return MediaQuery(
      data: widget.liveData
          ? mq
          : mq.copyWith(textScaler: TextScaler.linear(system * _font.factor)),
      child: Theme(
        data: theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: kitFont),
        ),
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: widget.liveData
              ? _AccountSwitchWatch(
                  onSwitch: _closeSubpages,
                  onRemoved: _closeOtherSubpages,
                  // Startbildschirm-Widget mit dem Stand der App
                  // (home_widget_sync.dart): unter FamilyScope, damit es
                  // jedes Konto der Familie erreicht.
                  child: LiveDataScope(
                    child: FamilyScope(
                      child: HomeWidgetSync(
                        child: WidgetLaunchHandler(
                          onTarget: _onWidgetTarget,
                          child: shell,
                        ),
                      ),
                    ),
                  ),
                )
              : shell,
        ),
      ),
    );
  }
}

/// Seitlicher Systemrand (Kameraaussparung im Querformat) für den Inhalt.
///
/// Ursache (Prüfung Querformat 14.11.26): Die Seiten setzen Titel und Karten
/// bis an den Rand; quer liegt die Kameralinse des Telefons aber links oder
/// rechts. Hier einmal für alle Reiter statt in jeder Seite. Der Rand wird
/// danach aus MediaQuery entfernt, damit innere SafeAreas ihn nicht doppelt
/// nehmen. [left] = false: links liegt schon die Leiste (Querformat).
class _SideInset extends StatelessWidget {
  const _SideInset({required this.left, required this.child});

  final bool left;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.only(left: left ? pad.left : 0, right: pad.right),
      child: MediaQuery.removePadding(
        context: context,
        removeLeft: true,
        removeRight: true,
        child: child,
      ),
    );
  }
}

/// Schwebende Leiste (Pille) aus dem Entwurf A + C; quer (Handy und Tablet)
/// senkrecht links ([axis] vertikal, Entwurf 14.11.26).
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.selected,
    required this.items,
    required this.onSelect,
    this.axis = Axis.horizontal,
  });

  final int selected;
  final List<NavDest> items;
  final ValueChanged<int> onSelect;
  final Axis axis;

  /// Breite der senkrechten Leiste samt Rändern (wie [_rail]: Abstand +
  /// linker Systemrand + Pille + Abstand rechts).
  static double railExtent(MediaQueryData mq) =>
      Sz.navMargin + mq.padding.left + Sz.navRailWidth + Sp.s;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    if (axis == Axis.vertical) return _rail(context, k);
    final inset = MediaQuery.paddingOf(context).bottom;
    // Fläche um die Pille in Seitenfarbe, damit nichts durchscheint.
    return ColoredBox(
      color: k.p.bg,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Sz.navMargin,
          Sp.s,
          Sz.navMargin,
          Sz.navBottom + inset,
        ),
        // Tablet: mittig und höchstens Sz.navMaxWidth breit. Ursache
        // (Bildschirmfoto Tablet 30.10.26): Über die ganze Breite lagen die
        // fünf Ziele weit auseinander.
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Sz.navMaxWidth),
            child: Container(
              height: Sz.navHeight,
              padding: const EdgeInsets.symmetric(horizontal: Sp.s),
              decoration: BoxDecoration(
                color: k.p.navBg,
                borderRadius: BorderRadius.circular(Rad.nav),
                boxShadow: k.navShadow,
              ),
              // Jedes Ziel bekommt ein Fünftel der Breite. Ursache: Mit freier
              // Breite lief die Leiste bei großer Systemschrift um bis zu 220 px
              // über („Nachrichten“, Test today_page_test, Schrift ×1,3).
              child: LayoutBuilder(
                builder: (context, c) {
                  final scale = _labelScale(
                    context,
                    k,
                    c.maxWidth / items.length - 2 * Sp.xs,
                  );
                  return Row(
                    children: [
                      for (final (i, d) in items.indexed)
                        Expanded(
                          child: _NavItem(
                            icon: i == selected ? d.iconSelected : d.icon,
                            label: d.label,
                            semanticLabel: d.semanticLabel,
                            selected: i == selected,
                            count: d.count,
                            alert: d.alert,
                            labelScale: scale,
                            onTap: () => onSelect(i),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on FloatingNavBar {
  /// Gemeinsamer Faktor für ALLE Beschriftungen: so weit verkleinert, dass
  /// die breiteste (fett wie gewählt) in [avail] passt, höchstens 1.
  /// Ursache (Rundgang 04.12.26, Wunsch Reinhard): Jede Beschriftung
  /// schrumpfte einzeln per FittedBox – „Nachrichten“ stand kleiner da als
  /// „Heute“, bei großer Schrift deutlich. Grenze: Die FittedBox in
  /// [_NavItem] bleibt für die Höhe (quer, sehr große Schrift).
  double _labelScale(BuildContext context, Kit k, double avail) {
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final d in items) {
      final tp = TextPainter(
        text: TextSpan(text: d.label, style: k.navLabel(true)),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (tp.width > widest) widest = tp.width;
      tp.dispose();
    }
    if (widest <= 0 || avail <= 0) return 1;
    return (avail / widest).clamp(0.0, 1.0);
  }

  /// Senkrechte Pille links. Der linke Systemrand (Kamera) kommt zum Abstand
  /// hinzu; oben und unten die Systemleisten. Jedes Ziel bekommt ein Fünftel
  /// der Höhe – wie unten ein Fünftel der Breite, damit große Systemschrift
  /// nicht überläuft (Beschriftung schrumpft per FittedBox in _NavItem).
  Widget _rail(BuildContext context, Kit k) {
    final pad = MediaQuery.paddingOf(context);
    final scale = _labelScale(context, k, Sz.navRailWidth - 2 * Sp.xs);
    return ColoredBox(
      color: k.p.bg,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Sz.navMargin + pad.left,
          Sp.s + pad.top,
          Sp.s,
          Sp.s + pad.bottom,
        ),
        // Mittig und höchstens Sz.navRailMaxHeight hoch (Tablet quer).
        child: Center(
          widthFactor: 1,
          child: Container(
            width: Sz.navRailWidth,
            constraints: const BoxConstraints(maxHeight: Sz.navRailMaxHeight),
            padding: const EdgeInsets.symmetric(vertical: Sp.s),
            decoration: BoxDecoration(
              color: k.p.navBg,
              borderRadius: BorderRadius.circular(Rad.nav),
              boxShadow: k.navShadow,
            ),
            child: Column(
              children: [
                for (final (i, d) in items.indexed)
                  Expanded(
                    child: Center(
                      child: _NavItem(
                        icon: i == selected ? d.iconSelected : d.icon,
                        label: d.label,
                        semanticLabel: d.semanticLabel,
                        selected: i == selected,
                        count: d.count,
                        alert: d.alert,
                        labelScale: scale,
                        onTap: () => onSelect(i),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
    this.alert = false,
    this.labelScale = 1,
    this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int count;
  final bool alert;

  /// Gemeinsamer Verkleinerungsfaktor aller Ziele (FloatingNavBar).
  final double labelScale;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final fg = selected ? k.p.onNavSelected : k.p.muted;
    return Semantics(
      selected: selected,
      button: true,
      label: semanticLabel ?? label,
      // excludeSemantics verwirft die Tipp-Aktion der InkWell darunter;
      // onTap hier hält den Knopf für Schalterbedienung und Voice Access
      // antippbar (Nachprüfung 09.12.26, wie combined_messages.dart).
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Rad.navItem),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.xs,
            vertical: Sp.xs + Sp.xxs,
          ),
          decoration: BoxDecoration(
            color: selected ? k.p.navSelected : null,
            borderRadius: BorderRadius.circular(Rad.navItem),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: Sz.navIcon, color: fg),
                  if (alert || count > 0)
                    Positioned(
                      right: -Sp.s - 1,
                      top: -Sp.xs - 1,
                      child: _Badge(text: alert ? '!' : '$count', alert: alert),
                    ),
                ],
              ),
              const SizedBox(height: Sp.xxs),
              // Zu lange Beschriftung wird verkleinert, nie abgeschnitten
              // oder umgebrochen („Stundenpla-n“ im Lanis-Original) – in der
              // Breite UND in der Höhe: Flexible gibt der FittedBox die
              // Resthöhe der festen Pille (Sz.navHeight bzw. ein Fünftel der
              // Leiste). Ursache (Nachprüfung 14.11.26): Vorher galt überall
              // fest höchstens ×1,3 der Systemschrift, obwohl unten rund
              // 28 dp für die Zeile frei sind (64 − 12 Rand − 22 Symbol − 2)
              // und die Leiste quer mehr hat; nötig war eine Grenze nur bei
              // ×1,82 (1 px Überlauf, Test shell_nav_test). Jetzt wächst die
              // Schrift, so weit Platz ist. Grenze: Quer unter rund 200 dp
              // Fensterhöhe passen schon Symbol und Abstand nicht mehr
              // (Prüfbefund 14.11.26: 7 px Überlauf, vorher bis 23 px).
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: k
                        .navLabel(selected)
                        .copyWith(
                          fontSize: k.navLabel(selected).fontSize! * labelScale,
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ein Ziel der unteren Leiste mit optionaler Marke.
class NavDest {
  const NavDest(
    this.icon,
    this.iconSelected,
    this.label, {
    this.count = 0,
    this.alert = false,
    this.semanticLabel,
  });

  final IconData icon;
  final IconData iconSelected;
  final String label;

  /// Für Bildschirmleser, wenn die sichtbare Beschriftung gekürzt ist
  /// („Post“ → „Nachrichten“, wie die Seite heißt).
  final String? semanticLabel;

  /// Zahl an der Marke (0 = keine).
  final int count;

  /// Rote Marke „!“ statt Zahl.
  final bool alert;
}

/// Marken der unteren Leiste (Entwurf 17.10.26): offene Hausaufgaben an
/// „Unterricht“, ungelesene Nachrichten an „Nachrichten“, „!“ an „Heute“
/// bei Ausfall heute oder morgen.
class NavBadges {
  const NavBadges({
    this.homework = 0,
    this.unread = 0,
    this.todayAlert = false,
  });

  final int homework;
  final int unread;
  final bool todayAlert;
}

/// Marken aus den geladenen Daten. Grenze: Der Ausfall zählt nur für die
/// Stunden des Kindes (applySubstitutions, wie „Heute“); ohne Stundenplan
/// gibt es kein „!“.
/// Marken über alle Konten der Familie (FamilyData); ohne Familie nur das
/// aktive Konto.
NavBadges familyBadges(BuildContext c) {
  final members = FamilyData.of(c);
  if (members.isEmpty) return navBadgesOf(LiveData.of(c), c.t);
  var homework = 0, unread = 0;
  var alert = false;
  for (final m in members) {
    final b = navBadgesOf(m.snapshot, c.t);
    homework += b.homework;
    unread += b.unread;
    alert = alert || b.todayAlert;
  }
  return NavBadges(homework: homework, unread: unread, todayAlert: alert);
}

NavBadges navBadgesOf(LiveSnapshot? s, ForkL10n t) {
  if (s == null) return const NavBadges();
  var alert = false;
  final live = s.offers('stundenplan.php') && s.timetable.content != null
      ? livePlanOf(s)
      : null;
  if (live != null) {
    final now = DateTime.now();
    final r = applySubstitutions(
      plan: live.plan,
      choice: effectiveChoice(live.auto, s.userChoice),
      days: s.substitutions.content?.days ?? const [],
      now: now,
      t: t,
      className: liveClassName(s),
    );
    // Wie Heute: heute nur Ausfälle von Stunden, die noch kommen oder
    // laufen (Karte des Kindes, lessonDone), morgen alle (Kasten „Morgen“).
    // Ursache (Prüfung 20.10.26): Das „!“ zählte auch heutige Ausfälle, die
    // schon vorbei waren – auf Heute war dann nichts zu sehen.
    final today = DateTime(now.year, now.month, now.day);
    alert =
        r.today.any((l) => l.cancelled && !lessonDone(l, now)) ||
        r.changes.any(
          (c) => c.kind == ChangeKind.cancelled && dayDiff(today, c.day) == 1,
        );
  }
  return NavBadges(
    // Abgaben zählen wie auf Heute mit (Wunsch 15.11.26).
    homework: liveOpenHomework(s) + liveOpenSubmissions(s).length,
    unread: liveUnreadMessages(s),
    todayAlert: alert,
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.alert});

  final String text;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: Sp.l),
      height: Sp.l,
      padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: alert ? k.p.cancel.dot : k.p.strong,
        borderRadius: BorderRadius.circular(Sp.s),
      ),
      child: Text(text, style: k.cellTeacher(k.p.onStrong)),
    );
  }
}

/// Navigator eines Reiters mit seiner Startseite.
class _TabNavigator extends StatefulWidget {
  const _TabNavigator({required this.navKey, required this.root});

  final GlobalKey<NavigatorState> navKey;
  final Widget root;

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator> {
  // Eigener HeroController: Den der App darf nur ein Navigator benutzen
  // (sonst Assertion „can not be shared by multiple Navigators“).
  final _hero = MaterialApp.createMaterialHeroController();

  @override
  void dispose() {
    _hero.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HeroControllerScope(
    controller: _hero,
    child: Navigator(
      key: widget.navKey,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => widget.root,
      ),
    ),
  );
}

/// Schließt beim Wechsel des aktiven Kontos alle Unterseiten der Reiter.
///
/// Ursache (Prüfung 27.10.26): Nach „Konto wechseln“ (Einstellungen →
/// Konten, danach zurück zur Startseite) bleiben PreviewShell, der
/// IndexedStack und die Navigatoren der Reiter samt offener Unterseiten
/// bestehen. Eine Unterseite des bisher weiteren Kontos B hing an dessen
/// Familien-Container, den FamilyScope gleich darauf entsorgt (Absturz
/// „disposed container“); eine Seite des bisher aktiven Kontos A las über
/// `ref` plötzlich die Sitzung von B. Jetzt beginnt jeder Reiter wieder bei
/// seiner Übersicht. Grenze: Seiten über der ganzen App (pushFullScreen)
/// bleiben – sie sind während der Einstellungen nicht offen.
class _AccountSwitchWatch extends ConsumerWidget {
  const _AccountSwitchWatch({
    required this.onSwitch,
    required this.onRemoved,
    required this.child,
  });

  final VoidCallback onSwitch;

  /// Ein Konto verschwand aus der Liste (entfernt), das aktive blieb.
  final VoidCallback onRemoved;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<int?>(activeAccountProvider.select((a) => a?.localId), (
      before,
      now,
    ) {
      if (before != null && before != now) onSwitch();
    });
    ref.listen<Set<int>?>(
      accountsProvider.select(
        (v) => v.asData?.value.map((a) => a.localId).toSet(),
      ),
      (before, now) {
        if (before != null && now != null && !now.containsAll(before)) {
          onRemoved();
        }
      },
    );
    return child;
  }
}

/// Meldet jeden Neuaufbau der Leiste an die Startseiten der Reiter.
class _ShellRevision extends InheritedWidget {
  const _ShellRevision({required this.revision, required super.child});

  final int revision;

  static void watch(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<_ShellRevision>();

  @override
  bool updateShouldNotify(_ShellRevision old) => old.revision != revision;
}
