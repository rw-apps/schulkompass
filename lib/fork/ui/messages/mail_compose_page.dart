import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart' show lookupMimeType;

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_graph.dart';
import '../../mail/ms_mail.dart' show describeMsError;
import '../../mail/reply_recipients.dart';
import '../kit.dart';
import 'mail_recipients_sheet.dart';
import '../nav.dart' show KeepOnLaunch;

/// Absender einer Mail: Elternadresse mit Herkunftszeile und Farbe des
/// Kindes („Lena · Elternadresse“).
class MailFrom {
  const MailFrom({
    required this.address,
    required this.origin,
    required this.color,
  });
  final String address;
  final String origin;
  final int color;
}

/// Antworten, Allen antworten und neue E-Mail (Stufe 2, Entwürfe
/// antwort-viele/empfaenger-hinzufuegen, Abnahme 03.12.26):
/// - „An“ und „Kopie“ je als eine Zeile mit den ersten Namen und „n von m
///   gewählt“; ein Tipp öffnet die Auswahl (mail_recipients_sheet.dart).
///   Ursache: Bei Rundmails an rund 30 Eltern wären Chips zu lang.
/// - „Senden“ fest unten, darunter an wen; ab [manyRecipients] Empfängern
///   fragt die App einmal nach.
/// - Text als reiner Text; Anhänge zusammen bis [maxOutgoingBytes].
/// Gibt `true` zurück, wenn gesendet wurde.
class MailComposePage extends ConsumerStatefulWidget {
  const MailComposePage.reply({
    super.key,
    required MailFrom this.replyFrom,
    required MailDetail this.original,
    required this.all,
  }) : fromChoices = const [];

  const MailComposePage.newMail({super.key, required this.fromChoices})
    : replyFrom = null,
      original = null,
      all = false;

  final MailFrom? replyFrom;
  final MailDetail? original;
  final bool all;

  /// Neue Mail: wählbare Absender (Elternadressen der sichtbaren Kinder).
  final List<MailFrom> fromChoices;

  bool get isReply => original != null;

  @override
  ConsumerState<MailComposePage> createState() => _MailComposePageState();
}

class _MailComposePageState extends ConsumerState<MailComposePage>
    with KeepOnLaunch {
  /// Angefangene Mail oder laufendes Senden: nicht durch einen Tipp im
  /// Widget verwerfen (nav.dart, closeForLaunch).
  @override
  bool get keepOnLaunch => _sending || _dirty;

  late MailFrom _from = widget.replyFrom ?? widget.fromChoices.first;
  late List<RecipientChoice> _to;
  late List<RecipientChoice> _cc;
  final _subject = TextEditingController();
  final _text = TextEditingController();
  final _files = <OutgoingAttachment>[];
  bool _sending = false;
  bool _asking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final o = widget.original;
    if (o != null) {
      final r = replyRecipients(o, _from.address, all: widget.all);
      _to = r.to;
      _cc = r.cc;
    } else {
      _to = [];
      _cc = [];
    }
  }

  @override
  void dispose() {
    _subject.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _text.text.trim().isNotEmpty ||
      _files.isNotEmpty ||
      (!widget.isReply &&
          (_subject.text.trim().isNotEmpty ||
              _to.isNotEmpty ||
              _cc.isNotEmpty));

  /// Ohne Text und Anhang nicht senden – ein versehentlicher Tipp schickte
  /// sonst eine leere Antwort (Prüfbefund 03.12.26).
  bool get _canSend => !_sending && (!_textEmpty || _files.isNotEmpty);
  bool _textEmpty = true;

  List<MailRecipient> _chosen(List<RecipientChoice> l) => [
    for (final c in l)
      if (c.selected) c.recipient,
  ];

  Future<void> _pick({required bool cc, bool adding = false}) async {
    final t = context.t;
    final r = await showMailRecipientsSheet(
      context,
      title: cc ? t.mailRecipientsTitleCc : t.mailRecipientsTitleTo,
      address: _from.address,
      choices: cc ? _cc : _to,
      startAdding: adding,
    );
    if (r == null || !mounted) return;
    setState(() => cc ? _cc = r : _to = r);
  }

  Future<void> _pickFrom() async {
    final k = Kit.of(context);
    final chosen = await showModalBottomSheet<MailFrom>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: k.p.bg,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in widget.fromChoices)
              ListTile(
                leading: _Dot(color: k.kid(f.color).accent),
                title: Text(f.address, style: k.planSubject(k.p.ink)),
                subtitle: Text(f.origin, style: k.planMeta(k.p.muted)),
                onTap: () => Navigator.of(sheet).pop(f),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _from = chosen);
  }

  Future<void> _attach() async {
    final t = context.t;
    setState(() => _error = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      var total = _files.fold<int>(0, (n, f) => n + f.bytes.length);
      for (final f in files) {
        // Größe vor dem Lesen prüfen: Ein Handyvideo von 200 MB ganz in
        // den Speicher zu laden, nur um es abzulehnen, kann die App
        // beenden (Prüfbefund 03.12.26).
        final size = f.lengthSync() ?? await f.length();
        if (total + size > maxOutgoingBytes) {
          if (mounted) setState(() => _error = t.mailAttachTooBig);
          _dropPickerCopy(f.path);
          break;
        }
        final bytes = await f.readAsBytes();
        _dropPickerCopy(f.path);
        total += bytes.length;
        if (!mounted) return;
        setState(
          () => _files.add(
            OutgoingAttachment(
              f.name,
              lookupMimeType(f.name) ?? 'application/octet-stream',
              bytes,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = t.mailAttachmentFailed);
    }
  }

  /// Kopie, die der Dateiauswahl-Dienst unter Android im Zwischenspeicher
  /// der App ablegt (…/cache/file_picker/…), gleich wieder löschen – sonst
  /// blieben etwa ärztliche Atteste dort liegen (Prüfbefund 03.12.26). Nur
  /// diese eine Datei, nicht clearTemporaryFiles: das räumte auch die
  /// Auswahl anderer Seiten (lib/utils/file_picker.dart). Grenzen: Liefert
  /// die Auswahl den Originalpfad (iOS, manche Dateimanager), bleibt die
  /// Datei unberührt; schlägt das Lesen fehl, bleibt die Kopie; der leere
  /// Zeitstempel-Ordner bleibt (räumt das System mit dem Zwischenspeicher).
  static void _dropPickerCopy(String? path) {
    if (path == null || !path.contains('/cache/file_picker/')) return;
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  Future<void> _send() async {
    // Doppelter Tipp, auch während der Rückfrage unten.
    if (_sending || _asking) return;
    final t = context.t;
    final to = _chosen(_to);
    // Steht jemand unter „An“ und „Cc“, nur unter „An“.
    final cc = _ccWithoutTo();
    final n = to.length + cc.length;
    // Mindestens einer unter „An“: Ein leeres „An“ beim Antworten könnte
    // Graph als „nicht angegeben“ lesen und doch den Absender einsetzen
    // (Prüfbefund 03.12.26, nicht belegt – lieber ausschließen).
    if (to.isEmpty) {
      setState(() => _error = t.mailNeedRecipient);
      return;
    }
    if (n >= manyRecipients) {
      final k = Kit.of(context);
      _asking = true;
      final bool? ok;
      try {
        ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t.mailConfirmMany(n), style: k.sheetTitle),
            content: Text(t.mailConfirmManyText, style: k.body),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(t.cancel, style: k.link),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(t.mailSend, style: k.link),
              ),
            ],
          ),
        );
      } finally {
        _asking = false;
      }
      if (ok != true || !mounted) return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final g = mailGraphOf(ref);
      final o = widget.original;
      if (o != null) {
        await g.reply(
          _from.address,
          o.id,
          to: to,
          cc: cc,
          text: _text.text,
          attachments: _files,
        );
      } else {
        await g.sendNew(
          _from.address,
          to: to,
          cc: cc,
          subject: _subject.text.trim(),
          text: _text.text,
          attachments: _files,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = switch (e) {
            MailNeedsLogin() => t.mailNeedsLoginNote(e.address),
            MailSendUnclear() => t.mailSendUnclear,
            _ => '${t.mailSendFailed} ${describeMsError(e)}',
          },
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _close() async {
    if (!_dirty) {
      Navigator.of(context).pop(false);
      return;
    }
    final k = Kit.of(context);
    final t = context.t;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.mailDiscardQuestion, style: k.sheetTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t.mailKeepEditing, style: k.link),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t.mailDiscard, style: k.link),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop(false);
  }

  /// Tatsächliche Empfänger wie beim Senden: „Cc“ ohne die schon unter
  /// „An“ stehenden.
  List<MailRecipient> _ccWithoutTo() {
    final toKeys = {for (final r in _chosen(_to)) r.key};
    return [
      for (final r in _chosen(_cc))
        if (!toKeys.contains(r.key)) r,
    ];
  }

  String _sendLine(ForkL10n t) {
    final all = [..._chosen(_to), ..._ccWithoutTo()];
    if (all.isEmpty) return t.mailNoRecipients;
    if (all.length <= 2) {
      return t.mailSendTo(all.map((r) => r.label).join(t.mailAnd));
    }
    return t.mailSendToCount(all.length);
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final tone = k.kid(_from.color);
    final o = widget.original;
    final title = o == null
        ? t.mailNew
        : widget.all
        ? t.mailReplyAll
        : t.mailReply;
    InputDecoration field(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: k.meta,
      filled: true,
      fillColor: k.p.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Rad.row),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.all(Sp.m),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_sending) _close();
      },
      child: Scaffold(
        backgroundColor: k.p.bg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Sp.page,
                    Sp.m,
                    Sp.page,
                    Sp.l,
                  ),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: _sending ? null : _close,
                          icon: Icon(Icons.close, color: k.p.ink),
                          tooltip: t.cancel,
                        ),
                        const SizedBox(width: Sp.xs),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(title, style: k.pageTitle),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Sp.s),
                    if (widget.fromChoices.length > 1)
                      _SummaryRow(
                        label: t.mailFromLabel,
                        text: _from.address,
                        sub: _from.origin,
                        lead: _Dot(color: tone.accent),
                        onTap: _sending ? null : _pickFrom,
                      )
                    else
                      Row(
                        children: [
                          _Dot(color: tone.accent),
                          const SizedBox(width: Sp.xs + Sp.xxs),
                          Expanded(
                            child: Text(
                              _from.origin,
                              style: k.tileKid(tone.accent),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: Sp.m),
                    _recipientRow(k, t, cc: false),
                    if (widget.original case final o?)
                      if (replyElsewhere(o, _chosen(_to), own: _from.address)
                          case final from?) ...[
                        const SizedBox(height: Sp.s),
                        _ReplyWarning(
                          title: t.replyElsewhereTitle,
                          text: t.replyElsewhere(from),
                        ),
                      ],
                    if (_cc.isNotEmpty) ...[
                      const SizedBox(height: Sp.s),
                      _recipientRow(k, t, cc: true),
                    ] else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _sending
                              ? null
                              : () => _pick(cc: true, adding: true),
                          icon: Icon(Icons.add, color: k.p.ink),
                          label: Text(t.mailAddCc, style: k.link),
                        ),
                      ),
                    const SizedBox(height: Sp.m),
                    if (o != null)
                      Text(replySubject(o.subject), style: k.tileTitle)
                    else ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          left: Sp.xs,
                          bottom: Sp.xs,
                        ),
                        child: Text(t.mailSubjectLabel, style: k.meta),
                      ),
                      TextField(
                        controller: _subject,
                        style: k.body,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: field(t.mailSubjectLabel),
                      ),
                    ],
                    const SizedBox(height: Sp.s),
                    TextField(
                      controller: _text,
                      minLines: 8,
                      maxLines: 20,
                      style: k.body,
                      textCapitalization: TextCapitalization.sentences,
                      // Nur neu aufbauen, wenn „leer“ wechselt (Senden an/aus).
                      onChanged: (v) {
                        final empty = v.trim().isEmpty;
                        if (empty != _textEmpty) {
                          setState(() => _textEmpty = empty);
                        }
                      },
                      decoration: field(
                        o != null ? t.mailReplyHint : t.mailBodyHint,
                      ),
                    ),
                    for (final (i, f) in _files.indexed)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.attach_file, color: k.p.muted),
                        title: Text(f.name, style: k.rowSubject(k.p.ink)),
                        trailing: IconButton(
                          tooltip: t.mailRemove,
                          icon: Icon(Icons.close, color: k.p.muted),
                          onPressed: _sending
                              ? null
                              : () => setState(() {
                                  _files.removeAt(i);
                                  _error = null;
                                }),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _sending ? null : _attach,
                        icon: Icon(Icons.attach_file, color: k.p.ink),
                        label: Text(t.mailAttach, style: k.link),
                      ),
                    ),
                    if (o != null)
                      Padding(
                        padding: const EdgeInsets.only(left: Sp.xs),
                        child: Text(t.mailQuoted, style: k.meta),
                      ),
                  ],
                ),
              ),
              // „Senden“ fest unten, auch über der Tastatur (Scaffold
              // schiebt den Inhalt hoch).
              Container(
                padding: const EdgeInsets.fromLTRB(
                  Sp.page,
                  Sp.m,
                  Sp.page,
                  Sp.m,
                ),
                decoration: BoxDecoration(
                  color: k.p.bg,
                  border: Border(top: BorderSide(color: k.p.line)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Fehler hier im festen Balken: unten in der Liste sah man
                    // sie bei offener Tastatur nicht (Prüfbefund 03.12.26).
                    if (_error case final e?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Sp.s),
                        child: SelectableText(
                          e,
                          style: k.planMeta(k.p.change.ink),
                        ),
                      ),
                    Semantics(
                      button: true,
                      enabled: _canSend,
                      child: Opacity(
                        opacity: _canSend || _sending ? 1 : 0.4,
                        child: Material(
                          color: k.p.strong,
                          borderRadius: BorderRadius.circular(Rad.button),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(Rad.button),
                            onTap: _canSend ? _send : null,
                            child: SizedBox(
                              height: Sz.button,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_sending)
                                    SizedBox.square(
                                      dimension: Sz.icon,
                                      child: CircularProgressIndicator(
                                        strokeWidth: Sz.spinnerStroke,
                                        color: k.p.onStrong,
                                      ),
                                    )
                                  else
                                    Icon(Icons.send, color: k.p.onStrong),
                                  const SizedBox(width: Sp.s),
                                  Text(
                                    t.mailSend,
                                    style: k.button(k.p.onStrong),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Sp.xs),
                    Text(
                      _sendLine(t),
                      style: k.meta,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recipientRow(Kit k, ForkL10n t, {required bool cc}) {
    final l = cc ? _cc : _to;
    final chosen = _chosen(l);
    return _SummaryRow(
      label: cc ? t.mailCcLabel : t.mailToLabel,
      text: chosen.isEmpty
          ? t.mailAddRecipientPlaceholder
          : chosen.map((r) => r.label).join(', '),
      // Eine einzige Person: ihre Adresse statt „1 von 1“ (Absenderprüfung
      // 09.12.26 – den Namen kann jeder frei setzen).
      sub: l.isEmpty
          ? null
          : chosen.length == 1 && l.length == 1
          ? chosen.single.address
          : t.mailRecipientsSummary(chosen.length, l.length),
      muted: chosen.isEmpty,
      onTap: _sending ? null : () => _pick(cc: cc, adding: l.isEmpty),
    );
  }
}

/// Zeile „An“/„Cc“/„Von“: Beschriftung, erste Namen, Zahl, Pfeil.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.text,
    this.sub,
    this.lead,
    this.muted = false,
    this.onTap,
  });

  final String label;
  final String text;
  final String? sub;
  final Widget? lead;
  final bool muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Material(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.row),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rad.row),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Sp.m),
            child: Row(
              children: [
                // Mindestbreite statt fester Breite: „Kimden“ (tr) bräche
                // sonst um (Prüfbefund 03.12.26).
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: Sz.avatar),
                  child: Padding(
                    padding: const EdgeInsets.only(right: Sp.s),
                    child: Text(label, style: k.meta),
                  ),
                ),
                if (lead != null) ...[lead!, const SizedBox(width: Sp.s)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        style: muted ? k.meta : k.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (sub != null) Text(sub!, style: k.meta),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: k.p.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: Sz.dot,
    height: Sz.dot,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Hinweis „Andere Antwortadresse“ (replyElsewhere, Entwurf haertung,
/// Abnahme 09.12.26).
class _ReplyWarning extends StatelessWidget {
  const _ReplyWarning({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final tone = k.p.change;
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
              Icons.alternate_email,
              size: Sz.iconSmall,
              color: tone.ink,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: k.boxStrong(tone)),
                const SizedBox(height: Sp.xxs),
                Text(text, style: k.boxText(tone)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
