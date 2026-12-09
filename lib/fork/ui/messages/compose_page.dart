import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import '../../data/message_templates.dart';
import '../../l10n/l10n.dart';
import '../../demo/demo_entry.dart' show blockedInDemo;
import '../kit.dart';
import '../pinned_page.dart';
import '../../name_repair.dart' show replacementChar;
import '../plan/plan_page.dart' show TeacherNameDialog;
import 'compose_model.dart';
import '../nav.dart' show KeepOnLaunch;

/// Abfrage und Versand, austauschbar für Tests (kein Portal nötig).
abstract class ComposeBackend {
  Future<List<ReceiverEntry>> search(String query);
  Future<bool> send({
    required List<String> receivers,
    required String subject,
    required String text,
  });
}

/// Echter Versand über ConversationsParser (liblanis) – dieselben Aufrufe
/// wie die bisherige Ansicht (conversations_view.dart, createConversation):
/// Art nur, wenn die Schule die Wahl anbietet (canChooseType), dann wie dort
/// vorgeschlagen „groupOnly“.
class PortalComposeBackend implements ComposeBackend {
  PortalComposeBackend(this.parser);

  final ConversationsParser parser;

  @override
  Future<List<ReceiverEntry>> search(String query) =>
      parser.searchTeacher(query);

  @override
  Future<bool> send({
    required List<String> receivers,
    required String subject,
    required String text,
  }) async {
    final choose = await parser.canChooseType();
    final r = await parser.createConversation(
      receivers,
      choose ? ChatType.groupOnly.name : null,
      subject,
      text,
    );
    if (r.success) {
      // Liste nachladen darf das Ergebnis nicht kippen: Die Nachricht ist
      // schon beim Portal. Ursache: Ein Fehler hier hätte „nicht angenommen“
      // gemeldet und zum doppelten Senden verleitet (Prüfbefund 17.10.26).
      try {
        await parser.fetchData(forceRefresh: true);
      } catch (_) {}
    }
    return r.success;
  }
}

enum _State { idle, resolving, notFound }

/// „Neue Nachricht“ in drei Schritten (Konzept 17.10.26): An wen? (aus dem
/// Unterricht des Kindes, freie Suche als Rückfall) · Worum geht es?
/// (Vorlagen) · Senden (mit Rückfrage).
class ComposePage extends StatefulWidget {
  const ComposePage({
    super.key,
    required this.candidates,
    required this.backend,
    this.initialKuerzel,
    this.initialSubject,
    this.initialText,
    this.onNameTeacher,
    this.focus = const {},
    this.extraTemplates = const [],
  });

  /// Vorlagen vor den üblichen (Krankmeldung: sickNoteTemplate).
  final List<MessageTemplate> extraTemplates;

  /// Kürzel der Lehrkräfte, die zuerst stehen (Krankmeldung: Unterricht und
  /// Vertretungen an den gemeldeten Tagen, absenceRecipients); die übrigen
  /// hinter „Weitere Lehrkräfte“. Leer = alle wie bisher.
  final Set<String> focus;

  /// Eigenen Namen zu einem Kürzel speichern (LiveSnapshot.nameTeacher, ein
  /// Eintrag: [candidates] ist ein Stand vom Öffnen, die ganze Map daraus
  /// verlöre frühere Korrekturen); leer = eigenen Eintrag löschen. Ohne
  /// Rückruf kein „Name korrigieren“.
  final void Function(String kuerzel, String name)? onNameTeacher;

  /// Vorausgefüllter Betreff und Text (Entschuldigung aus „Abwesenheiten“).
  final String? initialSubject;
  final String? initialText;

  final List<RecipientCandidate> candidates;
  final ComposeBackend backend;

  /// Lehrkraft, die schon gewählt sein soll (Kursseite → „Schreiben“).
  final String? initialKuerzel;

  @override
  State<ComposePage> createState() => _ComposePageState();
}

class _ComposePageState extends State<ComposePage> with KeepOnLaunch {
  /// Eigener Text oder laufendes Senden: nicht durch einen Tipp im Widget
  /// verwerfen (nav.dart, closeForLaunch).
  @override
  bool get keepOnLaunch =>
      _sending ||
      _confirming ||
      _picked ||
      _text.text.trim() != (widget.initialText ?? '').trim() ||
      _subject.text.trim() != (widget.initialSubject ?? '').trim();

  /// Gewählte Empfänger: Portal-ID → Anzeigename (Knopf „Senden an …“).
  final _chosen = <String, String>{};

  /// Portal-ID → Name, wie das Portal den Empfänger nennt (ReceiverEntry
  /// .name). Ursache (Prüfung 27.10.26): Die Rückfrage vor dem Senden zeigte
  /// unseren Anzeigenamen aus dem Unterricht – ging die Zuordnung schief,
  /// stand dort trotzdem der erwartete Name. Jetzt bestätigt man den echten
  /// Empfänger. Grenze: Fehlt ein Eintrag, gilt der Anzeigename.
  final _portalName = <String, String>{};

  /// Welche Portal-ID zu welcher Lehrkraft (Kürzel) gehört.
  final _idOf = <String, String>{};
  final _state = <String, _State>{};

  /// Hier korrigierte Lehrkräfte (Kürzel → Kandidat mit neuem Namen und
  /// neuen Suchbegriffen). Die Liste kommt beim Öffnen fertig mit
  /// (candidates), daher die Korrektur hier sofort nachziehen – auch für die
  /// Portal-Suche (searchQueries mit dem eigenen Namen, Prüfbefund 10.11.26).
  final _renamed = <String, RecipientCandidate>{};

  RecipientCandidate _cand(RecipientCandidate c) => _renamed[c.kuerzel] ?? c;
  String _display(RecipientCandidate c) => _cand(c).display;

  /// „Weitere Lehrkräfte“ aufgeklappt (nur mit [ComposePage.focus]).
  bool _showOthers = false;

  /// Zugeklappt angetippte „weitere“ Lehrkräfte bleiben sichtbar, auch nach
  /// dem Abwählen – sonst verschwände die Kachel unter dem Finger
  /// (Prüfbefund 14.11.26).
  final _touched = <String>{};

  /// Empfänger selbst angetippt – nicht die Vorauswahl aus initialKuerzel
  /// (initState). Für KeepOnLaunch (Nachprüfung 06.12.26: sonst galt jede
  /// „Lehrkraft anschreiben“-Seite ab dem ersten Bild als Eingabe).
  bool _picked = false;

  bool _inFocus(RecipientCandidate c) => widget.focus.contains(c.kuerzel);

  /// Lehrkräfte außerhalb von [ComposePage.focus]; leer ohne Fokus oder
  /// wenn keine Lehrkraft des Fokus bekannt ist (dann alle wie bisher).
  List<RecipientCandidate> get _others {
    if (!widget.candidates.any(_inFocus)) return const [];
    return [
      for (final c in widget.candidates)
        if (!_inFocus(c)) c,
    ];
  }

  /// Zugeklappt verborgene Lehrkräfte (gewählte zählen nicht, sie bleiben
  /// sichtbar).
  int get _hidden => _showOthers ? 0 : _others.where((c) => !_keep(c)).length;

  bool _keep(RecipientCandidate c) =>
      _chosen.containsKey(_idOf[c.kuerzel]) || _touched.contains(c.kuerzel);

  List<RecipientCandidate> _visible() {
    final others = _others;
    if (others.isEmpty || _showOthers) {
      // Aufgeklappt: Fokus zuerst, dann die übrigen.
      return [
        ...widget.candidates.where(_inFocus),
        ...widget.candidates.where((c) => !_inFocus(c)),
      ];
    }
    return [
      for (final c in widget.candidates)
        if (_inFocus(c) || _keep(c)) c,
    ];
  }

  /// „Name korrigieren“ (Wunsch 10.11.26): Das Portal schickt manche Namen
  /// mit „�“, und nicht jedes Kürzel verrät den Buchstaben („Lk“ statt
  /// „Lü“, repairWithKuerzel). Der eigene Name gilt danach überall.
  /// Grenzen: Markiert ist nur das erste „�“ (TeacherNameDialog); der Link
  /// bleibt nach einer Korrektur hier stehen, um Tippfehler zu beheben.
  Future<void> _rename(RecipientCandidate c) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          TeacherNameDialog(kuerzel: c.kuerzel, initial: _display(c)),
    );
    if (name == null || !mounted) return;
    widget.onNameTeacher?.call(c.kuerzel, name);
    setState(() {
      if (name.isEmpty) {
        _renamed.remove(c.kuerzel);
      } else {
        _renamed[c.kuerzel] = RecipientCandidate(
          kuerzel: c.kuerzel,
          display: name,
          lastName: c.lastName,
          knownLastName: ownLastName(name, c.lastName) ?? c.knownLastName,
          firstName: c.firstName,
          subjects: c.subjects,
          substituteFor: c.substituteFor,
          searchNames: searchQueries(
            c.lastName,
            // Vertretung nur mit Kürzel (withSubstitutes: Nachname = Kürzel):
            // nach dem eingetippten Nachnamen suchen (Prüfbefund 14.11.26).
            repaired:
                c.knownLastName ??
                (c.lastName == c.kuerzel
                    ? name.trim().split(RegExp(r'\s+')).last
                    : c.lastName),
            own: name,
          ),
        );
      }
      final id = _idOf[c.kuerzel];
      if (id != null && _chosen.containsKey(id)) _chosen[id] = _display(c);
    });
  }

  final _subject = TextEditingController();
  final _text = TextEditingController();
  final _search = TextEditingController();
  List<ReceiverEntry> _found = const [];
  bool _searching = false;
  bool _sending = false;

  /// Rückfrage vor dem Senden ist offen oder wird gerade geöffnet.
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _subject.text = widget.initialSubject ?? '';
    _text.text = widget.initialText ?? '';
    final kz = widget.initialKuerzel;
    final c = widget.candidates.where((c) => c.kuerzel == kz).firstOrNull;
    // Nach dem ersten Bild: _toggle sucht im Portal und kann bei mehreren
    // Treffern eine Auswahl öffnen (braucht einen fertigen Kontext).
    if (c != null)
      WidgetsBinding.instance.addPostFrameCallback((_) => _toggle(c));
  }

  @override
  void dispose() {
    _subject.dispose();
    _text.dispose();
    _search.dispose();
    super.dispose();
  }

  bool get _ready =>
      _chosen.isNotEmpty &&
      _subject.text.trim().isNotEmpty &&
      _text.text.trim().isNotEmpty &&
      !_sending &&
      !_confirming;

  Future<void> _toggle(RecipientCandidate given) async {
    final c = _cand(given);
    _touched.add(c.kuerzel);
    final id = _idOf[c.kuerzel];
    if (id != null && _chosen.containsKey(id)) {
      setState(() {
        _chosen.remove(id);
        _portalName.remove(id);
      });
      return;
    }
    setState(() => _state[c.kuerzel] = _State.resolving);
    // Mehrere Suchbegriffe nacheinander (searchQueries): Nachnamen mit „�“
    // findet die Portal-Suche womöglich nur über einen Teil.
    // Ohne Rückfrage nur über den ersten Begriff: Ein Stück wie „we“ findet
    // zu viel, um selbst zu wählen (Prüfbefund 09.11.26).
    var hits = const <ReceiverEntry>[];
    var firstQuery = true;
    final queries = c.searchNames.isEmpty ? [c.lastName] : c.searchNames;
    for (final (i, q) in queries.indexed) {
      try {
        hits = matchReceivers(await widget.backend.search(q), c);
      } catch (_) {
        hits = const [];
      }
      firstQuery = i == 0;
      if (hits.isNotEmpty || !mounted) break;
    }
    if (!mounted) return;
    // Ohne Rückfrage nur ein sicherer Treffer (isSureReceiver); ein
    // einzelner, der nur im Nachnamen passt, geht in die Auswahl.
    ReceiverEntry? pick;
    if (hits.length == 1 && firstQuery && isSureReceiver(hits.single, c)) {
      pick = hits.single;
    } else if (hits.isNotEmpty) {
      pick = await _choose(_display(c), hits);
    }
    if (!mounted) return;
    setState(() {
      if (pick == null) {
        _state[c.kuerzel] = hits.isEmpty ? _State.notFound : _State.idle;
        return;
      }
      _state[c.kuerzel] = _State.idle;
      _idOf[c.kuerzel] = pick.id;
      _chosen[pick.id] = _display(c);
      _portalName[pick.id] = pick.name;
    });
  }

  Future<ReceiverEntry?> _choose(String who, List<ReceiverEntry> hits) {
    final k = Kit.of(context);
    return showModalBottomSheet<ReceiverEntry>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: k.p.card,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Sp.xl, 0, Sp.xl, Sp.l),
          children: [
            Text(context.t.whichPerson(who), style: k.sheetTitle),
            const SizedBox(height: Sp.m),
            for (final h in hits)
              ListTile(
                title: Text(h.name, style: k.planSubject(k.p.ink)),
                onTap: () => Navigator.of(context).pop(h),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _runSearch() async {
    final q = _search.text.trim();
    if (q.length < 2) return;
    setState(() => _searching = true);
    List<ReceiverEntry> r;
    try {
      r = await widget.backend.search(q);
    } catch (_) {
      r = const [];
    }
    if (!mounted) return;
    setState(() {
      _found = r;
      _searching = false;
    });
  }

  void _template(MessageTemplate m) {
    setState(() {
      if (_subject.text.trim().isEmpty) _subject.text = m.subject;
      if (_text.text.trim().isEmpty) _text.text = m.text;
    });
  }

  Future<void> _send() async {
    // Sperre VOR dem ersten await. Ursache (Prüfung 27.10.26): Zwei schnelle
    // Tipps öffneten zwei Rückfragen – zweimal „Senden“ hieß zwei
    // Nachrichten. _confirming macht den Knopf sofort unbedienbar (_ready),
    // auch der zweite Tipp desselben Bildes läuft hier ins Leere.
    if (_confirming || _sending) return;
    if (blockedInDemo(context)) return;
    final k = Kit.of(context);
    final t = context.t;
    final names = [
      for (final e in _chosen.entries) _portalName[e.key] ?? e.value,
    ].join(', ');
    setState(() => _confirming = true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.sendQuestion, style: k.sheetTitle),
        content: Text(t.sendConfirmText(names), style: k.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.cancel, style: k.link),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.send, style: k.link),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (ok != true) {
      setState(() => _confirming = false);
      return;
    }
    setState(() {
      _confirming = false;
      _sending = true;
    });
    var sent = false;
    var unclear = false;
    try {
      sent = await widget.backend.send(
        receivers: _chosen.keys.toList(),
        subject: _subject.text.trim(),
        text: _text.text.trim(),
      );
    } on SendUnclearException {
      unclear = true;
    } catch (_) {
      sent = false;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    // Antwort blieb nach dem Senden aus (Prüfung Stufe 3, 09.12.26): nicht
    // „fehlgeschlagen“ – das verleitete zum doppelten Senden –, sondern
    // unklar. „Schließen“ meldet dem Aufrufer bewusst NICHT „gesendet“
    // (pop ohne Wert). Ursache (Nachprüfung 09.12.26, Befund A3):
    // absences_page.dart vermerkte bei true die Fehlzeit dauerhaft als
    // entschuldigt, obwohl die Nachricht womöglich nie ankam.
    if (unclear) {
      final close = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t.sendUnclearTitle, style: k.sheetTitle),
          content: Text(t.sendUnclear, style: k.body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t.sendUnclearStay, style: k.link),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t.sendUnclearList, style: k.link),
            ),
          ],
        ),
      );
      if (close == true && mounted) Navigator.of(context).pop();
      return;
    }
    if (sent) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.sentTo(names))));
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.sendFailed)));
    }
  }

  /// Beschriftung der Vorlage in der App-Sprache (Inhalt bleibt deutsch).
  String _templateLabel(ForkL10n t, MessageTemplate m) => switch (m.id) {
    'homeworkQuestion' => t.tplHomeworkQuestion,
    'callback' => t.tplCallback,
    'appointment' => t.tplAppointment,
    'sickNote' => t.tplSickNote,
    'absenceNote' => t.tplAbsenceNote,
    _ => m.subject,
  };

  InputDecoration _field(Kit k, String hint) => InputDecoration(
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

  Widget _step(Kit k, String n, String title) => Padding(
    padding: const EdgeInsets.only(top: Sp.xl, bottom: Sp.s, left: Sp.xs),
    child: Text('$n  $title', style: k.section),
  );

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final german = Localizations.localeOf(context).languageCode == 'de';
    // Kopf (Schließen, Titel) fest wie auf allen Seiten (PinnedPage).
    return Scaffold(
      backgroundColor: k.p.bg,
      body: PinnedPage(
        headerPadding: const EdgeInsets.fromLTRB(Sp.page, Sp.m, Sp.page, 0),
        bodyPadding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.xl),
        header: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close, color: k.p.ink),
                tooltip: t.cancel,
              ),
              const SizedBox(width: Sp.xs),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(t.newMessage, style: k.pageTitle),
                ),
              ),
            ],
          ),
        ],
        children: [
          _step(k, '1', t.stepToWhom),
          if (_others.isNotEmpty && !_showOthers)
            Padding(
              padding: const EdgeInsets.only(left: Sp.xs, bottom: Sp.s),
              child: Text(t.focusTeachersHint, style: k.meta),
            ),
          if (widget.candidates.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: Sp.xs, bottom: Sp.s),
              child: Text(t.noKnownTeachers, style: k.meta),
            ),
          for (final c in _visible())
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s),
              child: _CandidateTile(
                candidate: c,
                display: _display(c),
                selected: _chosen.containsKey(_idOf[c.kuerzel]),
                state: _state[c.kuerzel] ?? _State.idle,
                onTap: () {
                  _picked = true;
                  _toggle(c);
                },
                onRename:
                    widget.onNameTeacher != null &&
                        (c.display.contains(replacementChar) ||
                            _renamed.containsKey(c.kuerzel))
                    ? () => _rename(c)
                    : null,
              ),
            ),
          // Wunsch 14.11.26 (Krankmeldung): zuerst nur die Lehrkräfte der
          // gemeldeten Tage, die übrigen auf Wunsch. Gewählte bleiben
          // sichtbar, auch wenn sie zu den übrigen gehören.
          if (_hidden > 0 || _showOthers && _others.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showOthers = !_showOthers),
                icon: Icon(
                  _showOthers ? Icons.expand_less : Icons.expand_more,
                  color: k.p.ink,
                ),
                label: Text(
                  _showOthers ? t.fewerTeachers : t.moreTeachersToggle(_hidden),
                  style: k.link,
                ),
              ),
            ),
          const SizedBox(height: Sp.s),
          TextField(
            controller: _search,
            style: k.body,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _runSearch(),
            decoration: _field(k, t.searchOtherPerson).copyWith(
              suffixIcon: IconButton(
                icon: _searching
                    ? const SizedBox.square(
                        dimension: Sz.icon,
                        child: CircularProgressIndicator(
                          strokeWidth: Sz.spinnerStroke,
                        ),
                      )
                    : Icon(Icons.search, color: k.p.muted),
                onPressed: _runSearch,
              ),
            ),
          ),
          for (final r in _found)
            CheckboxListTile(
              value: _chosen.containsKey(r.id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _chosen[r.id] = r.name;
                  _portalName[r.id] = r.name;
                } else {
                  _chosen.remove(r.id);
                  _portalName.remove(r.id);
                }
              }),
              title: Text(r.name, style: k.planSubject(k.p.ink)),
              subtitle: r.isTeacher
                  ? Text(t.teacher, style: k.planMeta(k.p.muted))
                  : null,
            ),
          _step(k, '2', t.stepTopic),
          Wrap(
            spacing: Sp.s,
            runSpacing: Sp.s,
            children: [
              for (final m in [...widget.extraTemplates, ...messageTemplates])
                ActionChip(
                  label: Text(
                    _templateLabel(t, m),
                    style: k.chipLabel(false, k.p.onStrong),
                  ),
                  backgroundColor: k.p.card,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Rad.pill),
                  ),
                  onPressed: () => _template(m),
                ),
            ],
          ),
          if (!german)
            Padding(
              padding: const EdgeInsets.only(top: Sp.s, left: Sp.xs),
              child: Text(t.templatesNote, style: k.meta),
            ),
          const SizedBox(height: Sp.m),
          TextField(
            controller: _subject,
            style: k.body,
            onChanged: (_) => setState(() {}),
            decoration: _field(k, t.subject),
          ),
          const SizedBox(height: Sp.s),
          TextField(
            controller: _text,
            style: k.body,
            minLines: 6,
            maxLines: null,
            onChanged: (_) => setState(() {}),
            decoration: _field(k, t.message),
          ),
          _step(k, '3', t.send),
          Material(
            color: _ready ? k.p.strong : k.p.inset,
            borderRadius: BorderRadius.circular(Rad.button),
            child: InkWell(
              borderRadius: BorderRadius.circular(Rad.button),
              onTap: _ready ? _send : null,
              child: SizedBox(
                height: Sz.button,
                child: Center(
                  child: _sending
                      ? const CircularProgressIndicator()
                      : Text(
                          _chosen.isEmpty
                              ? t.chooseRecipientFirst
                              : _chosen.length == 1
                              ? t.sendToOne(_chosen.values.single)
                              : t.sendToMany(_chosen.length),
                          style: k.button(_ready ? k.p.onStrong : k.p.muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.display,
    required this.selected,
    required this.state,
    required this.onTap,
    this.onRename,
  });

  final RecipientCandidate candidate;
  final String display;

  /// Link „Name korrigieren“ unter den Fächern: bei Namen mit „�“ und nach
  /// einer Korrektur hier (für Tippfehler).
  final VoidCallback? onRename;
  final bool selected;
  final _State state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final tone = k.kid(0);
    // „Vertretung: Fach“ nur, wo sie nicht regulär unterrichtet
    // (withSubstitutes, Wunsch 14.11.26).
    final sub = state == _State.notFound
        ? context.t.notReachable
        : [
            if (candidate.subjects.isNotEmpty) candidate.subjects.join(', '),
            if (candidate.substituteFor.isNotEmpty)
              context.t.substituteFor(candidate.substituteFor.join(', ')),
          ].join(' · ');
    return Material(
      color: selected ? tone.tint : k.p.card,
      borderRadius: BorderRadius.circular(Rad.signal),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rad.signal),
        onTap: state == _State.resolving ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.l, vertical: Sp.m),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      display,
                      style: k.planSubject(selected ? tone.onTint : k.p.ink),
                    ),
                    Text(
                      sub,
                      style: k.planMeta(selected ? tone.meta : k.p.muted),
                    ),
                    // Knopf statt Text mit InkWell (Prüfbefund 10.11.26):
                    // Trefferfläche nach Material und als Schaltfläche
                    // vorgelesen; sonst wählte ein knapper Tipp die
                    // Lehrkraft aus.
                    if (onRename != null)
                      TextButton(
                        onPressed: onRename,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          alignment: Alignment.centerLeft,
                        ),
                        child: Text(context.t.fixTeacherName, style: k.link),
                      ),
                  ],
                ),
              ),
              if (state == _State.resolving)
                const SizedBox.square(
                  dimension: Sz.icon,
                  child: CircularProgressIndicator(
                    strokeWidth: Sz.spinnerStroke,
                  ),
                )
              else
                Icon(
                  selected ? Icons.check_circle : Icons.add_circle_outline,
                  size: Sz.navIcon,
                  color: selected ? tone.label : k.p.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Für die Live-Seite: Backend aus dem Provider.
ComposeBackend portalBackend(WidgetRef ref) =>
    PortalComposeBackend(ref.read(conversationsParserProvider));
