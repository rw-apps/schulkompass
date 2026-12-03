import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart' show sharedOverAccountSettingsProvider;

import '../l10n/l10n.dart';
import 'mail_graph.dart';
import 'mail_store.dart';
import 'ms_mail.dart';

/// Elternadressen für alle sichtbar? Bis die Schule den Zugriff freigegeben
/// hat, der Test klappt und PRIVACY.md Microsoft nennt (Prüfbefund
/// 03.12.26), nein: Verbinden geht dann nur über die Entwickler-Testseite
/// (mail_test_page.dart). Was einmal verbunden ist, zeigt die App aber
/// überall (Nachrichten, Kindblatt) – sonst ließe es sich nicht prüfen.
const mailPublic = false;

/// Speicher der Elternadressen (gemeinsame Einstellungen des Geräts).
MailStore mailStoreOf(WidgetRef ref) =>
    MailStore(ref.read(sharedOverAccountSettingsProvider));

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
Future<String?> connectMailbox(WidgetRef ref, int accountId) async {
  final c = await MsMail.connect();
  if (c == null) return null;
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
