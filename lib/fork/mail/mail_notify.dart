import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import '../notify/summary.dart';
import 'mail_graph.dart';
import 'mail_store.dart';

/// Neue Mails der Elternadressen in der Sammel-Benachrichtigung
/// („Das Wichtigste“, summary.dart) – wie neue Portalnachrichten
/// (conversations/background.dart), im selben Hintergrundlauf
/// (callbackDispatcher, background_service.dart).
///
/// Was zählt: ungelesene Mails im Posteingang der letzten [recent] Tage,
/// höchstens die neuesten 25 (eine Graph-Seite). Ursache: Viele
/// Elternpostfächer haben hunderte alte ungelesene Rundmails; ohne
/// Zeitgrenze stünde die Meldung beim ersten Lauf voll davon. Wie beim
/// Portal gilt der aktuelle Stand: Was gelesen ist (in der App oder in
/// Outlook), fällt beim nächsten Lauf heraus.
///
/// Zuordnung: Die Zeilen stehen unter dem ersten Konto der Adresse, für
/// das Nachrichten-Benachrichtigungen erlaubt sind (Quelle `<Konto>/mail`,
/// summaryTopicsFor). Eine gemeinsame Adresse von Geschwistern erscheint
/// so nur einmal.
///
/// Grenzen: Unterordner melden nichts (die Schule sortiert dorthin meist
/// Erledigtes, Regeln der Eltern ebenso). Schlägt der Abruf einer Adresse
/// fehl (Netz, abgelaufene Anmeldung), bleiben die bisherigen Zeilen dieses
/// Kontos stehen, bis ein Lauf klappt – lieber eine alte Zeile als eine
/// verschwundene ungelesene Mail.
const recent = Duration(days: 7);

/// Je Konto ([owners]: erlaubt, Name in der Zeile) die Zeilen seiner
/// Adressen. Fehlt ein Konto im Ergebnis, ist sein Stand unbekannt (Fehler)
/// und soll unverändert bleiben; eine leere Liste leert die Quelle.
Future<Map<int, List<SummaryItem>>> buildMailSummary({
  required MailStore store,
  required MailGraph graph,
  required Map<int, String> owners,
  required ForkL10n t,
  required DateTime now,
}) async {
  final out = <int, List<SummaryItem>>{
    for (final id in owners.keys) id: <SummaryItem>[],
  };
  final failed = <int>{};
  for (final a in store.accounts()) {
    final owner = a.accountIds.where(owners.containsKey).firstOrNull;
    if (owner == null) continue;
    if (a.needsLogin) {
      failed.add(owner);
      continue;
    }
    try {
      final page = await graph
          .messages(a.address, inboxAlias)
          .timeout(const Duration(seconds: 20));
      out[owner]!.addAll(
        messageSummaryItems(
          scope: 'mail:${a.address}',
          name: owners[owner]!,
          unread: [
            for (final m in page.items)
              if (!m.read &&
                  m.received != null &&
                  now.difference(m.received!) <= recent)
                (id: m.id, from: m.sender, subject: m.subject),
          ],
          t: t,
        ),
      );
    } catch (e) {
      debugPrint('Elternadresse im Hintergrund übersprungen: ${e.runtimeType}');
      failed.add(owner);
    }
  }
  return {
    for (final e in out.entries)
      if (!failed.contains(e.key)) e.key: e.value,
  };
}
