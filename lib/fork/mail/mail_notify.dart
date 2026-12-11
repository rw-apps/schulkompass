import 'package:dio/dio.dart' show DioException;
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
      // Zahlungen und Eingangsbestätigungen für die Übersicht
      // (payment_request.dart): gleichzeitig, eigenes Zeitlimit; ein Fehler
      // hier stört die Benachrichtigung nicht.
      final sync = syncPayments(store, graph, a.address);
      try {
        final unread = await graph
            .unreadSince(a.address, now.subtract(recent))
            .timeout(perAddress);
        final reg = PaymentRegister(store.settings);
        final receipts = PaymentReceipts(store.settings);
        final linked = store.takesPayments(a.address);
        // Ungelesene Zahlungs- und Bestätigungsmails gleich eintragen, damit
        // „Heute“ und die Zeilen unten nicht erst auf den Suchindex warten.
        final pays = <String, PaymentPreview>{};
        final receiptIds = <String, int>{};
        for (final m in unread) {
          // Getrennte Adresse (linked false, MailStore.takesPayments): auch
          // in der Benachrichtigung „E-Mail von …“ statt „Zahlung: …“.
          if (!linked) continue;
          // Nur aus zugelassener Absender-Domain (paymentSenderAllowed);
          // echt erst nach verifyPaymentSenders unten.
          if (!paymentSenderAllowed(m.fromAddress)) continue;
          if (parsePaymentPreview(m.subject, m.preview) case final p?) {
            pays[m.id] = p;
            reg.put(
              a.address,
              m.id,
              linked: linked,
              items: p.items,
              cents: p.totalCents,
              due: p.due,
              received: m.received,
              subject: m.subject,
              messageId: m.messageId,
              trusted: null,
            );
          } else if (parsePaymentReceipt(m.subject, m.preview) case final c?) {
            receiptIds[m.id] = c;
            receipts.put(
              a.address,
              m.id,
              linked: linked,
              cents: c,
              received: m.received,
              messageId: m.messageId,
              trusted: null,
            );
          }
        }
        await sync;
        // Absender der neuen Zahlungsmails prüfen, bevor die Meldung sie
        // als „Zahlung“ nennt; nicht bestätigte bleiben „E-Mail von …“.
        // Nur die neuen Mails dieser Meldung (syncPayments hat den Rest
        // schon geprüft; Zeitbudget, Nachprüfung 9556).
        await verifyPaymentSenders(
          store,
          graph,
          a.address,
          onlyIds: {...pays.keys, ...receiptIds.keys},
          budget: const Duration(seconds: 8),
        );
        pays.removeWhere((id, _) => reg.trustOf(a.address, id) != true);
        // Bestätigungen ebenso (Nachprüfung 9556: sonst „Eingang einer
        // Zahlung bestätigt“ für eine gefälschte Mail).
        // Eine Kopie wird nicht eigens gespeichert – dann zählt das
        // gespeicherte Original (keyFor, wie die Liste; Nachprüfung 9556).
        receiptIds.removeWhere(
          (id, cents) =>
              receipts.trustOfKey(
                receipts.keyFor(
                  a.address,
                  id,
                  unread.firstWhere((m) => m.id == id).messageId,
                  cents,
                ),
              ) !=
              true,
        );
        final all = reg.entries(now: now);
        // Mit ausgeblendeten: Die erste Aufforderung ist oft schon gelöscht,
        // wenn die Erinnerung kommt.
        final withRemoved = reg.entries(now: now, withRemoved: true);
        final match = storedPaymentMatch(store.settings, now: now);
        final owners = {
          for (final x in store.accounts())
            x.address: ([...x.accountIds]..sort()).join(','),
        };
        final since = paymentSinceFor(
          store.settings,
          [for (final x in store.accounts()) x.address],
          owners,
          now,
          write: false,
        );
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
            switch (_mailId(i.key, a.address)) {
              // Zahlungsaufforderung (Abnahme 04.12.26): einmal beim
              // Eintreffen Posten und Frist statt „E-Mail von …“; eine
              // Erinnerung der Schule als „Zahlungserinnerung“ (Wunsch
              // 05.12.26) – am Betreff oder an einer früheren gleichen
              // Aufforderung (remindsOf).
              final id? when pays[id] != null => i.withText(
                paymentSummaryText(
                  t,
                  pays[id]!,
                  reminder:
                      isPaymentReminder(
                        unread.firstWhere((m) => m.id == id).subject,
                      ) ||
                      withRemoved.any(
                        (r) =>
                            r.address == a.address &&
                            r.id == id &&
                            remindsOf(r, withRemoved),
                      ),
                ),
              ),
              // Eingangsbestätigung (Wunsch 05.12.26): „Zahlung eingegangen:
              // Posten“, ohne Betrag.
              final id? when receiptIds.containsKey(id) => i.withText(
                receiptSummaryText(
                  t,
                  // Kopie einer gespeicherten Bestätigung: deren Zuordnung.
                  match.receiptTargets[receipts.keyFor(
                    a.address,
                    id,
                    unread.firstWhere((m) => m.id == id).messageId,
                    receiptIds[id]!,
                  )],
                ),
              ),
              _ => i,
            },
          ...dueSoonSummaryItems(
            t: t,
            address: a.address,
            name: name,
            entries: all,
            match: match,
            marks: PaymentMarks(store.settings).all(),
            owners: owners,
            legacy: (r) => paymentIsLegacy(r.due, r.received, since[r.address]),
            legacyEntries: withRemoved,
            unreadPayments: {
              for (final id in pays.keys) PaymentMarks.key(a.address, id),
            },
            active: {
              for (final x in store.accounts())
                if (!x.needsLogin) x.address,
            },
            now: now,
          ),
        ]);
      } on MailNeedsLogin {
        // Gerade abgelehnt: Zeilen fallen weg wie bei needsLogin oben.
        await sync;
      } catch (e) {
        debugPrint(
          'Elternadresse im Hintergrund übersprungen: ${e.runtimeType}',
        );
        keep.putIfAbsent(owner, () => {}).add(mailSummaryPrefix(a.address));
        await sync;
      }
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

/// Mail-Kennung aus dem Schlüssel der Sammelmeldung (mailSummaryKey).
String? _mailId(String key, String address) {
  final prefix = mailSummaryPrefix(address);
  return key.startsWith(prefix) ? key.substring(prefix.length) : null;
}

/// „Zahlung Skifahrt Klasse 8 bis Fr 15.1.“ – ohne Frist ohne
/// „bis …“; mit [reminder] „Zahlungserinnerung: …“.
/// Ohne Betrag (Wunsch 04.12.26 nach Gesamtprüfung Bereich 3): Eine
/// Benachrichtigung kann auf dem Sperrbildschirm stehen; Betrag und
/// Verwendungszweck gehören in die App (Zahlungskarte, Übersicht).
String paymentSummaryText(
  ForkL10n t,
  PaymentPreview p, {
  bool reminder = false,
}) {
  final title = paymentTitle(t, p.items);
  return switch (p.due) {
    final d? when reminder => t.summaryPaymentReminderDue(
      title,
      formatDate(t, t.dateShort, d),
    ),
    null when reminder => t.summaryPaymentReminder(title),
    final d? => t.summaryPaymentDue(title, formatDate(t, t.dateShort, d)),
    null => t.summaryPayment(title),
  };
}

/// Zeile einer Eingangsbestätigung: der Posten, wenn die Bestätigung auf
/// genau eine Zahlung fiel oder alle Zahlungen der Gruppe denselben Titel
/// tragen; sonst ohne Posten (nicht eindeutig oder keiner Zahlung
/// zugeordnet) – die App rät nicht.
String receiptSummaryText(ForkL10n t, List<RegisteredPayment>? targets) {
  final titles = {
    for (final r in targets ?? const []) paymentTitle(t, r.items),
  };
  return titles.length == 1
      ? t.summaryPaymentConfirmed(titles.single)
      : t.summaryPaymentConfirmedAny;
}

/// Wie viele Tage vor der Frist die Zeile „Frist für Zahlung …“ erscheint.
const paymentDueSoonDays = 3;

/// Zeilen „Frist für Zahlung …“ (Wunsch 05.12.26): ab [paymentDueSoonDays]
/// Tagen vor der Frist bis zum Fristtag, nur ohne Bestätigung der Schule
/// und ohne eigene Marke ([possiblyOpenPayments]). Mit Tag ([SummaryItem.day]),
/// damit die Zeile „Morgen“/„Di 8.12.“ sagt und nach der Frist von selbst
/// wegfällt. Klingelt nur einmal: Der Schlüssel bleibt gleich, die
/// Sammelmeldung klingelt nur bei neuen Schlüsseln (summary.dart).
/// Grenze: Läuft im Hintergrund nur mit erlaubter Mail-Benachrichtigung.
List<SummaryItem> dueSoonSummaryItems({
  required ForkL10n t,
  required String address,
  required String name,
  required Iterable<RegisteredPayment> entries,
  required PaymentMatch match,
  required Map<String, DateTime> marks,
  required DateTime now,
  Map<String, String> owners = const {},
  Set<String> unreadPayments = const {},
  Set<String> active = const {},
  bool Function(RegisteredPayment)? legacy,
  Iterable<RegisteredPayment>? legacyEntries,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + paymentDueSoonDays);
  String payment(RegisteredPayment r) {
    final k = PaymentMarks.key(r.address, r.id);
    return match.paymentOf[k] ?? k;
  }

  // Steht die Aufforderung noch ungelesen in der Meldung („Zahlung X bis
  // …“), keine zweite Zeile für dieselbe Zahlung.
  final shown = {for (final k in unreadPayments) match.paymentOf[k] ?? k};
  return [
    for (final r in possiblyOpenPayments(
      entries,
      match,
      marks,
      now: now,
      owner: (a) => owners[a] ?? a,
      active: (a) => active.contains(a),
      // Altfälle wie „Heute“ (todayPayments): Ursache (Nachprüfung 9555) –
      // ohne zeigte die Meldung „Frist für Zahlung“ für eine Zahlung, die
      // auf „Heute“ als erledigt fehlte.
      legacy: legacy,
      legacyEntries: legacyEntries,
    ))
      if (r.address == address && !shown.contains(payment(r)))
        if (r.due case final d? when !d.isBefore(today) && !d.isAfter(end))
          SummaryItem(
            // Je Zahlung (erste Mail), nicht je neuester Mail: Eine
            // Erinnerung im Fenster brächte sonst einen neuen Schlüssel und
            // erneuten Ton (Nachprüfung 05.12.26).
            key: '${mailSummaryPrefix(address)}due:${payment(r)}',
            kind: SummaryKind.message,
            name: name,
            text: t.summaryPaymentDueSoon(paymentTitle(t, r.items)),
            day: d,
          ),
  ];
}

/// Zahlungsaufforderungen und Eingangsbestätigungen der Adresse suchen und
/// eintragen (Übersicht „Zahlungen“, Zeile auf „Heute“); Treffer im
/// Papierkorb, in „Gesendet“ oder „Entwürfe“ herausnehmen. Fehler und
/// Zeitlimit werfen nicht, sondern liefern false – syncPaymentsOnce
/// (payments_route.dart) versucht es dann beim nächsten Anlass erneut.
/// Aufgerufen im Hintergrund (nur bei eingeschalteten
/// Nachrichten-Benachrichtigungen, forkMailSummary) und zudem beim
/// Öffnen von „Heute“, der Übersicht und bei Rückkehr in die App.
Future<bool> syncPayments(
  MailStore store,
  MailGraph graph,
  String address,
) async {
  // Inzwischen getrennt (MailStore.takesPayments): keine Zahlungssuche.
  // Seit 9563 zählt auch eine Adresse aus einem Schülerkonto.
  if (!store.takesPayments(address)) return true;
  // Tag des Verbindens vor dem ersten Eintrag festhalten: Für eine schon
  // vor 9548 verbundene Adresse ist das der erste Abgleich mit der neuen
  // Version (PaymentSince, Altfälle).
  PaymentSince(store.settings).ensure([address], DateTime.now());
  // Gleichzeitig: Beide zusammen bleiben im Zeitlimit [perAddress]; danach
  // die Absenderprüfung in Runden zu 8 s, bis alles geprüft ist
  // (verifyAllPaymentSenders, höchstens 45 s; Rückmeldung 11.12.26).
  // Android lässt dem Hintergrund Minuten, iOS wird nicht gebaut. Was nach
  // einem Fehler übrig bleibt, prüft der nächste Lauf.
  // true nur, wenn beide Suchen durchliefen (payments_route.dart
  // syncPaymentsOnce versucht es sonst später noch einmal).
  final ok = await Future.wait([
    _syncRequests(store, graph, address),
    _syncReceipts(store, graph, address),
  ]);
  final checked = await verifyAllPaymentSenders(store, graph, address);
  return ok.every((x) => x) && checked;
}

/// Absender prüfen, bis nichts mehr offen ist: Runden zu je 8 s
/// ([verifyPaymentSenders]), solange jede Runde etwas schafft, höchstens
/// [total] lang. Ursache (Rückmeldung 11.12.26, zweites Gerät mit derselben
/// Elternadresse): Beim ersten Verbinden liegen bis zu 25 Aufforderungen
/// und 25 Bestätigungen an (MailGraph.paymentCandidates), eine Runde prüft
/// höchstens 40; der Rest wartete auf das nächste Öffnen von „Heute“, und
/// bestätigte Zahlungen fehlten im Archiv. Grenze: Ein Fehler oder eine
/// Runde ohne Fortschritt beendet die Schleife; dann versucht es
/// syncPaymentsOnce beim nächsten Anlass erneut. [total] prüft die Schleife
/// erst nach einer Runde: Im ungünstigsten Fall wartet die Benachrichtigung
/// im Hintergrund etwa [total] + 18 s (Runde 8 s + Abfragezeitlimit 10 s)
/// länger – Android lässt dem Abruf Minuten; iOS wird nicht gebaut.
Future<bool> verifyAllPaymentSenders(
  MailStore store,
  MailGraph graph,
  String address, {
  int maxChecks = 40,
  Duration round = const Duration(seconds: 8),
  Duration total = const Duration(seconds: 45),
}) async {
  final end = DateTime.now().add(total);
  int left() =>
      PaymentRegister(store.settings).unverifiedIds(address).length +
      PaymentReceipts(store.settings).unverifiedIds(address).length;
  var before = left();
  while (true) {
    final ok = await verifyPaymentSenders(
      store,
      graph,
      address,
      maxChecks: maxChecks,
      budget: round,
    );
    if (ok) return true;
    final now = left();
    if (now == 0 || now >= before || DateTime.now().isAfter(end)) return false;
    before = now;
  }
}

/// Absender der noch ungeprüften Zahlungsmails und Bestätigungen dieser
/// Adresse prüfen (MailGraph.paymentSenderVerified,
/// paymentSenderAuthentic) und das Ergebnis eintragen. Erst danach zählen
/// sie (PaymentRegister.entries, PaymentReceipts.entries). Ursache
/// (Sicherheitsprüfung 09.12.26, Entscheidung Reinhard): Eine fremde Mail
/// im Stil der Vorlage mit eigener IBAN wurde sonst zur Zahlungskarte.
///
/// Je Mail eine Abfrage, nur einmal (das Ergebnis bleibt); neueste zuerst,
/// Aufforderungen und Bestätigungen abwechselnd, höchstens [maxChecks] je
/// Lauf, vier gleichzeitig, keine neue Runde nach [budget]
/// ([verifyAllPaymentSenders] reiht Runden aneinander). [onlyIds]: nur diese
/// Mails (Meldung: die ungelesenen). Endgültig gelöscht (404): markGone –
/// eine Bestätigung zählt weiter, eine markierte ausgeblendete Zahlung
/// ebenso, eine andere fällt weg. false, wenn eine Abfrage scheiterte oder
/// etwas übrig blieb (dann später noch einmal, syncPaymentsOnce). Meldet
/// paymentRevision einmal am Ende statt je Mail.
Future<bool> verifyPaymentSenders(
  MailStore store,
  MailGraph graph,
  String address, {
  int maxChecks = 40,
  Duration budget = const Duration(seconds: 20),
  Set<String>? onlyIds,
}) async {
  final reg = PaymentRegister(store.settings);
  final receipts = PaymentReceipts(store.settings);
  final requests = [
    for (final id in reg.unverifiedIds(address))
      if (onlyIds == null || onlyIds.contains(id)) (id, true),
  ];
  final receiptsTodo = [
    for (final id in receipts.unverifiedIds(address))
      if (onlyIds == null || onlyIds.contains(id)) (id, false),
  ];
  // Abwechselnd Aufforderung und Bestätigung, je neueste zuerst. Ursache
  // (Rückmeldung 11.12.26): Vorher kamen alle Aufforderungen vor allen
  // Bestätigungen; bei vielen Mails blieben die Bestätigungen in der
  // ersten Runde ungeprüft, bezahlte Zahlungen standen ohne „bestätigt“.
  final all = [
    for (var i = 0; i < requests.length || i < receiptsTodo.length; i++) ...[
      if (i < requests.length) requests[i],
      if (i < receiptsTodo.length) receiptsTodo[i],
    ],
  ];
  final todo = all.take(maxChecks).toList();
  var ok = todo.length == all.length;
  var changed = false;
  final end = DateTime.now().add(budget);
  for (var i = 0; i < todo.length; i += 4) {
    if (DateTime.now().isAfter(end)) {
      ok = false;
      break;
    }
    await Future.wait([
      for (final (id, request) in todo.skip(i).take(4))
        graph
            .paymentSenderVerified(address, id)
            .timeout(const Duration(seconds: 10))
            .then(
              (v) {
                changed = true;
                request
                    ? reg.setTrusted(address, id, v, notify: false)
                    : receipts.setTrusted(address, id, v, notify: false);
              },
              onError: (Object e) {
                if (e is DioException && e.response?.statusCode == 404) {
                  changed = true;
                  request
                      ? reg.markGone(address, id, notify: false)
                      : receipts.markGone(address, id, notify: false);
                  return;
                }
                ok = false;
              },
            ),
    ]);
  }
  if (changed) paymentRevision.value++;
  return ok;
}

Future<bool> _syncRequests(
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
      if (!paymentSenderAllowed(m.fromAddress)) continue;
      final p = parsePaymentPreview(m.subject, m.preview);
      if (p == null) continue;
      reg.put(
        address,
        m.id,
        linked: store.takesPayments(address),
        items: p.items,
        cents: p.totalCents,
        due: p.due,
        received: m.received,
        subject: m.subject,
        messageId: m.messageId,
        trusted: null,
      );
    }
    return true;
  } catch (e) {
    debugPrint('Zahlungen im Hintergrund übersprungen: ${e.runtimeType}');
    return false;
  }
}

Future<bool> _syncReceipts(
  MailStore store,
  MailGraph graph,
  String address,
) async {
  try {
    final r = await graph
        .paymentCandidates(address, term: 'Überweisung eingegangen')
        .timeout(perAddress);
    // Nur gefundene, nicht [gone], und nur bei vollständiger Ordnerliste:
    // Eine weitergeleitete Kopie in „Gesendet“ zählte sonst als zweite
    // Bestätigung und schlösse eine Gruppe dauerhaft. Eine schon
    // eingetragene Bestätigung bleibt, auch wenn die Mail gelöscht wird.
    // Eine von Hand kopierte zählt einmal (PaymentReceipts: Message-ID).
    if (!r.complete) return false;
    final receipts = PaymentReceipts(store.settings);
    for (final m in r.found) {
      if (!paymentSenderAllowed(m.fromAddress)) continue;
      final c = parsePaymentReceipt(m.subject, m.preview);
      if (c == null) continue;
      receipts.put(
        address,
        m.id,
        linked: store.takesPayments(address),
        cents: c,
        received: m.received,
        messageId: m.messageId,
        trusted: null,
      );
    }
    return true;
  } catch (e) {
    debugPrint('Bestätigungen im Hintergrund übersprungen: ${e.runtimeType}');
    return false;
  }
}
