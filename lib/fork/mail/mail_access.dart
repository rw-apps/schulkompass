import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart'
    show AccountType, sharedOverAccountSettingsProvider;

import '../l10n/l10n.dart';
import '../notify/summary.dart' show dropSummaryItems, mailSummaryPrefix;
import 'mail_graph.dart';
import 'mail_store.dart';
import 'ms_mail.dart';

/// Elternadressen für alle sichtbar: „Elternadresse verbinden“ im Blatt
/// des Kindes, in der Auswahl unter Nachrichten und bei der Erstanmeldung.
/// Eingeschaltet zusammen mit dem Datenschutzhinweis, der Microsoft nennt
/// (PRIVACY.md, privacyPolicyPublishedAt 2026-12-03 – alle stimmen einmal
/// neu zu). Vorher ging Verbinden nur über die Entwickler-Testseite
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
Future<String?> connectMailbox(
  WidgetRef ref,
  int accountId, {
  String? expect,
}) async {
  final c = await MsMail.connect();
  if (c == null) return null;
  if (expect != null && c.address != expect) throw MailOtherAccount(c.address);
  final graph = mailGraphOf(ref);
  await graph.store.link(accountId, c.address, c.refreshToken);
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
  final d = describeMsError(e);
  // 90095: Freigabe-Anfrage an Administratoren ist eingerichtet, gleiche
  // Lage für Eltern (Prüfbefund 03.12.26).
  if (d.contains('AADSTS90094') ||
      d.contains('AADSTS90095') ||
      d.contains('AADSTS65001')) {
    return t.mailNeedsAdmin;
  }
  return '${t.mailConnectFailed} $d';
}

/// Kann dieses Konto eine Elternadresse tragen? Alle außer Lehrkräften –
/// EINE Regel für Kindblatt, Auswahl unter Nachrichten und Erstanmeldung
/// (Prüfbefund 03.12.26: vorher nur im Kindblatt). Ursache: Lehrkräfte
/// bekommen von der Schule keine Elternadresse; der Eintrag führte nur zu
/// einer Microsoft-Anmeldung, die nichts bringt. Grenze: Kontoart
/// unbekannt (null) zählt als möglich.
bool mailOffered(AccountType? type) => type != AccountType.teacher;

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
