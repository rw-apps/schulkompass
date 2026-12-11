import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart' show AccountType;

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_graph.dart';
import '../../mail/mail_store.dart';
import '../kit.dart';
import '../settings/mail_connect_flow.dart';
import '../live/family.dart';
import '../today/today_from_lanis.dart' show shortSchoolName;

/// „Was soll die Liste zeigen?“ (Entwurf mail-auswahl-familie, Abnahme
/// 03.12.26): je Kind das Schulportal und seine Elternadressen, jede
/// Adresse aufklappbar mit ihren Ordnern zum Anhaken. Liefert die neue
/// Auswahl, null bei Schließen ohne „Anzeigen“.
///
/// Eine gemeinsame Adresse von Geschwistern steht einmal, beim ersten
/// sichtbaren Kind, beschriftet mit beiden Namen (Rückfrage 03.12.26:
/// „zeigt die Mailbox einmal an, beschriftet mit Lena + Tim“).
Future<Set<MailSource>?> showMailSourcesSheet(
  BuildContext context, {
  required List<FamilyMember> members,
  required Set<MailSource> selected,
}) => showModalBottomSheet<Set<MailSource>>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: Kit.of(context).p.bg,
  builder: (_) => _SourcesSheet(members: members, selected: selected),
);

class _SourcesSheet extends ConsumerStatefulWidget {
  const _SourcesSheet({required this.members, required this.selected});

  final List<FamilyMember> members;
  final Set<MailSource> selected;

  @override
  ConsumerState<_SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends ConsumerState<_SourcesSheet> {
  late final Set<MailSource> _chosen = {...widget.selected};
  final _open = <String>{};
  final _trees = <String, Future<List<MailFolder>>>{};

  MailGraph get _graph => mailGraphOf(ref);

  Future<List<MailFolder>> _tree(String address) =>
      _trees[address] ??= _graph.cachedFolders(address);

  Set<FolderSource> _selectedOf(String address) => {
    for (final s in _chosen)
      if (s is FolderSource && s.address == address) s,
  };

  void _toggleAll(String address, List<MailFolder>? tree) {
    final all = {
      for (final f in tree ?? const <MailFolder>[]) FolderSource(address, f.id),
    };
    if (all.isEmpty) all.add(FolderSource(address, inboxAlias));
    setState(() {
      if (_chosen.containsAll(all)) {
        _chosen.removeAll(all);
      } else {
        _chosen.addAll(all);
      }
    });
  }

  void _toggle(MailSource s, bool on) =>
      setState(() => on ? _chosen.add(s) : _chosen.remove(s));

  /// Verbinden über den gemeinsamen Ablauf (mail_connect_flow.dart);
  /// neu verbundene Adressen kommen mit ihrem Posteingang in die Auswahl.
  Future<void> _connect(FamilyMember m) async {
    final t = context.t;
    final before = {for (final a in _graph.store.accounts()) a.address};
    await runMailConnect(
      context,
      ref,
      target: mailKidOf(m, t),
      family: [for (final f in widget.members) mailKidOf(f, t)],
    );
    if (!mounted) return;
    setState(() {
      for (final a in _graph.store.accounts()) {
        if (!before.contains(a.address)) {
          _chosen.add(FolderSource(a.address, inboxAlias));
        }
      }
    });
  }

  /// Bezeichnung nach MailAccount.student (Entwurf 08.12.26); seit 9564
  /// für beide „Schul-E-Mail“ (Wunsch 11.12.26, combined_messages.dart).
  String _label(ForkL10n t, MailAccount a) =>
      a.student ? t.mailAddressStudent : t.mailAddress;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final store = _graph.store;
    final byId = {for (final m in widget.members) m.accountId: m};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.page),
              child: Text(t.mailSheetTitle, style: k.sheetTitle),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: Sp.page),
                children: [
                  for (final m in widget.members) ...[
                    _caption(k, m),
                    if (m.snapshot.offers('nachrichten.php'))
                      CheckboxListTile(
                        value: _chosen.contains(PortalSource(m.accountId)),
                        onChanged: (v) =>
                            _toggle(PortalSource(m.accountId), v == true),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          t.mailPortal,
                          style: k.planSubject(k.p.ink),
                        ),
                        subtitle: switch (_typeOf(t, m)) {
                          final s? => Text(s, style: k.planMeta(k.p.muted)),
                          null => null,
                        },
                      ),
                    for (final a in store.of(m.accountId))
                      if (_firstOwner(a) == m.accountId)
                        ..._mailbox(k, t, a, byId),
                    // Ohne Statusdienst für jedes Konto ohne Adresse
                    // (Entwurf 08.12.26); Microsoft sagt beim Anmelden,
                    // ob die Schule die App zugelassen hat.
                    if (mailPublic &&
                        store.of(m.accountId).isEmpty &&
                        mailShown(m.snapshot.session.accountTypeOrNull))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.add, color: k.p.muted),
                        title: Text(
                          isStudentAccount(m.snapshot.session.accountTypeOrNull)
                              ? t.mailConnectStudent
                              : t.mailConnect,
                          style: k.rowSubject(k.p.ink),
                        ),
                        onTap: () => _connect(m),
                      ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.page, Sp.l, Sp.page, Sp.l),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_chosen),
                child: Text(t.mailShow),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Erstes sichtbares Kind, dem die Adresse gehört.
  int? _firstOwner(MailAccount a) => widget.members
      .where((m) => a.accountIds.contains(m.accountId))
      .firstOrNull
      ?.accountId;

  static String? _typeOf(ForkL10n t, FamilyMember m) =>
      switch (m.snapshot.session.accountTypeOrNull) {
        AccountType.parent => t.parentAccount,
        AccountType.student => t.studentAccount,
        AccountType.teacher => t.teacherAccount,
        _ => null,
      };

  Widget _caption(Kit k, FamilyMember m) {
    final tone = k.kid(m.colorIndex);
    final school = shortSchoolName(m.snapshot.schoolName);
    final kid = kidLabel(m.snapshot);
    return Padding(
      padding: const EdgeInsets.only(top: Sp.l, bottom: Sp.xs),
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
          Expanded(
            child: Text(
              [
                kid,
                if (school.isNotEmpty && school != kid) school,
              ].join(' · ').toUpperCase(),
              style: k.dateCaps,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _mailbox(
    Kit k,
    ForkL10n t,
    MailAccount a,
    Map<int, FamilyMember> byId,
  ) {
    if (a.needsLogin) {
      return [
        ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: false,
          title: Text(_label(t, a), style: k.planSubject(k.p.muted)),
          subtitle: Text(t.mailExpired, style: k.planMeta(k.p.muted)),
        ),
      ];
    }
    final shared = [
      for (final id in a.accountIds)
        if (byId[id] case final m?) kidLabel(m.snapshot),
    ];
    return [
      FutureBuilder<List<MailFolder>>(
        future: _tree(a.address),
        builder: (context, snap) {
          final tree = snap.data;
          final sel = _selectedOf(a.address);
          final total = tree?.length ?? 1;
          final known = tree == null
              ? sel.where((s) => s.folderId == inboxAlias).length
              : tree
                    .where((f) => sel.contains(FolderSource(a.address, f.id)))
                    .length;
          final bool? value = known == 0
              ? false
              : known >= total
              ? true
              : null;
          final onlyInbox =
              sel.length == 1 && sel.single.folderId == inboxAlias;
          final inboxName =
              tree?.where((f) => f.isInbox).firstOrNull?.name ?? t.mailInbox;
          final sub = [
            if (snap.hasError)
              t.mailFoldersFailed
            else if (onlyInbox)
              inboxName
            else if (tree != null)
              t.mailFoldersOf(known, total),
            if (shared.length > 1) shared.join(' + '),
          ].join(' · ');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CheckboxListTile(
                value: value,
                tristate: true,
                onChanged: (_) => _toggleAll(a.address, tree),
                contentPadding: EdgeInsets.zero,
                secondary: IconButton(
                  tooltip: t.mailFolders,
                  icon: Icon(
                    _open.contains(a.address)
                        ? Icons.expand_less
                        : Icons.expand_more,
                    color: k.p.muted,
                  ),
                  onPressed: tree == null
                      ? null
                      : () => setState(() {
                          if (!_open.remove(a.address)) _open.add(a.address);
                        }),
                ),
                title: Text(_label(t, a), style: k.planSubject(k.p.ink)),
                subtitle: Text(
                  sub.isEmpty ? a.address : sub,
                  style: k.planMeta(k.p.muted),
                ),
              ),
              if (tree != null && _open.contains(a.address))
                for (final f in tree)
                  CheckboxListTile(
                    value: sel.contains(FolderSource(a.address, f.id)),
                    onChanged: (v) =>
                        _toggle(FolderSource(a.address, f.id), v == true),
                    dense: true,
                    contentPadding: EdgeInsets.only(
                      left: Sp.xl * (f.depth + 1),
                    ),
                    title: Text(
                      f.name.isEmpty ? t.mailInbox : f.name,
                      style: k.rowSubject(k.p.ink),
                    ),
                    subtitle: f.unread > 0
                        ? Text(
                            t.mailUnreadNew(f.unread),
                            style: k.planMeta(k.p.muted),
                          )
                        : null,
                  ),
            ],
          );
        },
      ),
    ];
  }
}
