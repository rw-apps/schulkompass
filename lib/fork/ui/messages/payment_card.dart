import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../../mail/payment_request.dart';
import '../kit.dart';

/// Stand in einer Zeile: „Als bezahlt markiert“ oder nur die Frist („bis Fr
/// 15.1.“, „Frist war Fr 13.11.“), ohne Frist leer. [short] = Liste,
/// sonst lang.
///
/// Nie „offen“ (Rückmeldung 04.12.26): Die App sieht das Konto nicht. Wer
/// überwiesen, aber nicht markiert hat, läse sonst „offen“ und überwiese
/// womöglich doppelt.
String paymentStatus(
  ForkL10n t,
  DateTime? due,
  DateTime? paidOn,
  DateTime now, {
  required bool short,
  DateTime? confirmedOn,
}) {
  // Bestätigung der Schule (Mail „Überweisung eingegangen“) geht vor der
  // eigenen Markierung – sie ist die einzige Aussage über das Konto der
  // Schule (Entwurf zahlung-eingang, 05.12.26).
  if (confirmedOn != null) {
    return short
        ? t.payConfirmed
        : t.payConfirmedOn(formatDate(t, 'dd.MM.yyyy', confirmedOn));
  }
  if (paidOn != null) {
    return short ? t.payPaid : t.payPaidOn(formatDate(t, 'dd.MM.yyyy', paidOn));
  }
  if (due == null) return '';
  final date = formatDate(t, short ? t.dateShort : t.payDateLong, due);
  final today = DateTime(now.year, now.month, now.day);
  return due.isBefore(today) ? t.payDueWas(date) : t.payDueUntil(date);
}

/// Karte über dem Text einer Zahlungsaufforderung (Entwurf zahlung-detail,
/// Abnahme 03.12.26): Posten, Betrag, Stand; Empfänger, IBAN,
/// Verwendungszweck und Betrag zum Kopieren; „GiroCode verwenden“ (nur
/// mit Bild in der Mail) und „Als bezahlt markieren“. Bezahlt markiert
/// schrumpft sie auf eine Zeile mit „Doch nicht bezahlt“.
///
/// Kopieren ist der Hauptweg (Rückmeldung 03.12.26: die App geht an viele
/// Personen mit verschiedenen Banken): Einfügen kann jede Banking-App,
/// einen GiroCode vom eigenen Bildschirm einlesen nicht jede.
///
/// Ohne sicher gelesene Kontoangaben ([details] null, Text weicht von der
/// Vorlage ab) bleiben Betrag, Frist und „Als bezahlt markieren“; statt der
/// Kopierfelder steht ein Hinweis auf den Text darunter. Ursache
/// (Nachprüfung 04.12.26): Sonst zeigte die Liste „Offen“, ohne dass sich
/// die Zahlung je als bezahlt markieren ließe.
class PaymentCard extends StatelessWidget {
  const PaymentCard({
    super.key,
    required this.items,
    required this.totalCents,
    required this.due,
    required this.details,
    required this.paidOn,
    required this.onPaid,
    this.onGiroCode,
    this.similarPaidOn,
    this.confirmedOn,
    this.now,
  });

  /// Die Schule hat den Eingang bestätigt (Mail „Überweisung eingegangen“,
  /// payment_request.dart). Dann schrumpft die Karte auf eine Zeile, ohne
  /// „Doch nicht bezahlt“ – das Konto der Schule sagt es, nicht wir.
  final DateTime? confirmedOn;

  /// Gleiche Zahlung aus einer anderen Mail schon als bezahlt markiert
  /// (payments_route.dart similarPaidOn): Hinweis oben in der Karte, damit
  /// eine Erinnerung nicht zum zweiten Überweisen verleitet (Gesamtprüfung
  /// 04.12.26). Alles andere bleibt – es kann auch eine neue Forderung
  /// gleicher Höhe sein.
  final DateTime? similarPaidOn;

  final List<PaymentItem> items;
  final int totalCents;
  final DateTime? due;
  final PaymentRequest? details;
  final DateTime? paidOn;
  final void Function(bool paid) onPaid;
  final VoidCallback? onGiroCode;

  /// Für Tests; sonst jetzt.
  final DateTime? now;

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.t.payCopied(label))));
  }

  Widget _field(
    BuildContext context,
    Kit k,
    String label,
    String shown, {
    String? copy,
  }) => Padding(
    padding: const EdgeInsets.only(top: Sp.s),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(upperFor(context.t, label), style: k.tileCaption),
              SelectableText(shown, style: k.rowSubject(k.p.ink)),
            ],
          ),
        ),
        if (copy != null)
          IconButton(
            tooltip: context.t.payCopy(label),
            onPressed: () => _copy(context, label, copy),
            icon: Icon(Icons.copy, size: Sz.iconSmall, color: k.p.muted),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final r = details;
    final confirmed = confirmedOn != null;
    final paid = paidOn != null || confirmed;
    // Offen: Ton für offene Aufgaben (grau, kit.dart todo). Bezahlt ohne
    // Farbfläche: Rot hieße in der App „Ausfall“ (Sichtprüfung 04.12.26).
    final tone = k.p.todo;
    final amount = formatCents(totalCents);
    return Material(
      color: k.p.card,
      borderRadius: BorderRadius.circular(Rad.row),
      child: Padding(
        padding: const EdgeInsets.all(Sp.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(upperFor(t, t.payCaption), style: k.tileCaption),
            const SizedBox(height: Sp.xs),
            Text(paymentTitle(t, items), style: k.tileTitle),
            const SizedBox(height: Sp.xs),
            Text('$amount €', style: k.planNowSubject),
            const SizedBox(height: Sp.xs),
            // Bestätigung der Schule als Fläche wie die Frist (Ton todo,
            // kein Grün – Kit kennt keinen Erfolgston, Rot hieße Ausfall).
            // Ursache (Sichtprüfung 10.12.26): klein und grau ging die
            // wichtigste Aussage der Karte unter.
            if (confirmed)
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.s,
                    vertical: Sp.xs,
                  ),
                  decoration: BoxDecoration(
                    color: tone.bg,
                    borderRadius: BorderRadius.circular(Rad.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.done_all, size: Sz.iconSmall, color: tone.ink),
                      const SizedBox(width: Sp.xs),
                      Flexible(
                        child: Text(
                          paymentStatus(
                            t,
                            due,
                            paidOn,
                            now ?? DateTime.now(),
                            short: false,
                            confirmedOn: confirmedOn,
                          ),
                          style: k.boxStrong(tone),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (paid)
              Row(
                children: [
                  // Doppelhaken: Bestätigung der Schule, einfacher: eigene
                  // Markierung.
                  Icon(
                    confirmed ? Icons.done_all : Icons.check,
                    size: Sz.iconSmall,
                    color: k.p.muted,
                  ),
                  const SizedBox(width: Sp.xs),
                  Expanded(
                    child: Text(
                      paymentStatus(
                        t,
                        due,
                        paidOn,
                        now ?? DateTime.now(),
                        short: false,
                        confirmedOn: confirmedOn,
                      ),
                      style: k.planMeta(k.p.muted),
                    ),
                  ),
                ],
              )
            else if (due != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Sp.s,
                  vertical: Sp.xs,
                ),
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: BorderRadius.circular(Rad.pill),
                ),
                child: Text(
                  paymentStatus(
                    t,
                    due,
                    paidOn,
                    now ?? DateTime.now(),
                    short: false,
                  ),
                  style: k.boxStrong(tone),
                ),
              ),
            if (!paid) ...[
              if (similarPaidOn case final on?)
                Container(
                  margin: const EdgeInsets.only(top: Sp.s),
                  padding: const EdgeInsets.all(Sp.s),
                  decoration: BoxDecoration(
                    color: tone.bg,
                    borderRadius: BorderRadius.circular(Rad.signal),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          top: Sp.xxs,
                          right: Sp.s,
                        ),
                        child: Icon(
                          Icons.info_outline,
                          size: Sz.iconSmall,
                          color: tone.ink,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.paySimilarPaidOn(formatDate(t, 'dd.MM.yyyy', on)),
                          style: k.boxStrong(tone),
                        ),
                      ),
                    ],
                  ),
                ),
              if (items.length > 1)
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.only(top: Sp.xs),
                    child: Text(
                      '${i.label} · ${formatCents(i.cents)} €',
                      style: k.meta,
                    ),
                  ),
              if (r != null) ...[
                // Empfänger kopierbar: Die Empfängerüberprüfung der Banken
                // vergleicht den Namen (Nachprüfung 04.12.26).
                if (r.holder case final h?)
                  _field(context, k, t.payRecipient, h, copy: h),
                _field(context, k, t.payIban, r.ibanGrouped, copy: r.iban),
                _field(context, k, t.payPurpose, r.purpose, copy: r.purpose),
                _field(
                  context,
                  k,
                  t.payAmount,
                  amount,
                  copy: formatCents(totalCents, group: false),
                ),
              ] else ...[
                const SizedBox(height: Sp.s),
                Text(t.payDetailsMissing, style: k.meta),
              ],
              const SizedBox(height: Sp.m),
              if (onGiroCode != null) ...[
                OutlinedButton.icon(
                  onPressed: onGiroCode,
                  icon: const Icon(Icons.qr_code_2),
                  label: Text(t.payGiroCode),
                ),
                const SizedBox(height: Sp.s),
              ],
              FilledButton.icon(
                onPressed: () => onPaid(true),
                icon: const Icon(Icons.check),
                label: Text(t.payMarkPaid),
              ),
              if (r != null) ...[
                const SizedBox(height: Sp.s),
                Text(t.payHint, style: k.meta),
              ],
            ] else if (!confirmed) ...[
              const SizedBox(height: Sp.s),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => onPaid(false),
                  child: Text(t.payStillOpen),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// „GiroCode verwenden“ (Entwurf zahlung-girocode): groß anzeigen zum
/// Scannen mit einem zweiten Gerät, oder über das Teilen-Menü an die
/// Banking-App geben bzw. speichern. Ursache für beide Wege: Die Kamera
/// kann den eigenen Bildschirm nicht scannen, und ob eine Banking-App ein
/// Bild einliest, hängt von der Bank ab.
Future<void> showGiroCodeSheet(
  BuildContext context, {
  required VoidCallback onShow,
  required VoidCallback onShare,
}) {
  final k = Kit.of(context);
  final t = context.t;
  Widget row(
    BuildContext sheet,
    IconData i,
    String title,
    String sub,
    VoidCallback go,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.s),
    child: Material(
      color: k.p.card,
      borderRadius: BorderRadius.circular(Rad.row),
      child: ListTile(
        leading: Icon(i, color: k.p.ink),
        title: Text(title, style: k.planSubject(k.p.ink)),
        subtitle: Text(sub, style: k.planMeta(k.p.muted)),
        onTap: () {
          Navigator.of(sheet).pop();
          go();
        },
      ),
    ),
  );
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: k.p.bg,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.payGiroTitle, style: k.sheetTitle),
            const SizedBox(height: Sp.xs),
            Text(t.payGiroText, style: k.meta),
            const SizedBox(height: Sp.m),
            row(
              sheet,
              Icons.qr_code_scanner,
              t.payGiroScan,
              t.payGiroScanDetail,
              onShow,
            ),
            row(
              sheet,
              Icons.share,
              t.payGiroShare,
              t.payGiroShareDetail,
              onShare,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Der GiroCode groß auf weißem Grund (Scanner brauchen hellen Rand);
/// ohne Glättung vergrößert, damit die Module scharf bleiben.
class GiroCodePage extends StatelessWidget {
  const GiroCodePage({super.key, required this.png});
  final Uint8List png;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        foregroundColor: k.p.ink,
        title: Text(context.t.payGiroScan, style: k.sheetTitle),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Sp.page),
          // Weiß unabhängig vom Farbschema: Scanner brauchen dunkle Module
          // auf hellem Grund, im dunklen Modus fänden sie den Code nicht.
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(Sp.l),
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.memory(
                png,
                filterQuality: FilterQuality.none,
                fit: BoxFit.contain,
                semanticLabel: context.t.payGiroCode,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
