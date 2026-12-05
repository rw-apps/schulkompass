import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mail/payment_request.dart' show formatCents;
import '../kit.dart';
import 'payment_card.dart' show paymentStatus;

/// Eine Zahlungsaufforderung in der Übersicht.
class PaymentEntry {
  const PaymentEntry({
    required this.title,
    required this.cents,
    required this.due,
    required this.received,
    required this.kidName,
    required this.kidColor,
    required this.paidOn,
    required this.address,
    required this.id,
    this.confirmedOn,
  });
  final String title;
  final int cents;
  final DateTime? due;
  final DateTime? received;
  final String? kidName;
  final int kidColor;
  final DateTime? paidOn;
  final String address;
  final String id;

  /// Eingang von der Schule bestätigt (payment_request.dart).
  final DateTime? confirmedOn;

  /// Bezugstag für „aktuell“ und Sortierung: Frist, ohne Frist der Eingang.
  DateTime? get day => due ?? received;
}

/// Wie lange eine Frist zurückliegen darf, bevor die Zahlung ins Archiv
/// wandert (Wunsch 04.12.26: „bis zu 3 Monaten überfällig“).
const paymentArchiveAfterDays = 92;

/// Aufteilung der Übersicht (Wunsch 04.12.26): kommende Fristen, Fristen
/// der letzten drei Monate, der Rest ins zugeklappte Archiv – dorthin auch,
/// was als bezahlt markiert ist.
///
/// Keine Aussage „offen“ (Rückmeldung 04.12.26): Die App sieht das Konto
/// nicht; wer überwiesen, aber nicht markiert hat, läse sonst „offen“ und
/// überwiese womöglich doppelt. Gezeigt wird nur die Frist.
({
  List<PaymentEntry> upcoming,
  List<PaymentEntry> recent,
  List<PaymentEntry> archive,
})
splitPayments(List<PaymentEntry> all, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  // Kalendertage statt Duration: über die Zeitumstellung genau 92 Tage.
  final limit = DateTime(
    now.year,
    now.month,
    now.day - paymentArchiveAfterDays,
  );
  final upcoming = <PaymentEntry>[];
  final recent = <PaymentEntry>[];
  final archive = <PaymentEntry>[];
  for (final e in all) {
    final d = e.day;
    if (e.paidOn != null ||
        e.confirmedOn != null ||
        d == null ||
        d.isBefore(limit)) {
      archive.add(e);
    } else if (e.due != null && !e.due!.isBefore(today)) {
      upcoming.add(e);
    } else {
      recent.add(e);
    }
  }
  int asc(PaymentEntry a, PaymentEntry b) =>
      (a.day ?? today).compareTo(b.day ?? today);
  upcoming.sort(asc);
  recent.sort((a, b) => asc(b, a));
  archive.sort((a, b) => asc(b, a));
  return (upcoming: upcoming, recent: recent, archive: archive);
}

/// „Zahlungen“: alle erkannten Zahlungsaufforderungen der Elternadressen
/// (Entwurf 04.12.26). Antippen öffnet die Mail mit der Zahlungskarte.
class PaymentsPage extends StatefulWidget {
  const PaymentsPage({
    super.key,
    required this.entries,
    required this.now,
    this.onOpen,
    this.archiveOpen = false,
  });

  final List<PaymentEntry> entries;
  final DateTime now;
  final void Function(PaymentEntry entry)? onOpen;

  /// Für Entwürfe/Tests: Archiv aufgeklappt starten.
  final bool archiveOpen;

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  late bool _archive = widget.archiveOpen;

  /// Wie die Zeile der Liste (paymentStatus); ohne Frist der Eingangstag.
  String _meta(ForkL10n t, PaymentEntry e) {
    final s = paymentStatus(
      t,
      e.due,
      e.paidOn,
      widget.now,
      short: true,
      confirmedOn: e.confirmedOn,
    );
    if (s.isNotEmpty) return s;
    if (e.received case final r?) {
      return t.payReceived(formatDate(t, t.dateShort, r));
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final s = splitPayments(widget.entries, widget.now);
    Widget caption(String text) => Padding(
      padding: const EdgeInsets.only(top: Sp.l, bottom: Sp.s),
      child: Text(upperFor(t, text), style: k.tileCaption),
    );
    List<Widget> rows(List<PaymentEntry> list) => [
      for (final e in list)
        Padding(
          padding: const EdgeInsets.only(bottom: Sp.s),
          child: _PaymentRow(
            entry: e,
            meta: _meta(t, e),
            onTap: widget.onOpen == null ? null : () => widget.onOpen!(e),
          ),
        ),
    ];
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        foregroundColor: k.p.ink,
        title: Text(t.payOverviewTitle, style: k.sheetTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.xl),
        children: [
          Text(t.payOverviewNote, style: k.meta),
          if (s.upcoming.isEmpty && s.recent.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Sp.l),
              child: Text(t.payOverviewEmpty, style: k.body),
            ),
          if (s.upcoming.isNotEmpty) ...[
            caption(t.payUpcoming),
            ...rows(s.upcoming),
          ],
          if (s.recent.isNotEmpty) ...[caption(t.payRecent), ...rows(s.recent)],
          if (s.archive.isNotEmpty) ...[
            const SizedBox(height: Sp.l),
            Material(
              color: k.p.card,
              borderRadius: BorderRadius.circular(Rad.signal),
              child: ListTile(
                leading: Icon(Icons.inventory_2_outlined, color: k.p.muted),
                title: Text(
                  t.payArchive(s.archive.length),
                  style: k.planSubject(k.p.ink),
                ),
                subtitle: Text(
                  t.payArchiveDetail,
                  style: k.planMeta(k.p.muted),
                ),
                trailing: Icon(
                  _archive ? Icons.expand_less : Icons.expand_more,
                  color: k.p.muted,
                ),
                onTap: () => setState(() => _archive = !_archive),
              ),
            ),
            if (_archive) ...[const SizedBox(height: Sp.s), ...rows(s.archive)],
          ],
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.entry, required this.meta, this.onTap});
  final PaymentEntry entry;
  final String meta;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final tone = k.kid(entry.kidColor);
    final e = entry;
    return Material(
      color: k.p.card,
      borderRadius: BorderRadius.circular(Rad.signal),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rad.signal),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.l, vertical: Sp.m),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: Sp.xxs, right: Sp.m),
                child: Icon(
                  e.confirmedOn != null
                      ? Icons.done_all
                      : e.paidOn != null
                      ? Icons.check
                      : Icons.euro_symbol,
                  size: Sz.iconSmall,
                  color: k.p.muted,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.title, style: k.rowSubject(k.p.ink)),
                    Text(meta, style: k.planMeta(k.p.muted)),
                    if (e.kidName case final kid?)
                      Padding(
                        padding: const EdgeInsets.only(top: Sp.xxs),
                        child: Row(
                          children: [
                            Container(
                              width: Sz.dot,
                              height: Sz.dot,
                              decoration: BoxDecoration(
                                color: tone.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: Sp.xs + Sp.xxs),
                            Flexible(
                              child: Text(
                                kid,
                                style: k.tileKid(tone.accent),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: Sp.s),
                child: Text(
                  '${formatCents(e.cents)} €',
                  style: k.rowSubject(k.p.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
