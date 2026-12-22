import 'dart:convert';
import 'dart:math' as math;

import 'package:background_fetch/background_fetch.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/kid_name.dart';
import 'package:lanis/fork/notify/channel_text.dart';
import 'package:lanis/fork/notify/consent_reminder.dart';
import 'package:lanis/fork/login_guard.dart';
import 'package:lanis/fork/notify/notify_keys.dart';
import 'package:lanis/fork/notify/notify_launch.dart';
import 'package:lanis/fork/widget/launch_target.dart';
import 'package:lanis/fork/notify/notify_task.dart'
    show forkMailSummary, showForkSummary;
import 'package:lanis/fork/notify/notify_window.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lanis/applets/definitions.dart';
import 'package:lanis/bridge/lanis_bootstrap.dart';
import 'package:lanis/l10n/account_type_ui.dart';
import 'package:lanis/utils/logger.dart';
import 'package:lanis/utils/privacy_policy.dart';
import 'package:lanis/fork_identity.dart' show forkAppName;

const _oneShotTaskId = 'com.transistorsoft.notftask';

/// Android headless entry (app swiped away). iOS ignores this registration.
@pragma('vm:entry-point')
void backgroundFetchHeadlessTask(HeadlessEvent event) async {
  await _runFetchTask(event.taskId, timeout: event.timeout);
}

Future<void> _onBackgroundFetch(String taskId) async {
  await _runFetchTask(taskId, timeout: false, inApp: true);
}

Future<void> _onBackgroundFetchTimeout(String taskId) async {
  await _runFetchTask(taskId, timeout: true);
}

/// [inApp]: Lauf im Prozess der geöffneten App (BackgroundFetch.configure,
/// auch der Einmal-Lauf nach dem Start, startRunDelay), nicht headless.
Future<void> _runFetchTask(
  String taskId, {
  required bool timeout,
  bool inApp = false,
}) async {
  debugPrint('[Lanis BG] fetch taskId=$taskId timeout=$timeout');
  if (timeout) {
    await BackgroundFetch.finish(taskId);
    return;
  }
  try {
    await callbackDispatcher(inApp: inApp);
  } finally {
    await BackgroundFetch.finish(taskId);
    debugPrint('[Lanis BG] fetch finished taskId=$taskId');
  }
}

Future<void> _stopBackgroundFetch() async {
  _configuredInterval = null;
  try {
    await BackgroundFetch.stop();
  } catch (e, s) {
    backgroundLogger.e(e, stackTrace: s);
  }
}

/// Fork: Abstand (Minuten) der zuletzt in diesem Prozess eingerichteten
/// Hintergrundabfrage; null = gestoppt oder noch nie eingerichtet.
int? _configuredInterval;
Future<void> _setupQueue = Future<void>.value();

/// Fork: Hintergrundabfrage einrichten – mehrfach aufrufbar.
/// Ursache (Prüfung 27.10.26): Auf Android 13+ zählt eine nie erfragte
/// Benachrichtigungs-Erlaubnis als `isDenied`; beim ersten Start wurde die
/// Abfrage daher gestoppt und nach dem späteren Erlauben (NotifyIntroPage,
/// StartupScreen.requestPermissions, Einstellungen) nie eingerichtet – erst
/// beim nächsten App-Start. Jetzt rufen diese Stellen und der Hauptschalter
/// (fork/ui/settings/settings_page.dart) [refreshBackgroundService] auf.
/// Aufrufe laufen nacheinander ([_setupQueue]); ist die Abfrage mit gleichem
/// Abstand schon eingerichtet ([_configuredInterval]), entfallen configure
/// und der Einmal-Lauf nach dem Start – sonst meldete jeder Aufruf alle Konten
/// erneut an. Grenze: Ein Abstand ist im Fork nicht einstellbar; geändert
/// wird er nur über die Lanis-Einstellung `notifications-target-interval-…`.
Future<void> setupBackgroundService() {
  final run = _setupQueue.then((_) => _setupBackgroundService());
  _setupQueue = run.catchError((Object _) {});
  return run;
}

/// Fork: [setupBackgroundService] für Aufrufer aus der Oberfläche – Fehler
/// werden protokolliert statt geworfen (ohne Plattform, z. B. in Tests,
/// wirft schon die Erlaubnis-Abfrage).
Future<void> refreshBackgroundService() async {
  try {
    await setupBackgroundService();
  } catch (e, s) {
    backgroundLogger.e(e, stackTrace: s);
  }
}

Future<void> _setupBackgroundService() async {
  await BackgroundFetch.registerHeadlessTask(backgroundFetchHeadlessTask);

  if ((await Permission.notification.isDenied)) {
    logger.d('User disallowed notifications');
    await _stopBackgroundFetch();
    return;
  }

  // Fork: removeLegacyV3StorageArtifacts nur noch einmal je App-Start in
  // main.dart. Ursache (Prüfung 27.10.26): lief dreimal je Start (main, hier,
  // im Einmal-Lauf nach dem Start) und las jedes Mal den sicheren Speicher.
  // Grenze: Headless-Läufe räumen nicht mehr auf; die Reste (v3-Dateien,
  // `encryption_key`) stören dort nicht und gehen beim nächsten Öffnen.
  final overrides = await bootstrapLanisClient(forApp: false);
  final container = ProviderContainer(overrides: overrides);
  try {
    final accounts = await container.read(accountsProvider.future);
    var disabledCount = 0;
    for (final account in accounts) {
      final settings = TypedSettings.account(
        container.read(lanisDatabaseProvider),
        account.localId,
      );
      if (settings.getBool('notifications-allow') == false) {
        disabledCount++;
      }
    }
    // Fork: Erlaubte Konten/Themen der Sammelmeldung merken und still
    // aufräumen – auch wenn gleich alles abgeschaltet wird und kein
    // Hintergrundlauf mehr kommt (Prüfung 27.10.26).
    await showForkSummary(
      container,
      [for (final a in accounts) a.localId],
      alert: false,
      parents: _parentIds(accounts),
    );
    if (accounts.isNotEmpty && disabledCount == accounts.length) {
      await _stopBackgroundFetch();
      return;
    }

    final shared = container.read(sharedOverAccountSettingsProvider);
    final targetIntervalMinutes =
        shared.getInt('notifications-target-interval-minutes') ?? 60;
    // Fork: siehe _configuredInterval.
    if (_configuredInterval == targetIntervalMinutes) return;
    logger.i(
      'Setting up background task with interval of $targetIntervalMinutes minutes',
    );

    try {
      await BackgroundFetch.configure(
        BackgroundFetchConfig(
          minimumFetchInterval: targetIntervalMinutes,
          stopOnTerminate: false,
          startOnBoot: true,
          enableHeadless: true,
          requiresBatteryNotLow: true,
          requiresCharging: false,
          requiresDeviceIdle: false,
          requiresStorageNotLow: false,
        ),
        _onBackgroundFetch,
        _onBackgroundFetchTimeout,
      );

      // Fork: Einmal-Lauf nach dem Start nur, wenn der letzte vollständige Lauf
      // fehlt oder einen Abstand zurückliegt (startRunDue, notify_keys.dart).
      // Ursache (Prüfung 27.10.26, Befund 9): Er kam nach JEDEM App-Start
      // und meldete alle Konten ein zweites Mal an. Grenze: Zeitfenster und
      // Nachtregel prüft weiter der Lauf selbst (callbackDispatcher); die
      // regelmäßige Abfrage richtet configure oben unverändert ein.
      // Fällig nach dem Turnus (fullRunInterval, Entscheidung 04.12.26);
      // zufällig 10 s bis 3 min verzögert (startRunDelay).
      final now = DateTime.now();
      if (startRunDue(lastFullRun(shared), now, fullRunInterval(now))) {
        await BackgroundFetch.scheduleTask(
          TaskConfig(
            taskId: _oneShotTaskId,
            delay: startRunDelay(math.Random()).inMilliseconds,
            enableHeadless: true,
            stopOnTerminate: false,
          ),
        );
      } else {
        logger.i('Skipping start-up fetch: last full run is recent');
      }
      _configuredInterval = targetIntervalMinutes; // Fork: siehe oben.
    } catch (e, s) {
      backgroundLogger.e(e, stackTrace: s);
    }
  } finally {
    container.dispose();
  }
}

Future<void> initializeNotifications() async {
  try {
    // Fork: abgewartet – sonst fing der catch asynchrone Fehler nie, und
    // ein Aufrufer zeigte womöglich vor Ende der Initialisierung eine Meldung
    // (Prüfung 27.10.26).
    await FlutterLocalNotificationsPlugin().initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        ),
      ),
      // Fork: Tipp öffnet die passende Seite (notify_launch.dart).
      onDidReceiveNotificationResponse: onNotificationTap,
    );
  } catch (e, s) {
    backgroundLogger.e(e, stackTrace: s);
  }
}

const _runLockKey = 'fork/bg-run-since';

/// Bis hierher (ab Laufbeginn) darf der zweite Durchgang laufen – mit
/// Abstand zum Ende eines Android-Jobs (_runLockFor), damit Aufräumen und
/// Freigabe des Riegels noch vor dem Ende drankommen. Die
/// Kursmappen prüfen die Frist auch zwischen den Seiten
/// (BackgroundTaskToolkit.pastDeadline). Grenze: Eine einzelne Anfrage
/// (bis 30 s, session_guard.dart) kann sie überziehen.
const _extrasUntil = Duration(minutes: 6);

/// Länger dauert ein Lauf nicht: Android beendet einen JobScheduler-Job
/// nach höchstens 10 Minuten (Android-Doku JobService/JobScheduler);
/// BackgroundFetch läuft darüber. Für tsbackgroundfetch selbst nicht
/// gesondert belegt – kommt das Ende früher, sperrt der Riegel höchstens
/// bis hierher.
const _runLockFor = Duration(minutes: 10);

/// [inApp]: Lauf im Prozess der geöffneten App (siehe _runFetchTask).
@pragma('vm:entry-point')
Future<void> callbackDispatcher({bool inApp = false}) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    backgroundLogger.i('Background fetch triggered');
    debugPrint('[Lanis BG] callbackDispatcher started');
    // Fork: Datumsformate wie main.dart. Ursache (Prüfung 27.10.26): Der
    // headless Lauf (App geschlossen) startet nicht über main(); ohne
    // initializeDateFormatting warf DateFormat('E', 'de') in weekDayGer
    // (applets/substitutions/background.dart) eine LocaleDataException und
    // die Vertretungsmeldung entfiel. Grenze: lädt alle eingebauten
    // Sprachen; im Prozess der geöffneten App ist der Aufruf wirkungslos.
    await initializeDateFormatting();
    await initializeNotifications();

    // Fork: kein removeLegacyV3StorageArtifacts mehr (siehe
    // setupBackgroundService).
    // Fork: forApp: false – siehe bootstrapLanisClient (Demo-Modus der
    // geöffneten App bleibt unberührt).
    final overrides = await bootstrapLanisClient(forApp: false);
    final container = ProviderContainer(overrides: overrides);
    // Fork: Riegel gegen gleichzeitige Läufe (Gesamtprüfung Bereich 3,
    // 04.12.26). Ursache: Der Einmal-Lauf nach dem Start (eigene
    // Task-ID) und die regelmäßige Abfrage sind getrennte Jobs; liefen zwei
    // zugleich, meldeten beide jedes Konto an, und zwei showSummary konnten
    // dieselbe neue Zeile beide mit Ton zeigen. Der Zeitstempel liegt in der
    // gemeinsamen Datenbank, gilt also auch zwischen App und headless Lauf.
    // Grenze: Lesen und Schreiben sind nicht atomar – zwei Läufe in
    // derselben Sekunde kommen beide durch; ein abgestürzter Lauf sperrt
    // höchstens [_runLockFor] lang.
    final lockSettings = container.read(sharedOverAccountSettingsProvider);
    final since = DateTime.tryParse(lockSettings.getString(_runLockKey) ?? '');
    final started = DateTime.now();
    if (since != null &&
        started.difference(since) < _runLockFor &&
        !started.isBefore(since)) {
      backgroundLogger.w('Another background run is active, skipping');
      container.dispose();
      return;
    }
    lockSettings.setString(_runLockKey, started.toIso8601String());
    try {
      // Fork: Außerhalb der Uhrzeiten nur Nachrichten, still, wenn
      // „Nachrichten auch nachts“ an ist (notify_keys.dart, Abnahme
      // 27.10.26); an einem abgewählten Tag gar nichts (notify_window.dart,
      // Prüfung 27.10.26). Sonst wie bisher: nichts abrufen, still aufräumen.
      final window = notifyWindowAt(
        container.read(sharedOverAccountSettingsProvider),
        DateTime.now(),
      );
      final inWindow = window == NotifyWindow.open;
      final night =
          window == NotifyWindow.offHours &&
          notifyNightMessages(
            container.read(sharedOverAccountSettingsProvider),
          );
      if (!inWindow && !night) {
        backgroundLogger.w('Task not within constraints... aborting');
        // Fork: still aufräumen (vergangene Tage, abgeschaltete Konten).
        await _quietSummary(container);
        return;
      }
      // Fork: Turnus (fullRunInterval, Entscheidung 04.12.26): morgens
      // stündlich, sonst alle 2 Stunden – die regelmäßige Abfrage kommt
      // stündlich, ein noch nicht fälliger Lauf meldet niemanden an.
      {
        final shared = container.read(sharedOverAccountSettingsProvider);
        final now = DateTime.now();
        final last = inWindow
            ? lastFullRun(shared)
            : DateTime.tryParse(shared.getString(notifyLastNightRunKey) ?? '');
        if (!startRunDue(last, now, fullRunInterval(now))) {
          backgroundLogger.i('Not due yet (interval), skipping');
          await _quietSummary(container);
          return;
        }
      }

      if (!await container.read(connectionCheckerProvider).connected) {
        backgroundLogger.w('No network connection, aborting background fetch');
        await _quietSummary(container);
        return;
      }

      final sharedPolicy = container.read(sharedOverAccountSettingsProvider);
      if (!shouldRunBackgroundFetch(sharedPolicy)) {
        backgroundLogger.w(
          'Privacy policy not accepted, aborting background fetch',
        );
        // Fork: einmal daran erinnern (consent_reminder.dart, Prüfbefund
        // 19.11.26) – nicht im Lauf der geöffneten App ([inApp]): Die zeigt
        // dann gerade selbst den Zustimmungsbildschirm.
        if (!inApp)
          try {
            final accounts = await container.read(accountsProvider.future);
            await remindPrivacyConsent(
              sharedPolicy,
              hasAccounts: accounts.isNotEmpty,
              channelId: notificationChannelId,
            );
          } catch (_) {}
        // Sammelmeldung still kürzen (vergangene Tage fallen weg), sonst
        // bliebe „Morgen: …“ bis zur Zustimmung stehen (Gesamtprüfung
        // Bereich 3, 04.12.26). Ruft nichts ab.
        await _quietSummary(container);
        return;
      }

      final accounts = await container.read(accountsProvider.future);

      // Fork: neue Mails der Elternadressen (mail_notify.dart) – auch nachts
      // wie die Nachrichten des Portals. Gleichzeitig mit der Kontenschleife
      // (eigene Verbindung zu Microsoft), abgewartet vor der Sammelmeldung.
      final mailRun = forkMailSummary(container, [
        for (final a in accounts) a.localId,
      ], parents: _parentIds(accounts));

      // One shared activeAccount/session — must run accounts sequentially.
      //
      // Fork: jedes Konto für sich abgesichert. Ursache (Prüfbefund
      // 17.10.26): Schlug die Anmeldung oder eine Aufgabe eines Kontos fehl,
      // brach die Schleife ab – alle folgenden Konten blieben ohne Meldung.
      // Jetzt: Fehler protokollieren, mit dem nächsten weitermachen. Ein
      // Konto mit abgelehntem Passwort überspringt guardedLogin
      // (login_guard.dart).
      //
      // Fork: je Konto ein eigener Container (gleiche Datenbank). Ursache
      // (Prüfung 27.10.26): Im Prozess der geöffneten App ([inApp]) meldete
      // der Lauf jedes Konto am Ende ab (Session.deAuthenticate,
      // `index.php?logout=all`) – auch beim Wechsel zum nächsten Konto
      // (ActiveAccount.select meldet das vorige ab). Ob das Portal damit
      // auch die Sitzung der App für dasselbe Konto beendet, ist nicht
      // belegt; „all“ legt es nahe. Mit eigenem Container entfällt das
      // Abmelden beim Wechsel, und [inApp] meldet gar nicht ab – die
      // Sitzung des Laufs verfällt im Portal von selbst.
      //
      // Fork (Entscheidung 11.12.26): Auch headless (App geschlossen) kein
      // Abmelden mehr. Ursache (Rückmeldung 11.12.26: Bild einer Lehrkraft
      // öffnete erst nach Neustart): Eltern teilen Schülerkonten über
      // mehrere Handys; der Lauf auf dem einen Handy meldete mit
      // `logout=all` womöglich auch die geöffnete App auf dem anderen ab.
      // Belegt ist das nicht, „all“ legt es nahe. Grenze: Die Sitzung des
      // Laufs bleibt im Portal gültig, bis sie dort mangels Nutzung abläuft;
      // ihr Cookie liegt nur im Speicher dieses Laufs (CookieJar,
      // session.dart prepareDio) und ist mit c.dispose weg. Kein Keep-Alive
      // im Lauf (forkProviderOverrides keepAlive: false, session_guard.dart);
      // dispose bricht offene Anfragen ab (LanisSession.dispose).
      final db = container.read(lanisDatabaseProvider);
      // Fork: zwei Durchgänge (Entscheidung 04.12.26). Erst für alle Konten
      // das Wichtige (Vertretungen, Nachrichten, Vorabend), dann die
      // Sammelmeldung, danach – solange [_extrasUntil] reicht – Dateispeicher,
      // Wahlen und Kursmappen (BackgroundTaskToolkit.later). Ursache: Bei
      // vielen Konten und langsamem Netz beendete Android den Lauf (nach
      // spätestens etwa 10 Minuten, _runLockFor), bevor die Sammelmeldung
      // kam. Die Sitzungen bleiben dafür bis zum Schluss offen (open).
      // Grenze: Was im zweiten Durchgang nicht mehr drankommt, holt der
      // nächste fällige Lauf nach.
      var anyLogin = false;
      final deferred = <(int, Future<void> Function())>[];
      final open = <ProviderContainer>[];
      try {
        for (final summary in accounts) {
          // Inzwischen entfernt (Abmelden während des Laufs): nichts mehr
          // für dieses Konto schreiben oder melden (Gesamtprüfung Bereich 3,
          // 04.12.26 – sonst kehrten seine Meldungen zurück).
          if (await db.getAccount(summary.localId) == null) continue;
          final settings = TypedSettings.account(db, summary.localId);
          if (settings.getBool('notifications-allow') == false) {
            continue;
          }

          final c = ProviderContainer(
            overrides: [
              ...overrides,
              lanisDatabaseProvider.overrideWithValue(db),
            ],
          );
          var authenticated = false;
          try {
            await c
                .read(activeAccountProvider.notifier)
                .select(summary.localId);
            final account = c.read(activeAccountProvider);
            if (account == null) continue;

            // Anmeldung des Laufs. [withData] liest zusätzlich die
            // Benutzerseite und damit die Kontoart (Session.authenticate,
            // parseAccountType); der normale Lauf spart sich das
            // (withoutData: true).
            // Fork: last_login wie vorher. Ursache (Prüfung 27.10.26):
            // Session.authenticate setzt ihn für jedes Konto; nach jedem
            // Lauf startete die App mit dem zuletzt geprüften Konto (bei
            // zwei Konten abwechselnd). Gleiche Lösung wie family.dart
            // (_start, restoreLastLogin).
            // Fork: nie mit einem schon abgelehnten Passwort und nie
            // während einer Sperre des Portals (login_guard.dart) – sonst
            // verlängerte jeder Lauf die Sperre, auch für die Webseite.
            Future<void> login({bool withData = false}) async {
              final before = (await db.getAccount(account.localId))?.lastLogin;
              await guardedLogin(
                settings,
                account.password,
                () => c
                    .read(sessionProvider.notifier)
                    .authenticate(withoutData: !withData),
              );
              authenticated = true;
              anyLogin = true;
              await restoreLastLogin(db, account.localId, before);
            }

            // Fork (5.4): Kontoart unbekannt → erst ermitteln, sonst nichts
            // prüfen. Ursache: Vorher galt ein Konto ohne gespeicherte Art
            // als Schülerkonto (`accountType ?? AccountType.student`). Bei
            // einem Lehrerkonto las der Lauf dann den Vertretungsplan der
            // ganzen Schule mit dem Schülerparser – genau die Flut, die 5.2
            // (forkExcludedAccountTypes) abstellt. Wann die Art fehlt: Konto
            // aus einem Geräteumzug oder einer Sicherung ohne Feld „t“
            // (device_transfer.dart, vor Build 9379) und noch nie im Vordergrund
            // angemeldet. Die Anmeldung mit Daten speichert die erkannte
            // Art (SessionNotifier.authenticate → db.setAccountType), der
            // nächste Lauf braucht die Extra-Seite also nicht mehr.
            // Ermittelt wird erst, wenn in diesem Lauf eine Aufgabe ansteht
            // (unten in der Schleife, Nachprüfung 22.12.26): Vorher meldete
            // sich der Lauf dafür auch nachts und bei ausgeschalteten
            // Meldungen an.
            // Grenze: Erkennt das Portal die Art nicht (kein bekanntes
            // Symbol auf der Benutzerseite), bleibt das Konto ohne Meldungen,
            // bis die App es im Vordergrund einmal erkannt hat; jeder Lauf
            // mit anstehender Aufgabe meldet sich dann erneut mit
            // Benutzerseite an.
            var accountType = account.accountType;

            for (final applet in AppDefinitions.applets.where(
              (a) => a.notificationTask != null,
            )) {
              // Nachts nur die Nachrichten (siehe oben).
              if (night && applet.appletPhpUrl != 'nachrichten.php') continue;
              // Fork: Der Vertretungsplan-Abruf liefert auch die großen
              // Termine am Vorabend – er läuft, wenn einer der beiden
              // Schalter an ist (notify_keys.dart).
              final enabled =
                  (settings.getBool('notification-${applet.appletPhpUrl}') ??
                      true) ||
                  (applet.appletPhpUrl == 'vertretungsplan.php' &&
                      notifyEventsOn(settings));
              if (!enabled) continue;
              if (accountType == null) {
                await login(withData: true);
                accountType = c
                    .read(sessionProvider)
                    .asData
                    ?.value
                    ?.accountTypeOrNull;
                if (accountType == null) {
                  backgroundLogger.w(
                    'Account ${summary.localId}: type unknown, skipped',
                  );
                  break;
                }
              }
              if (!applet.supportedAccountTypes.contains(accountType)) {
                continue;
              }

              if (!authenticated) await login();

              final session = c.read(sessionProvider).asData?.value;
              if (session == null) continue;
              if (!session.doesSupportFeature(
                Applets.byPhpUrl(applet.appletPhpUrl),
                overrideAccountType: accountType,
              )) {
                continue;
              }

              // One shared session/Dio — run applet tasks sequentially.
              // Fork: eine fehlerhafte Aufgabe stoppt die übrigen nicht.
              try {
                await applet.notificationTask!(
                  c,
                  accountType,
                  BackgroundTaskToolkit(
                    accountId: account.localId,
                    username: account.username,
                    schoolName: account.schoolName,
                    settings: settings,
                    appletId: applet.appletPhpUrl,
                    multiAccount: accounts.length > 1,
                    hideOnLockScreen: notifyHideLockScreen(
                      container.read(sharedOverAccountSettingsProvider),
                    ),
                    deferred: deferred,
                    deadline: started.add(_extrasUntil),
                  ),
                );
              } catch (e, s) {
                backgroundLogger.e('Task ${applet.appletPhpUrl} failed');
                backgroundLogger.e(e, stackTrace: s);
              }
            }
          } catch (e, s) {
            backgroundLogger.e('Account ${summary.localId} skipped');
            backgroundLogger.e(e, stackTrace: s);
          } finally {
            open.add(c);
          }
        }

        // Fork: Beginn eines vollständigen Laufs im Zeitfenster merken – der
        // Einmal-Lauf nach dem App-Start entfällt dann (startRunDue,
        // Prüfung 27.10.26, Befund 9). Grenze: Nachts (nur Nachrichten) nicht,
        // sonst fehlte morgens der Vertretungsplan bis zum nächsten Takt;
        // gescheiterte Anmeldungen einzelner Konten zählen mit – der Lauf hat
        // sie versucht, der nächste Takt versucht es wieder.
        //
        // Turnus (fullRunInterval): ab Laufbeginn ([started]) gemessen, sonst
        // fräße die Laufzeit den Spielraum, und morgens fiele ein Lauf aus
        // (Nachprüfung 04.12.26). Nur, wenn sich mindestens ein Konto
        // anmelden ließ: Bei gestörtem Portal versucht es der nächste Takt
        // (stündlich) wieder, statt 2 Stunden zu warten.
        if (anyLogin && inWindow) {
          noteFullRun(sharedPolicy, started);
        } else if (anyLogin) {
          // Nachts eigener Zeitstempel für den Turnus.
          sharedPolicy.setString(
            notifyLastNightRunKey,
            started.toIso8601String(),
          );
        }

        // Fork: Elternadressen (forkMailSummary), vor der Schleife gestartet.
        await mailRun;

        // Fork: Sammel-Benachrichtigung aus allen Konten (summary.dart).
        await showForkSummary(
          container,
          [for (final a in accounts) a.localId],
          alert: !night,
          parents: _parentIds(accounts),
        );

        // Fork: zweiter Durchgang (siehe oben), je Aufgabe abgesichert. Vor
        // jeder Aufgabe erneut: Frist, Konto noch da, Meldungen noch erlaubt
        // (Abmelden während des Laufs, Gesamtprüfung Bereich 3).
        // Reihum beginnen (je Stunde ein anderes Konto zuerst): Sonst fiele bei
        // knapper Frist immer dasselbe letzte Konto aus (Nachprüfung 04.12.26).
        final shift = deferred.isEmpty ? 0 : started.hour % deferred.length;
        for (final (id, job) in [
          ...deferred.skip(shift),
          ...deferred.take(shift),
        ]) {
          if (DateTime.now().isAfter(started.add(_extrasUntil))) {
            backgroundLogger.w('Extras skipped: time budget used');
            break;
          }
          if (await db.getAccount(id) == null) continue;
          if (TypedSettings.account(db, id).getBool('notifications-allow') ==
              false) {
            continue;
          }
          try {
            await job();
          } catch (e, s) {
            backgroundLogger.e(e, stackTrace: s);
          }
        }
      } finally {
        // Ohne Abmelden (siehe oben, Entscheidung 11.12.26).
        for (final c in open) {
          c.dispose();
        }
      }

      backgroundLogger.i('Background fetch completed');
    } finally {
      try {
        if (lockSettings.getString(_runLockKey) == started.toIso8601String()) {
          lockSettings.setString(_runLockKey, null);
        }
      } catch (_) {}
      container.dispose();
    }
  } catch (e, s) {
    backgroundLogger.e('Error in background fetch');
    backgroundLogger.e(e, stackTrace: s);
  }
}

/// Kanal aller Hinweise (bestehende Installationen behalten ihre
/// Kanal-Einstellungen); auch für die Sammelmeldung (fork/notify/summary).
const notificationChannelId = 'io.github.alessioc42.sphplan';

/// Fork: Elternkonten für den Namen in der Sammelmeldung (summaryName,
/// fork/notify/summary.dart).
Set<int> _parentIds(Iterable<AccountSummary> accounts) => {
  for (final a in accounts)
    if (a.accountType == AccountType.parent) a.localId,
};

/// Fork: Sammelmeldung ohne neuen Abruf still neu zeichnen bzw. entfernen
/// (abgebrochener Lauf: Zeitfenster, kein Netz) – sonst stünde nachts noch
/// „Morgen …“ für den heutigen Tag da (Prüfung 27.10.26).
Future<void> _quietSummary(ProviderContainer container) async {
  try {
    final accounts = await container.read(accountsProvider.future);
    await showForkSummary(
      container,
      [for (final a in accounts) a.localId],
      alert: false,
      parents: _parentIds(accounts),
    );
  } catch (_) {}
}

class BackgroundTaskToolkit {
  final int accountId;
  final String username;
  final String schoolName;
  final TypedSettings settings;
  final String appletId;
  final bool multiAccount;

  /// Sperrbildschirm (notify_keys.dart notifyHideLockScreen).
  final bool hideOnLockScreen;

  /// Zweiter Durchgang (callbackDispatcher), je Eintrag mit Konto;
  /// null = sofort ausführen.
  final List<(int, Future<void> Function())>? deferred;

  /// Ende des zweiten Durchgangs (callbackDispatcher, _extrasUntil).
  final DateTime? deadline;

  bool get pastDeadline {
    final d = deadline;
    return d != null && DateTime.now().isAfter(d);
  }

  /// Weniger Dringendes (Dateispeicher, Wahlen, Kursmappen) in den zweiten
  /// Durchgang legen – oder sofort, wenn es keinen gibt (Tests).
  Future<void> later(Future<void> Function() job) async {
    final d = deferred;
    if (d == null) return job();
    d.add((accountId, job));
  }

  BackgroundTaskToolkit({
    required this.accountId,
    required this.username,
    required this.schoolName,
    required this.settings,
    required this.appletId,
    this.multiAccount = false,
    this.hideOnLockScreen = true,
    this.deferred,
    this.deadline,
  });

  /// Platform notification id: account + applet + local slot (0–9999).
  int _seedId(int id) {
    final appletSlot = (appletId.hashCode & 0x7fffffff) % 100;
    return id + appletSlot * 10000 + accountId * 1000000;
  }

  Future<void> sendMessage({
    required String title,
    required String message,
    int id = 0,
    bool avoidDuplicateSending = false,
    Importance importance = Importance.high,
    Priority priority = Priority.high,
    // Fork: Ziel beim Antippen, mit diesem Konto (notify_launch.dart).
    WidgetTarget target = WidgetTarget.today,
  }) async {
    if (id > 10000 || id < 0) {
      throw ArgumentError('id must be between 0 and 10000');
    }
    id = _seedId(id);
    // Fork: Ist der Vorname des Kindes bekannt (kid_name.dart), steht er
    // schon im Titel jedes Hinweises – dann ohne die Zeile „name@Schule“.
    // Ursache (Wunsch 20.10.26): Die Zeile nannte bei Elternkonten den
    // Benutzernamen der Eltern, nicht das Kind. Grenze: Ohne bekannten
    // Namen bleibt sie, damit mehrere Konten unterscheidbar sind.
    message = multiAccount && storedKidName(settings).isEmpty
        ? '${username.toLowerCase()}@$schoolName\n$message'
        : message;
    if (avoidDuplicateSending) {
      final hash = hashString(message);
      final key = 'notif-dupe/$appletId/$id';
      if (settings.getString(key) == hash) {
        return;
      }
      settings.setString(key, hash);
    }
    try {
      final androidDetails = AndroidNotificationDetails(
        notificationChannelId,
        forkAppName,
        channelDescription: notifyChannelDescription(),
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(message),
        ongoing: false,
        // Fork (Sicherheitsprüfung 17.10.26): Inhalt (Namen, Fächer,
        // Betreffzeilen) gilt als vertraulich. Auf einem gesperrten Handy
        // zeigt Android dann nur den App-Namen (forkAppName) ohne Text, sofern unter
        // „Sperrbildschirm“ das Ausblenden sensibler Inhalte gewählt ist.
        // Grenze: Mit „Alle Inhalte anzeigen“ entscheidet der Nutzer anders –
        // dafür der Schalter der App (notifyHideLockScreen): an = gar nicht
        // auf dem Sperrbildschirm.
        visibility: hideOnLockScreen
            ? NotificationVisibility.secret
            : NotificationVisibility.private,
      );
      const iOSDetails = DarwinNotificationDetails(
        presentAlert: false,
        presentBadge: true,
      );
      await FlutterLocalNotificationsPlugin().show(
        id: id,
        title: title,
        body: message,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iOSDetails,
        ),
        payload: notifyPayload(target, account: accountId),
      );
    } catch (e, s) {
      backgroundLogger.e(e, stackTrace: s);
    }
  }

  String hashString(String input) {
    return sha256.convert(utf8.encode(input)).toString();
  }
}
