import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import '../notify/summary.dart';
import 'mail_graph.dart';
import 'mail_store.dart';
import 'payment_request.dart';

/// Neue Mails der Elternadressen in der Sammel-Benachrichtigung
/// („Das Wichtigste“, summary.dart) – wie neue Portalnachrichten
/// (conversations/background.dart), im selben Hintergrundlauf
/// (callbackDispatcher, background_service.dart).
///
/// Was zählt: ungelesene Mails im Posteingang der letzten [recent] Tage,
/// höchstens 25 je Adresse (MailGraph.unreadSince, Filter bei Microsoft).
/// Ursache der Zeitgrenze: Viele Elternpostfächer haben hunderte alte
/// ungelesene Rundmails; ohne sie stünde die Meldung beim ersten Lauf voll
/// davon. Wie beim Portal gilt der aktuelle Stand: Was gelesen ist (in der
/// App oder in Outlook), fällt beim nächsten Lauf heraus.
///
/// Zuordnung: Die Zeilen stehen unter dem ersten Konto der Adresse, für
/// das Nachrichten-Benachrichtigungen erlaubt sind (Quelle `<Konto>/mail`,
/// summaryTopicsFor); eine gemeinsame Adresse von Geschwistern erscheint so
/// nur einmal, mit beiden Namen („Lena + Tim“).
///
/// Grenzen (Prüfbefund 03.12.26, je Adresse statt je Konto):
/// - Unterordner melden nichts (die Schule sortiert dorthin meist
///   Erledigtes, Regeln der Eltern ebenso).
/// - Schlägt der Abruf einer Adresse fehl (Netz, Zeitlimit), bleiben genau
///   ihre bisherigen Zeilen stehen; die anderen Adressen des Kontos werden
///   neu geschrieben.
/// - Abgelaufene Anmeldung ([MailAccount.needsLogin]): Ihre Zeilen fallen
///   weg – sie ließen sich in der App nicht öffnen, und der Zustand endet
///   erst mit „Neu anmelden“; den Hinweis zeigt „Nachrichten“.
/// - Alle Adressen laufen gleichzeitig mit je [perAddress] Zeitlimit,
///   damit eine hängende Adresse die Sammelmeldung am Ende des Laufs nicht
///   aufhält (Android-Doku: JobScheduler-Jobs höchstens 10 min; iOS gibt
///   BackgroundFetch 30 s; background_service.dart _runLockFor).
const recent = Duration(days: 7);
const perAddress = Duration(seconds: 15);

/// Je Konto in [owners] (Wert: Name des Kindes für die Zeile, leer = ohne)
/// die neuen Zeilen der Quelle `<Konto>/mail`. [previous] liefert die
/// bisher abgelegten Zeilen eines Kontos (summaryItemsOf).
Future<Map<int, List<SummaryItem>>> buildMailSummary({
  required MailStore store,
  required MailGraph graph,
  required Map<int, String> owners,
  required ForkL10n t,
  required DateTime now,
  List<SummaryItem> Function(int account)? previous,
}) async {
  final out = <int, List<SummaryItem>>{
    for (final id in owners.keys) id: <SummaryItem>[],
  };
  final keep = <int, Set<String>>{};
  final jobs = <Future<void>>[];
  for (final a in store.accounts()) {
    final mine = [
      for (final id in a.accountIds)
        if (owners.containsKey(id)) id,
    ];
    if (mine.isEmpty || a.needsLogin) continue;
    final owner = mine.first;
    final name = [
      for (final id in mine)
        if (owners[id]!.isNotEmpty) owners[id]!,
    ].join(' + ');
    jobs.add(() async {
      // Zahlungen für die Übersicht (payment_request.dart PaymentRegister):
      // gleichzeitig, eigenes Zeitlimit; ein Fehler hier stört die
      // Benachrichtigung nicht.
      final sync = syncPayments(store, graph, a.address);
      try {
        final unread = await graph
            .unreadSince(a.address, now.subtract(recent))
            .timeout(perAddress);
        // Je Schlüssel der Sammelmeldung die Mail (mailSummaryKey) – statt
        // die Kennung aus dem Schlüssel zurückzurechnen.
        final byKey = {
          for (final m in unread) mailSummaryKey(a.address, m.id): m,
        };
        final reg = PaymentRegister(store.settings);
        out[owner]!.addAll([
          for (final i in messageSummaryItems(
            // Ergibt mailSummaryKey(address, id) – 'm|mail:<adresse>|<id>';
            // geprüft in mail_data_test.dart („gelesene Mail fällt …“).
            scope: 'mail:${a.address}',
            name: name,
            mail: true,
            unread: [
              for (final m in unread)
                if (!m.read) (id: m.id, from: m.sender, subject: m.subject),
            ],
            t: t,
          ))
            // Zahlungsaufforderung (Abnahme 04.12.26): einmal beim Eintreffen
            // Posten, Betrag und Frist statt „E-Mail von …“ – reine Info, keine
            // wiederkehrende Mahnung. Gleich in die Liste, damit „Heute“ nicht
            // erst auf den Suchindex wartet.
            switch (byKey[i.key]) {
              final m? when parsePaymentPreview(m.subject, m.preview) != null =>
                () {
                  final p = parsePaymentPreview(m.subject, m.preview)!;
                  reg.put(
                    a.address,
                    m.id,
                    linked: store.isLinked(a.address),
                    items: p.items,
                    cents: p.totalCents,
                    due: p.due,
                    received: m.received,
                  );
                  return SummaryItem(
                    key: i.key,
                    kind: i.kind,
                    name: i.name,
                    text: paymentSummaryText(t, p),
                  );
                }(),
              _ => i,
            },
        ]);
      } on MailNeedsLogin {
        // Gerade abgelehnt: Zeilen fallen weg wie bei needsLogin oben.
      } catch (e) {
        debugPrint(
          'Elternadresse im Hintergrund übersprungen: ${e.runtimeType}',
        );
        keep.putIfAbsent(owner, () => {}).add(mailSummaryPrefix(a.address));
      }
      await sync;
    }());
  }
  await Future.wait(jobs);
  for (final e in keep.entries) {
    for (final i in previous?.call(e.key) ?? const <SummaryItem>[]) {
      if (e.value.any(i.key.startsWith)) out[e.key]!.add(i);
    }
  }
  return out;
}

/// „Zahlung Skifahrt Klasse 8 · 280,00 € bis Fr 15.1.“ – ohne Frist ohne
/// „bis …“.
/// Ohne Betrag (Wunsch 04.12.26 nach Gesamtprüfung Bereich 3): Eine
/// Benachrichtigung kann auf dem Sperrbildschirm stehen; Betrag und
/// Verwendungszweck gehören in die App (Zahlungskarte, Übersicht).
String paymentSummaryText(ForkL10n t, PaymentPreview p) {
  final title = paymentTitle(t, p.items);
  return switch (p.due) {
    final d? => t.summaryPaymentDue(title, formatDate(t, t.dateShort, d)),
    null => t.summaryPayment(title),
  };
}

/// Zahlungsaufforderungen der Adresse suchen und in die Liste eintragen
/// (Übersicht „Zahlungen“, Zeile auf „Heute“); Treffer im Papierkorb, in
/// „Gesendet“ oder „Entwürfe“ herausnehmen. Fehler und Zeitlimit
/// schlucken: Beim nächsten Lauf oder beim Öffnen von „Nachrichten“ kommt
/// die Liste nach. Grenze: Läuft nur für Konten, deren
/// Nachrichten-Benachrichtigungen an sind (forkMailSummary bricht sonst
/// vorher ab); dann füllt sich die Liste nur über „Nachrichten“.
Future<void> syncPayments(
  MailStore store,
  MailGraph graph,
  String address,
) async {
  try {
    final r = await graph.paymentCandidates(address).timeout(perAddress);
    final reg = PaymentRegister(store.settings);
    for (final id in r.gone) {
      reg.remove(address, id);
    }
    for (final m in r.found) {
      final p = parsePaymentPreview(m.subject, m.preview);
      if (p == null) continue;
      reg.put(
        address,
        m.id,
        linked: store.isLinked(address),
        items: p.items,
        cents: p.totalCents,
        due: p.due,
        received: m.received,
      );
    }
  } catch (e) {
    debugPrint('Zahlungen im Hintergrund übersprungen: ${e.runtimeType}');
  }
}
