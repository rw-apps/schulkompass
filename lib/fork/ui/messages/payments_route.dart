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

/// Zahlungen für die Zeile auf „Heute“ des Kontos [accountId]: Frist heute
/// bis in [paymentTodayDays] Tagen, nicht als bezahlt markiert, Adresse
/// noch verbunden und diesem Konto zugeordnet.
List<OpenPayment> todayPayments(MailStore store, int accountId, DateTime now) {
  final addresses = {
    for (final a in store.accounts())
      if (a.accountIds.contains(accountId)) a.address,
  };
  if (addresses.isEmpty) return const [];
  final t0 = DateTime(now.year, now.month, now.day);
  final end = t0.add(const Duration(days: paymentTodayDays));
  final marks = PaymentMarks(store.settings);
  return [
    for (final r in PaymentRegister(store.settings).entries())
      if (addresses.contains(r.address) &&
          r.due != null &&
          !r.due!.isBefore(t0) &&
          !r.due!.isAfter(end) &&
          marks.paidOn(r.address, r.id) == null)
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
    final marks = PaymentMarks(store.settings);
    final entries = [
      for (final r in PaymentRegister(store.settings).entries())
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
