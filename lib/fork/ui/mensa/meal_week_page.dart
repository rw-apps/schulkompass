import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart' show sharedOverAccountSettingsProvider;
import 'meal_cancel.dart' show mealCancelDeadline;

import '../../l10n/l10n.dart';
import '../../mensa.dart'
    show isoWeek, mensaSameSite, mensaUrlForWeek, mensaWeekUrl;
import '../../mensa_store.dart';
import '../../mensa_week.dart';
import '../kit.dart';
import '../nav.dart';
import '../today/today_page.dart' show dayDiff, schoolWeek;
import '../../demo/demo_entry.dart' show blockedInDemo;
import 'meal_fetcher.dart';
import 'meal_order.dart';
import 'meal_remind_sheet.dart';
import 'mensa_page.dart';

/// Seite der Woche zum Bestellen: gelesene Adresse, auf die Woche von
/// [day] gesetzt (mensaUrlForWeek); beim Reiter-Aufbau ohne `week=` in der
/// Adresse wird es ergänzt. Grenze: Ohne Wochenmuster (Tagesliste) bleibt
/// es die gelesene Adresse – zeigt sie eine andere Woche, bricht
/// MealOrderRunner ab, statt falsch zu bestellen.
String mealWeekPageUrl(MealWeek w, DateTime day, String base) {
  var u = w.url ?? base;
  if (w.kind == MealLayout.tabs && !u.contains('week=')) {
    final x = Uri.parse(u);
    final wk = isoWeek(day);
    u = x
        .replace(
          queryParameters: {
            ...x.queryParameters,
            'week': '${wk.year}_${wk.week}',
          },
        )
        .toString();
  }
  return mensaUrlForWeek(u, isoWeek(day));
}

/// Seite „Essen · Kind“: gespeicherte Wochen sofort, im Hintergrund neu
/// gelesen (MealFetcher). Lässt sich die Seite des Caterers nicht lesen und
/// ist nichts gespeichert, bleibt der Hinweis mit „Beim Caterer bestellen“
/// (öffnet MensaPage) und „Details zum Abruf“ stehen (seit 9420).
class MealWeekPage extends ConsumerStatefulWidget {
  const MealWeekPage({
    super.key,
    required this.url,
    required this.owner,
    this.childName,
    this.colorIndex = 0,
    this.now,
    this.onSettings,
    this.cancelDay,
    @visibleForTesting this.skipRead = false,
  });

  /// Nach dem ersten Lesen gleich die Rückfrage „Abbestellen?“ für diesen
  /// Tag öffnen (Hinweis „Essen abbestellen“ an einem Krankheitstag,
  /// Wunsch 05.11.26). Abbestellt wird erst nach der Bestätigung. Grenze:
  /// Ohne „In der App bestellen“ (mealOrderInApp) oder wenn der Tag nicht
  /// mehr abbestellbar ist, nur ein Hinweis – die Woche steht trotzdem da.
  final DateTime? cancelDay;

  /// Tests: nichts lesen (keine eingebettete Ansicht), als wäre der Abruf
  /// ohne Ergebnis zu Ende.
  final bool skipRead;

  /// Zahnrad oben rechts: Caterer, Zugang und Erinnerung dieses Kindes
  /// (editMensa). true = Adresse geändert – dann passt diese Woche nicht
  /// mehr und die Seite schließt sich. null = nur die Erinnerung (Glocke,
  /// wie bis 9467).
  final Future<bool> Function()? onSettings;

  final String url;
  final String owner;
  final String? childName;
  final int colorIndex;

  /// Nur Tests.
  final DateTime? now;

  @override
  ConsumerState<MealWeekPage> createState() => _MealWeekPageState();
}

class _MealWeekPageState extends ConsumerState<MealWeekPage> with KeepOnLaunch {
  /// Während des Bestellens nicht schließen (wie PopScope in build).
  @override
  bool get keepOnLaunch => _job != null;

  late final DateTime _now = widget.now ?? DateTime.now();
  final _cache = MealCache.instance;
  DateTime? _shown;
  String? _fetch;
  DateTime? _want;
  int _count = 2;
  int _round = 0;

  DateTime get _thisWeek => schoolWeek(_now).first;

  bool get _inApp => _cache.demo != null || mealOrderInApp(_cache.settings);

  /// Zuletzt gelesene Wochenseite statt Startseite (mealBaseUrl).
  String get _base => mealBaseUrl(widget.url, _entry);

  /// Nur Wochen der eingetragenen Seite (mealEntryFor, Rückmeldung
  /// 01.11.26): Sonst stand nach dem Korrigieren einer falsch eingetragenen
  /// Adresse weiter die Übersicht des Geschwisters hier.
  MealEntry? get _entry => _cache.ofSite(widget.owner, widget.url);

  /// Noch offene Rückfrage aus [MealWeekPage.cancelDay].
  late DateTime? _autoCancel = widget.cancelDay;

  @override
  void initState() {
    super.initState();
    try {
      _cache.attach(ref.read(sharedOverAccountSettingsProvider));
    } catch (_) {}
    if (widget.cancelDay case final d?) _shown = schoolWeek(d).first;
    _refresh();
    // Demo liest nichts – Rückfrage gleich nach dem ersten Bild.
    if (_demo) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryCancel());
    }
  }

  /// Rückfrage für [_autoCancel], sobald der frische Stand da ist (nach dem
  /// Lesen, MealFetcher.onDone). Ursache: Erst der neue Stand sagt, ob noch
  /// bestellt und die Frist offen ist; _change lehnt während des Lesens ab.
  void _tryCancel() {
    final day = _autoCancel;
    if (day == null || !mounted) return;
    _autoCancel = null;
    void tell(String text) => ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(text)));
    final t = context.t;
    for (final w in _weeks) {
      for (final d in w.days) {
        if (dayDiff(d.day, day) != 0) continue;
        // Alter Stand (Lesen gescheitert): keine Rückfrage auf Daten von
        // damals, sondern derselbe Hinweis wie über der Woche (Nachprüfung
        // 06.12.26). Grenze: Abbestellen geht dann nur beim Caterer.
        if (!_fresh(w)) return tell(t.mealNotCurrent);
        if (d.state != MealState.ordered) return tell(t.mealCancelNotOrdered);
        // Frist auch gegen die Uhrzeit beim Öffnen der Seite (_now, Prüfung
        // 06.11.26): Nach einem gescheiterten Lesen (onDone kommt auch dann)
        // wäre canCancel der alte Stand. Grenze: _now ist fest ab dem
        // Öffnen; das Lesen dauert Sekunden.
        final dl = mealCancelDeadline(d.cancelUntil);
        if (!d.canCancel || (dl != null && !_now.isBefore(dl))) {
          return tell(t.mealCancelGone);
        }
        if (!_inApp) return tell(t.mealCancelNotInApp);
        _change(w, d, null);
        return;
      }
    }
    tell(t.mealCancelGone);
  }

  /// Demo: feste Wochen (demo_meals.dart), nichts zu lesen.
  bool get _demo => _cache.demo != null;

  void _refresh() => setState(() {
    if (_demo || widget.skipRead) return;
    _round++;
    _fetch = mensaUrlForWeek(_base, isoWeek(_thisWeek));
    _want = _thisWeek;
    _count = 2;
  });

  /// In dieser Ansicht gelesene Wochen (MealFetcher.onWeek, Ergebnis einer
  /// Bestellung), nach Montag. Ursache (unabhängige Prüfung 06.12.26): Der
  /// Speicher hält nur die drei jüngsten Wochen (MealCache.put) – eine
  /// zurückgeblätterte, gerade gelesene Woche fiel dort sofort heraus, und
  /// die Ansicht blieb auf der alten stehen. Grenze: nur solange die Ansicht
  /// offen ist.
  final _readNow = <DateTime, MealWeek>{};

  void _gotWeek(MealWeek w) {
    _cache.put(widget.owner, [w]);
    _readNow[schoolWeek(w.start).first] = w;
  }

  /// In dieser Ansicht frisch gelesen? Demo: immer (nichts zu lesen).
  bool _fresh(MealWeek w) =>
      _demo || _readNow.containsKey(schoolWeek(w.start).first);

  /// Gespeicherte Wochen, ergänzt um in dieser Ansicht gelesene, die der
  /// Speicher verdrängt hat. Der Speicher gewinnt: Er kann neuer sein
  /// (Bestellung auf der Seite des Caterers, MensaPage._remember;
  /// Nachprüfung 06.12.26 – sonst stand der Tag wieder als offen da).
  List<MealWeek> get _weeks {
    final stored = _entry?.weeks ?? const <MealWeek>[];
    if (_readNow.isEmpty) return stored;
    final by = <DateTime, MealWeek>{
      ..._readNow,
      for (final w in stored) schoolWeek(w.start).first: w,
    };
    return by.values.toList()..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Gewünschte Woche: die geblätterte, sonst die laufende (am Wochenende
  /// die nächste, schoolWeek).
  DateTime get _wanted => _shown ?? _thisWeek;

  /// Die gewünschte Woche, sonst die jüngste davor, sonst die erste danach.
  ///
  /// Bis 9535 die älteste gespeicherte (_weeks.first). Ursache des Fehlers
  /// (Bildschirmfoto 06.12.26): Ließ sich die laufende Woche nicht lesen,
  /// stand im Dezember der Plan vom 9.11. da, als wäre er aktuell. Grenze:
  /// Auch die jüngste gespeicherte Woche kann alt sein – darum der Hinweis
  /// mealNotCurrent über jeder Woche, die diese Ansicht nicht selbst gelesen
  /// hat (_fresh, build).
  MealWeek? get _week {
    final want = _wanted;
    MealWeek? before, after;
    for (final w in _weeks) {
      // Tage von dieser Woche bis zur gewünschten: positiv = liegt davor.
      final d = dayDiff(schoolWeek(w.start).first, want);
      if (d == 0) return w;
      if (d > 0) {
        if (before == null || w.start.isAfter(before.start)) before = w;
      } else if (after == null || w.start.isBefore(after.start)) {
        after = w;
      }
    }
    return before ?? after;
  }

  void _go(MealWeek w, int dir) {
    // Wer blättert, will nicht mehr die Rückfrage von „Heute“ – sie soll
    // nicht Sekunden später über einer anderen Woche aufgehen.
    _autoCancel = null;
    final target = DateTime(w.start.year, w.start.month, w.start.day + 7 * dir);
    setState(() => _shown = schoolWeek(target).first);
    // Auch gespeicherte Wochen neu lesen: Bestellstand und Fristen ändern
    // sich (Bildschirmfoto 27.10.26 – alte Woche ohne „Bestellen“).
    if (!_demo && !widget.skipRead) {
      final link = dir > 0 ? w.next : w.prev;
      if (link != null) {
        setState(() {
          _round++;
          _fetch = Uri.parse(_base).resolve(link).toString();
          _want = schoolWeek(target).first;
          _count = 1;
        });
      }
    }
  }

  /// Testfunktion „In der App bestellen“ hier einschalten – erst nach
  /// Rückfrage, weil es um Geld geht und die App dafür die Knöpfe der
  /// Caterer-Seite drückt (mealOrderInAppKey, mensa_store.dart).
  Future<void> _enableInApp() async {
    final st = _cache.settings;
    if (st == null) return;
    final yes = await confirmMealOrderInApp(context);
    if (yes != true || !mounted) return;
    setMealOrderInApp(st, true);
    setState(() {});
  }

  /// [afterFailure]: aus „Laden fehlgeschlagen“ – nach der Anmeldung zurück
  /// und neu lesen (MensaPage.returnAfterLogin, Rückmeldung 08.11.26).
  ///
  /// [day]: Woche dieses Tages öffnen statt der von [w] – bei altem Stand
  /// die gewünschte (unabhängige Prüfung 06.12.26: sonst öffnete der Knopf
  /// unter „Die Seite des Caterers zeigt den aktuellen“ die alte Woche).
  /// Grenze: Ohne Woche in der Adresse (mensaUrlForWeek) öffnet die zuletzt
  /// gelesene Seite.
  Future<void> _order(
    MealWeek? w, {
    bool afterFailure = false,
    DateTime? day,
  }) async {
    if (blockedInDemo(context)) return;
    await pushFullScreen<void>(
      context,
      (_) => MensaPage(
        url: widget.url,
        open: w == null
            ? (_base == widget.url ? null : mensaWeekUrl(_base, DateTime.now()))
            : mealWeekPageUrl(w, day ?? w.start, _base),
        owner: widget.owner,
        childName: widget.childName,
        returnAfterLogin: afterFailure,
      ),
    );
    if (mounted) _refresh();
  }

  /// Laufender Bestell- bzw. Abbestellvorgang (MealOrderRunner).
  ({MealDay day, MealOption? option, String url})? _job;
  int _jobRound = 0;

  Future<void> _change(MealWeek w, MealDay d, MealOption? o) async {
    // Nicht parallel zu einem Abruf: Beide Ansichten teilen die Anmeldung
    // beim Caterer, und ein Wochenwechsel dort könnte das Speichern in eine
    // andere Woche lenken (Prüfung 27.10.26).
    // Nicht still abbrechen (unabhängige Prüfung 02.11.26): Sonst sah ein
    // Antippen während des Lesens aus wie eine Bestellung ohne Wirkung.
    void tell(String text) => ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(text)));
    if (_job != null || _fetch != null) return tell(context.t.mealBusy);
    if (blockedInDemo(context)) return;
    if (!await confirmMealChange(context, day: d, option: o)) return;
    if (!mounted) return;
    if (_job != null || _fetch != null) return tell(context.t.mealBusy);
    final url = mealWeekPageUrl(w, d.day, _base);
    // Nie auf einer anderen Seite als der eingetragenen bestellen
    // (mealEntryFor, Rückmeldung 01.11.26).
    if (!mensaSameSite(widget.url, url)) {
      return tell(context.t.mealChangeNotDone);
    }
    setState(() {
      _jobRound++;
      _job = (day: d, option: o, url: url);
    });
  }

  void Function(MealOrderResult) _onResultFor(int round) =>
      (r) => _done(round, r);

  void _done(int round, MealOrderResult r) {
    final job = _job;
    // Nur das Ergebnis des laufenden Vorgangs zählt.
    if (!mounted || job == null || round != _jobRound) return;
    final shown = _week;
    if (r.week case final w?) _gotWeek(w);
    setState(() => _job = null);
    final t = context.t;
    final dish = job.option?.name ?? job.day.ordered?.name ?? '';
    final text = switch (r.outcome) {
      MealOrderOutcome.ok =>
        job.option == null ? t.mealCancelDone(dish) : t.mealOrderDone(dish),
      MealOrderOutcome.notDone => [t.mealChangeNotDone, ?r.message].join('\n'),
      MealOrderOutcome.unclear => [t.mealChangeFailed, ?r.message].join('\n'),
    };
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: Duration(seconds: r.ok ? 4 : 10),
        action: r.ok
            ? null
            : SnackBarAction(
                label: t.mealOpenCaterer,
                // Die Meldung kann die Seite überdauern (10 s, äußerer
                // ScaffoldMessenger) – dann nichts mehr öffnen.
                onPressed: () {
                  if (mounted) _order(shown);
                },
              ),
      ),
    );
  }

  /// Seite nicht lesbar: merken; ohne gespeicherte Wochen bleibt der
  /// Hinweis mit „Beim Caterer bestellen“ und „Details“ stehen.
  ///
  /// Bis 9419 ersetzte sich die Ansicht dann gleich durch MensaPage. Grenze
  /// der Änderung (27.10.26): Für einen unbekannten Caterer ist das jedes
  /// Mal ein Tipp mehr (Heute öffnet seit 9421 immer diese Ansicht). Dafür
  /// bleibt der Verlauf des Abrufs (MealTrace) sichtbar, um Fehler auf dem
  /// Gerät zu finden.
  void _unreadable() => _cache.markUnreadable(widget.owner);

  bool _details = false;

  /// Hinweis über einer Woche mit altem Stand (stale in build) samt
  /// „Details zum Abruf“ wie bei „Laden fehlgeschlagen“. Ursache: Bis 9535
  /// sah ein alter Stand aus wie ein aktueller, und der Abrufverlauf
  /// (MealTrace) war nur ohne jede gespeicherte Woche erreichbar – die
  /// Ursache eines gescheiterten Lesens blieb auf dem Gerät unsichtbar.
  Widget _notCurrent(Kit k, ForkL10n t) {
    final trace = MealTrace.of(widget.owner);
    return Container(
      padding: const EdgeInsets.all(Sp.l),
      decoration: BoxDecoration(
        color: k.p.inset,
        borderRadius: BorderRadius.circular(Rad.panel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.mealNotCurrent, style: k.body),
          if (trace.isNotEmpty) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _details = !_details),
                child: Text(t.mealFetchDetails),
              ),
            ),
            if (_details) SelectableText(trace.join('\n'), style: k.trace),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final name = widget.childName;
    final fetch = _fetch;
    // Während des Bestellens nicht verlassen: sonst bliebe offen, ob die
    // Seite des Caterers die Bestellung angenommen hat.
    return PopScope(
      canPop: _job == null,
      child: Scaffold(
        backgroundColor: k.p.bg,
        appBar: AppBar(
          backgroundColor: k.p.bg,
          surfaceTintColor: k.p.bg,
          title: Text(
            name == null || name.isEmpty
                ? t.mealWeekTitle
                : t.mealWeekTitleFor(name),
            style: k.section,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (widget.onSettings case final open?)
              IconButton(
                tooltip: t.mealHubSettings,
                icon: const Icon(Icons.settings_outlined),
                onPressed: _job != null
                    ? null
                    : () async {
                        final changed = await open();
                        if (!mounted) return;
                        if (changed) {
                          Navigator.of(context).maybePop();
                        } else {
                          setState(() {});
                        }
                      },
              )
            else
              IconButton(
                tooltip: t.mealRemindTitle,
                icon: const Icon(Icons.notifications_outlined),
                onPressed: () async {
                  await showMealRemindSheet(context, widget.owner);
                  if (mounted) setState(() {});
                },
              ),
          ],
          bottom: fetch == null && _job == null
              ? null
              : const PreferredSize(
                  preferredSize: Size.fromHeight(Sz.progress),
                  child: LinearProgressIndicator(minHeight: Sz.progress),
                ),
        ),
        // Abruf und Bestellung arbeiten in eingebetteten Ansichten in
        // voller Größe HINTER der Seite (hiddenWebView, meal_fetcher.dart);
        // die deckende Fläche darüber verbirgt sie.
        body: Stack(
          children: [
            if (_job case final j?)
              Positioned.fill(
                child: MealOrderRunner(
                  key: ValueKey('job$_jobRound'),
                  url: j.url,
                  owner: widget.owner,
                  day: j.day.day,
                  option: j.option,
                  onResult: _onResultFor(_jobRound),
                ),
              ),
            if (fetch != null)
              Positioned.fill(
                child: MealFetcher(
                  key: ValueKey('$_round:$fetch'),
                  url: fetch,
                  owner: widget.owner,
                  want: _want,
                  weeks: _count,
                  onWeek: _gotWeek,
                  onUnreadable: _unreadable,
                  onDone: () {
                    if (mounted) setState(() => _fetch = null);
                    if (mounted && _autoCancel != null) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _tryCancel(),
                      );
                    }
                  },
                ),
              ),
            Positioned.fill(
              key: const ValueKey('page'),
              child: ColoredBox(
                color: k.p.bg,
                child: ValueListenableBuilder(
                  valueListenable: _cache.notifier,
                  builder: (context, _, _) {
                    final w = _week;
                    // Alter Stand: Es liest nichts mehr, und diese Woche hat
                    // die Ansicht nicht selbst gelesen (_fresh) – Abruf
                    // gescheitert, abgelaufen oder die Woche fehlte
                    // (Bildschirmfoto 06.12.26: Plan vom 9.11. im
                    // Dezember). Dann Hinweis mit Abrufverlauf und keine
                    // Knöpfe zum Bestellen, Abbestellen oder Einschalten,
                    // denn Fristen und „bestellbar“ stammen von damals.
                    // Grenze: Zeigt der Caterer statt der gewünschten eine
                    // andere Woche und die ist frisch gelesen, gibt es
                    // keinen Hinweis – der Kopf nennt die Daten.
                    final stale = w != null && fetch == null && !_fresh(w);
                    if (w != null) {
                      return MealWeekView(
                        week: w,
                        notice: stale ? _notCurrent(k, t) : null,
                        now: _now,
                        colorIndex: widget.colorIndex,
                        onPrev: w.prev == null || _job != null
                            ? null
                            : () => _go(w, -1),
                        onNext: w.next == null || _job != null
                            ? null
                            : () => _go(w, 1),
                        onOrder: () => _order(w, day: stale ? _wanted : null),
                        // Während eines Vorgangs keine weiteren Knöpfe;
                        // ohne „In der App bestellen“ (mealOrderInApp)
                        // gar keine – dann „Beim Caterer bestellen“.
                        onOrderOption:
                            _job != null || fetch != null || !_inApp || stale
                            ? null
                            : (d, o) => _change(w, d, o),
                        onCancel:
                            _job != null || fetch != null || !_inApp || stale
                            ? null
                            : (d) => _change(w, d, null),
                        // Hinweis nur, solange die Testfunktion aus ist
                        // (im Demo-Modus gilt sie als an, _inApp) und es
                        // einen Speicherort gibt (settings). Während eines
                        // Lesevorgangs (fetch) bleibt er sichtbar – die
                        // Knöpfe kommen dann nach dem Lesen, weil
                        // onOrderOption an fetch hängt. _job nur als Schutz:
                        // Vorgänge entstehen nur mit eingeschalteter Funktion.
                        onEnableInApp:
                            _inApp ||
                                _cache.settings == null ||
                                _job != null ||
                                stale
                            ? null
                            : _enableInApp,
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.all(Sp.page),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(Sp.xl),
                          child: Text(
                            fetch == null ? t.mealLoadFailed : t.mealLoading,
                            style: k.meta,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (fetch == null)
                          FilledButton.icon(
                            onPressed: () => _order(null, afterFailure: true),
                            icon: const Icon(Icons.open_in_new),
                            label: Text(t.mealOrderAtCaterer),
                          ),
                        if (fetch == null &&
                            MealTrace.of(widget.owner).isNotEmpty) ...[
                          const SizedBox(height: Sp.m),
                          TextButton(
                            onPressed: () =>
                                setState(() => _details = !_details),
                            child: Text(t.mealFetchDetails),
                          ),
                          if (_details)
                            SelectableText(
                              MealTrace.of(widget.owner).join('\n'),
                              style: k.trace,
                            ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bestellte Essen einer Woche im Stil der App (mensa_week.dart).
///
/// Ursache (Wunsch 26.10.26, „Kantine Schritt 2“): Die Seite des Caterers
/// war in der App schwer lesbar. Hier steht je Tag nur, was zählt: bestellt
/// (Gericht, Menülinie, Abbestellfrist), nichts bestellt (noch möglich bzw.
/// Frist vorbei) oder keine Essensausgabe.
///
/// Aufbau (Rückmeldung 27.10.26, „Kopf- und Fußzeile fixieren“): Woche und
/// Guthaben stehen fest oben, „Beim Caterer bestellen“ fest unten über der
/// Systemleiste (SafeArea); nur die Tage scrollen. Vorher lief beides mit
/// und der Knopf lag halb unter der Gestenleiste.
///
/// Farbstreifen links wie in der Terminliste (event_list.dart): Kinderfarbe
/// = bestellt, Gelb = nichts bestellt, aber noch möglich (Essen ist laut
/// Farbregel Gelb), Grau = vorbei bzw. geschlossen.
///
/// Bestellen und Abbestellen je Tag über [onOrderOption]/[onCancel]
/// (MealOrderRunner); „Seite des Caterers“ bzw. „Beim Caterer bestellen“
/// öffnet die Seite für diese Woche ([onOrder]).
class MealWeekView extends StatelessWidget {
  const MealWeekView({
    super.key,
    required this.week,
    required this.now,
    required this.colorIndex,
    this.onPrev,
    this.onNext,
    this.onOrder,
    this.onOrderOption,
    this.onCancel,
    this.onEnableInApp,
    this.notice,
  });

  /// Hinweis über den Tagen (MealWeekPage._notCurrent); null = keiner.
  final Widget? notice;

  /// Hinweis „In der App bestellen einschalten“ unter „Bestellen oder
  /// ändern“; null = kein Hinweis. Ursache (Rückmeldung 14.11.26): Der
  /// Schalter (mealOrderInApp) stand nur unter Mehr → Essen und Caterer –
  /// mit „aus“ ließ sich hier kein Gericht wählen, ohne dass die App sagte,
  /// warum. null, wenn die Funktion an ist, im Demo-Modus oder ohne
  /// Einstellungen (Bedingung in MealWeekPage, onEnableInApp).
  final VoidCallback? onEnableInApp;

  /// Gericht bestellen bzw. Tag abbestellen in der App (Entwurf 27.10.26);
  /// null = keine Knöpfe, nur „Beim Caterer bestellen“.
  final void Function(MealDay day, MealOption option)? onOrderOption;
  final void Function(MealDay day)? onCancel;

  final MealWeek week;
  final DateTime now;
  final int colorIndex;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onOrder;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final balance = week.balance;
    // Unter 15 €: gelb mit „bitte Geld überweisen“ (mensa_store.dart).
    final low = (week.balanceValue ?? mealLowBalance) < mealLowBalance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kopf: fest.
        Container(
          color: k.p.bg,
          padding: const EdgeInsets.fromLTRB(Sp.s, 0, Sp.s, Sp.s),
          child: Row(
            children: [
              IconButton(
                tooltip: t.prevWeek,
                onPressed: onPrev,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        week.label,
                        style: k.cardSection,
                        maxLines: 1,
                      ),
                    ),
                    if (balance != null)
                      Text(
                        low
                            ? '${t.mealBalance(balance)} · ${t.mealTransferShort}'
                            : t.mealBalance(balance),
                        style: low ? k.boxText(k.p.change) : k.meta,
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: t.nextWeek,
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        Container(height: Sz.frame, color: k.p.line),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Sp.page, Sp.m, Sp.page, Sp.m),
            children: [
              if (notice case final n?) ...[n, const SizedBox(height: Sp.m)],
              for (final (i, d) in week.days.indexed) ...[
                if (i > 0) const SizedBox(height: Sp.s),
                _MealRow(
                  day: d,
                  now: now,
                  colorIndex: colorIndex,
                  onOrderOption: onOrderOption,
                  onCancel: onCancel,
                ),
              ],
            ],
          ),
        ),
        // Fuß: fest, über der Gesten- bzw. Navigationsleiste.
        if (onOrder != null)
          Container(
            decoration: BoxDecoration(
              color: k.p.bg,
              border: Border(
                top: BorderSide(color: k.p.line, width: Sz.frame),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Sp.page,
                  Sp.m,
                  Sp.page,
                  Sp.m,
                ),
                // Bestellt die App selbst, ist die Seite des Caterers nur
                // noch der Ausweg (umrandet statt gefüllt).
                child: onOrderOption != null
                    ? OutlinedButton.icon(
                        onPressed: onOrder,
                        icon: const Icon(Icons.open_in_new),
                        label: Text(t.mealOpenCaterer),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // „Beim Caterer“ statt „Bestellen oder ändern“:
                          // Sonst las sich der Knopf wie Bestellen in der App
                          // und der Hinweis darunter blieb unklar
                          // (Rückmeldung 15.11.26).
                          FilledButton.icon(
                            onPressed: onOrder,
                            icon: const Icon(Icons.open_in_new),
                            label: Text(t.mealOrderAtCaterer),
                          ),
                          if (onEnableInApp != null)
                            TextButton.icon(
                              onPressed: onEnableInApp,
                              icon: Icon(
                                Icons.science_outlined,
                                color: k.link.color,
                              ),
                              label: Text(t.mealInAppEnable, style: k.link),
                            ),
                        ],
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

/// „29.10.26 08:30“ → „08:30“, wenn es der Tag des Essens ist.
String _shortUntil(String until, DateTime day) {
  final m = RegExp(
    r'^(\d{1,2})\.(\d{1,2})\.\d{2,4}\s+(\d{1,2}:\d{2})$',
  ).firstMatch(until.trim());
  if (m == null) return until;
  if (int.parse(m[1]!) == day.day && int.parse(m[2]!) == day.month) {
    return m[3]!;
  }
  return until;
}

/// Ein Tag. Offene Tage („Nichts bestellt“) zeigen nur die Zahl der
/// Gerichte zur Wahl und klappen auf Antippen auf. Ursache (Bildschirmfoto
/// 27.10.26): Mit drei Gerichten je Tag ausgeschrieben war eine Woche
/// mehrere Bildschirme lang, und das Bestellte ging darin unter.
class _MealRow extends StatefulWidget {
  const _MealRow({
    required this.day,
    required this.now,
    required this.colorIndex,
    this.onOrderOption,
    this.onCancel,
  });

  final void Function(MealDay day, MealOption option)? onOrderOption;
  final void Function(MealDay day)? onCancel;

  final MealDay day;
  final DateTime now;
  final int colorIndex;

  @override
  State<_MealRow> createState() => _MealRowState();
}

class _MealRowState extends State<_MealRow> {
  var _open = false;

  /// Offener Tag in drei Ebenen (Rückmeldung 27.10.26: „stärker
  /// differenzieren“): „Nichts bestellt“ mit gelber Marke „noch
  /// bestellbar“ in einer Zeile, darunter in Linkfarbe die Zahl zur Wahl
  /// mit Pfeil; aufgeklappt die Gerichte in einem Kasten über die ganze
  /// Kartenbreite (Rückmeldung 27.10.26 früh: „Platz nicht optimal
  /// genutzt“ – vorher standen Kasten und Pfeil neben der Datumsspalte).
  Widget _pill(Kit k, ForkL10n t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Sp.s, vertical: Sp.xxs),
    decoration: BoxDecoration(
      color: k.p.change.bg,
      borderRadius: BorderRadius.circular(Rad.pill),
    ),
    child: Text(
      t.mealStillOpen,
      style: k.tileCaption.copyWith(color: k.p.change.ink),
    ),
  );

  Widget _openBox(Kit k, ForkL10n t, MealDay d) => Container(
    decoration: BoxDecoration(
      color: k.p.inset,
      borderRadius: BorderRadius.circular(Rad.bar),
    ),
    padding: const EdgeInsets.only(left: Sp.m, right: Sp.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, x) in d.options.indexed) ...[
          if (i > 0) Container(height: Sz.frame, color: k.p.line),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.s),
            // Aufbau (Wunsch 27.10.26): rechts der Preis direkt über einem
            // umrandeten „Bestellen“. Zwei Zeilen statt zwei Spalten: Die
            // Menülinie (Großbuchstaben, gesperrt) läuft bis zum Preis über
            // fast die ganze Breite – in einer schmalen linken Spalte brach
            // „VEGETARISCHER BRATLING“ um (Entwurf 27.10.26). Grenze: Sehr
            // lange Linien brechen weiterhin um.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        x.line.isEmpty ? '' : upperFor(t, x.line),
                        style: k.planNowLabel,
                      ),
                    ),
                    if (_nbsp(x.price) case final p?) ...[
                      const SizedBox(width: Sp.s),
                      Text(p, style: k.planNowLabel),
                    ],
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: Text(x.name, style: k.planMeta(k.p.ink))),
                    if (x.orderable && widget.onOrderOption != null) ...[
                      const SizedBox(width: Sp.m),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, Sz.buttonTiny),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Sp.l,
                            vertical: Sp.xs,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(color: k.p.onNavSelected),
                        ),
                        onPressed: () => widget.onOrderOption!(d, x),
                        child: Text(t.mealOrderAction, style: k.link),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final d = widget.day;
    final today = dayDiff(widget.now, d.day) == 0;
    final accent = switch (d.state) {
      MealState.ordered => k.kid(widget.colorIndex).accent,
      MealState.open => k.p.change.dot,
      MealState.missed || MealState.closed => k.p.faint,
    };
    final o = d.ordered;
    final until = d.cancelUntil;
    final canOpen = d.state == MealState.open && d.options.isNotEmpty;
    final lines = <String>[];
    final List<Widget> content;
    switch (d.state) {
      case MealState.ordered:
        lines.add(
          [
            if (o!.line.isNotEmpty) o.line,
            t.mealOrdered,
            if (until != null) t.mealCancelUntil(_shortUntil(until, d.day)),
          ].join(' · '),
        );
        if (d.sides.isNotEmpty) {
          lines.add(t.mealSides(d.sides.map((s) => s.name).join(', ')));
        }
        content = [
          Text(o.name, style: k.planSubject(k.p.ink)),
          for (final l in lines) Text(l, style: k.planMeta(k.p.muted)),
          // Umrandet wie „Bestellen“ (Rückmeldung 02.11.26: vorher nur
          // roter Text, als Befehl kaum erkennbar); Rahmen in Ausfallfarbe.
          if (d.canCancel && widget.onCancel != null) ...[
            const SizedBox(height: Sp.s),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, Sz.buttonTiny),
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.l,
                    vertical: Sp.xs,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide(color: k.p.cancel.ink),
                ),
                onPressed: () => widget.onCancel!(d),
                child: Text(
                  t.mealCancelAction,
                  style: k.link.copyWith(color: k.p.cancel.ink),
                ),
              ),
            ),
          ],
        ];
      case MealState.open:
        content = [
          Wrap(
            spacing: Sp.s,
            runSpacing: Sp.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(t.mealNothing, style: k.planSubject(k.p.change.ink)),
              _pill(k, t),
            ],
          ),
          if (d.options.isNotEmpty) ...[
            const SizedBox(height: Sp.xxs),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.mealChoices(d.options.length),
                  style: k.planMeta(k.p.onNavSelected),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: Sz.icon,
                  color: k.p.onNavSelected,
                ),
              ],
            ),
          ],
        ];
      case MealState.missed:
        content = [
          Text(t.mealNothing, style: k.planSubject(k.p.muted)),
          Text(t.mealMissed, style: k.planMeta(k.p.muted)),
        ];
      case MealState.closed:
        content = [
          Text(d.note ?? t.mealClosed, style: k.planSubject(k.p.muted)),
        ];
    }
    final head = Padding(
      padding: const EdgeInsets.all(Sp.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: Sz.slotColumn,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  today ? t.dayToday : formatDate(t, 'ccc', d.day),
                  style: k.timeStart,
                ),
                Text(formatDate(t, t.dateDayMonth, d.day), style: k.timeEnd),
              ],
            ),
          ),
          const SizedBox(width: Sp.s),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: content,
            ),
          ),
        ],
      ),
    );
    return Material(
      color: k.p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Rad.row),
        side: today
            ? BorderSide(color: k.p.onNavSelected, width: Sz.frame)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: Sp.xs, color: accent),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (canOpen)
                    InkWell(
                      onTap: () => setState(() => _open = !_open),
                      child: head,
                    )
                  else
                    head,
                  if (canOpen && _open)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Sp.m, 0, Sp.m, Sp.m),
                      child: _openBox(k, t, d),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rückfrage vor dem Bestellen bzw. Abbestellen in der App; true = ja.
///
/// Ursache (Entwurf 27.10.26): Bestellen kostet Geld und geht auf der Seite
/// des Caterers – deshalb immer mit Tag, Linie, Gericht und Preis bestätigen.
Future<bool> confirmMealChange(
  BuildContext context, {
  required MealDay day,
  MealOption? option,
}) async {
  final cancel = option == null;
  final o = option ?? day.ordered;
  final r = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: Kit.of(context).p.card,
    builder: (sheet) {
      final k = Kit.of(sheet);
      final t = sheet.t;
      final until = day.cancelUntil;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Sp.xl, 0, Sp.xl, Sp.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                cancel ? t.mealCancelTitle : t.mealOrderTitle,
                style: k.sheetTitle,
              ),
              const SizedBox(height: Sp.m),
              Text(
                [
                  formatDate(t, t.dateShort, day.day),
                  if (o != null && o.line.isNotEmpty) o.line,
                ].join(' · '),
                style: k.meta,
              ),
              if (o != null) Text(o.name, style: k.planSubject(k.p.ink)),
              if (!cancel && o?.price != null)
                Text(_nbsp(o!.price)!, style: k.meta),
              if (until != null && cancel)
                Text(t.mealCancelUntil(until), style: k.meta),
              const SizedBox(height: Sp.m),
              Text(t.mealChangeHint, style: k.meta),
              const SizedBox(height: Sp.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheet).pop(false),
                      child: Text(t.cancel),
                    ),
                  ),
                  const SizedBox(width: Sp.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheet).pop(true),
                      child: Text(
                        cancel ? t.mealCancelAction : t.mealOrderAction,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return r ?? false;
}

/// Preis ohne Umbruch zwischen Betrag und „€“. Ursache (Bildschirmfoto
/// 27.10.26): Bei langen Menülinien („VEGETARISCHER BRATLING · 3,00 €“)
/// stand das „€“ allein in der nächsten Zeile.
String? _nbsp(String? price) => price?.replaceAll(' ', '\u00A0');

/// Rückfrage vor dem Einschalten von „In der App bestellen“ (Hinweis im
/// Wochenplan, Rückmeldung 14.11.26). true = einschalten.
Future<bool> confirmMealOrderInApp(BuildContext context) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: Kit.of(context).p.card,
    builder: (sheet) {
      final k = Kit.of(sheet);
      final t = sheet.t;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Sp.xl, 0, Sp.xl, Sp.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.mealInAppTitle, style: k.sheetTitle),
              const SizedBox(height: Sp.m),
              // Haftung vorn und hervorgehoben (Rückmeldung 14.11.26 zum
              // Entwurf: kürzer, stärker auf „ohne Haftung“ hinweisen).
              Text(t.mealInAppWarn, style: k.planSubject(k.p.ink)),
              const SizedBox(height: Sp.s),
              Text(t.mealInAppBody, style: k.meta),
              const SizedBox(height: Sp.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheet).pop(false),
                      child: Text(t.cancel),
                    ),
                  ),
                  const SizedBox(width: Sp.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheet).pop(true),
                      child: Text(t.mealInAppOn),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return r == true;
}
