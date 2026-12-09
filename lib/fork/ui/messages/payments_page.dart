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
    this.legacy = false,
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

  /// Altfall: lag schon beim Verbinden im Postfach und ist alt oder schon
  /// bestätigt (payment_request.dart paymentIsLegacy) – steht im Archiv mit
  /// „vor dem Verbinden“, zählt nicht unter „Ohne Bestätigung“.
  final bool legacy;

  String get _payment => paymentKey ?? '$address|$id';

  /// Bezugstag für „aktuell“ und Sortierung: Frist, ohne Frist der Eingang.
  DateTime? get day => due ?? received;
}

/// Wie lange eine bestätigte oder markierte Zahlung (Frist, sonst Eingang)
/// zurückliegen darf, bevor sie ins Archiv wandert (Wunsch 04.12.26).
/// Zahlungen ohne Bestätigung kommen nicht ins Archiv (Abnahme 09.12.26) –
/// außer Altfällen von vor dem Verbinden (paymentIsLegacy, Abnahme
/// 09.12.26).
const paymentArchiveAfterDays = 92;

/// Aufteilung der Übersicht (Abnahme 09.12.26, ersetzt „Kommende Fristen /
/// Letzte 3 Monate“ vom 04.12.26):
/// - [open] „Ohne Bestätigung“: weder von der Schule bestätigt noch als
///   bezahlt markiert – dieselben Zahlungen wie auf „Heute“
///   (payments_route.dart todayPayments), gleich wie alt. Grenze: Eine
///   gemeinsame Adresse von Geschwistern zeigt „Heute“ nur beim ersten
///   Kind, die Übersicht nennt beide; aus einer Gruppe zeigt „Heute“ nur
///   so viele Zeilen, wie Bestätigungen fehlen, die Übersicht die ganze
///   Gruppe mit dem Stand. Früheste Frist
///   zuerst, überfällige also vorn; ohne Frist zuletzt nach Eingang.
/// - [done] „Bestätigt oder markiert“: Bezugstag (Frist, sonst Eingang) in
///   den letzten [paymentArchiveAfterDays] Tagen oder später, neueste
///   zuerst. Ursache: Wer nachsehen will, ob die Schule den Eingang
///   bestätigt hat, findet es ohne das Archiv aufzuklappen.
/// - [archive]: erledigt und älter, oder ohne Bezugstag; dazu Altfälle
///   ([PaymentEntry.legacy]) gleich wie alt und ob bestätigt.
///
/// Ursache für „Ohne Bestätigung“ ganz oben (Entwurf 09.12.26): Vorher stand
/// eine überfällige Zahlung unter „Letzte 3 Monate“ zwischen bestätigten.
/// Keine Aussage „offen“: Die App sieht das Konto nicht; wer überwiesen,
/// aber nicht markiert hat, läse sonst „offen“ und überwiese womöglich
/// doppelt.
///
/// Gruppen gleich hoher Zahlungen (groupKey) stehen zusammen: unter „Ohne
/// Bestätigung“, solange nach Abzug der Bestätigungen noch eine Zahlung
/// fehlt, die nicht selbst markiert ist (min(Größe − bestätigt, nicht
/// markiert) > 0, wie possiblyOpenPayments), sonst bei den erledigten.
/// Eine Erinnerung zählt wie ihre Aufforderung (paymentKey).
({List<PaymentEntry> open, List<PaymentEntry> done, List<PaymentEntry> archive})
splitPayments(List<PaymentEntry> all, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  // Kalendertage statt Duration: über die Zeitumstellung genau 92 Tage.
  final limit = DateTime(
    now.year,
    now.month,
    now.day - paymentArchiveAfterDays,
  );
  // Eine Zeile je Zahlung (Nachprüfung 09.12.26): Eine Erinnerung mit
  // verschobener Frist stand sonst als zweite Zeile mit gleichem Betrag da
  // – Gefahr des Doppelzahlens, und „Heute“ zeigt sie auch nur einmal. Es
  // vertritt die Zeile, die markiert oder bestätigt ist (sonst stand eine
  // unmarkierte Erinnerung mit €-Zeichen bei den erledigten), sonst die
  // neueste Mail wie possiblyOpenPayments. Die übrigen Mails bleiben in
  // „Post“.
  final one = <String, PaymentEntry>{};
  // Danach eine Mail von nach dem Verbinden vor einem Altfall.
  int doneRank(PaymentEntry e) => e.confirmedOn != null
      ? 3
      : e.paidOn != null
      ? 2
      : e.legacy
      ? 0
      : 1;
  for (final e in all) {
    final cur = one[e._payment];
    if (cur == null ||
        doneRank(e) > doneRank(cur) ||
        (doneRank(e) == doneRank(cur) &&
            (e.received?.isAfter(cur.received ?? DateTime(0)) ?? false))) {
      one[e._payment] = e;
    }
  }
  final settled = _settled(all);
  final openGroups = <String>{
    for (final MapEntry(:key, value: n) in _groupsMissing(all, settled).entries)
      if (n > 0) key,
  };
  // Altfälle immer ins Archiv, auch aus einer offenen Gruppe (Abnahme
  // 09.12.26: „Altfälle als erledigt“) – vorher stand ein Altfall mit „vor
  // dem Verbinden“ unter „Ohne Bestätigung“.
  bool isOpen(PaymentEntry e) {
    if (e.legacy) return false;
    final g = e.groupKey;
    return g != null ? openGroups.contains(g) : !settled.contains(e._payment);
  }

  final open = <PaymentEntry>[];
  final done = <PaymentEntry>[];
  final archive = <PaymentEntry>[];
  for (final e in one.values) {
    final d = e.day;
    if (isOpen(e)) {
      open.add(e);
    } else if (e.legacy) {
      archive.add(e);
    } else if (d != null && !d.isBefore(limit)) {
      done.add(e);
    } else {
      archive.add(e);
    }
  }
  // Eine erledigte Gruppe steht zusammen im jüngeren Abschnitt ihrer
  // Mitglieder – sonst zerfiele die Karte „2 von 2 bestätigt“. Altfälle
  // bleiben im Archiv (Abnahme 09.12.26).
  final recentGroups = {for (final e in done) ?e.groupKey};
  final moved = [
    for (final e in archive)
      if (e.groupKey case final g? when recentGroups.contains(g))
        if (!e.legacy) e,
  ];
  for (final e in moved) {
    archive.remove(e);
    done.add(e);
  }
  final far = DateTime(9999);
  int byDue(PaymentEntry a, PaymentEntry b) {
    final c = (a.due ?? far).compareTo(b.due ?? far);
    return c != 0 ? c : (a.received ?? far).compareTo(b.received ?? far);
  }

  int newest(PaymentEntry a, PaymentEntry b) =>
      (b.day ?? today).compareTo(a.day ?? today);
  open.sort(byDue);
  done.sort(newest);
  archive.sort(newest);
  return (open: open, done: done, archive: archive);
}

/// Zahlungen (paymentKey bzw. Adresse|Mail), von denen eine Zeile markiert
/// oder bestätigt ist – dann zählt auch ihre Erinnerung als erledigt, wie
/// auf „Heute“ (possiblyOpenPayments; Nachprüfung 05.12.26).
Set<String> _settled(List<PaymentEntry> all) => {
  for (final e in all)
    if (e.paidOn != null || e.confirmedOn != null) e._payment,
};

/// Je Gruppe: wie viele Zahlungen noch ohne Bestätigung sind – fehlende
/// Bestätigungen, höchstens so viele, wie Zahlungen der Gruppe nicht selbst
/// markiert sind. Altfälle (paymentIsLegacy) gelten als erledigt (Abnahme
/// 09.12.26): Sie zählen nicht als fehlend, eine Bestätigung fällt damit
/// auf die übrigen. Ursache (Nachprüfung 09.12.26, Sonde S1): Altfall
/// „Kopiergeld 12 €“ und neue „Werkstoff 12 €“ bildeten eine Gruppe, die
/// neue, fast sicher bezahlte Zahlung blieb nach der Bestätigung auf
/// „Heute“. Grenze: Galt die Bestätigung doch dem Altfall, steht die neue
/// Zahlung als bestätigt da – die Übersicht zeigt sie mit der Gruppe.
/// Wie possiblyOpenPayments (payment_request.dart).
Map<String, int> _groupsMissing(List<PaymentEntry> all, Set<String> settled) {
  final groups = <String, (Set<String>, Set<String>, int, int)>{};
  for (final e in all) {
    final g = e.groupKey;
    if (g == null) continue;
    final (keys, old, size, conf) =
        groups[g] ?? (<String>{}, <String>{}, e.groupSize, e.groupConfirmed);
    if (!settled.contains(e._payment)) {
      (e.legacy ? old : keys).add(e._payment);
    }
    groups[g] = (keys, old, size, conf);
  }
  return {
    for (final MapEntry(key: g, value: (keys, old, size, conf))
        in groups.entries)
      // Ältere Einträge ohne groupSize (Entwürfe): Zeilen zählen.
      g: ((size > 0 ? size : keys.length + old.length) - conf - old.length)
          .clamp(0, keys.length)
          .toInt(),
  };
}

/// Wie viele Zahlungen ohne Bestätigung der Schule und ohne eigene Marke
/// sind – dieselben wie unter „Ohne Bestätigung“ und auf „Heute“, gezählt
/// als Zahlungen, nicht Zeilen: je Gruppe die fehlenden Bestätigungen.
int paymentsNeedingAttention(List<PaymentEntry> all) {
  final settled = _settled(all);
  final single = <String>{
    for (final e in all)
      if (e.groupKey == null && !settled.contains(e._payment) && !e.legacy)
        e._payment,
  };
  return single.length +
      _groupsMissing(all, settled).values.fold<int>(0, (a, n) => a + n);
}

/// Zeile unter „Zahlungen“ in „Mehr“ (Entwurf 09.12.26): „2 ohne
/// Bestätigung · 3 bestätigt“, dazu „· 1 als bezahlt markiert“, wenn man
/// selbst markiert hat (das ist keine Bestätigung der Schule). Gezählt
/// werden Zahlungen aller erkannten Aufforderungen (bis zu paymentKeepDays).
String paymentsSummary(ForkL10n t, List<PaymentEntry> all) {
  final open = paymentsNeedingAttention(all);
  final confirmed = <String>{};
  final marked = <String>{};
  final groups = <String, int>{};
  final groupMarked = <String, Set<String>>{};
  for (final e in all) {
    if (e.confirmedOn != null) {
      confirmed.add(e._payment);
    } else if (e.paidOn != null && e.groupKey == null) {
      // In einer Gruppe zählt die Marke nur über die Bestätigungen hinaus
      // (unten): sonst „1 ohne · 1 bestätigt · 1 markiert“ für zwei
      // Zahlungen (Nachprüfung 09.12.26).
      marked.add(e._payment);
    }
    if (e.groupKey case final g?) {
      groups[g] = e.groupConfirmed;
      if (e.paidOn != null) {
        groupMarked.putIfAbsent(g, () => {}).add(e._payment);
      }
    }
  }
  // Je Gruppe: markierte Mitglieder über die Bestätigungen hinaus (3
  // Zahlungen, 1 bestätigt, 2 markiert: eine Marke zählt extra).
  var groupExtra = 0;
  for (final MapEntry(key: g, value: m) in groupMarked.entries) {
    groupExtra += (m.length - (groups[g] ?? 0)).clamp(0, m.length).toInt();
  }
  marked.removeAll(confirmed);
  final nConfirmed =
      confirmed.length + groups.values.fold<int>(0, (a, n) => a + n);
  final parts = [
    if (open > 0) t.payMoreOpen(open),
    if (nConfirmed > 0) t.payMoreConfirmed(nConfirmed),
    if (marked.length + groupExtra > 0)
      t.payMoreMarked(marked.length + groupExtra),
  ];
  return parts.isEmpty ? t.payMoreNone : parts.join(' · ');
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
  /// Zeile unter dem Titel: Eingang der Mail, dann Stand mit Datum
  /// (Wunsch 09.12.26: „Datum des Eingangs der E-Mail sowie das Datum der
  /// Bestätigung“) – „Mail vom 12.10. · bestätigt am 26.10.“, „Mail vom
  /// 12.10. · Frist war Fr 13.11.“. Ein Altfall ohne Bestätigung und Marke
  /// sagt dazu, warum er im Archiv steht (paymentIsLegacy), ohne „bezahlt“
  /// zu behaupten.
  String _meta(ForkL10n t, PaymentEntry e) {
    String d(DateTime x) => formatDate(t, t.dateShort, x);
    final String status;
    if (e.confirmedOn case final c?) {
      status = t.payConfirmedShort(d(c));
    } else if (e.paidOn case final p?) {
      status = t.payPaidShort(d(p));
    } else {
      status = paymentStatus(t, e.due, null, widget.now, short: true);
    }
    final parts = [
      if (e.received case final r?) t.payMailOn(d(r)),
      if (status.isNotEmpty) status,
    ];
    final base = parts.join(' · ');
    if (e.legacy && e.paidOn == null && e.confirmedOn == null) {
      return base.isEmpty ? t.payLegacyOnly : t.payLegacy(base);
    }
    return base;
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
      padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.xl),
      children: [
        Text(t.payOverviewNote, style: k.meta),
        caption(t.payOpen),
        if (s.open.isEmpty)
          Text(t.payOverviewEmpty, style: k.body)
        else
          ...rows(s.open),
        if (s.done.isNotEmpty) ...[caption(t.payDone), ...rows(s.done)],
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
