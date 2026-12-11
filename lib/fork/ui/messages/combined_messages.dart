import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/mail_feed.dart';
import '../../mail/payment_request.dart';
import '../../mail/mail_graph.dart';
import '../../mail/mail_notify.dart' show verifyPaymentSenders;
import '../../mail/mail_store.dart';
import '../kit.dart';
import '../live/family.dart';
import '../nav.dart';
import 'mail_compose_page.dart';
import 'mail_detail_page.dart';
import 'mail_sources_sheet.dart';
import 'messages_page.dart';
import 'payment_card.dart';
import 'payments_route.dart';
import 'messages_request.dart';

/// Eine Portalnachricht für die gemischte Liste: Zeitpunkt (zum Sortieren),
/// Zeile und Konto.
typedef PortalRow = ({DateTime time, MessageItem item, FamilyMember member});

/// „Nachrichten“ mit Elternadressen (Entwurf mail-alle, Abnahme 03.12.26):
/// Schulportal und gewählte Mail-Ordner in einer Liste, neueste zuerst,
/// darüber der Knopf für die Auswahl (mail_sources_sheet.dart) und die
/// Suche. Ohne verbundene Adresse der sichtbaren Kinder bleibt es bei
/// [base] – für Familien ohne Elternadresse ändert sich nichts.
///
/// [page] ist die Portalseite als Vorlage: Krankmeldungen, Schreiben,
/// Hinweise und Ziehen zum Aktualisieren des Portals übernimmt die
/// gemischte Liste unverändert. [base] ist, was ohne Elternadresse
/// erscheint – meist [page] selbst, ohne Portal-Postfach oder bei
/// Portalfehler die bisherige Meldung. Ursache (Prüfbefund 03.12.26): Ein
/// Schülerkonto ohne Nachrichtenmodul sah seine Elternadresse sonst nie.
class MailAwareMessages extends ConsumerWidget {
  const MailAwareMessages({
    super.key,
    required this.page,
    required this.members,
    required this.portal,
    required this.onOpenPortal,
    Widget? base,
    this.showKids = false,
  }) : base = base ?? page;

  final Widget base;
  final MessagesPage page;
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
          page: page,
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

/// Platzhalter-Quelle des Portals: Seine Einträge setzt der State direkt
/// (MergedFeed.setItems), sobald sich das Portal ändert.
class _PortalLoader extends FeedLoader<_Entry> {
  _PortalLoader(this.rows);
  final List<(DateTime, _Entry)> rows;
  @override
  Future<({List<(DateTime, _Entry)> items, bool more})> next() async =>
      (items: rows, more: false);
}

/// Ein Ordner, seitenweise; gehört genau einem Feed (mail_feed.dart).
class _FolderLoader extends FeedLoader<_Entry> {
  _FolderLoader(this.graph, this.source, this.search);
  final MailGraph graph;
  final FolderSource source;
  final String? search;
  String? _next;
  bool _started = false;

  /// Obergrenze je Seite: Ein hängendes Postfach soll „wird noch geladen“
  /// (bzw. bei leerem Portal „Wird geladen …“) nicht endlos stehen lassen.
  /// Danach gilt die Quelle als nicht erreichbar, Ziehen zum Aktualisieren
  /// versucht es neu (Prüfbefund 03.12.26).
  static const pageTimeout = Duration(seconds: 12);

  /// Erkannte Zahlungen der Seite für die Übersicht merken
  /// (PaymentRegister) – nicht aus Papierkorb, Gesendet, Entwürfe: Der
  /// Hintergrund nimmt sie dort heraus, sonst schaukelte der Eintrag hin
  /// und her (Gesamtprüfung 04.12.26). Ohne Warten auf die Seite, damit die
  /// Ordnerabfrage [pageTimeout] nicht verlängert (Nachprüfung 04.12.26).
  /// Posteingang ohne Zusatzabfrage; kommt die Ordnerabfrage nicht binnen
  /// [pageTimeout], wird nichts eingetragen (der Hintergrund holt es nach).
  Future<void> _register(List<MailSummary> items) async {
    // Nur aus zugelassener Absender-Domain (paymentSenderAllowed); echt
    // erst nach verifyPaymentSenders unten.
    final found = [
      for (final m in items)
        if (paymentSenderAllowed(m.fromAddress))
          if (parsePaymentPreview(m.subject, m.preview) case final pay?)
            (m, pay),
    ];
    // Eingangsbestätigungen ebenso (payment_request.dart PaymentReceipts).
    final receipts = [
      for (final m in items)
        if (paymentSenderAllowed(m.fromAddress))
          if (parsePaymentReceipt(m.subject, m.preview) case final c?) (m, c),
    ];
    if (found.isEmpty && receipts.isEmpty) return;
    if (source.folderId != inboxAlias) {
      final skip = await graph
          .skipFolderIds(source.address)
          .timeout(pageTimeout, onTimeout: () => const {'*'});
      if (skip.contains('*') || skip.contains(source.folderId)) return;
      // Bestätigungen nur bei vollständiger Ordnerliste (weitergeleitete
      // Kopie in „Gesendet“ zählte sonst doppelt).
      if (skip.length < 3) receipts.clear();
    }
    final reg = PaymentRegister(graph.store.settings);
    for (final (m, pay) in found) {
      reg.put(
        source.address,
        m.id,
        linked: graph.store.takesPayments(source.address),
        items: pay.items,
        cents: pay.totalCents,
        due: pay.due,
        received: m.received,
        subject: m.subject,
        messageId: m.messageId,
        trusted: null,
      );
    }
    final store = PaymentReceipts(graph.store.settings);
    for (final (m, c) in receipts) {
      store.put(
        source.address,
        m.id,
        linked: graph.store.takesPayments(source.address),
        cents: c,
        received: m.received,
        messageId: m.messageId,
        trusted: null,
      );
    }
    await verifyPaymentSenders(graph.store, graph, source.address);
  }

  @override
  Future<({List<(DateTime, _Entry)> items, bool more})> next() async {
    if (_started && _next == null) {
      return (items: const <(DateTime, _Entry)>[], more: false);
    }
    final p = await graph
        .messages(source.address, source.folderId, next: _next, search: search)
        .timeout(pageTimeout);
    _started = true;
    _next = p.next;
    unawaited(_register(p.items));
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
    required this.page,
    required this.members,
    required this.portal,
    required this.onOpenPortal,
    required this.showKids,
  });

  final MessagesPage page;
  final List<FamilyMember> members;
  final List<PortalRow> portal;
  final Future<void> Function(PortalRow row) onOpenPortal;
  final bool showKids;

  @override
  ConsumerState<_CombinedMessages> createState() => _CombinedMessagesState();
}

class _CombinedMessagesState extends ConsumerState<_CombinedMessages> {
  final _names = <String, Map<String, String>>{};

  /// In dieser Sitzung geöffnete (als gelesen markierte) Mails. Ursache
  /// (Prüfbefund 03.12.26): Der Punkt kam beim nächsten Neuaufbau zurück,
  /// solange nur der Feed-Eintrag ersetzt war.
  final _readIds = <String>{};
  late MergedFeed<_Entry> _feed;

  /// Feed eines laufenden Aktualisierens, bis er die Liste ablöst.
  MergedFeed<_Entry>? _refreshing;
  late _PortalLoader _portalLoader;
  late Set<MailSource> _selection;
  String? _query;
  bool _firstDone = false;
  ScrollMetrics? _metrics;
  final _search = TextEditingController();

  MailGraph get _graph => mailGraphOf(ref);
  PaymentMarks get _marks => PaymentMarks(_graph.store.settings);

  /// „Als bezahlt markiert“ in der geöffneten Mail: Zeile sofort anpassen.
  void _onPayment() {
    if (mounted) setState(() {});
  }

  Set<int> get _ids => {for (final m in widget.members) m.accountId};

  /// Konten mit Postfach im Portal; nur deren Schulportal zählt als Quelle
  /// (sonst nannte der Knopf ein Schulportal, das nichts liefern kann).
  Set<int> get _portalIds => {
    for (final m in widget.members)
      if (m.snapshot.offers('nachrichten.php')) m.accountId,
  };

  @override
  void initState() {
    super.initState();
    paymentRevision.addListener(_onPayment);
    messagesRequest.addListener(_takeRequest);
    _rebuild();
    // Auftrag schon vor dem Aufbau gesetzt (Reiter neu).
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeRequest());
  }

  /// Tipp auf die Sammelmeldung (messages_request.dart).
  void _takeRequest() {
    if (!mounted || !messagesRequest.value) return;
    messagesRequest.value = false;
    final searching = _query != null;
    _search.clear();
    // Neu laden nur, wenn ein Suchbegriff wegfällt – sonst lüde jeder Tipp
    // alle Quellen erneut (Nachprüfung 08.12.26).
    if (searching) {
      setState(() {
        _query = null;
        _rebuild();
      });
    }
  }

  @override
  void didUpdateWidget(_CombinedMessages old) {
    super.didUpdateWidget(old);
    // Andere Kinder, andere Auswahl oder Adresse verbunden/getrennt/neu
    // angemeldet (mailRevision baut über MailAwareMessages neu auf; auch
    // ein Portal-Postfach, das erst nach dem ersten Aufbau bekannt wird):
    // neuer Feed. Ursache (Nachprüfung 03.12.26): Sonst erschienen neue
    // Adressen erst nach dem Aktualisieren, getrennte blieben sichtbar.
    if (_sourcesKey() != _key) {
      _rebuild();
      return;
    }
    // Nur neuer Portalstand: dessen Einträge ersetzen – kein neuer Feed,
    // keine neuen Mail-Abfragen, die Liste springt nicht (Prüfbefund
    // 03.12.26: vorher bei jedem Neuaufbau des Elternteils).
    _feed.setItems(_portalLoader, _portalRows());
  }

  /// Woraus der Feed besteht: sichtbare Konten, Quellen und Adressen mit
  /// abgelaufener Anmeldung.
  String _key = '';

  Set<MailSource> _currentSelection() {
    final portalIds = _portalIds;
    return {
      for (final s in _graph.store.selection(_ids))
        if (s is! PortalSource || portalIds.contains(s.accountId)) s,
    };
  }

  String _sourcesKey() => [
    ...(_ids.toList()..sort()).map((i) => 'k$i'),
    ...(_currentSelection().map((s) => s.key).toList()..sort()),
    for (final a in _graph.store.accounts())
      if (a.needsLogin) 'x${a.address}',
  ].join(',');

  @override
  void dispose() {
    paymentRevision.removeListener(_onPayment);
    messagesRequest.removeListener(_takeRequest);
    _search.dispose();
    super.dispose();
  }

  List<(DateTime, _Entry)> _portalRows([Set<int>? only]) {
    final q = _query?.toLowerCase();
    final chosen =
        only ??
        {
          for (final s in _selection)
            if (s is PortalSource) s.accountId,
        };
    return [
      for (final r in widget.portal)
        if (chosen.contains(r.member.accountId))
          if (q == null ||
              r.item.subject.toLowerCase().contains(q) ||
              r.item.sender.toLowerCase().contains(q))
            (r.time, _PortalEntry(r) as _Entry),
    ];
  }

  /// Neuer Feed mit neuen Ladern: bei Auswahl, Suche, anderen Kindern oder
  /// Ziehen zum Aktualisieren.
  void _rebuild() {
    _install(_prepare());
    _firstDone = false;
    unawaited(_more());
  }

  static Set<int> _portalChosen(Set<MailSource> selection) => {
    for (final s in selection)
      if (s is PortalSource) s.accountId,
  };

  ({Set<MailSource> selection, _PortalLoader portal, MergedFeed<_Entry> feed})
  _prepare() {
    final selection = _currentSelection();
    final chosen = _portalChosen(selection);
    final portal = _PortalLoader(_portalRows(chosen));
    final folders = [
      for (final s in selection)
        if (s is FolderSource) s,
    ]..sort((a, b) => a.key.compareTo(b.key));
    for (final f in folders) {
      if (f.folderId != inboxAlias) unawaited(_loadNames(f.address));
    }
    return (
      selection: selection,
      portal: portal,
      feed: MergedFeed<_Entry>([
        portal,
        for (final f in folders) _FolderLoader(_graph, f, _query),
      ]),
    );
  }

  void _install(
    ({Set<MailSource> selection, _PortalLoader portal, MergedFeed<_Entry> feed})
    p,
  ) {
    _selection = p.selection;
    _portalLoader = p.portal;
    _feed = p.feed;
    _refreshing = null;
    _key = _sourcesKey();
    _metrics = null;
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

  /// Nächste Seite; danach prüfen, ob die Liste schon bis unten gefüllt
  /// ist. Ursache (Prüfbefund 03.12.26): Das Nachladen hing an einer
  /// Fußzeile, die – als Sliver-Box – sofort gebaut wurde und so das ganze
  /// Postfach lud. Jetzt entscheidet die Scroll-Lage ([_onScroll],
  /// [_nearEnd]); ist die Liste kürzer als der Bildschirm, gilt sie als am
  /// Ende und lädt weiter, bis sie es nicht mehr ist.
  Future<void> _more() async {
    final feed = _feed;
    // Jede fertige Quelle sofort zeigen: das Portal steht, während ein
    // Postfach noch lädt (Reinhard 03.12.26).
    final worked = await feed.loadMore(
      onSlot: () {
        if (mounted && identical(feed, _feed)) setState(() {});
      },
    );
    if (!mounted || !identical(feed, _feed)) return;
    if (!_firstDone || worked) setState(() => _firstDone = true);
    if (!worked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(feed, _feed) && feed.hasMore && _nearEnd) {
        unawaited(_more());
      }
    });
  }

  /// Weniger als etwa eine Bildschirmhöhe bis zum Ende – oder noch keine
  /// Scroll-Lage bekannt (Liste passt ganz ins Bild).
  bool get _nearEnd {
    final m = _metrics;
    return m == null || m.extentAfter < m.viewportDimension;
  }

  bool _onScroll(Notification n) {
    // Nur die Liste selbst (Tiefe 0), nicht verschachtelte Bereiche.
    final m = switch (n) {
      ScrollNotification(:final metrics, depth: 0) => metrics,
      ScrollMetricsNotification(:final metrics, depth: 0) => metrics,
      _ => null,
    };
    if (m == null || m.axis != Axis.vertical) return false;
    _metrics = m;
    if (_feed.hasMore && !_feed.loading && _nearEnd) unawaited(_more());
    return false;
  }

  /// Ziehen zum Aktualisieren: Portal neu, dann ein neuer Feed, der erst
  /// nach seiner ersten Seite die alte Liste ablöst – sonst stünde kurz
  /// „Wird geladen …“ da (Nachprüfung 03.12.26).
  ///
  /// Der Kreis endet mit der ersten fertigen Quelle (meist dem Portal, das
  /// über didUpdateWidget/setItems schon in der alten Liste steht); bis die
  /// übrigen da sind, bleibt die alte Liste mit „wird noch geladen“.
  /// Ursache (Nachprüfung 03.12.26): Vorher drehte der Kreis bis zum
  /// Zeitlimit des langsamsten Postfachs (12 s). Ein neuerer Aufbau
  /// (Auswahl, Suche, zweites Ziehen) ersetzt [_refreshing] – der alte
  /// Feed wird dann verworfen statt eingesetzt.
  Future<void> _refresh() async {
    _names.clear();
    _graph.forgetFolders();
    await widget.page.onRefresh?.call();
    if (!mounted) return;
    final p = _prepare();
    setState(() => _refreshing = p.feed);
    final first = Completer<void>();
    final all = p.feed.loadMore(
      onSlot: () {
        if (!first.isCompleted) first.complete();
      },
    );
    unawaited(
      all.then((_) {
        if (!mounted || !identical(_refreshing, p.feed)) return;
        // Portal von jetzt, nicht vom Start des Ziehens: Änderungen im
        // Wartefenster (z. B. Eintrag gelesen) kamen per setItems nur in
        // den alten Feed (Nachprüfung 03.12.26).
        p.feed.setItems(p.portal, _portalRows(_portalChosen(p.selection)));
        setState(() {
          _install(p);
          _firstDone = true;
        });
      }),
    );
    await Future.any([first.future, all]);
  }

  /// Absender für eine neue E-Mail: verbundene, nicht abgelaufene
  /// Elternadressen der sichtbaren Kinder.
  List<MailFrom> _fromChoices() {
    final t = context.t;
    final owners = _owners();
    final ids = _ids;
    return [
      for (final a in _graph.store.accounts())
        if (!a.needsLogin && a.accountIds.any(ids.contains))
          MailFrom(
            address: a.address,
            origin: [
              if (owners[a.address]?.kids case final k? when k.isNotEmpty) k,
              a.student ? t.mailAddressStudent : t.mailAddress,
            ].join(' · '),
            color: owners[a.address]?.color ?? 0,
          ),
    ];
  }

  /// „Neue Nachricht“ mit Elternadresse: erst wählen, ob über das
  /// Schulportal (bisheriger Weg) oder als E-Mail (Entwurf neue-wahl,
  /// Abnahme 03.12.26). Ohne Portal-Postfach direkt die E-Mail.
  Future<void> _compose() async {
    final t = context.t;
    final portal = widget.page.onCompose;
    final from = _fromChoices();
    // Zwischen Aufbau und Tipp kann eine Adresse abgelaufen sein
    // (Prüfbefund 03.12.26): dann der bisherige Weg.
    if (from.isEmpty) {
      portal?.call();
      return;
    }
    var mail = portal == null;
    if (!mail) {
      final k = Kit.of(context);
      Widget way(
        BuildContext sheet,
        IconData i,
        String title,
        String sub,
        bool v,
      ) => Padding(
        padding: const EdgeInsets.only(bottom: Sp.s),
        child: Material(
          color: k.p.bg,
          borderRadius: BorderRadius.circular(Rad.row),
          child: ListTile(
            leading: Icon(i, color: k.p.ink),
            title: Text(title, style: k.planSubject(k.p.ink)),
            subtitle: Text(sub, style: k.planMeta(k.p.muted)),
            trailing: Icon(Icons.chevron_right, color: k.p.muted),
            onTap: () => Navigator.of(sheet).pop(v),
          ),
        ),
      );
      final r = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        backgroundColor: k.p.card,
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.l),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t.mailComposeWay, style: k.sheetTitle),
                const SizedBox(height: Sp.m),
                way(
                  sheet,
                  Icons.school_outlined,
                  t.mailWayPortal,
                  t.mailWayPortalDetail,
                  false,
                ),
                way(
                  sheet,
                  Icons.alternate_email,
                  t.mailWayMail,
                  t.mailWayMailDetail,
                  true,
                ),
              ],
            ),
          ),
        ),
      );
      if (r == null || !mounted) return;
      mail = r;
    }
    if (!mail) {
      portal?.call();
      return;
    }
    final sent = await pushFullScreen<bool>(
      context,
      (_) => MailComposePage.newMail(fromChoices: from),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.mailSent)));
    }
  }

  Future<void> _pick() async {
    final chosen = await showMailSourcesSheet(
      context,
      members: widget.members,
      selected: _selection,
    );
    if (chosen == null || !mounted) return;
    _graph.store.setSelection(_ids, chosen, portals: _portalIds);
    setState(_rebuild);
  }

  void _runSearch(String q) {
    final v = q.replaceAll('"', '').trim();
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

  /// Kinder (Ansicht „Alle“) und Farbe je Adresse, einmal je Aufbau.
  Map<String, ({String? kids, int color})> _owners() {
    final out = <String, ({String? kids, int color})>{};
    for (final a in _graph.store.accounts()) {
      final own = [
        for (final m in widget.members)
          if (a.accountIds.contains(m.accountId)) m,
      ];
      out[a.address] = (
        kids: widget.showKids
            ? own.map((m) => kidLabel(m.snapshot)).join(' + ')
            : null,
        color: own.firstOrNull?.colorIndex ?? 0,
      );
    }
    return out;
  }

  /// Bezeichnung der Adresse nach MailAccount.student (Entwurf 08.12.26).
  /// Seit 9564 heißen beide „Schul-E-Mail“ (Wunsch 11.12.26: eine
  /// Elternadresse hängt oft am Schülerkonto); die Unterscheidung bleibt,
  /// falls die Texte wieder auseinandergehen. Zahlungen zählen aus jeder
  /// Adresse (seit 9563).
  /// Einmal je Aufbau gelesen (build setzt es zurück) statt je Zeile.
  Set<String>? _students;

  bool _isStudent(String address) => (_students ??= {
    for (final a in _graph.store.accounts())
      if (a.student) a.address,
  }).contains(address);

  String _kindLabel(ForkL10n t, String address) =>
      _isStudent(address) ? t.mailAddressStudent : t.mailAddress;

  String _sourceLabel(ForkL10n t, FolderSource s) {
    final kind = _kindLabel(t, s.address);
    if (s.folderId == inboxAlias) return kind;
    final name = _names[s.address]?[s.folderId];
    return name == null ? kind : '$kind · $name';
  }

  MessageItem _item(
    ForkL10n t,
    _Entry e,
    DateTime now,
    Map<String, ({String? kids, int color})> owners,
    PaymentSimilarity similar,
    PaymentMatch match,
  ) => switch (e) {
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
    // Zahlungszeile nur aus zugelassener Absender-Domain mit geprüftem
    // Absender (paymentSenderAllowed, Absenderprüfung 09.12.26); sonst –
    // auch solange die Prüfung aussteht (Nachprüfung 9556) – eine
    // gewöhnliche Mailzeile. Nach der Prüfung baut paymentRevision neu.
    _MailEntry(:final source, :final mail) => switch (!paymentSenderAllowed(
              mail.fromAddress,
            ) ||
            PaymentRegister(
                  _graph.store.settings,
                ).trustOf(source.address, mail.id) !=
                true
        ? null
        : parsePaymentPreview(mail.subject, mail.preview)) {
      // Zahlungsaufforderung (Entwurf zahlung-liste, Abnahme 03.12.26):
      // Posten und Betrag statt Betreff, Stand statt Datum. Der Absender
      // bleibt: Eine fremde Mail mit eigener IBAN sähe sonst aus wie die
      // der Schule (Nachprüfung 04.12.26).
      final pay? => MessageItem(
        id: 'mail|${source.key}|${mail.id}',
        subject: t.payListSubject(
          paymentTitle(t, pay.items),
          formatCents(pay.totalCents),
        ),
        sender: mail.sender,
        // Von der Schule bestätigt (Wunsch 05.12.26) vor allem anderen;
        // in einer nicht eindeutigen Gruppe deren Stand („1 von 2
        // Eingängen bestätigt“). Nicht markiert, aber eine gleiche Zahlung
        // schon (Erinnerung): statt der Frist „Gleiche Zahlung markiert“
        // (similarPaidOn).
        date: switch ((
          _marks.paidOn(source.address, mail.id),
          match.groups[PaymentMarks.key(source.address, mail.id)],
        )) {
          _
              when match.confirmed.containsKey(
                PaymentMarks.key(source.address, mail.id),
              ) =>
            t.payConfirmed,
          (null, final g?) => t.payGroupStatus(g.confirmed, g.size),
          (null, _)
              when similar.paidOn(
                    address: source.address,
                    id: mail.id,
                    cents: pay.totalCents,
                    firstLabel: pay.items.isEmpty ? '' : pay.items.first.label,
                    due: pay.due,
                    received: mail.received,
                  ) !=
                  null =>
            t.paySimilarPaid,
          (final paidOn, _) => paymentStatus(
            t,
            pay.due,
            paidOn,
            now,
            short: true,
          ),
        },
        unread: !mail.read && !_readIds.contains(mail.id),
        kidName: owners[source.address]?.kids,
        kidColor: owners[source.address]?.color ?? 0,
        source: _sourceLabel(t, source),
        attachment: mail.attachments,
      ),
      null => _plainOrReceipt(t, source, mail, now, owners, match),
    },
  };

  /// Eingangsbestätigung (Entwurf 05.12.26): eindeutig zugeordnet
  /// „Eingang bestätigt: Posten · Betrag“, in einer Gruppe nur „Eingang
  /// bestätigt · Betrag“ (die App rät nicht), ohne passende Zahlung der
  /// Betreff mit „Eingang bestätigt · keiner Zahlung zugeordnet“ statt des
  /// Datums. Sonst die Mail wie jede andere.
  MessageItem _plainOrReceipt(
    ForkL10n t,
    FolderSource source,
    MailSummary mail,
    DateTime now,
    Map<String, ({String? kids, int color})> owners,
    PaymentMatch match,
  ) {
    // Auch aus einer Schüleradresse (MailStore.takesPayments, seit 9563)
    // – wie die Übersicht „Zahlungen“, die dieselbe Bestätigung zählt.
    final parsed = !paymentSenderAllowed(mail.fromAddress)
        ? null
        : parsePaymentReceipt(mail.subject, mail.preview);
    // Nur mit geprüftem Absender – bei einer Kopie der des gespeicherten
    // Originals (keyFor), sonst – auch solange die Prüfung aussteht –
    // eine gewöhnliche Zeile (Nachprüfung 9556).
    final cents = parsed == null
        ? null
        : PaymentReceipts(_graph.store.settings).trustOfKey(
                PaymentReceipts(
                  _graph.store.settings,
                ).keyFor(source.address, mail.id, mail.messageId, parsed),
              ) ==
              true
        ? parsed
        : null;
    final targets = cents == null
        ? null
        // Kopie einer gespeicherten Bestätigung (gleiche Message-ID): wie
        // das Original, statt „keiner Zahlung zugeordnet“.
        : match.receiptTargets[PaymentReceipts(
            _graph.store.settings,
          ).keyFor(source.address, mail.id, mail.messageId, cents)];
    return MessageItem(
      id: 'mail|${source.key}|${mail.id}',
      subject: switch (targets) {
        [final one] => t.payReceiptSubject(
          '${paymentTitle(t, one.items)} · ${formatCents(cents!)} €',
        ),
        [_, _, ...] => t.payReceiptAmount(formatCents(cents!)),
        _ => mail.subject,
      },
      sender: mail.sender,
      date: cents != null && targets == null
          ? t.payReceiptUnmatched
          : mailDateLabel(t, mail.received, now),
      unread: !mail.read && !_readIds.contains(mail.id),
      kidName: owners[source.address]?.kids,
      kidColor: owners[source.address]?.color ?? 0,
      source: _sourceLabel(t, source),
      attachment: mail.attachments,
    );
  }

  List<String> _notes(ForkL10n t) {
    final ids = _ids;
    final out = [...widget.page.notes];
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
    _students = null;
    final owners = _owners();
    final entries = _feed.visible;
    final similar = PaymentSimilarity(_graph.store);
    final match = storedPaymentMatch(_graph.store.settings);
    final items = [
      for (final e in entries) _item(t, e.data, now, owners, similar, match),
    ];
    final byId = {for (final (i, e) in entries.indexed) items[i].id: e.data};
    final unread = items.where((i) => i.unread).length;
    final page = widget.page;
    final stillLoading = _feed.waiting || _refreshing != null;
    return NotificationListener<Notification>(
      onNotification: _onScroll,
      child: MessagesPage(
        reports: page.reports,
        onOpenReports: page.onOpenReports,
        onCompose: _fromChoices().isEmpty ? page.onCompose : _compose,
        onRefresh: _refresh,
        // Zählt nur die geladenen Einträge – ältere ungelesene Mails, die
        // noch nicht nachgeladen sind, fehlen in der Zahl (Grenze bewusst:
        // die Zahl je Ordner kostete eine Abfrage mehr je Quelle).
        // Kein „Alles gelesen“, solange ein Postfach noch lädt – es könnte
        // Ungelesenes bringen. Grenze: Nach Zeitlimit oder Fehler steht es
        // wieder da; das nicht erreichbare Postfach nennt dann der Hinweis
        // darunter (_notes, mailSourceFailed).
        headline: unread > 0
            ? t.unreadShort(unread)
            : stillLoading
            ? t.loading
            : t.allRead,
        loading: entries.isEmpty && (!_firstDone || page.loading),
        notes: _notes(t),
        toolbar: [
          // Suche und Auswahl in einer Zeile (Entwurf Post-Kopf B, Reinhard
          // 08.12.26): Der Platzhalter nennt die gewählten Quellen, der
          // runde Knopf öffnet die Auswahl. Grenze: Während man tippt oder
          // eine Suche läuft, sieht man die Quellen nur noch über den
          // Knopf (Bedienungshilfe liest sie mit).
          Row(
            children: [
              Expanded(
                child: _SearchField(
                  controller: _search,
                  hint: _selection.isEmpty
                      ? t.mailSearch
                      : t.mailSearchIn(_chipLabel(t)),
                  onSubmit: _runSearch,
                  active: _query != null,
                  onClear: () {
                    _search.clear();
                    _runSearch('');
                  },
                ),
              ),
              const SizedBox(width: Sp.s),
              _SourceButton(label: _chipLabel(t), onTap: _pick),
            ],
          ),
          // Nur neben schon sichtbaren Einträgen; bei leerer Liste steht
          // „Wird geladen …“ in der Mitte.
          if (stillLoading && entries.isNotEmpty) const _StillLoading(),
        ],
        items: items,
        footer: _feed.hasMore && entries.isNotEmpty && !stillLoading
            ? Center(
                child: Text(t.mailLoadingMore, style: Kit.of(context).meta),
              )
            : null,
        onOpen: (item) async {
          switch (byId[item.id]) {
            case _PortalEntry(:final row):
              await widget.onOpenPortal(row);
            case _MailEntry(:final source, :final mail):
              final o = owners[source.address];
              final read = await pushInTab<bool>(
                context,
                (_) => MailDetailPage(
                  address: source.address,
                  id: mail.id,
                  unread: !mail.read && !_readIds.contains(mail.id),
                  origin: [?o?.kids, _sourceLabel(t, source)].join(' · '),
                  color: o?.color ?? 0,
                ),
              );
              if (read == true && mounted) {
                setState(() => _readIds.add(mail.id));
              }
            case null:
              break;
          }
        },
      ),
    );
  }
}

/// „Elternadresse wird noch geladen …“ über der Liste, solange ein Postfach
/// seine erste Seite lädt (höchstens _FolderLoader.pageTimeout).
///
/// Grenze (Nachprüfung 03.12.26): Kommen die Mails, schieben sich neuere
/// oben ein und die Liste rutscht nach unten – wer genau dann tippt, kann
/// eine andere Nachricht treffen. Das gehört zu „Portal sofort zeigen“
/// (Reinhard 03.12.26); der Hinweis macht den laufenden Ladevorgang
/// sichtbar. Die Zeile selbst verschwindet im selben Bild und gleicht so
/// einen Teil des Rutschens aus.
class _StillLoading extends StatelessWidget {
  const _StillLoading();

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          const SizedBox(width: Sp.xs),
          SizedBox.square(
            dimension: Sz.iconSmall,
            child: CircularProgressIndicator(
              strokeWidth: Sz.spinnerStroke,
              color: k.p.muted,
            ),
          ),
          const SizedBox(width: Sp.s),
          Expanded(child: Text(context.t.mailStillLoading, style: k.meta)),
        ],
      ),
    );
  }
}

/// Runder Knopf für die Auswahl der Quellen (mail_sources_sheet.dart).
/// Die gewählten Quellen stehen im Platzhalter der Suche und in der
/// Bedienungshilfe.
class _SourceButton extends StatelessWidget {
  const _SourceButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return Semantics(
      button: true,
      label: '${t.mailSheetTitle} $label',
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: k.p.card,
          shape: CircleBorder(side: BorderSide(color: k.p.line)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(
              dimension: Sz.buttonSmall,
              child: Icon(Icons.inbox_outlined, size: Sz.icon, color: k.p.ink),
            ),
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
    required this.hint,
  });

  final TextEditingController controller;
  final String hint;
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
        hintText: hint,
        hintStyle: k.meta,
        // Enger als die 48 dp von Material, damit mehr vom Platzhalter mit
        // den Quellen passt (Entwurf Post-Kopf B). Grenze (Abbild
        // 08.12.26): Auf 411 dp Breite steht „Schulportal + Elternadresse
        // durchsuchen“ ganz da, auf 360 dp fehlt das Wortende („durch…“).
        // Höhe fest auf Sz.buttonSmall, mit und ohne Schließen-Knopf –
        // sonst wüchse die Zeile beim Suchen um 4 dp und die Liste
        // spränge (Nachprüfung 08.12.26: Materials Mindesthöhe 48 dp).
        prefixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(start: Sp.m, end: Sp.s),
          child: Icon(Icons.search, size: Sz.iconSmall, color: k.p.muted),
        ),
        prefixIconConstraints: const BoxConstraints(minHeight: Sz.buttonSmall),
        suffixIconConstraints: const BoxConstraints.tightFor(
          width: Sz.buttonSmall,
          height: Sz.buttonSmall,
        ),
        suffixIcon: active
            ? IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: Sz.buttonSmall,
                  height: Sz.buttonSmall,
                ),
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
