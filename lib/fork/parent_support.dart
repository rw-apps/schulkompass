import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:riverpod/misc.dart' show Override;

import 'absence/absence_parser.dart';
import 'lessons_parent.dart';
import 'session_guard.dart';
import 'substitutions_fix.dart';
import 'timetable_fix.dart';

/// Module, die der Fork über liblanis hinaus für weitere Kontoarten freigibt.
///
/// Ursache: liblanis bindet `stundenplan.php` fest an Schülerkonten
/// (Applets.timetable in liblanis/src/applets/definition.dart). Ein
/// Elternkonto von Schule A bekommt den Klassenplan aber
/// vollständig (Debug-Export 16.10.26 10:47: 302 auf
/// `stundenplan.php?a=detail_klasse…&p=<Kind>`, danach 200 mit `#all` und
/// `#own`), und TimetableStudentParser.parseDocumentHtml liest ihn fehlerfrei
/// (5 Tage, 4 Blöcke).
///
/// Grenze: Nur Module, deren Auslese für die Kontoart nachgewiesen ist.
/// `meinunterricht.php` erlaubt liblanis für Eltern bereits, der Schülerparser
/// stürzt dort aber ab (fehlendes `#mappen`, Eltern-Reiter heißen
/// `mappen<Kind-ID>`) — das regelt ein eigener Eltern-Parser, nicht diese Liste.
const forkExtraAccountTypes = <String, Set<AccountType>>{
  'stundenplan.php': {AccountType.parent},
};

/// Module, die der Fork für eine Kontoart sperrt, obwohl liblanis sie
/// freigibt.
///
/// Ursache (Fehlerbericht 16.12.26, Lehrer-Testkonto): `meinunterricht.php`
/// gibt liblanis auch Lehrkräften frei. Der Fork liest die Seite aber immer
/// mit dem Schülerparser (live_data.dart `_lessons`,
/// lessons_student.dart parseStudentLessons); die Lehreransicht hat kein
/// `#mappen` → UnknownException bei jedem Abruf, jedes Mal mit
/// Neuanmeldung (5× in einer Minute). Beleg für den anderen Aufbau: liblanis
/// LessonsTeacherParser liest `#hefte` statt `#mappen`
/// (lessons/teacher_parser.dart:31). Grenze: Eine eigene Lehreransicht
/// kommt erst, wenn der Bedarf mit der Schule geklärt ist; bis dahin zeigt
/// „Unterricht“ für Lehrkräfte einen Hinweis (live_courses_page.dart), die
/// Kurs-Links (CourseOpener, coursesOfTeacher) entfallen, und „Mehr“ führt
/// ins Portal (school_apps.dart shown). Die Lehrerseite bleibt über den
/// anonymen Export erreichbar (anon_export.dart lessonsTeacher).
///
/// `vertretungsplan.php` (anonymer Export 16.12.26): Lehrkräfte bekommen
/// über `?a=my` den Plan der ganzen Schule (329 Einträge an einem Tag). Die
/// App zeigt ihn nur auf Kinderkarten mit Stundenplan, für Lehrkräfte also
/// nie – geladen wurde er trotzdem alle 10 Minuten. Unter „Mehr“ öffnet er
/// im Portal (school_apps.dart shown); Benachrichtigungen:
/// notify_task.dart _run.
const forkExcludedAccountTypes = <String, Set<AccountType>>{
  'meinunterricht.php': {AccountType.teacher},
  'vertretungsplan.php': {AccountType.teacher},
};

/// Wie Session.doesSupportFeature in liblanis, plus [forkExtraAccountTypes],
/// minus [forkExcludedAccountTypes].
bool forkSupportsApplet(
  AppletMeta applet,
  AccountType type,
  List<dynamic> travelMenu,
) {
  final offered = travelMenu.any(
    (e) => e is Map && e['link']?.toString() == applet.appletPhpUrl,
  );
  if (!offered) return false;
  if (forkExcludedAccountTypes[applet.appletPhpUrl]?.contains(type) ?? false) {
    return false;
  }
  return applet.supportedAccountTypes.contains(type) ||
      (forkExtraAccountTypes[applet.appletPhpUrl]?.contains(type) ?? false);
}

/// Riverpod-Overrides des Forks, angehängt in bridge/lanis_bootstrap.dart.
///
/// Ersetzt supportedAppletPhpUrlsProvider (liblanis core_providers.dart)
/// durch dieselbe Logik mit [forkSupportsApplet]. Die Abhängigkeiten
/// (sessionFeatureEpoch, session, aktives Konto) bleiben identisch, damit
/// Aktualisierung nach Anmeldung/Kontowechsel unverändert funktioniert.
///
/// [keepAlive]: eigene Sitzungs-Erhaltung (session_guard.dart); aus im
/// Hintergrundlauf (bootstrapLanisClient, forApp: false).
List<Override> forkProviderOverrides({bool keepAlive = true}) => [
  // Zeitlimits + eigene Sitzungs-Erhaltung (fork/session_guard.dart).
  sessionProvider.overrideWith(() => ForkSession(keepAlive: keepAlive)),
  // Seite ohne Plan = Fehler, kein leerer Plan (fork/substitutions_fix.dart).
  // Filter wie in liblanis applet_providers.dart:53 laden.
  substitutionsParserProvider.overrideWith((ref) {
    final ctx = ref.watch(appletContextProvider);
    final parser = ForkSubstitutionsParser(
      ctx,
      isConnected: () => ref.read(connectionCheckerProvider).connected,
    );
    parser.loadFilterFromStorage();
    ref.onDispose(parser.dispose);
    return parser;
  }),
  // Eltern-Übersicht für meinunterricht.php (fork/lessons_parent.dart);
  // Schüler zeilenweise fehlertolerant (fork/lessons_student.dart).
  lessonsStudentParserProvider.overrideWith((ref) {
    final ctx = ref.watch(appletContextProvider);
    final parser = LessonsParentAwareParser(
      ctx,
      isConnected: () => ref.read(connectionCheckerProvider).connected,
      // Abgaben nur in der App, nicht im Hintergrundlauf (keepAlive aus).
      withSubmissions: keepAlive,
    );
    ref.onDispose(parser.dispose);
    return parser;
  }),
  // 0. Stunde/Block in der ersten Tabellenzeile (fork/timetable_fix.dart).
  timetableParserProvider.overrideWith((ref) {
    final ctx = ref.watch(appletContextProvider);
    final parser = ForkTimetableParser(
      ctx,
      isConnected: () => ref.read(connectionCheckerProvider).connected,
    );
    ref.onDispose(parser.dispose);
    return parser;
  }),
  supportedAppletPhpUrlsProvider.overrideWith((ref) {
    ref.watch(sessionFeatureEpochProvider);
    final session = ref.watch(sessionProvider).asData?.value;
    final account = ref.watch(activeAccountProvider);
    if (session == null || account == null) return const {};
    final type = account.accountType ?? session.accountTypeOrNull;
    if (type == null) return const {};
    return {
      // Fork-Module (Krankmeldung) laufen durch dieselbe Prüfung: nur wenn
      // die Schule sie in der App-Liste führt und die Kontoart passt.
      for (final applet in [...Applets.all, ...forkApplets])
        if (forkSupportsApplet(applet, type, session.travelMenu))
          applet.appletPhpUrl,
    };
  }),
];
