import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show FlutterLocalNotificationsPlugin;
import 'package:liblanis/liblanis.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart' show getTemporaryDirectory;

import 'package:lanis/background_service.dart' show refreshBackgroundService;
import 'package:lanis/features/auth/auth_controller.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_access.dart' show clearMailFiles;
import 'package:lanis/fork/mail/mail_store.dart' show MailStore;
import 'package:lanis/fork/mensa.dart' show MensaAddresses;
import 'package:lanis/fork/course_seen.dart' show forgetCourseSeen;
import 'package:lanis/fork/mensa_login.dart' show forgetMensaLogin;
import 'package:lanis/fork/mensa_store.dart'
    show dropMensaOwnersOf, forgetMealAccount;
import 'package:lanis/fork/web_data.dart';
import 'package:lanis/fork/web_owner.dart' show portalWebOwnerKey;
import 'package:lanis/fork/notify/summary.dart'
    show
        pruneSummarySources,
        readSummaryAllowed,
        showSummary,
        writeSummaryAllowed;
import 'package:lanis/fork/ui/live/live_data.dart'
    show mensaUrlsSetting, showPhotoKey;
import 'package:lanis/fork/ui/language.dart' show languageProvider;
import 'package:lanis/fork/widget/home_widget_sync.dart'
    show removeHomeWidgetKid;

/// Dateicache des Kontos [localId] unter [root] (LanisConfig.
/// documentCacheDirectory) – derselbe Pfad wie
/// StorageManager.getDocumentCacheDirectory in liblanis
/// (`<root>/<Konto>/document_cache`). null ohne eingerichteten Speicher.
Directory? accountDocumentCache(String? root, int localId) =>
    root == null || root.isEmpty
    ? null
    : Directory(p.join(root, '$localId', 'document_cache'));

/// Heruntergeladene Dateien des Kontos [localId] löschen; Fehler (Datei
/// gesperrt, kein Speicher) werden geschluckt, weil das Konto dann schon
/// entfernt ist.
Future<void> deleteAccountDocuments(String? root, int localId) async {
  final dir = accountDocumentCache(root, localId);
  try {
    if (dir != null && dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {}
}

/// Konto [localId] vom Gerät entfernen – der eine Weg für alle Stellen
/// (Einstellungen → Kind abmelden, Kontenliste account_tile.dart).
///
/// Ursache (Prüfung 27.10.26): Nur die Einstellungen
/// (fork/ui/settings/settings_page.dart, _logout) räumten Dateicache und
/// WebView-Cookies (Moodle-Anmeldung) auf; die Kontenliste entfernte das
/// Konto ohne beides, und „Konto zurücksetzen“ (ResetAccountPage, jetzt
/// gelöscht) sogar ohne Rückfrage. Die Rückfrage stellt weiter der Aufrufer.
/// Grenze: Die WebView-Cookies gelten für alle Konten – andere Konten melden
/// sich in Moodle neu an. Danach wird die Hintergrundabfrage neu bewertet
/// (refreshBackgroundService), damit Meldungen des Kontos verschwinden und
/// sie stoppt, wenn kein Konto mehr Meldungen will.
///
/// Startbildschirm-Widget: Das Kind verschwindet aus der Datei, ohne
/// übriges Kind wird sie gelöscht (removeHomeWidgetKid,
/// home_widget_sync.dart). Ursache (Prüfung 28.10.26): Vorher blieb ein
/// abgemeldetes Kind mit seinem letzten Stand auf dem Startbildschirm.
/// Grenze: Die übrigen Kinder werden in der Sprache der Einstellung neu
/// geschrieben (wie der Hintergrund-Lauf, notify_task.dart), nicht in der
/// des Widget-Baums.
Future<void> removeAccountFromDevice(WidgetRef ref, int localId) async {
  String? root;
  try {
    root = ref.read(lanisConfigProvider).documentCacheDirectory;
  } catch (_) {}
  String? language;
  try {
    language = ref.read(languageProvider);
  } catch (_) {}
  // Caterer-Zugänge, Wochen und Erinnerungen des Kontos (forgetMealAccount,
  // Sicherheitsprüfung 03.11.26) – Kinder aus der Adressliste des Kontos,
  // solange es noch besteht.
  try {
    final db = ref.read(lanisDatabaseProvider);
    final acc = TypedSettings.account(db, localId);
    final mensa = MensaAddresses.decode(
      acc.getString('fork/$mensaUrlsSetting'),
    );
    await forgetMealAccount(
      ref.read(sharedOverAccountSettingsProvider),
      localId,
      kids: mensa.byKid.keys,
      forgetLogin: forgetMensaLogin,
    );
  } catch (_) {}
  // Elternadressen des Kontos (mail_store.dart): Zuordnung, Token und
  // Auswahl; eine mit einem Geschwister geteilte Adresse bleibt für dieses.
  try {
    await MailStore(
      ref.read(sharedOverAccountSettingsProvider),
    ).unlinkAccount(localId);
    await clearMailFiles();
  } catch (_) {}
  // Meldungen des Kontos: Einzelmeldungen (Nummernbereich localId × 10⁶,
  // BackgroundTaskToolkit._seedId) und seine Zeilen der Sammelmeldung.
  // Ursache (Gesamtprüfung Bereich 3, 04.12.26): Sie trugen Namen, Fächer
  // und Dateinamen des abgemeldeten Kindes weiter. Grenze: Ein Lauf, der
  // gerade läuft, prüft das Konto erst am Anfang jedes Kontos
  // (background_service.dart) und vor der Sammelmeldung (showForkSummary).
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    for (final n in await plugin.getActiveNotifications()) {
      final id = n.id;
      if (id != null && id ~/ 1000000 == localId) await plugin.cancel(id: id);
    }
  } catch (_) {}
  // Foto-Wahl des Kontos (live_data.dart showPhotoKey): Sie liegt in den
  // gemeinsamen Einstellungen; ein später unter derselben Nummer angelegtes
  // Konto erbte sie sonst (Nachprüfung 09.12.26).
  try {
    ref
        .read(sharedOverAccountSettingsProvider)
        .setBool(showPhotoKey(localId), null);
  } catch (_) {}
  // „Neu“ im Kurs (course_seen.dart): gleicher Grund wie die Foto-Wahl.
  try {
    forgetCourseSeen(ref.read(sharedOverAccountSettingsProvider), localId);
  } catch (_) {}
  // Essenskinder des Kontos (mensa_store.dart mensaOwnersKey).
  try {
    dropMensaOwnersOf(ref.read(sharedOverAccountSettingsProvider), localId);
  } catch (_) {}
  try {
    final shared = ref.read(sharedOverAccountSettingsProvider);
    final allowed = readSummaryAllowed(shared)..remove('$localId');
    writeSummaryAllowed(shared, allowed);
    pruneSummarySources(shared, allowed);
    await showSummary(
      shared,
      forkL10nFor(
        resolveLanguage(
          language,
          PlatformDispatcher.instance.locale.languageCode,
        ),
      ),
      alert: false,
    );
  } catch (_) {}
  await ref
      .read(authControllerProvider.notifier)
      .removeAccountAndContinue(localId);
  await deleteAccountDocuments(root, localId);
  // Cookies und Web-Speicher aller eingebetteten Seiten (web_data.dart),
  // dazu der Vermerk, für wen sie galten (web_owner.dart). Ursache für den
  // Vermerk (Nachprüfung 09.12.26): Ein später unter derselben Nummer
  // angelegtes Konto hätte als „dasselbe Kind“ gegolten und nichts geleert.
  try {
    await clearEmbeddedWebData();
  } catch (_) {}
  try {
    ref
        .read(sharedOverAccountSettingsProvider)
        .setString(portalWebOwnerKey, null);
  } catch (_) {}
  // Downloads aus Angeboten der Schule (portal_app_page.dart) – sie
  // gehörten womöglich zu diesem Konto.
  try {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'angebote'),
    );
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {}

  await removeHomeWidgetKid(
    localId,
    t: forkL10nFor(
      resolveLanguage(
        language,
        PlatformDispatcher.instance.locale.languageCode,
      ),
    ),
    now: DateTime.now(),
  );
  unawaited(refreshBackgroundService());
}
