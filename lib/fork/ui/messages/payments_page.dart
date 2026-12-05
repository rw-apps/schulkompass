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
    this.groupKey,
    this.groupConfirmed = 0,
    this.groupSize = 0,
    this.groupConfirmedOn,
    this.paymentKey,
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

  /// Gruppe gleich hoher Zahlungen, zu denen Bestätigungen nicht eindeutig
  /// passen (Wunsch 05.12.26): „2 × 12 € angefordert, 1 × 12 € bestätigt“ –
  /// die App rät nicht, welche, sondern zeigt beide zusammen mit der Zahl
  /// der Bestätigungen [groupConfirmed] (zuletzt [groupConfirmedOn]).
  /// [groupSize] zählt Zahlungen, nicht Zeilen: Eine Erinnerung steht als
  /// eigene Zeile da, ist aber dieselbe Zahlung (matchPaymentReceipts).
  final String? groupKey;
  final int groupConfirmed;
  final int groupSize;
  final DateTime? groupConfirmedOn;

  /// Kennung der Zahlung (Erinnerung und Aufforderung gleich); null = die
  /// eigene Mail.
  final String? paymentKey;

  String get _payment => paymentKey ?? '$address|$id';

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
  // Eine Gruppe steht zusammen im dringendsten Abschnitt ihrer Mitglieder
  // (kommend vor zurückliegend vor Archiv) – sonst zerfiele die Karte „1
  // von 2 bestätigt“ auf zwei Abschnitte.
  final rank = <String, int>{};
  for (final (i, l) in [upcoming, recent, archive].indexed) {
    for (final e in l) {
      if (e.groupKey case final g?) {
        rank[g] = (rank[g] ?? i) < i ? rank[g]! : i;
      }
    }
  }
  final sections = [upcoming, recent, archive];
  for (final (i, l) in sections.indexed) {
    final moved = [
      for (final e in l)
        if (e.groupKey case final g? when rank[g]! != i) e,
    ];
    for (final e in moved) {
      l.remove(e);
      sections[rank[e.groupKey]!].add(e);
    }
  }
  int asc(PaymentEntry a, PaymentEntry b) =>
      (a.day ?? today).compareTo(b.day ?? today);
  upcoming.sort(asc);
  recent.sort((a, b) => asc(b, a));
  archive.sort((a, b) => asc(b, a));
  return (upcoming: upcoming, recent: recent, archive: archive);
}

/// Wie viele Zahlungen Aufmerksamkeit brauchen – die Zahl am Reiter
/// „Zahlungen“ (Wunsch 05.12.26): kommende und letzte drei Monate, weder
/// bestätigt noch als bezahlt markiert; je Gruppe abzüglich der
/// Bestätigungen, die zu ihr passen.
int paymentsNeedingAttention(List<PaymentEntry> all, DateTime now) {
  final s = splitPayments(all, now);
  // Ist eine Zeile der Zahlung markiert oder bestätigt (z. B. die
  // Aufforderung), zählt auch ihre Erinnerung nicht – wie „Heute“
  // (possiblyOpenPayments; Nachprüfung 05.12.26).
  final settled = {
    for (final e in all)
      if (e.paidOn != null || e.confirmedOn != null) e._payment,
  };
  final single = <String>{};
  final groups = <String, (Set<String>, int, int)>{};
  for (final e in [...s.upcoming, ...s.recent]) {
    if (settled.contains(e._payment)) continue;
    final g = e.groupKey;
    if (g == null) {
      single.add(e._payment);
    } else {
      final (keys, size, conf) =
          groups[g] ?? (<String>{}, e.groupSize, e.groupConfirmed);
      groups[g] = (keys..add(e._payment), size, conf);
    }
  }
  var n = single.length;
  for (final (keys, size, conf) in groups.values) {
    // Nicht mehr als Zahlungen der Gruppe ohne eigene Marke sichtbar sind.
    n += (size - conf).clamp(0, keys.length);
  }
  return n;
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
    this.embedded = false,
  });

  final List<PaymentEntry> entries;
  final DateTime now;
  final void Function(PaymentEntry entry)? onOpen;

  /// Für Entwürfe/Tests: Archiv aufgeklappt starten.
  final bool archiveOpen;

  /// Als Reiter in Post (ohne eigene Kopfzeile).
  final bool embedded;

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
    _PaymentRow row(PaymentEntry e, {bool inGroup = false}) => _PaymentRow(
      entry: e,
      meta: _meta(t, e),
      inGroup: inGroup,
      onTap: widget.onOpen == null ? null : () => widget.onOpen!(e),
    );
    // Zahl der Zahlungen; ältere Einträge ohne [PaymentEntry.groupSize]
    // (Entwürfe) zählen die Zeilen.
    int size(PaymentEntry e, List<PaymentEntry> members) =>
        e.groupSize > 0 ? e.groupSize : members.length;
    // Gruppen zusammenhalten: an der Stelle ihres ersten Mitglieds.
    List<Widget> rows(List<PaymentEntry> list) {
      final out = <Widget>[];
      final done = <String>{};
      for (final e in list) {
        final g = e.groupKey;
        if (g != null && done.contains(g)) continue;
        final members = g == null
            ? const <PaymentEntry>[]
            : [
                for (final x in list)
                  if (x.groupKey == g) x,
              ];
        if (g != null) done.add(g);
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: Sp.s),
            child: g != null && size(e, members) > 1
                ? _PaymentGroupCard(
                    status: e.groupConfirmedOn == null
                        ? t.payGroupStatus(e.groupConfirmed, size(e, members))
                        : t.payGroupStatusOn(
                            e.groupConfirmed,
                            size(e, members),
                            formatDate(t, t.dateShort, e.groupConfirmedOn!),
                          ),
                    missing: size(e, members) - e.groupConfirmed,
                    children: [for (final m in members) row(m, inGroup: true)],
                  )
                : row(e),
          ),
        );
      }
      return out;
    }

    final list = ListView(
      padding: EdgeInsets.fromLTRB(
        Sp.page,
        widget.embedded ? Sp.m : 0,
        Sp.page,
        // Als Reiter über der schwebenden Leiste (Scaffold extendBody).
        Sp.xl + (widget.embedded ? MediaQuery.paddingOf(context).bottom : 0),
      ),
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
              subtitle: Text(t.payArchiveDetail, style: k.planMeta(k.p.muted)),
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
    );
    if (widget.embedded) return list;
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        foregroundColor: k.p.ink,
        title: Text(t.payOverviewTitle, style: k.sheetTitle),
      ),
      body: list,
    );
  }
}

/// Mehrere gleich hohe Zahlungen mit gemeinsamen Bestätigungen in einer
/// Karte: oben der Stand („1 von 2 bestätigt am 26.10.“), darunter eine
/// klare Zeile, wie viele Bestätigungen noch fehlen, dann die Zahlungen.
/// Ursache (Wunsch 05.12.26): Die Bestätigungsmail nennt nur den Betrag;
/// die App rät nicht, welche Zahlung gemeint ist.
class _PaymentGroupCard extends StatelessWidget {
  const _PaymentGroupCard({
    required this.status,
    required this.missing,
    required this.children,
  });

  final String status;
  final int missing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final tone = k.p.todo;
    return Material(
      color: k.p.card,
      borderRadius: BorderRadius.circular(Rad.signal),
      child: Padding(
        padding: const EdgeInsets.only(top: Sp.m, bottom: Sp.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.l),
              child: Row(
                children: [
                  Icon(Icons.done_all, size: Sz.iconSmall, color: k.p.muted),
                  const SizedBox(width: Sp.s),
                  Expanded(child: Text(status, style: k.planMeta(k.p.muted))),
                ],
              ),
            ),
            if (missing > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(Sp.l, Sp.s, Sp.l, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.s,
                    vertical: Sp.xs,
                  ),
                  decoration: BoxDecoration(
                    color: tone.bg,
                    borderRadius: BorderRadius.circular(Rad.signal),
                  ),
                  child: Text(
                    t.payGroupMissing(missing),
                    style: k.boxStrong(tone),
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.entry,
    required this.meta,
    this.onTap,
    this.inGroup = false,
  });
  final PaymentEntry entry;
  final String meta;
  final VoidCallback? onTap;

  /// In einer Gruppenkarte: ohne eigene Fläche.
  final bool inGroup;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final tone = k.kid(entry.kidColor);
    final e = entry;
    return Material(
      color: inGroup ? Colors.transparent : k.p.card,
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
