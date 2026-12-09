import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_graph.dart' show MailGraph;
import '../../mail/mail_notify.dart' show syncPayments;
import '../../mail/mail_store.dart';
import '../../mail/payment_request.dart';
import '../live/family.dart';
import '../nav.dart';
import '../today/today_model.dart' show OpenPayment;
import 'mail_detail_page.dart';
import 'payments_page.dart';

/// Zugeordnete Konten je Adresse („1,2“) – wer dasselbe Kind ist, für
/// distinctPayments und possiblyOpenPayments.
Map<String, String> paymentOwnerKeys(MailStore store) => {
  for (final a in store.accounts())
    a.address: ([...a.accountIds]..sort()).join(','),
};

/// Kinder und Farbe je verbundener Adresse („Lena + Tim“ bei Geschwistern).
Map<String, ({String names, int color})> paymentOwners(
  MailStore store,
  List<FamilyMember> members,
) => {
  for (final a in store.accounts())
    a.address: (
      names: [
        for (final m in members)
          if (a.accountIds.contains(m.accountId)) kidLabel(m.snapshot),
      ].join(' + '),
      color:
          members
              .where((m) => a.accountIds.contains(m.accountId))
              .firstOrNull
              ?.colorIndex ??
          0,
    ),
};

/// Doppel derselben Zahlung (Erinnerung der Schule, Kopie in einem anderen
/// Ordner, zwei Adressen am selben Kind) zählen einmal: gleicher Betrag,
/// gleiche Frist, gleicher erster Posten (Nachprüfung 04.12.26 – „2
/// Zahlungen · 560 €“ statt 280 € verleitete zum Doppelzahlen). Ist eins
/// der Doppel als bezahlt markiert, vertritt es die Zahlung; sonst die
/// neueste Mail. [owner] trennt nach Kindern: Geschwister mit je eigener
/// Adresse und derselben schulweiten Forderung bleiben zwei Zahlungen
/// (zweite Nachprüfung 04.12.26). Ohne Frist zählt der Eingangstag mit,
/// sonst verschmölzen wiederkehrende Beträge. Grenze: Geschwister mit
/// EINER gemeinsamen Adresse und gleicher Forderung stehen nur einmal da.
///
/// [prefer] (statt nur [paid]): höherer Rang vertritt, bei Gleichstand die
/// neueste Mail – für die Übersicht markiert > bestätigt > Mitglied einer
/// Gruppe (livePaymentEntries; Nachprüfung 09.12.26).
List<RegisteredPayment> distinctPayments(
  Iterable<RegisteredPayment> all,
  bool Function(RegisteredPayment) paid, {
  String Function(RegisteredPayment)? owner,
  int Function(RegisteredPayment)? prefer,
}) {
  final groups = <String, List<RegisteredPayment>>{};
  for (final r in all) {
    final day = r.due ?? r.received;
    groups
        .putIfAbsent(
          '${owner?.call(r) ?? ''}|${r.cents}|${r.due == null ? 'r' : 'd'}'
          '$day|${r.firstLabel}',
          () => [],
        )
        .add(r);
  }
  int rank(RegisteredPayment r) => prefer?.call(r) ?? (paid(r) ? 1 : 0);
  return [
    for (final g in groups.values)
      g.reduce((a, b) {
        final c = rank(b).compareTo(rank(a));
        if (c != 0) return c > 0 ? b : a;
        // Gleicher Rang: die neueste; ganz gleich: die zuerst eingetragene.
        return (b.received?.isAfter(a.received ?? DateTime(0)) ?? false)
            ? b
            : a;
      }),
  ];
}

/// Fristen einer Erinnerung liegen höchstens so weit auseinander; ein
/// monatlich gleicher Betrag (Essensgeld, Frist je Monat) liegt darüber.
const paymentReminderDueDays = 21;

/// Erinnerungs-Hinweis (Gesamtprüfung 04.12.26, Entwurf zahlung-erinnerung,
/// Abnahme 04.12.26): Wann eine gleiche Zahlung aus einer ANDEREN Mail als
/// bezahlt markiert wurde (die jüngste Markierung), sonst null. Einmal je
/// Bild bauen und für alle Zeilen fragen – liest Konten, Register und
/// Marken nur einmal (Nachprüfung 04.12.26: je Zeile neu war P×R).
///
/// Gleich heißt: dasselbe Kind (zugeordnete Konten der Adresse wie in der
/// Übersicht), gleicher Betrag, gleicher erster Posten, und
/// - haben beide eine Frist: höchstens [paymentReminderDueDays] Tage
///   auseinander (Erinnerungen verschieben die Frist oft etwas; ein
///   monatlicher Betrag fällt so heraus),
/// - haben beide einen Eingang: die markierte Mail kam nicht später und
///   höchstens [paymentArchiveAfterDays] Tage früher – ohne Fristen auf
///   beiden Seiten nur [paymentReminderDueDays] Tage (sonst träfe ein
///   Monatsbetrag ohne Frist im Text jeden Monat),
/// - fehlt beides paarweise, zählt sie nicht (sonst träfe die Skifahrt
///   des Vorjahres).
/// Mit ausgeblendeten Einträgen (PaymentRegister.remove): Die markierte
/// Mail ist oft schon gelöscht, wenn die Erinnerung kommt.
///
/// Grenzen: Geschwister mit EINER gemeinsamen Adresse und gleicher
/// schulweiter Forderung gelten als dasselbe Kind – der Hinweis erscheint
/// dann auch beim zweiten Kind (der Verwendungszweck mit dem Namen steht
/// bewusst nicht im Register). Deshalb nennt er das Datum der Markierung
/// und lässt Kopierfelder und „Als bezahlt markieren“ unverändert.
class PaymentSimilarity {
  PaymentSimilarity(MailStore store, {DateTime? now})
    : _keys = {
        for (final a in store.accounts())
          a.address: ([...a.accountIds]..sort()).join(','),
      },
      _marks = PaymentMarks(store.settings).all() {
    for (final r in PaymentRegister(
      store.settings,
    ).entries(now: now, withRemoved: true)) {
      final on = _marks[PaymentMarks.key(r.address, r.id)];
      if (on != null) _paid.add((r, on));
    }
  }

  final Map<String, String> _keys;
  final Map<String, DateTime> _marks;
  final List<(RegisteredPayment, DateTime)> _paid = [];

  /// Kalendertag als UTC-Mitternacht: Abstände in ganzen Tagen auch über
  /// die Zeitumstellung (lokal läge März-Mitternacht 23 h auseinander und
  /// ~/ 24 verlöre einen Tag; Nachprüfung 04.12.26).
  static DateTime _day(DateTime d) {
    final l = d.toLocal();
    return DateTime.utc(l.year, l.month, l.day);
  }

  static int _days(DateTime a, DateTime b) =>
      _day(a).difference(_day(b)).inDays.abs();

  DateTime? paidOn({
    required String address,
    required String id,
    required int cents,
    required String firstLabel,
    required DateTime? due,
    required DateTime? received,
  }) {
    // Selbst markiert: dann gilt die eigene Marke, kein Hinweis.
    if (_marks.containsKey(PaymentMarks.key(address, id))) return null;
    final owner = _keys[address] ?? address;
    DateTime? best;
    for (final (r, on) in _paid) {
      if (r.address == address && r.id == id) continue;
      if ((_keys[r.address] ?? r.address) != owner) continue;
      if (r.cents != cents || r.firstLabel != firstLabel) continue;
      final dues = due != null && r.due != null;
      final recs = received != null && r.received != null;
      if (!dues && !recs) continue;
      if (dues && _days(due, r.due!) > paymentReminderDueDays) continue;
      if (recs &&
          (_day(r.received!).isAfter(_day(received)) ||
              _days(received, r.received!) >
                  (dues ? paymentArchiveAfterDays : paymentReminderDueDays))) {
        continue;
      }
      if (best == null || on.isAfter(best)) best = on;
    }
    return best;
  }
}

/// Einzelabfrage (Mailansicht); für Listen [PaymentSimilarity] einmal bauen.
DateTime? similarPaidOn(
  MailStore store, {
  required String address,
  required String id,
  required int cents,
  required String firstLabel,
  required DateTime? due,
  required DateTime? received,
}) => PaymentSimilarity(store).paidOn(
  address: address,
  id: id,
  cents: cents,
  firstLabel: firstLabel,
  due: due,
  received: received,
);

/// Tag des Verbindens je Adresse für Altfälle (paymentIsLegacy) – je Kind
/// der früheste Tag unter seinen Adressen (gleiche Konten,
/// paymentOwnerKeys). Ursache (Nachprüfung 09.12.26): Kommt eine zweite
/// Adresse desselben Kindes später dazu, wäre dieselbe Forderung an ihr ein
/// Altfall, an der ersten nicht. Nur Adressen mit Zahlungssuche
/// (MailStore.takesPayments); fehlende Tage setzt PaymentSince.ensure.
Map<String, DateTime> paymentSinceByAddress(MailStore store, DateTime now) =>
    paymentSinceFor(
      store.settings,
      [
        for (final a in store.accounts())
          if (!a.student) a.address,
      ],
      paymentOwnerKeys(store),
      now,
    );

/// Stand der Schulbestätigung einer Zahlungsmail für die Mailansicht – wie
/// livePaymentEntries: eindeutig bestätigt, sonst über eine bestätigte Kopie
/// an einer anderen Adresse desselben Kindes (confirmedByCopy). [group]:
/// Die Mail gehört zu gleich hohen Zahlungen, deren Bestätigungen nicht
/// eindeutig zuzuordnen sind (matchPaymentReceipts). Ursache (Nachprüfung
/// 09.12.26): Die Mailansicht las nur die eindeutige Bestätigung; die
/// Übersicht zeigte „Eingang bestätigt“, die Mail bot „Als bezahlt
/// markieren“ samt Rückfrage „keine Eingangsbestätigung gefunden“.
({DateTime? confirmedOn, bool group}) paymentConfirmation(
  MailStore store,
  String address,
  String id, {
  DateTime? now,
}) {
  final match = storedPaymentMatch(store.settings, now: now);
  final k = PaymentMarks.key(address, id);
  final keys = paymentOwnerKeys(store);
  final reg = PaymentRegister(store.settings);
  // Altfälle wie in der Übersicht (livePaymentEntries): Gruppe ohne sie,
  // eine allein übrige Zahlung gilt als bestätigt, ein Altfall steht nie in
  // einer Gruppe (Nachprüfung 9555).
  final since = paymentSinceByAddress(store, now ?? DateTime.now());
  bool old(RegisteredPayment r) =>
      paymentIsLegacy(r.due, r.received, since[r.address]);
  final withRemoved = reg.entries(now: now, withRemoved: true);
  final groupLegacy = paymentGroupLegacy(withRemoved, match, old);
  // Altfall je Zahlung wie paymentGroupLegacy: nur, wenn alle Mails
  // derselben Zahlung (Aufforderung und Erinnerung) Altfälle sind
  // (Nachprüfung 9555: das Original einer neuen Erinnerung zeigte sonst
  // „Als bezahlt markieren“ ohne Gruppenhinweis).
  final pay = match.paymentOf[k] ?? k;
  final mine = [
    for (final r in withRemoved)
      if ((match.paymentOf[PaymentMarks.key(r.address, r.id)] ??
              PaymentMarks.key(r.address, r.id)) ==
          pay)
        r,
  ];
  final legacy = mine.isNotEmpty && mine.every(old);
  // Ohne eigene Gruppe die einer gleichen Kopie an einer anderen Adresse
  // desselben Kindes (wie confirmedByCopy): Sonst zeigte die Kopie an der
  // zweiten Adresse keine Bestätigung, wo die Übersicht „bestätigt“ zeigt
  // (Nachprüfung 9555). Grenze: Bei mehreren solchen Kopien gilt die erste.
  final self = mine.where((r) => r.address == address && r.id == id);
  final g =
      match.groups[k] ??
      [
        for (final s in self)
          for (final r in withRemoved)
            // Eine Altfall-Kopie vertritt nicht (wie prefer in
            // livePaymentEntries; Nachprüfung 9555: sonst „bestätigt“ für
            // eine neu geschickte Kopie, die Übersicht zeigt sie offen).
            if (r.address != address &&
                !old(r) &&
                (keys[r.address] ?? r.address) == (keys[address] ?? address) &&
                paymentIdentity(r, keys[r.address] ?? r.address) ==
                    paymentIdentity(s, keys[address] ?? address))
              ?match.groups[PaymentMarks.key(r.address, r.id)],
      ].firstOrNull;
  final on =
      match.confirmed[k] ??
      confirmedByCopy(reg.entries(now: now), match, (a) => keys[a] ?? a)[k] ??
      (legacy ? null : paymentDoneByGroup(g, groupLegacy));
  return (
    confirmedOn: on,
    group: !legacy && trimmedPaymentGroup(g, groupLegacy) != null,
  );
}

/// Zahlungen für die Zeile auf „Heute“ des Kontos [accountId]: jede
/// erkannte Aufforderung ohne Eingangsbestätigung der Schule und ohne
/// eigene Marke (possiblyOpenPayments), Adresse noch verbunden – ab dem
/// Eingang der Mail, auch nach der Frist und ohne Frist.
///
/// Ursache (Abnahme 09.12.26): Vorher nur Fristen der nächsten 14 Tage;
/// wer nicht regelmäßig hineinschaut, sah eine überfällige Zahlung gar
/// nicht mehr, und die Schule will säumige Eltern weiter erinnern. Die
/// Zeile drängt trotzdem nicht: Sie sagt „Frist war …“, nie „offen“ – die
/// App sieht das Konto nicht (kid_hints.dart).
///
/// Grenzen: Eine Schule ohne Eingangsbestätigung per Mail (nur der Satz aus
/// parsePaymentReceipt wird erkannt) hinterlässt jede Zahlung hier, bis man
/// sie markiert – höchstens [paymentKeepDays] Tage (PaymentRegister).
/// Ausgenommen sind Altfälle von vor dem Verbinden (paymentIsLegacy). Eine
/// gemeinsame Adresse von Geschwistern zählt nur beim ersten zugeordneten
/// Konto – wie die Benachrichtigung (mail_notify.dart); die Übersicht nennt
/// beide Namen. Die Benachrichtigung nimmt das erste Konto mit erlaubter
/// Mail-Benachrichtigung, „Heute“ das erste verbundene; zeigt „Heute“ dieses
/// Konto nicht als Karte, steht die Zeile nur in der Übersicht.
List<OpenPayment> todayPayments(MailStore store, int accountId, DateTime now) {
  final addresses = {
    for (final a in store.accounts())
      if (a.accountIds.firstOrNull == accountId) a.address,
  };
  if (addresses.isEmpty) return const [];
  final marks = PaymentMarks(store.settings).all();
  // Aus einer nicht eindeutigen Gruppe nur so viele, wie Bestätigungen
  // fehlen (possiblyOpenPayments).
  final keys = paymentOwnerKeys(store);
  // Alle Adressen hinein, erst danach auf die dieses Kontos: Eine markierte
  // Kopie an der zweiten Adresse desselben Kindes zählt mit.
  // Altfälle von vor dem Verbinden (paymentIsLegacy, Abnahme 09.12.26)
  // gibt possiblyOpenPayments selbst nicht als Vertreter aus.
  final since = paymentSinceByAddress(store, now);
  final open = possiblyOpenPayments(
    PaymentRegister(store.settings).entries(now: now),
    storedPaymentMatch(store.settings, now: now),
    marks,
    now: now,
    owner: (a) => keys[a] ?? a,
    legacy: (r) => paymentIsLegacy(r.due, r.received, since[r.address]),
    legacyEntries: PaymentRegister(
      store.settings,
    ).entries(now: now, withRemoved: true),
  ).where((r) => addresses.contains(r.address));
  return [
    // owner wie in der Übersicht (livePaymentEntries): Ursache
    // (Nachprüfung 09.12.26, Sonde S2): Ohne fielen eine eigene Adresse
    // von Kind 1 und eine gemeinsame von Kind 1 und 2 zusammen – „Heute“
    // zeigte eine Zahlung, die Übersicht zwei.
    for (final r in distinctPayments(
      open,
      (_) => false,
      owner: (r) => keys[r.address] ?? r.address,
    ))
      OpenPayment(
        title: r.firstLabel,
        cents: r.cents,
        due: r.due,
        received: r.received,
        address: r.address,
        id: r.id,
        count: r.count,
      ),
  ];
}

/// Einträge der Übersicht „Zahlungen“: alle erkannten Aufforderungen der
/// verbundenen Adressen, Doppel einmal (distinctPayments), mit Marke,
/// Bestätigung der Schule und Gruppe (matchPaymentReceipts).
List<PaymentEntry> livePaymentEntries(
  ForkL10n t,
  MailStore store,
  List<FamilyMember> members, {
  DateTime? now,
}) {
  final owners = paymentOwners(store, members);
  final accountKeys = paymentOwnerKeys(store);
  final marks = PaymentMarks(store.settings).all();
  final match = storedPaymentMatch(store.settings, now: now);
  final all = PaymentRegister(store.settings).entries(now: now);
  // Bestätigung einer Kopie an einer ANDEREN Adresse desselben Kindes
  // (distinctPayments zeigt nur eine Kopie) – nur unter den Bedingungen von
  // confirmedByCopy (zweite Nachprüfung 05.12.26).
  final copies = confirmedByCopy(all, match, (a) => accountKeys[a] ?? a);
  DateTime? confirmedOn(RegisteredPayment r) {
    final k = PaymentMarks.key(r.address, r.id);
    return match.confirmed[k] ?? copies[k];
  }

  DateTime? paidOn(RegisteredPayment r) =>
      marks[PaymentMarks.key(r.address, r.id)];
  final since = paymentSinceByAddress(store, now ?? DateTime.now());
  bool old(RegisteredPayment r) =>
      paymentIsLegacy(r.due, r.received, since[r.address]);
  // Wie possiblyOpenPayments (todayPayments): dieselbe Zählung der Altfälle
  // je Gruppe (paymentGroupLegacy). Die Gruppe der übrigen Zahlungen ohne
  // die Altfälle: [trimmed] verkleinert sie, ist danach höchstens eine
  // Zahlung übrig, gilt sie als einzelne; reichen die Bestätigungen für die
  // übrigen, gelten sie als bestätigt (paymentDoneByGroup). So zählt die
  // Übersicht wie „Heute“, auch wo distinctPayments gleiche Kopien
  // zusammenlegt (Geschwister an einer Adresse, Nachprüfung 9555).
  final groupLegacy = paymentGroupLegacy(
    PaymentRegister(store.settings).entries(now: now, withRemoved: true),
    match,
    old,
  );
  PaymentGroupState? trimmed(PaymentGroupState? g) =>
      trimmedPaymentGroup(g, groupLegacy);

  return [
    for (final r in distinctPayments(
      all,
      (r) => paidOn(r) != null,
      // Bestätigte Kopie und Mitglied einer Gruppe vor der neuesten Mail:
      // Sonst vertrat eine spätere, ungruppierte Kopie (zweite Adresse, von
      // der Schule erneut geschickt) – Gruppe und Bestätigung fielen weg,
      // und die Übersicht zählte anders als „Heute“ (Nachprüfung 09.12.26).
      // Innerhalb desselben Rangs eine Mail, die kein Altfall ist – wie
      // possiblyOpenPayments, das Altfälle nie vertreten lässt.
      prefer: (r) {
        final k = PaymentMarks.key(r.address, r.id);
        // Markiert und bestätigt vor allem; sonst eine Mail, die kein
        // Altfall ist, vor einem Gruppenmitglied, das einer ist
        // (Nachprüfung 9555: eine neu geschickte Kopie an der zweiten
        // Adresse stand auf „Heute“, die Übersicht zeigte nur den Altfall
        // im Archiv).
        if (paidOn(r) != null) return 6;
        if (confirmedOn(r) != null) return 4;
        final group = match.groups.containsKey(k) ? 1 : 0;
        return old(r) ? group : 2 + group;
      },
      // Nach zugeordneten Konten statt angezeigten Namen: stabil, auch
      // wenn ein Name fehlt (zwei Adressen am selben Kind fallen weiter
      // zusammen, Geschwister nicht).
      owner: (r) => accountKeys[r.address] ?? r.address,
    ))
      // Nur verbundene Adressen (getrennte räumt MailStore.unlink ab).
      if (owners[r.address] case final o?)
        if (PaymentMarks.key(r.address, r.id) case final key)
          if (paymentIsLegacy(
                r.due,
                r.received,
                since[r.address],
                confirmedOn: confirmedOn(r),
              )
              case final legacy)
            // Altfälle ohne Gruppe: Sie stehen einzeln im Archiv
            // (Nachprüfung 9555 – sonst zeigte das Archiv eine Gruppenkarte
            // „1 von 2“ mit fehlender Bestätigung für den Altfall). Die
            // Gruppe der übrigen zählt sie nicht mit (trimmed).
            PaymentEntry(
              title: paymentTitle(t, r.items),
              cents: r.cents,
              due: r.due,
              received: r.received,
              kidName: o.names.isEmpty ? null : o.names,
              kidColor: o.color,
              paidOn: paidOn(r),
              address: r.address,
              id: r.id,
              // Altfälle ohne Gruppenangaben und ohne Bestätigung der Gruppe
              // (Nachprüfung 9555: sonst „2 bestätigt“ bei einer Bestätigung
              // und „bestätigt am …“ statt „vor dem Verbinden“).
              groupKey: legacy ? null : trimmed(match.groups[key])?.key,
              groupConfirmed: legacy
                  ? 0
                  : trimmed(match.groups[key])?.confirmed ?? 0,
              groupSize: legacy ? 0 : trimmed(match.groups[key])?.size ?? 0,
              groupConfirmedOn: legacy
                  ? null
                  : trimmed(match.groups[key])?.last,
              paymentKey: match.paymentOf[key],
              confirmedOn:
                  confirmedOn(r) ??
                  (legacy
                      ? null
                      : paymentDoneByGroup(match.groups[key], groupLegacy)),
              legacy: legacy,
            ),
  ];
}

/// Übersicht „Zahlungen“ öffnen (von „Heute“, aus „Mehr“ und beim Tipp auf
/// eine Sammelmeldung mit Zahlungen, preview_shell.dart).
Future<void> openPayments(BuildContext context, List<FamilyMember> members) =>
    pushInTab<void>(context, (_) => LivePayments(members: members));

/// Zahlungen jeder Elternadresse einmal je App-Lauf suchen und eintragen
/// (mail_notify.dart syncPayments), sobald „Heute“ oder die Übersicht
/// öffnet (live_today_page.dart, [LivePayments]). Ursache
/// (Nachprüfung 09.12.26): Die Suche lief sonst nur mit eingeschalteten
/// Mail-Benachrichtigungen im Hintergrund; Einträge von vor 9550 bekamen
/// ihr Kürzel der Message-ID (Kopie in zweitem Ordner) dann nie, und „1
/// von 2 Eingängen bestätigt“ blieb stehen. Fehler still – die Übersicht
/// zeigt, was schon gespeichert ist; neue Treffer kommen über
/// paymentRevision nach.
void syncPaymentsOnce(MailGraph g) {
  for (final a in g.store.accounts()) {
    if (a.needsLogin || !g.store.takesPayments(a.address)) continue;
    if (!paymentsSyncedThisRun.add(a.address)) continue;
    // Gescheitert (kein Netz gleich nach dem Start, Anmeldung abgelaufen):
    // beim nächsten Anlass – Übersicht, Rückkehr in die App auf „Heute“
    // (live_today_page.dart, AppLifecycleListener) – noch einmal
    // (Nachprüfung 09.12.26).
    syncPayments(g.store, g, a.address).then(
      (ok) {
        if (!ok) paymentsSyncedThisRun.remove(a.address);
      },
      onError: (Object _) {
        paymentsSyncedThisRun.remove(a.address);
      },
    );
  }
}

/// Übersicht „Zahlungen“ mit Daten aus dem Gerät; baut bei jeder Änderung
/// (paymentRevision) neu auf.
class LivePayments extends StatefulWidget {
  const LivePayments({super.key, required this.members});
  final List<FamilyMember> members;

  @override
  State<LivePayments> createState() => _LivePaymentsListState();
}

class _LivePaymentsListState extends State<LivePayments> {
  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    paymentRevision.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) syncPaymentsOnce(mailGraphIn(context));
    });
  }

  @override
  void dispose() {
    paymentRevision.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final store = mailStoreIn(context);
    // Familie aus dem Baum bevorzugen: Beim Kaltstart aus einer
    // Sammelmeldung (preview_shell.dart) enthält [members] womöglich nur das
    // aktive Konto, und die Namen der Geschwister fehlten an ihren Zeilen
    // (Nachprüfung 09.12.26). Fester Wert nur, wo kein FamilyData darüber
    // liegt (Tests, Vorschau).
    final family = FamilyData.of(context);
    final members = family.isNotEmpty ? family : widget.members;
    return PaymentsPage(
      entries: livePaymentEntries(t, store, members),
      now: DateTime.now(),
      onOpen: (e) => pushInTab<bool>(
        context,
        (_) => MailDetailPage(
          address: e.address,
          id: e.id,
          unread: false,
          origin: [?e.kidName, t.mailAddress].join(' · '),
          color: e.kidColor,
        ),
      ),
    );
  }
}
