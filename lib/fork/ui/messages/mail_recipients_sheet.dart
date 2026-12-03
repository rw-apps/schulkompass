import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_graph.dart';
import '../../mail/reply_recipients.dart';
import '../kit.dart';

/// Empfänger „An“ bzw. „Kopie“ wählen (Entwurf empfaenger-hinzufuegen,
/// Abnahme 03.12.26): oben „Neuen Empfänger hinzufügen“, darunter Suche in
/// der Liste, „Alle auswählen“ (dreistufig) und die Empfänger zum An- und
/// Abhaken; vermutete Verteiler gelb. Liefert die neue Liste, null bei
/// Schließen ohne „Fertig“.
///
/// Vorschläge beim Eintippen einer neuen Adresse kommen aus früheren Mails
/// des Postfachs [address] (MailGraph.suggest), erst ab zwei Zeichen und
/// mit kurzer Pause, damit nicht jeder Buchstabe eine Abfrage auslöst.
Future<List<RecipientChoice>?> showMailRecipientsSheet(
  BuildContext context, {
  required String title,
  required String address,
  required List<RecipientChoice> choices,
  bool startAdding = false,
}) => showModalBottomSheet<List<RecipientChoice>>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: Kit.of(context).p.bg,
  builder: (_) => _RecipientsSheet(
    title: title,
    address: address,
    choices: choices,
    startAdding: startAdding,
  ),
);

class _RecipientsSheet extends ConsumerStatefulWidget {
  const _RecipientsSheet({
    required this.title,
    required this.address,
    required this.choices,
    required this.startAdding,
  });

  final String title;
  final String address;
  final List<RecipientChoice> choices;
  final bool startAdding;

  @override
  ConsumerState<_RecipientsSheet> createState() => _RecipientsSheetState();
}

class _RecipientsSheetState extends ConsumerState<_RecipientsSheet> {
  late final List<RecipientChoice> _list = [...widget.choices];
  late bool _adding = widget.startAdding;
  final _add = TextEditingController();
  final _filter = TextEditingController();
  String? _addError;
  List<MailRecipient> _suggestions = const [];
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _add.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _typed(String v) {
    setState(() => _addError = null);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final r = await mailGraphOf(ref).suggest(widget.address, v);
        if (!mounted || _add.text != v) return;
        final have = {for (final c in _list) c.recipient.key};
        setState(
          () => _suggestions = [
            for (final s in r)
              if (!have.contains(s.key)) s,
          ].take(5).toList(),
        );
      } catch (_) {
        // Ohne Vorschläge geht es auch; alte nicht stehen lassen.
        if (mounted) setState(() => _suggestions = const []);
      }
    });
  }

  void _addRecipient(MailRecipient r) {
    setState(() {
      final i = _list.indexWhere((c) => c.recipient.key == r.key);
      if (i >= 0) {
        _list[i] = _list[i].withSelected(true);
      } else {
        _list.insert(0, RecipientChoice(r));
      }
      _add.clear();
      _suggestions = const [];
      _adding = false;
    });
  }

  /// „Fertig“: eine noch eingetippte Adresse übernehmen statt still zu
  /// verwerfen (Prüfbefund 03.12.26); ungültig → Hinweis, Blatt bleibt.
  void _done(ForkL10n t) {
    final v = _add.text.trim();
    if (_adding && v.isNotEmpty) {
      if (!plausibleAddress(v)) {
        setState(() => _addError = t.mailInvalidAddress);
        return;
      }
      _addRecipient(MailRecipient('', v));
    }
    Navigator.of(context).pop(_list);
  }

  void _addTyped(ForkL10n t) {
    final v = _add.text.trim();
    if (!plausibleAddress(v)) {
      setState(() => _addError = t.mailInvalidAddress);
      return;
    }
    _addRecipient(MailRecipient('', v));
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final q = _filter.text.trim().toLowerCase();
    final shown = [
      for (final (i, c) in _list.indexed)
        if (q.isEmpty ||
            c.recipient.label.toLowerCase().contains(q) ||
            c.recipient.key.contains(q))
          (i, c),
    ];
    final selected = _list.where((c) => c.selected).length;
    // Zustand aus den sichtbaren Treffern – das Antippen wirkt auf sie
    // (Nachprüfung 03.12.26: sonst tat der Tipp bei Suche manchmal nichts).
    final shownSelected = shown.where((e) => e.$2.selected).length;
    final bool? all = shownSelected == 0
        ? false
        : shownSelected == shown.length
        ? true
        : null;
    final listHint = _list.any((c) => c.likelyList && !c.selected);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                child: Text(widget.title, style: k.sheetTitle),
              ),
              const SizedBox(height: Sp.m),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                child: _adding ? _addField(k, t) : _addRow(k, t),
              ),
              if (_list.isNotEmpty) ...[
                const SizedBox(height: Sp.m),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                  child: TextField(
                    controller: _filter,
                    onChanged: (_) => setState(() {}),
                    style: k.body,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: k.p.card,
                      hintText: t.mailSearchList,
                      hintStyle: k.meta,
                      prefixIcon: Icon(
                        Icons.search,
                        size: Sz.iconSmall,
                        color: k.p.muted,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Rad.pill),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                  child: CheckboxListTile(
                    value: all,
                    tristate: true,
                    // Bei aktiver Suche nur die Treffer (Prüfbefund 03.12.26).
                    onChanged: (_) => setState(() {
                      final on = all != true;
                      for (final (i, _) in shown) {
                        _list[i] = _list[i].withSelected(on);
                      }
                    }),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.mailSelectAll, style: k.planSubject(k.p.ink)),
                    subtitle: Text(
                      t.mailRecipientsSummary(selected, _list.length),
                      style: k.planMeta(k.p.muted),
                    ),
                  ),
                ),
                Divider(color: k.p.line, height: 1),
              ],
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                  children: [
                    if (listHint)
                      Padding(
                        padding: const EdgeInsets.only(top: Sp.s),
                        child: Text(t.mailListHint, style: k.meta),
                      ),
                    for (final (i, c) in shown)
                      CheckboxListTile(
                        value: c.selected,
                        onChanged: (v) => setState(
                          () => _list[i] = c.withSelected(v == true),
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          c.recipient.label,
                          style: k.rowSubject(k.p.ink),
                        ),
                        subtitle: Text(
                          c.likelyList
                              ? '${c.recipient.address} · ${t.mailLikelyList}'
                              : c.recipient.address,
                          style: k.planMeta(
                            c.likelyList ? k.p.change.ink : k.p.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Sp.page,
                  Sp.m,
                  Sp.page,
                  Sp.l,
                ),
                child: FilledButton(
                  onPressed: () => _done(t),
                  child: Text(t.mailDone),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _addRow(Kit k, ForkL10n t) => Material(
    color: k.p.card,
    borderRadius: BorderRadius.circular(Rad.row),
    child: ListTile(
      leading: Icon(Icons.person_add_alt, color: k.p.ink),
      title: Text(t.mailAddRecipient, style: k.planSubject(k.p.ink)),
      subtitle: Text(t.mailAddRecipientDetail, style: k.planMeta(k.p.muted)),
      onTap: () => setState(() => _adding = true),
    ),
  );

  /// Beschriftung über dem Feld statt schwebend (Rückmeldung 03.12.26:
  /// „halb im Kasten und halb darüber“).
  Widget _addField(Kit k, ForkL10n t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: Sp.xs, bottom: Sp.xs),
        child: Text(t.mailAddRecipient, style: k.meta),
      ),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _add,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              onChanged: _typed,
              onSubmitted: (_) => _addTyped(t),
              style: k.body,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: k.p.card,
                hintText: t.mailAddressHint,
                hintStyle: k.meta,
                contentPadding: const EdgeInsets.all(Sp.m),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Rad.row),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: Sp.s),
          FilledButton(onPressed: () => _addTyped(t), child: Text(t.mailAdd)),
        ],
      ),
      if (_addError case final e?)
        Padding(
          padding: const EdgeInsets.only(left: Sp.xs, top: Sp.xs),
          child: Text(e, style: k.planMeta(k.p.change.ink)),
        ),
      for (final s in _suggestions)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.history, color: k.p.muted),
          title: Text(s.label, style: k.rowSubject(k.p.ink)),
          subtitle: Text(s.address, style: k.planMeta(k.p.muted)),
          onTap: () => _addRecipient(s),
        ),
    ],
  );
}
