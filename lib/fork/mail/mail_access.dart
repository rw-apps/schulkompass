import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart'
    show AccountType, sharedOverAccountSettingsProvider;

import '../demo/demo_mode.dart' show demoActive;
import '../l10n/l10n.dart';
import '../ui/language.dart' show languageKey;
import '../notify/summary.dart'
    show dropSummaryItems, mailSummaryPrefix, putSummaryItems;
import 'mail_graph.dart';
import 'mail_store.dart';
import 'ms_mail.dart';
import 'school_status.dart';

/// Elternadressen für alle sichtbar: „Elternadresse verbinden“ im Blatt
/// des Kindes, in der Auswahl unter Nachrichten und bei der Erstanmeldung.
/// Eingeschaltet zusammen mit dem Datenschutzhinweis, der Microsoft nennt
/// (PRIVACY.md, privacyPolicyPublishedAt 2026-12-08 – alle stimmen einmal
/// neu zu; die erste Schule hat am 08.12.26 freigegeben). Vorher ging Verbinden nur über die Entwickler-Testseite
/// (mail_test_page.dart).
const mailPublic = true;

/// Speicher der Elternadressen (gemeinsame Einstellungen des Geräts).
MailStore mailStoreOf(WidgetRef ref) =>
    MailStore(ref.read(sharedOverAccountSettingsProvider));

/// Wie [mailStoreOf], für Seiten ohne WidgetRef (live_today_page.dart).
MailStore mailStoreIn(BuildContext context) => MailStore(
  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sharedOverAccountSettingsProvider),
);

MailGraph? _graph;

/// Eine Graph-Verbindung für die ganze App, damit die Zugriffstoken
/// (MailGraph._cache) zwischen Liste, Auswahl und Detailseite geteilt
/// werden. Neu, wenn sich der Einstellungsspeicher ändert (Tests).
MailGraph mailGraphOf(WidgetRef ref) {
  final s = ref.read(sharedOverAccountSettingsProvider);
  final g = _graph;
  if (g != null && identical(g.store.settings, s)) return g;
  return _graph = MailGraph(MailStore(s));
}

/// Für Tests: eigene Verbindung (mit Fake-Dio) einsetzen.
@visibleForTesting
set debugMailGraph(MailGraph? g) => _graph = g;

/// Elternadresse für Konto [accountId] anmelden und merken. Liefert die
/// Adresse, null bei Abbruch; Fehler gehen an den Aufrufer (er zeigt sie,
/// describeMsError).
///
/// Mit [expect] (Neu anmelden): Meldet sich jemand im Microsoft-Blatt mit
/// einem anderen Konto an, wird nichts verbunden ([MailOtherAccount]).
/// Ursache (Prüfbefund 03.12.26): Sonst käme still eine zweite Adresse
/// dazu, und die alte bliebe abgelaufen stehen.
///
/// [school] (Schulnummer): Ergebnis an den Schulstatus melden
/// (school_status.dart) – geklappt = freigegeben, an der fehlenden
/// Freigabe gescheitert = in Vorbereitung. [tenant] aus der Prüfung
/// (microsoftTenantOf), sonst ohne.
Future<String?> connectMailbox(
  WidgetRef ref,
  int accountId, {
  String? expect,
  String? school,
  String? loginHint,
  String? tenant,
}) async {
  final status = school == null ? null : schoolStatusOf(ref);
  final MsConnected? c;
  try {
    c = await MsMail.connect(loginHint: loginHint);
  } catch (e) {
    if (status != null && isMailConsentMissing(e)) {
      await status.report(school!, SchoolReport.consentMissing, tenant: tenant);
    }
    rethrow;
  }
  if (c == null) return null;
  // Gemeldet wird nur, wenn das angemeldete Konto zur geprüften Schule
  // gehört (Kennung im Token, tid): Wählt jemand auf der Microsoft-Seite
  // trotz vorausgefüllter Adresse ein anderes Konto (etwa das der Firma),
  // stünde die Schule sonst für alle Familien als freigegeben da
  // (Prüfbefund 06.12.26). Ohne erwartete Kennung (Verbinden bei
  // freigegebener Schule) geht die aus dem Token mit.
  final tid = tokenTenant(c.accessToken);
  // Token nicht lesbar, aber eine Schule erwartet: lieber nicht melden.
  if (status != null && (tenant == null || tid == tenant)) {
    await status.report(school!, SchoolReport.signedIn, tenant: tid ?? tenant);
  }
  if (expect != null && c.address != expect) throw MailOtherAccount(c.address);
  final graph = mailGraphOf(ref);
  await graph.store.link(accountId, c.address, c.refreshToken);
  // „E-Mails der Schule jetzt verfügbar“ hat sich erledigt (Quelle
  // `<Konto>/school`, notify_task.dart forkSchoolReady): aus dem Speicher
  // und still aus der angezeigten Meldung – sonst stünde sie bis zum
  // nächsten Hintergrundlauf da (Prüfbefund 06.12.26).
  // Reihenfolge: erst aus der angezeigten Meldung nehmen (dropSummaryItems
  // zeichnet nur neu, wenn es den Schlüssel noch findet), dann die Quelle
  // leeren (Prüfbefund 06.12.26).
  final shared = graph.store.settings;
  String? chosen;
  try {
    chosen = shared.getString(languageKey);
  } catch (_) {}
  try {
    await dropSummaryItems(
      shared,
      forkL10nFor(
        resolveLanguage(
          chosen,
          PlatformDispatcher.instance.locale.languageCode,
        ),
      ),
      key: 'm|school-ready:$accountId',
    );
  } catch (_) {
    // Einstellungen nicht schreibbar – die Quelle wird unten trotzdem
    // geleert, der nächste Hintergrundlauf zeichnet neu.
  }
  putSummaryItems(shared, '$accountId/school', const []);
  graph.prime(c.address, c.accessToken, c.until);
  return c.address;
}

/// Zeit einer Mail wie die Portalnachrichten: „heute 14:12“, „gestern
/// 09:40“, sonst „Sa 28.11.“ (dateShort); null = leer.
String mailDateLabel(ForkL10n t, DateTime? d, DateTime now) {
  if (d == null) return '';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  // Kalendertage vergleichen statt Differenz in Stunden: Über die
  // Zeitumstellung hat ein Tag 23 oder 25 Stunden.
  if (day == today) return t.mailToday(formatTime(d));
  if (day == DateTime(now.year, now.month, now.day - 1)) {
    return t.mailYesterday(formatTime(d));
  }
  return formatDate(t, t.dateShort, d);
}

class MailOtherAccount implements Exception {
  const MailOtherAccount(this.address);
  final String address;
}

/// Geöffnete Anhänge im Zwischenspeicher löschen (mail_detail_page.dart
/// legt sie unter „mail/“ ab) – beim Trennen einer Adresse und beim
/// Entfernen eines Kontos, damit keine persönlichen Dateien liegen
/// bleiben. Sonst räumt das System den Zwischenspeicher bei Platzmangel.
Future<void> clearMailFiles() async {
  final tmp = (await getTemporaryDirectory()).path;
  // Auch „share_plus“: Das Teilen-Paket kopiert jede geteilte Datei
  // (GiroCode, Eingaben-Datei, anonymer Export) dorthin und löscht sie erst
  // beim nächsten Teilen (share_plus 13.3.1, Share.kt) – ohne das stimmte
  // „gelöscht beim Trennen“ aus PRIVACY.md für geteilte GiroCodes nicht
  // (Datenschutzprüfung 04.12.26).
  for (final name in ['mail', 'share_plus']) {
    try {
      final d = Directory('$tmp/$name');
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}

/// Meldung zu einem gescheiterten Verbinden. Fehlt die Freigabe der Schule
/// (AADSTS90094 „Administratorgenehmigung erforderlich“, AADSTS65001
/// „Zustimmung fehlt“), ein verständlicher Satz statt des Codes – das ist
/// bei Schulen ohne Freigabe der häufigste Fall. Sonst der Code zum
/// Weitergeben (describeMsError).
String mailConnectError(ForkL10n t, Object e) {
  if (isMailConsentMissing(e)) return t.mailNeedsAdmin;
  return '${t.mailConnectFailed} ${describeMsError(e)}';
}

/// Scheiterte die Anmeldung an der fehlenden Freigabe der Schule? 90094
/// „Administratorgenehmigung erforderlich“, 90095 dasselbe mit
/// eingerichteter Freigabe-Anfrage (Prüfbefund 03.12.26), 65001
/// „Zustimmung fehlt“.
bool isMailConsentMissing(Object e) {
  final d = describeMsError(e);
  return d.contains('AADSTS90094') ||
      d.contains('AADSTS90095') ||
      d.contains('AADSTS65001');
}

/// Kennung des Microsoft-Verzeichnisses (tid) aus einem Zugriffstoken;
/// null, wenn es sich nicht lesen lässt. Nur zum Vergleich mit der
/// geprüften Schule, nie zur Prüfung der Echtheit (das tut Microsoft).
String? tokenTenant(String token) {
  try {
    final parts = token.split('.');
    if (parts.length < 2) return null;
    final body = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
    final j = jsonDecode(body);
    final tid = j is Map ? j['tid'] : null;
    return tid is String ? tid : null;
  } catch (_) {
    return null;
  }
}

/// Schulstatus-Dienst mit dem Gerätespeicher (school_status.dart).
SchoolStatusService schoolStatusOf(WidgetRef ref) => SchoolStatusService(
  SchoolStatusStore(ref.read(sharedOverAccountSettingsProvider)),
);

/// Kann dieses Konto eine Elternadresse tragen? Alle außer Lehrkräften –
/// EINE Regel für Kindblatt, Auswahl unter Nachrichten und Erstanmeldung
/// (Prüfbefund 03.12.26: vorher nur im Kindblatt). Ursache: Lehrkräfte
/// bekommen von der Schule keine Elternadresse; der Eintrag führte nur zu
/// einer Microsoft-Anmeldung, die nichts bringt. Grenze: Kontoart
/// unbekannt (null) zählt als möglich.
bool mailOffered(AccountType? type) => type != AccountType.teacher;

/// [mailOffered] für die Oberfläche: im Vorführmodus nie (Prüfbefund
/// 08.12.26, Freischaltung). Ursache: Die Beispielkonten haben keine echte
/// Schule; „Verbinden“ führte zu einer echten Microsoft-Anmeldung und einer
/// Meldung an den Statusdienst unter der Beispiel-Schulnummer.
/// Grenze: NUR an Stellen, die Beispielkonten zeigen. Der Hintergrundlauf
/// (background_service.dart, BackgroundFetch auch im Prozess der offenen
/// App) arbeitet mit den echten Konten und nimmt [mailOffered] – sonst
/// leerte er während einer Demo deren Zeile „Schule freigegeben“ und sie
/// klänge danach ein zweites Mal (Nachprüfung 08.12.26).
bool mailShown(AccountType? type) => !demoActive && mailOffered(type);

/// Elternadresse von Konto [accountId] trennen: Zuordnung und Token
/// (MailStore.unlink), geöffnete Anhänge und ihre Zeilen in der
/// Sammelmeldung – sonst stünden sie nach dem Trennen für immer da, weil
/// kein Mail-Lauf mehr kommt (Prüfbefund 03.12.26). Die Zeilen bleiben,
/// solange die Adresse noch einem Geschwister gehört.
Future<void> forgetMailbox(
  WidgetRef ref,
  int accountId,
  String address,
  ForkL10n t,
) async {
  final store = mailStoreOf(ref);
  await store.unlink(accountId, address);
  await clearMailFiles();
  if (store.accounts().any((a) => a.address == address)) return;
  mailGraphOf(ref).forgetAddress(address);
  try {
    await dropSummaryItems(
      ref.read(sharedOverAccountSettingsProvider),
      t,
      prefix: mailSummaryPrefix(address),
    );
  } catch (_) {}
}

/// Ergebnis des Prüfen-Blatts (mail_check_sheet.dart, Entwürfe status-2 bis
/// status-4, 06.12.26).
sealed class MailCheckOutcome {
  const MailCheckOutcome();
}

/// Verbunden; die Adresse, wie Microsoft sie meldet.
class MailCheckConnected extends MailCheckOutcome {
  const MailCheckConnected(this.address);
  final String address;
}

/// Microsoft-Schule, Freigabe fehlt: „in Vorbereitung“ (status-4).
class MailCheckPending extends MailCheckOutcome {
  const MailCheckPending();
}

/// Kein Microsoft-Schulkonto: nichts gespeichert (status-3).
class MailCheckNone extends MailCheckOutcome {
  const MailCheckNone();
}

/// Bleibt auf der Eingabe, mit Satz darunter (ungültig, nicht erreichbar,
/// anderer Anmeldefehler); [message] null = abgebrochen, ohne Satz.
class MailCheckRetry extends MailCheckOutcome {
  const MailCheckRetry([this.message]);
  final String? message;
}

/// Prüfen und, bei einer Microsoft-Schule, gleich anmelden (Konzept
/// 06.12.26): erst die Domain bei Microsoft (microsoftTenantOf, nur der
/// Teil hinter dem @), dann die Anmeldung mit vorausgefüllter Adresse.
/// Gescheitert an der fehlenden Freigabe = „in Vorbereitung“; gemeldet wird
/// in connectMailbox. Eine Adresse ohne Microsoft meldet nichts: Sie kann
/// privat sein und sagt über die Schule nichts.
Future<MailCheckOutcome> checkAndConnect(
  WidgetRef ref,
  ForkL10n t, {
  required int accountId,
  required String school,
  required String address,
  Future<String?> Function(String domain)? tenantOf,
  @visibleForTesting
  Future<String?> Function(String hint, String tenant)? connect,
}) async {
  final domain = mailDomain(address);
  if (domain == null) return MailCheckRetry(t.mailCheckInvalid);
  final String? tenant;
  try {
    tenant = await (tenantOf ?? microsoftTenantOf)(domain);
  } catch (_) {
    return MailCheckRetry(t.mailCheckOffline);
  }
  if (tenant == null) return const MailCheckNone();
  try {
    final a = connect != null
        ? await connect(address.trim(), tenant)
        : await connectMailbox(
            ref,
            accountId,
            school: school,
            loginHint: address.trim(),
            tenant: tenant,
          );
    return a == null ? const MailCheckRetry() : MailCheckConnected(a);
  } catch (e) {
    if (isMailConsentMissing(e)) return const MailCheckPending();
    return MailCheckRetry(mailConnectError(t, e));
  }
}
