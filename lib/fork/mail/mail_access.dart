import 'dart:io';

import 'package:dio/dio.dart' show DioException, DioExceptionType;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart'
    show AccountType, sharedOverAccountSettingsProvider;

import '../demo/demo_mode.dart' show demoActive;
import '../l10n/l10n.dart';
import '../notify/summary.dart' show dropSummaryItems, mailSummaryPrefix;
import 'mail_graph.dart';
import 'mail_store.dart';
import 'ms_mail.dart';

/// Elternadressen für alle sichtbar: „Elternadresse verbinden“ im Blatt
/// des Kindes, in der Auswahl unter Nachrichten und bei der Erstanmeldung.
/// Eingeschaltet zusammen mit dem Datenschutzhinweis, der Microsoft nennt
/// (PRIVACY.md, privacyPolicyPublishedAt 2026-12-08, seit 9555 2026-12-09 –
/// alle stimmen einmal
/// neu zu; die erste Schule hat am 08.12.26 freigegeben). Vorher ging
/// Verbinden nur über die Entwickler-Testseite (mail_test_page.dart).
///
/// Ohne Statusdienst (Reinhard 08.12.26, Version 9546): Ob eine Schule
/// Schulkompass zugelassen hat, sagt Microsoft bei der Anmeldung
/// ([classifyMailError]); die App fragt keinen eigenen Server. Schulen
/// lassen die App selbst zu (docs/schulen, [schoolInfoUrl]).
const mailPublic = true;

/// Seite für Schulen (GitHub Pages, docs/schulen/index.html): Freigabe bei
/// Microsoft mit dem Administratorkonto der Schule. Eltern geben den Link
/// aus dem Ergebnis „Freigabe fehlt“ weiter (mail_connect_flow.dart).
const schoolInfoUrl = 'https://rw-apps.github.io/schulkompass/schulen/';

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

/// Wie [mailGraphOf], aus einem BuildContext (ohne WidgetRef).
MailGraph mailGraphIn(BuildContext context) {
  final s = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sharedOverAccountSettingsProvider);
  final g = _graph;
  if (g != null && identical(g.store.settings, s)) return g;
  return _graph = MailGraph(MailStore(s));
}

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
/// [classifyMailError]).
///
/// Mit [expect] (Neu anmelden): Meldet sich jemand im Microsoft-Blatt mit
/// einem anderen Konto an, wird nichts verbunden ([MailOtherAccount]).
/// Ursache (Prüfbefund 03.12.26): Sonst käme still eine zweite Adresse
/// dazu, und die alte bliebe abgelaufen stehen.
Future<String?> connectMailbox(
  WidgetRef ref,
  int accountId, {
  String? expect,
}) async {
  final c = await MsMail.connect();
  if (c == null) return null;
  if (expect != null && c.address != expect) throw MailOtherAccount(c.address);
  await linkConnection(ref, accountId, c);
  return c.address;
}

/// Angemeldetes Postfach [c] mit Konto [accountId] verbinden: Token und
/// Zuordnung merken (MailStore.link), Zugriffstoken für die erste Liste
/// vorhalten.
///
/// [student]: aus einem Schülerkonto (Bezeichnung „Schüleradresse“, nie mit
/// Geschwistern geteilt; MailAccount.student); null = bisheriger Stand.
Future<void> linkConnection(
  WidgetRef ref,
  int accountId,
  MsConnected c, {
  bool? student,
}) async {
  final graph = mailGraphOf(ref);
  await graph.store.link(
    accountId,
    c.address,
    c.refreshToken,
    student: student,
  );
  graph.prime(c.address, c.accessToken, c.until);
}

/// Ausgang einer Anmeldung zum Verbinden (mail_connect_flow.dart, Entwurf
/// „ohne Statusdienst“, abgenommen 08.12.26): möglich, Freigabe fehlt,
/// Adresse nicht nutzbar – mehr sagen wir Eltern nicht.
sealed class MailAttempt {
  const MailAttempt();
}

class MailAttemptOk extends MailAttempt {
  const MailAttemptOk(this.connection);
  final MsConnected connection;
}

/// Im Microsoft-Blatt abgebrochen: nichts anzeigen.
class MailAttemptCancelled extends MailAttempt {
  const MailAttemptCancelled();
}

/// Die Schule hat Schulkompass (für diese Person) nicht zugelassen.
class MailAttemptRelease extends MailAttempt {
  const MailAttemptRelease();
}

/// Diese Adresse geht mit Schulkompass nicht (privates Microsoft-Konto,
/// unbekanntes Konto).
class MailAttemptUnusable extends MailAttempt {
  const MailAttemptUnusable();
}

/// Anderer Fehler (Netz, Microsoft); [detail] zum Weitergeben.
class MailAttemptFailed extends MailAttempt {
  const MailAttemptFailed(this.detail, {this.offline = false});
  final String detail;
  final bool offline;
}

/// Anmelden, ohne zu verbinden; Fehler als [MailAttempt] statt Ausnahme.
Future<MailAttempt> attemptMailLogin({
  @visibleForTesting Future<MsConnected?> Function()? connect,
}) async {
  try {
    final c = await (connect ?? MsMail.connect)();
    return c == null ? const MailAttemptCancelled() : MailAttemptOk(c);
  } catch (e) {
    return classifyMailError(e);
  }
}

/// Fehler der Anmeldung einordnen. Freigabe fehlt: AADSTS90094
/// „Administratorgenehmigung erforderlich“, 90095 dasselbe mit
/// eingerichteter Freigabe-Anfrage, 65001 „Zustimmung fehlt“, 50105 „der
/// Person nicht zugewiesen“ (die Schule hat die App nur für bestimmte
/// Gruppen zugelassen). Nicht nutzbar: 50020/500200 (privates oder fremdes
/// Konto), 50034 (Konto gibt es nicht). Grenze: Eine berufliche Adresse,
/// deren Firma die App nicht zugelassen hat, sieht für Microsoft genauso
/// aus wie eine Schule ohne Freigabe – dann steht „Freigabe fehlt“.
MailAttempt classifyMailError(Object e) {
  final d = describeMsError(e);
  // 65004: Zustimmung auf der Microsoft-Seite abgelehnt – wie Abbrechen,
  // nichts anzeigen (Nachprüfung 08.12.26).
  if (d.contains('AADSTS65004')) return const MailAttemptCancelled();
  if (isMailConsentMissing(e) || d.contains('AADSTS50105')) {
    return const MailAttemptRelease();
  }
  if (d.contains('AADSTS50020') ||
      d.contains('AADSTS500200') ||
      d.contains('AADSTS50034')) {
    return const MailAttemptUnusable();
  }
  final offline =
      e is SocketException ||
      (e is DioException &&
          (e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout)) ||
      d.contains('network_error') ||
      d.contains('Network error') ||
      // iOS: NSURLErrorDomain -1009 (Nachprüfung 08.12.26).
      d.contains('-1009') ||
      d.contains('appears to be offline');
  return MailAttemptFailed(d, offline: offline);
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
  // Ohne Zwischenspeicher-Pfad (Plugin fehlt, z. B. in Tests) gibt es auch
  // keine Dateien; Trennen und Ersetzen (mail_connect_flow.dart) sollen
  // daran nicht scheitern.
  final String tmp;
  try {
    tmp = (await getTemporaryDirectory()).path;
  } catch (_) {
    return;
  }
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
  if (classifyMailError(e) is MailAttemptRelease) return t.mailNeedsRelease;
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

/// Schülerkonto: Die Adresse heißt dort „Schuladresse“ bzw. in Listen
/// „Schüleradresse“ (Entwurf 08.12.26). Die Kontoart kommt vom Login ins
/// Schulportal; welche Adresse jemand bei Microsoft eingibt, sieht die App
/// nicht.
bool isStudentAccount(AccountType? type) => type == AccountType.student;

/// Kann dieses Konto eine Elternadresse tragen? Alle außer Lehrkräften –
/// EINE Regel für Kindblatt, Auswahl unter Nachrichten und Erstanmeldung
/// (Prüfbefund 03.12.26: vorher nur im Kindblatt). Ursache: Lehrkräfte
/// bekommen von der Schule keine Elternadresse; der Eintrag führte nur zu
/// einer Microsoft-Anmeldung, die nichts bringt. Grenze: Kontoart
/// unbekannt (null) zählt als möglich.
bool mailOffered(AccountType? type) => type != AccountType.teacher;

/// [mailOffered] für die Oberfläche: im Vorführmodus nie (Prüfbefund
/// 08.12.26, Freischaltung). Ursache: Die Beispielkonten haben keine echte
/// Schule; „Verbinden“ führte zu einer echten Microsoft-Anmeldung, und die
/// Adresse hinge an einem Beispielkonto. Grenze: NUR an Stellen, die
/// Beispielkonten zeigen; der Hintergrundlauf (background_service.dart)
/// arbeitet mit den echten Konten und nimmt [mailOffered].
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
  // Speicher der gemeinsamen Graph-Verbindung: derselbe wie mailStoreOf,
  // aber in Tests mit Speicher statt Schlüsselbund (debugMailGraph).
  final store = mailGraphOf(ref).store;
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
