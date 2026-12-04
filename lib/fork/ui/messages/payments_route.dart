import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_store.dart';
import '../../mail/payment_request.dart';
import '../live/family.dart';
import '../nav.dart';
import '../today/today_model.dart' show OpenPayment;
import 'mail_detail_page.dart';
import 'payments_page.dart';

/// Wie weit „Heute“ vorausschaut (Abnahme 04.12.26): Fristen der nächsten
/// 14 Tage; ist die Frist vorbei, steht die Zahlung nur noch in der
/// Übersicht – sie drängt niemanden, der schon überwiesen hat.
const paymentTodayDays = 14;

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
List<RegisteredPayment> distinctPayments(
  Iterable<RegisteredPayment> all,
  bool Function(RegisteredPayment) paid, {
  String Function(RegisteredPayment)? owner,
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
  return [
    for (final g in groups.values)
      g.where(paid).firstOrNull ??
          g.reduce(
            (a, b) => (b.received?.isAfter(a.received ?? DateTime(0)) ?? false)
                ? b
                : a,
          ),
  ];
}

/// Wann eine gleiche Zahlung aus einer ANDEREN Mail als bezahlt markiert
/// wurde (die jüngste Markierung), sonst null – für den Hinweis bei
/// Erinnerungsmails (Gesamtprüfung 04.12.26, Entwurf zahlung-erinnerung).
/// Gleich: dasselbe Kind (zugeordnete Konten der Adresse wie in der
/// Übersicht), gleicher Betrag, gleicher erster Posten, Eingang höchstens
/// [paymentArchiveAfterDays] Tage auseinander. Die Frist zählt bewusst
/// nicht: Erinnerungen nennen oft eine neue. Grenze: Ein monatlich gleicher
/// Betrag (z. B. Essensgeld mit gleichem Posten) löst den Hinweis auch aus –
/// er nennt deshalb das Datum der Markierung und lässt Kopierfelder und
/// „Als bezahlt markieren“ unverändert.
DateTime? similarPaidOn(
  MailStore store, {
  required String address,
  required String id,
  required int cents,
  required String firstLabel,
  required DateTime? received,
}) {
  final keys = {
    for (final a in store.accounts())
      a.address: ([...a.accountIds]..sort()).join(','),
  };
  final owner = keys[address] ?? address;
  final marks = PaymentMarks(store.settings);
  DateTime? best;
  for (final r in PaymentRegister(store.settings).entries()) {
    if (r.address == address && r.id == id) continue;
    if ((keys[r.address] ?? r.address) != owner) continue;
    if (r.cents != cents || r.firstLabel != firstLabel) continue;
    if (received != null &&
        r.received != null &&
        received.difference(r.received!).inDays.abs() >
            paymentArchiveAfterDays) {
      continue;
    }
    final on = marks.paidOn(r.address, r.id);
    if (on != null && (best == null || on.isAfter(best))) best = on;
  }
  return best;
}

/// Zahlungen für die Zeile auf „Heute“ des Kontos [accountId]: Frist heute
/// bis in [paymentTodayDays] Tagen, nicht als bezahlt markiert, Adresse
/// noch verbunden. Eine gemeinsame Adresse von Geschwistern zählt nur beim
/// ersten zugeordneten Konto – wie die Benachrichtigung (mail_notify.dart);
/// die Übersicht nennt beide Namen. Grenze: Die Benachrichtigung nimmt das
/// erste Konto mit erlaubter Mail-Benachrichtigung, „Heute“ das erste
/// verbundene; zeigt „Heute“ dieses Konto nicht als Karte, steht die Zeile
/// nur in der Übersicht.
List<OpenPayment> todayPayments(MailStore store, int accountId, DateTime now) {
  final addresses = {
    for (final a in store.accounts())
      if (a.accountIds.firstOrNull == accountId) a.address,
  };
  if (addresses.isEmpty) return const [];
  // Kalendertage statt Duration: über die Zeitumstellung genau 14 Tage.
  final t0 = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + paymentTodayDays);
  final marks = PaymentMarks(store.settings);
  bool paid(RegisteredPayment r) => marks.paidOn(r.address, r.id) != null;
  return [
    for (final r in distinctPayments(
      PaymentRegister(
        store.settings,
      ).entries().where((r) => addresses.contains(r.address)),
      paid,
    ))
      if (r.due != null &&
          !r.due!.isBefore(t0) &&
          !r.due!.isAfter(end) &&
          !paid(r))
        OpenPayment(
          title: r.firstLabel,
          cents: r.cents,
          due: r.due!,
          address: r.address,
          id: r.id,
          count: r.count,
        ),
  ];
}

/// Übersicht „Zahlungen“ öffnen (von „Heute“ und aus „Nachrichten“).
Future<void> openPayments(BuildContext context, List<FamilyMember> members) =>
    pushInTab<void>(context, (_) => _LivePayments(members: members));

class _LivePayments extends StatefulWidget {
  const _LivePayments({required this.members});
  final List<FamilyMember> members;

  @override
  State<_LivePayments> createState() => _LivePaymentsState();
}

class _LivePaymentsState extends State<_LivePayments> {
  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    paymentRevision.addListener(_changed);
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
    final owners = paymentOwners(store, widget.members);
    final accountKeys = {
      for (final a in store.accounts())
        a.address: ([...a.accountIds]..sort()).join(','),
    };
    final marks = PaymentMarks(store.settings);
    final entries = [
      for (final r in distinctPayments(
        PaymentRegister(store.settings).entries(),
        (r) => marks.paidOn(r.address, r.id) != null,
        // Nach zugeordneten Konten statt angezeigten Namen: stabil, auch
        // wenn ein Name fehlt (zwei Adressen am selben Kind fallen weiter
        // zusammen, Geschwister nicht).
        owner: (r) => accountKeys[r.address] ?? r.address,
      ))
        // Nur verbundene Adressen (getrennte räumt MailStore.unlink ab).
        if (owners[r.address] case final o?)
          PaymentEntry(
            title: paymentTitle(t, r.items),
            cents: r.cents,
            due: r.due,
            received: r.received,
            kidName: o.names.isEmpty ? null : o.names,
            kidColor: o.color,
            paidOn: marks.paidOn(r.address, r.id),
            address: r.address,
            id: r.id,
          ),
    ];
    return PaymentsPage(
      entries: entries,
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
