import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_feed.dart';
import '../../mail/mail_graph.dart';
import '../../mail/mail_store.dart';
import '../kit.dart';
import '../live/family.dart';
import '../nav.dart';
import 'mail_detail_page.dart';
import 'mail_sources_sheet.dart';
import 'messages_page.dart';

/// Eine Portalnachricht für die gemischte Liste: Zeitpunkt (zum Sortieren),
/// Zeile und Konto.
typedef PortalRow = ({DateTime time, MessageItem item, FamilyMember member});

/// „Nachrichten“ mit Elternadressen (Entwurf mail-alle, Abnahme 03.12.26):
/// Schulportal und gewählte Mail-Ordner in einer Liste, neueste zuerst,
/// darüber der Knopf für die Auswahl (mail_sources_sheet.dart) und die
/// Suche. Ohne verbundene Adresse der sichtbaren Kinder bleibt es bei
/// [base] – für Familien ohne Elternadresse ändert sich nichts.
///
/// [base] liefert alles Übrige unverändert (Krankmeldungen, Schreiben,
/// Ziehen zum Aktualisieren des Portals); [portal] sind dieselben Zeilen
/// wie in [base], mit Zeit und Konto; [onOpenPortal] öffnet eine davon.
class MailAwareMessages extends ConsumerWidget {
  const MailAwareMessages({
    super.key,
    required this.base,
    required this.members,
    required this.portal,
    required this.onOpenPortal,
    this.showKids = false,
  });

  final MessagesPage base;
  final List<FamilyMember> members;
  final List<PortalRow> portal;
  final Future<void> Function(PortalRow row) onOpenPortal;

  /// Ansicht „Alle“: Kind in jeder Zeile.
  final bool showKids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<int>(
      valueListenable: mailRevision,
      builder: (context, _, _) {
        final store = mailGraphOf(ref).store;
        final ids = {for (final m in members) m.accountId};
        final has = store.accounts().any((a) => a.accountIds.any(ids.contains));
        if (!has) return base;
        return _CombinedMessages(
          base: base,
          members: members,
          portal: portal,
          onOpenPortal: onOpenPortal,
          showKids: showKids,
        );
      },
    );
  }
}

/// Eintrag der gemischten Liste.
sealed class _Entry {}

class _PortalEntry extends _Entry {
  _PortalEntry(this.row);
  final PortalRow row;
}

class _MailEntry extends _Entry {
  _MailEntry(this.source, this.mail);
  final FolderSource source;
  final MailSummary mail;
}

class _PortalLoader extends FeedLoader<_Entry> {
  _PortalLoader(this.rows);
  final List<PortalRow> rows;
  @override
  Future<({List<(DateTime, _Entry)> items, bool more})> next() async => (
    items: [for (final r in rows) (r.time, _PortalEntry(r) as _Entry)],
    more: false,
  );
}

/// Ein Ordner, seitenweise. Bereits geladene Seiten bleiben gemerkt
/// ([rewind]): Ändert sich nur das Portal (neue Nachricht, Liste neu
/// aufgebaut), lädt die gemischte Liste die Mails nicht erneut.
class _FolderLoader extends FeedLoader<_Entry> {
  _FolderLoader(this.graph, this.source, this.search);
  final MailGraph graph;
  final FolderSource source;
  final String? search;
  final _pages = <MailPage>[];
  var _cursor = 0;

  void rewind() => _cursor = 0;

  @override
  Future<({List<(DateTime, _Entry)> items, bool more})> next() async {
    if (_cursor >= _pages.length) {
      final last = _pages.lastOrNull;
      if (last != null && last.next == null) {
        return (items: const <(DateTime, _Entry)>[], more: false);
      }
      _pages.add(
        await graph.messages(
          source.address,
          source.folderId,
          next: last?.next,
          search: search,
        ),
      );
    }
    final p = _pages[_cursor++];
    return (
      items: [
        for (final m in p.items)
          // Ohne Zeitpunkt ganz ans Ende (wie messageTimeOf beim Portal).
          (m.received ?? DateTime(1970), _MailEntry(source, m) as _Entry),
      ],
      more: p.next != null,
    );
  }
}

class _CombinedMessages extends ConsumerStatefulWidget {
  const _CombinedMessages({
    required this.base,
    required this.members,
    required this.portal,
    required this.onOpenPortal,
    required this.showKids,
  });

  final MessagesPage base;
  final List<FamilyMember> members;
  final List<PortalRow> portal;
  final Future<void> Function(PortalRow row) onOpenPortal;
  final bool showKids;

  @override
  ConsumerState<_CombinedMessages> createState() => _CombinedMessagesState();
}

class _CombinedMessagesState extends ConsumerState<_CombinedMessages> {
  final _loaders = <String, _FolderLoader>{};
  final _names = <String, Map<String, String>>{};
  late MergedFeed<_Entry> _feed;
  late Set<MailSource> _selection;
  String? _query;
  final _search = TextEditingController();

  MailGraph get _graph => mailGraphOf(ref);
  Set<int> get _ids => {for (final m in widget.members) m.accountId};

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(_CombinedMessages old) {
    super.didUpdateWidget(old);
    // Neuer Portalstand oder andere Kinder: neu mischen (Mail-Seiten kommen
    // aus dem Speicher der Lader).
    if (!identical(old.portal, widget.portal) ||
        old.members.length != widget.members.length) {
      _rebuild();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _rebuild() {
    _selection = _graph.store.selection(_ids);
    final q = _query?.toLowerCase();
    final portalIds = {
      for (final s in _selection)
        if (s is PortalSource) s.accountId,
    };
    final rows = [
      for (final r in widget.portal)
        if (portalIds.contains(r.member.accountId))
          if (q == null ||
              r.item.subject.toLowerCase().contains(q) ||
              r.item.sender.toLowerCase().contains(q))
            r,
    ];
    final folders = [
      for (final s in _selection)
        if (s is FolderSource) s,
    ]..sort((a, b) => a.key.compareTo(b.key));
    _feed = MergedFeed<_Entry>([
      _PortalLoader(rows),
      for (final f in folders)
        (_loaders['${f.key}|${_query ?? ''}'] ??= _FolderLoader(
          _graph,
          f,
          _query,
        ))..rewind(),
    ]);
    for (final f in folders) {
      if (f.folderId != inboxAlias) unawaited(_loadNames(f.address));
    }
    unawaited(_more());
  }

  Future<void> _loadNames(String address) async {
    if (_names.containsKey(address)) return;
    try {
      final tree = await _graph.cachedFolders(address);
      if (!mounted) return;
      setState(() => _names[address] = {for (final f in tree) f.id: f.name});
    } catch (_) {
      // Ohne Namen steht nur „Elternadresse“ in der Zeile.
    }
  }

  Future<void> _more() async {
    final feed = _feed;
    final worked = await feed.loadMore();
    if (worked && mounted && identical(feed, _feed)) setState(() {});
  }

  Future<void> _refresh() async {
    _loaders.clear();
    _names.clear();
    await widget.base.onRefresh?.call();
    if (!mounted) return;
    setState(_rebuild);
  }

  Future<void> _pick() async {
    final chosen = await showMailSourcesSheet(
      context,
      members: widget.members,
      selected: _selection,
    );
    if (chosen == null || !mounted) return;
    _graph.store.setSelection(_ids, chosen);
    setState(_rebuild);
  }

  void _runSearch(String q) {
    final v = q.trim();
    setState(() {
      _query = v.isEmpty ? null : v;
      _rebuild();
    });
  }

  String _chipLabel(ForkL10n t) {
    final portals = _selection.whereType<PortalSource>().length;
    final mail = {
      for (final s in _selection.whereType<FolderSource>()) s.address,
    }.length;
    if (portals > 0 && mail > 0) return t.mailChipBoth(mail);
    if (portals > 0) return t.mailChipPortal;
    if (mail > 0) return t.mailChipMail(mail);
    return t.mailChipNone;
  }

  ({String? kids, int color}) _owners(String address) {
    final a = _graph.store.accounts().where((x) => x.address == address);
    final own = [
      for (final m in widget.members)
        if (a.any((x) => x.accountIds.contains(m.accountId))) m,
    ];
    return (
      kids: widget.showKids
          ? own.map((m) => kidLabel(m.snapshot)).join(' + ')
          : null,
      color: own.firstOrNull?.colorIndex ?? 0,
    );
  }

  String _sourceLabel(ForkL10n t, FolderSource s) {
    if (s.folderId == inboxAlias) return t.mailAddress;
    final name = _names[s.address]?[s.folderId];
    return name == null ? t.mailAddress : '${t.mailAddress} · $name';
  }

  MessageItem _item(ForkL10n t, _Entry e, DateTime now) => switch (e) {
    _PortalEntry(:final row) => MessageItem(
      id: row.item.id,
      subject: row.item.subject,
      sender: row.item.sender,
      date: row.item.date,
      unread: row.item.unread,
      kidName: row.item.kidName,
      kidColor: row.item.kidColor ?? row.member.colorIndex,
      source: t.mailPortal,
    ),
    _MailEntry(:final source, :final mail) => () {
      final o = _owners(source.address);
      return MessageItem(
        id: 'mail|${source.key}|${mail.id}',
        subject: mail.subject,
        sender: mail.sender,
        date: mailDateLabel(t, mail.received, now),
        unread: !mail.read,
        kidName: o.kids,
        kidColor: o.color,
        source: _sourceLabel(t, source),
        attachment: mail.attachments,
      );
    }(),
  };

  List<String> _notes(ForkL10n t) {
    final ids = _ids;
    final out = <String>[];
    for (final a in _graph.store.accounts()) {
      if (!a.needsLogin || !a.accountIds.any(ids.contains)) continue;
      out.add(t.mailNeedsLoginNote(a.address));
    }
    final failed = <String>{};
    for (final (l, e) in _feed.failed) {
      if (l is! _FolderLoader || e is MailNeedsLogin) continue;
      failed.add(l.source.address);
    }
    for (final a in failed) {
      out.add(t.mailSourceFailed(a));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final now = DateTime.now();
    final entries = _feed.visible;
    final items = [for (final e in entries) _item(t, e.data, now)];
    final byId = {for (final (i, e) in entries.indexed) items[i].id: e.data};
    final unread = items.where((i) => i.unread).length;
    final base = widget.base;
    return MessagesPage(
      reports: base.reports,
      onOpenReports: base.onOpenReports,
      onCompose: base.onCompose,
      onRefresh: _refresh,
      // Zählt nur die geladenen Einträge – ältere ungelesene Mails, die
      // noch nicht nachgeladen sind, fehlen in der Zahl (Grenze bewusst:
      // die Zahl je Ordner kostete eine Abfrage mehr je Quelle).
      headline: unread == 0 ? t.allRead : t.unreadShort(unread),
      loading: entries.isEmpty && (_feed.hasMore || base.loading),
      notes: _notes(t),
      toolbar: [
        Align(
          alignment: Alignment.centerLeft,
          child: _SourceChip(label: _chipLabel(t), onTap: _pick),
        ),
        _SearchField(
          controller: _search,
          onSubmit: _runSearch,
          active: _query != null,
          onClear: () {
            _search.clear();
            _runSearch('');
          },
        ),
      ],
      items: items,
      footer: _feed.hasMore && entries.isNotEmpty
          ? _LoadMore(onVisible: _more, label: t.mailLoadingMore)
          : null,
      onOpen: (item) async {
        final e = byId[item.id];
        switch (e) {
          case _PortalEntry(:final row):
            await widget.onOpenPortal(row);
          case _MailEntry(:final source, :final mail):
            final kids = _owners(source.address).kids;
            final read = await pushInTab<bool>(
              context,
              (_) => MailDetailPage(
                address: source.address,
                id: mail.id,
                unread: !mail.read,
                origin: [?kids, _sourceLabel(t, source)].join(' · '),
                color: _owners(source.address).color,
              ),
            );
            if (read == true && !mail.read && mounted) {
              final hit = _feed.visible.where(
                (x) => switch (x.data) {
                  _MailEntry(mail: final m) => identical(m, mail),
                  _ => false,
                },
              );
              if (hit.isNotEmpty) {
                setState(
                  () => _feed.replace(
                    hit.first,
                    _MailEntry(source, mail.asRead()),
                  ),
                );
              }
            }
          case null:
            break;
        }
      },
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Material(
      color: k.p.card,
      shape: StadiumBorder(side: BorderSide(color: k.p.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.m, vertical: Sp.s),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox_outlined, size: Sz.iconSmall, color: k.p.ink),
              const SizedBox(width: Sp.s),
              Flexible(
                child: Text(
                  label,
                  style: k.chipLabel(false, k.p.onStrong),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: Sp.xs),
              Icon(Icons.arrow_drop_down, size: Sz.iconSmall, color: k.p.ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onSubmit,
    required this.onClear,
    required this.active,
  });

  final TextEditingController controller;
  final void Function(String) onSubmit;
  final VoidCallback onClear;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onSubmitted: onSubmit,
      style: k.body,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: k.p.card,
        hintText: t.mailSearch,
        hintStyle: k.meta,
        prefixIcon: Icon(Icons.search, size: Sz.iconSmall, color: k.p.muted),
        suffixIcon: active
            ? IconButton(
                tooltip: t.mailSearchClear,
                icon: Icon(Icons.close, size: Sz.iconSmall, color: k.p.muted),
                onPressed: onClear,
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Rad.pill),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// Fußzeile, die beim Erscheinen (Liste ans Ende gescrollt) nachlädt.
class _LoadMore extends StatefulWidget {
  const _LoadMore({required this.onVisible, required this.label});

  final Future<void> Function() onVisible;
  final String label;

  @override
  State<_LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<_LoadMore> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onVisible());
  }

  @override
  void didUpdateWidget(_LoadMore old) {
    super.didUpdateWidget(old);
    // Nach einer geladenen Seite steht die Fußzeile womöglich noch im
    // Bild (kurze Seite): dann gleich die nächste.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisible();
    });
  }

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(widget.label, style: Kit.of(context).meta));
}
