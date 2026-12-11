import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_file/open_file.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:liblanis/liblanis.dart' show sharedOverAccountSettingsProvider;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../../utils/safe_launch.dart';
import '../../l10n/l10n.dart';
import '../../notify/summary.dart' show dropSummaryItems, mailSummaryKey;
import '../../mail/mail_access.dart';
import '../../mail/mail_graph.dart';
import '../../mail/payment_request.dart';
import '../../mail/reply_recipients.dart';
import '../file_open.dart';
import '../kit.dart';
import 'mail_compose_page.dart';
import 'payment_card.dart';
import 'payments_route.dart' show paymentConfirmation, similarPaidOn;

/// Eine Mail einer Elternadresse (Entwurf mail-detail, Abnahme 03.12.26):
/// Herkunft, Betreff, Von/An/Zeit, Anhänge, Text. Beim Öffnen einer
/// ungelesenen Mail markiert die App sie als gelesen – im Postfach, also
/// auch in Outlook. Gibt `true` zurück, wenn das Markieren geklappt hat
/// oder beim Zurückgehen noch läuft (die Liste nimmt dann den Punkt weg,
/// combined_messages.dart). Grenze: Schlägt ein noch laufendes Markieren
/// danach fehl, fehlt der Punkt in der Liste bis zum nächsten Laden,
/// obwohl die Mail im Postfach ungelesen ist.
///
/// Text: als reiner Text von Microsoft angefordert (mail_graph.dart
/// MailGraph.message) – keine nachgeladenen Bilder, keine Zählpixel. Was
/// dabei fehlt (Tabellen, Bilder im Text), zeigt „In Outlook öffnen“.
class MailDetailPage extends ConsumerStatefulWidget {
  const MailDetailPage({
    super.key,
    required this.address,
    required this.id,
    required this.origin,
    this.unread = false,
    this.color = 0,
  });

  final String address;
  final String id;

  /// „Lena · Elternadresse · Klassenfahrt“.
  final String origin;
  final bool unread;
  final int color;

  @override
  ConsumerState<MailDetailPage> createState() => _MailDetailPageState();
}

class _MailDetailPageState extends ConsumerState<MailDetailPage> {
  late final Future<MailDetail> _mail = _load();

  /// null = nicht nötig/noch nicht begonnen, false = läuft oder geklappt,
  /// true = fehlgeschlagen.
  bool? _markFailed;
  String? _opening;
  String? _attError;

  /// Zahlung mit dem Volltext in die Übersicht (genauer als die Vorschau
  /// der Liste: alle Posten, Frist auch bei langer Anrede); liegt die Mail
  /// in Papierkorb/Gesendet/Entwürfe, stattdessen heraus (wie der
  /// Hintergrund, MailGraph.paymentCandidates). Ohne Warten: Die Mail steht
  /// sofort da, und „gelesen“ hängt nicht an der Ordnerabfrage
  /// (Nachprüfung 04.12.26). Ordnerabfrage nur bei einer Zahlung oder einem
  /// vorhandenen Eintrag; kommt sie nicht binnen 12 s, bleibt alles, wie es
  /// ist.
  Future<void> _register(MailGraph g, MailDetail d) async {
    final reg = PaymentRegister(g.store.settings);
    // Nur aus zugelassener Absender-Domain; ob echt, entscheidet die
    // Kopfzeile dieser Mail (_trusted) – ohne eigene Abfrage.
    final allowed = paymentSenderAllowed(d.fromRecipient?.address);
    final pay = allowed ? _payment(d) : null;
    final receipt = pay == null && allowed
        ? parsePaymentReceipt(d.subject, d.body)
        : null;
    final known = reg.entries().any(
      (e) => e.address == widget.address && e.id == widget.id,
    );
    if (pay == null && receipt == null && !known) return;
    var complete = false;
    if (d.folderId != null) {
      final skip = await g
          .skipFolderIds(widget.address)
          .timeout(const Duration(seconds: 12), onTimeout: () => const {'*'});
      if (skip.contains('*')) return;
      if (skip.contains(d.folderId)) {
        reg.remove(widget.address, widget.id);
        return;
      }
      complete = skip.length == 3;
    }
    if (pay != null) {
      reg.put(
        widget.address,
        widget.id,
        linked: g.store.takesPayments(widget.address),
        full: true,
        items: pay.items,
        cents: pay.totalCents,
        due: pay.due,
        received: d.received,
        subject: d.subject,
        messageId: d.messageId,
        trusted: _trusted(d),
      );
    }
    // Eingangsbestätigung (payment_request.dart PaymentReceipts); nicht aus
    // Papierkorb, Gesendet, Entwürfe (oben ausgeschieden).
    // Nur, wenn sicher nicht in „Gesendet“ (vollständige Ordnerliste).
    if (receipt != null && complete) {
      PaymentReceipts(g.store.settings).put(
        widget.address,
        widget.id,
        linked: g.store.takesPayments(widget.address),
        cents: receipt,
        received: d.received,
        messageId: d.messageId,
        trusted: _trusted(d),
      );
    }
  }

  /// Absender nachweislich der Schulmanager (paymentSenderAuthentic,
  /// Absenderprüfung 09.12.26): Nur dann Zahlungskarte, Kopierknöpfe und
  /// GiroCode; sonst eine Warnung statt der Karte.
  static bool _trusted(MailDetail d) =>
      paymentSenderAuthentic(d.fromRecipient?.address, d.headers);

  Future<MailDetail> _load() async {
    final g = mailGraphOf(ref);
    final shared = ref.read(sharedOverAccountSettingsProvider);
    final t = context.t;
    final MailDetail d;
    try {
      d = await g.message(widget.address, widget.id);
    } on DioException catch (e) {
      // Mail endgültig gelöscht: aus der Übersicht „Zahlungen“ nehmen,
      // sonst bliebe eine Zeile, die sich nicht mehr öffnen oder
      // markieren lässt (Nachprüfung 04.12.26).
      if (e.response?.statusCode == 404) {
        PaymentRegister(g.store.settings).remove(widget.address, widget.id);
      }
      rethrow;
    }
    // Nur, wenn die Seite noch offen ist: Wer vor dem Laden zurückgeht,
    // hat die Mail nicht gesehen (und die Liste behielte sonst einen Punkt
    // für eine im Postfach gelesene Mail).
    if (!mounted) return d;
    unawaited(_register(g, d));
    // Zeile aus der Sammelmeldung nehmen (mail_notify.dart) – auch wenn die
    // Mail schon anderswo gelesen war; Fehler dabei bleiben folgenlos.
    Future<void> drop() async {
      try {
        await dropSummaryItems(
          shared,
          t,
          key: mailSummaryKey(widget.address, widget.id),
        );
      } catch (_) {}
    }

    if (widget.unread && !d.read) {
      // Nicht abwarten: Die Mail soll sofort erscheinen; schlägt das
      // Markieren fehl, bleibt der Punkt in der Liste (ehrlich).
      _markFailed = false;
      unawaited(
        g
            .markRead(widget.address, widget.id)
            .then(
              (_) => drop(),
              onError: (Object _) {
                _markFailed = true;
              },
            ),
      );
    } else if (d.read) {
      unawaited(drop());
    }
    // Ungelesen geöffnet ohne Markieren (z. B. aus der Übersicht
    // „Zahlungen“, unread: false): Zeile der Sammelmeldung stehen lassen –
    // sonst brachte der nächste Lauf die weiterhin ungelesene Mail als neu
    // und laut zurück (Gesamtprüfung 04.12.26).
    return d;
  }

  PaymentMarks get _marks => PaymentMarks(mailStoreOf(ref).settings);

  /// „Als bezahlt markieren“ mit Rückfrage (Abnahme 09.12.26): Der Knopf
  /// steht nur, solange die Schule den Eingang nicht bestätigt hat
  /// (PaymentCard; Bestätigung auch über eine Kopie, paymentConfirmation).
  /// Ursache: Eine Marke nimmt die Zahlung von „Heute“ und aus „Ohne
  /// Bestätigung“ – wer sie aus Versehen oder vor dem Überweisen
  /// setzt, verliert die Erinnerung. Die Bestätigung der Schule (Schulmanager-
  /// Satz, parsePaymentReceipt) nimmt sie ohnehin von selbst weg. Ein Wort
  /// für alle Schulen, auch ohne Bestätigungsmail: Die App weiß nicht, ob
  /// eine Schule sie verschickt. „Doch noch nicht bezahlt“ fragt nicht nach.
  Future<void> _setPaid(bool paid) async {
    if (paid) {
      final t = context.t;
      // Gleich hohe Zahlungen mit nicht eindeutiger Bestätigung: Der Satz
      // „keine Eingangsbestätigung gefunden“ stimmte nur halb.
      final group = paymentConfirmation(
        mailStoreOf(ref),
        widget.address,
        widget.id,
      ).group;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t.payMarkAskTitle),
          content: Text(group ? t.payMarkAskGroup : t.payMarkAskText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: Text(t.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(c).pop(true),
              child: Text(t.payMarkAskYes),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(
      () =>
          _marks.mark(widget.address, widget.id, paid ? DateTime.now() : null),
    );
  }

  /// Zahlung mit Kontoangaben, sonst nur Betrag/Frist (wie in der Liste),
  /// damit sich eine dort mit Frist gezeigte Zahlung immer markieren lässt.
  ({
    List<PaymentItem> items,
    int totalCents,
    DateTime? due,
    PaymentRequest? details,
  })?
  _payment(MailDetail d) {
    // Getrennte Adresse: keine Zahlungskarte, kein „Als bezahlt markieren“
    // (MailStore.takesPayments, PRIVACY.md Abschnitt 4). Seit 9563 auch
    // aus einer Adresse, die an einem Schülerkonto hängt.
    if (!mailStoreOf(ref).takesPayments(widget.address)) return null;
    if (parsePaymentRequest(d.subject, d.body) case final r?) {
      return (items: r.items, totalCents: r.totalCents, due: r.due, details: r);
    }
    if (parsePaymentPreview(d.subject, d.body) case final p?) {
      return (
        items: p.items,
        totalCents: p.totalCents,
        due: p.due,
        details: null,
      );
    }
    return null;
  }

  /// GiroCode der Zahlungsaufforderung: das eingebettete Bild mit
  /// „GiroCode“ oder „QR“ im Namen bzw. in der cid (Vorlage: cid:qrCode).
  /// Kein Rückfall auf „das einzige Bild“: Das könnte ein Logo sein
  /// (Nachprüfung 04.12.26). Ursache für das Bild der Schule statt eines
  /// selbst erzeugten Codes: Ein Lesefehler der App käme so nicht in die
  /// Überweisung (Abnahme 03.12.26).
  MailAttachment? _giroImage(MailDetail d) {
    for (final a in d.inlineImages) {
      final n = '${a.name} ${a.contentId}'.toLowerCase();
      if (n.contains('girocode') || n.contains('qr')) return a;
    }
    return null;
  }

  Future<Uint8List?> _giroBytes(MailAttachment a) async {
    try {
      final b = await mailGraphOf(
        ref,
      ).attachment(widget.address, widget.id, a.id);
      // Leere Antwort: als Fehler melden statt ein leeres Bild zu zeigen.
      if (b.isEmpty) throw StateError('leer');
      return b;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.t.payGiroFailed)));
      }
      return null;
    }
  }

  Future<void> _giroShow(MailAttachment a) async {
    final png = await _giroBytes(a);
    if (png == null || !mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => GiroCodePage(png: png)));
  }

  /// Teilen-Menü mit dem Bild als Datei – im selben Zwischenspeicher-Ordner
  /// wie geöffnete Anhänge („mail/“), den clearMailFiles beim Trennen leert.
  Future<void> _giroShare(MailAttachment a) async {
    final png = await _giroBytes(a);
    if (png == null || !mounted) return;
    try {
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/mail/${widget.id.hashCode}',
      );
      await dir.create(recursive: true);
      final f = File('${dir.path}/GiroCode.png');
      await f.writeAsBytes(png, flush: true);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(f.path, mimeType: 'image/png')]),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.t.payGiroFailed)));
      }
    }
  }

  Future<void> _reply(MailDetail d, bool all) async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MailComposePage.reply(
          replyFrom: MailFrom(
            address: widget.address,
            origin: widget.origin,
            color: widget.color,
          ),
          original: d,
          all: all,
        ),
      ),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t.mailSent)));
    }
  }

  Future<void> _open(MailAttachment a) async {
    setState(() {
      _opening = a.id;
      _attError = null;
    });
    try {
      final bytes = await mailGraphOf(
        ref,
      ).attachment(widget.address, widget.id, a.id);
      // Eigener Unterordner im Zwischenspeicher, je Mail getrennt; das
      // System räumt ihn bei Platzmangel. Dateiname ohne Pfadteile.
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/mail/${widget.id.hashCode}',
      );
      await dir.create(recursive: true);
      // Sicherer Name ohne Pfadteile, Endung bleibt (file_open.dart).
      final f = File('${dir.path}/${safeFileName(a.name, fallback: 'anhang')}');
      await f.writeAsBytes(bytes, flush: true);
      final r = await OpenFile.open(f.path);
      if (r.type != ResultType.done && mounted) {
        setState(() => _attError = context.t.mailAttachmentFailed);
      }
    } catch (_) {
      if (mounted) setState(() => _attError = context.t.mailAttachmentFailed);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final tone = k.kid(widget.color);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_markFailed == false);
      },
      child: Scaffold(
        backgroundColor: k.p.bg,
        appBar: AppBar(backgroundColor: k.p.bg, surfaceTintColor: k.p.bg),
        // Antworten unten (Stufe 2, Entwurf antwort-detail, Abnahme
        // 03.12.26); „Allen antworten“ nur, wenn es mehr Empfänger gäbe
        // als beim einfachen Antworten.
        bottomNavigationBar: FutureBuilder<MailDetail>(
          future: _mail,
          builder: (context, snap) {
            final d = snap.data;
            if (d == null) return const SizedBox.shrink();
            final one = replyRecipients(d, widget.address, all: false);
            final all = replyRecipients(d, widget.address, all: true);
            final more = all.to.length + all.cc.length > one.to.length;
            return SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(
                  Sp.page,
                  Sp.m,
                  Sp.page,
                  Sp.m,
                ),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: k.p.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: one.to.isEmpty
                            ? null
                            : () => _reply(d, false),
                        icon: const Icon(Icons.reply),
                        label: Text(t.mailReply),
                      ),
                    ),
                    if (more) ...[
                      const SizedBox(width: Sp.s),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _reply(d, true),
                          icon: const Icon(Icons.reply_all),
                          label: Text(t.mailReplyAll),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
        body: FutureBuilder<MailDetail>(
          future: _mail,
          builder: (context, snap) {
            final d = snap.data;
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(Sp.page),
                child: Text(t.mailLoadFailed, style: k.meta),
              );
            }
            if (d == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final bottom = MediaQuery.paddingOf(context).bottom;
            return ListView(
              padding: EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, bottom + Sp.xl),
              children: [
                Row(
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
                    Expanded(
                      child: Text(widget.origin, style: k.tileKid(tone.accent)),
                    ),
                  ],
                ),
                const SizedBox(height: Sp.s),
                SelectableText(
                  d.subject.isEmpty ? t.noSubject : d.subject,
                  style: k.sheetTitle,
                ),
                const SizedBox(height: Sp.s),
                if (d.from.isNotEmpty) Text(t.mailFrom(d.from), style: k.body),
                // Adresse immer unter dem Namen (Absenderprüfung 09.12.26):
                // Den Namen kann jeder Absender frei setzen.
                if (d.fromRecipient case final f?
                    when f.address.isNotEmpty && f.address != d.from)
                  SelectableText(f.address, style: k.meta),
                if (d.to.isNotEmpty)
                  Text(t.mailTo(d.to.join(', ')), style: k.meta),
                if (d.cc.isNotEmpty)
                  Text(t.mailCc(d.cc.join(', ')), style: k.meta),
                if (d.received != null)
                  Text(
                    '${formatDate(t, t.dateShort, d.received!)} '
                    '${formatTime(d.received!)}',
                    style: k.meta,
                  ),
                if (_payment(d) != null && !_trusted(d)) ...[
                  const SizedBox(height: Sp.l),
                  _SenderWarning(k: k, t: t),
                ],
                if (_trusted(d))
                  if (_payment(d) case final pay?) ...[
                    const SizedBox(height: Sp.l),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: Sz.iconSmall,
                          color: k.p.muted,
                        ),
                        const SizedBox(width: Sp.xs),
                        Expanded(
                          child: Text(t.paySenderVerified, style: k.meta),
                        ),
                      ],
                    ),
                    const SizedBox(height: Sp.s),
                    PaymentCard(
                      items: pay.items,
                      totalCents: pay.totalCents,
                      due: pay.due,
                      details: pay.details,
                      paidOn: _marks.paidOn(widget.address, widget.id),
                      confirmedOn: paymentConfirmation(
                        mailStoreOf(ref),
                        widget.address,
                        widget.id,
                      ).confirmedOn,
                      similarPaidOn: similarPaidOn(
                        mailStoreOf(ref),
                        address: widget.address,
                        id: widget.id,
                        cents: pay.totalCents,
                        firstLabel: pay.items.isEmpty
                            ? ''
                            : pay.items.first.label,
                        due: pay.due,
                        received: d.received,
                      ),
                      onPaid: _setPaid,
                      onGiroCode: switch (_giroImage(d)) {
                        final a? => () => showGiroCodeSheet(
                          context,
                          onShow: () => unawaited(_giroShow(a)),
                          onShare: () => unawaited(_giroShare(a)),
                        ),
                        null => null,
                      },
                    ),
                  ],
                if (d.attachments.isNotEmpty) const SizedBox(height: Sp.l),
                for (final a in d.attachments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Sp.s),
                    child: Material(
                      color: k.p.card,
                      borderRadius: BorderRadius.circular(Rad.row),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(Rad.row),
                        onTap: _opening == null ? () => _open(a) : null,
                        child: Padding(
                          padding: const EdgeInsets.all(Sp.m),
                          child: Row(
                            children: [
                              Icon(
                                _iconOf(a),
                                size: Sz.icon,
                                color: tone.accent,
                              ),
                              const SizedBox(width: Sp.m),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(a.name, style: k.tileTitle),
                                    Text(
                                      t.mailAttachmentMeta(
                                        _size(context, a.size),
                                      ),
                                      style: k.meta,
                                    ),
                                  ],
                                ),
                              ),
                              _opening == a.id
                                  ? const SizedBox.square(
                                      dimension: Sz.iconSmall,
                                      child: CircularProgressIndicator(
                                        strokeWidth: Sz.spinnerStroke,
                                      ),
                                    )
                                  : Icon(
                                      Icons.open_in_new,
                                      size: Sz.iconSmall,
                                      color: k.p.muted,
                                    ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_attError case final e?) Text(e, style: k.meta),
                const SizedBox(height: Sp.l),
                SelectableText(d.body, style: k.body),
                if (d.webLink case final w?) ...[
                  const SizedBox(height: Sp.l),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => safeLaunchUrl(
                        Uri.parse(w),
                        context: context,
                        mode: LaunchMode.externalApplication,
                      ),
                      icon: const Icon(Icons.open_in_new),
                      label: Text(t.mailOpenWeb, style: k.link),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  static IconData _iconOf(MailAttachment a) {
    final c = a.contentType.toLowerCase();
    final n = a.name.toLowerCase();
    if (c.contains('pdf') || n.endsWith('.pdf')) {
      return Icons.picture_as_pdf_outlined;
    }
    if (c.startsWith('image/')) return Icons.image_outlined;
    return Icons.insert_drive_file_outlined;
  }

  static String _size(BuildContext context, int b) {
    if (b >= 1024 * 1024) {
      final f = NumberFormat(
        '0.0',
        Localizations.localeOf(context).toLanguageTag(),
      );
      return '${f.format(b / (1024 * 1024))} MB';
    }
    return '${(b / 1024).ceil().clamp(1, 1024)} KB';
  }
}

/// Warnung statt Zahlungskarte (Entwurf absender, Abnahme 09.12.26): Die
/// Mail sieht aus wie eine Zahlungsaufforderung, ihr Absender ist aber
/// nicht nachweislich der Schulmanager (paymentSenderAuthentic).
class _SenderWarning extends StatelessWidget {
  const _SenderWarning({required this.k, required this.t});
  final Kit k;
  final ForkL10n t;

  @override
  Widget build(BuildContext context) {
    final tone = k.p.cancel;
    return Container(
      padding: const EdgeInsets.all(Sp.m),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(Rad.signal),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Sp.xxs, right: Sp.s),
            child: Icon(
              Icons.gpp_maybe_outlined,
              size: Sz.iconSmall,
              color: tone.ink,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.paySenderUnverifiedTitle, style: k.boxStrong(tone)),
                const SizedBox(height: Sp.xxs),
                Text(t.paySenderUnverified, style: k.boxText(tone)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
