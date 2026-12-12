import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mensa.dart' show isoWeek;
import '../../name_repair.dart' show replacementChar;
import '../calendar/event_list.dart';
import '../kid_chips.dart';
import '../kit.dart';
import '../pinned_page.dart';
import '../today/today_model.dart' show ChangeKind, WeekItem, minutesOf;
import '../today/today_page.dart' show schoolWeek, dayDiff, weekdayShort;
import 'plan_model.dart';
import '../../l10n/slot_text.dart';

/// Tag und Woche zeigen Stunden, [events] die Termine der Schule.
enum PlanView { day, week, events }

/// Schulwoche [offset] Wochen vor (+) bzw. zurück (−) ab der von [now].
///
/// Kalendertage statt Duration. Ursache (Prüfung 27.10.26): `now.add(7 ×
/// 24 h)` über eine Zeitumstellung verschiebt die Uhrzeit um eine Stunde –
/// Freitag 23:30 wurde zu Samstag 0:30, schoolWeek sprang dann eine Woche
/// zu weit (Samstag zählt zur nächsten Woche).
List<DateTime> weekAtOffset(DateTime now, int offset) =>
    schoolWeek(DateTime(now.year, now.month, now.day + 7 * offset));

/// Bereich „Kalender“ im Stil A + C: Stunden je Kind als Tag oder Woche
/// (mit Gruppenwahl), dazu die Termine der Schule als Liste. Ursache für die
/// Zusammenlegung (Konzept 17.10.26): Plan und Termine sind beide „was ist
/// wann“ und überschnitten sich als eigene Bereiche.
class PlanPage extends StatefulWidget {
  const PlanPage({
    super.key,
    required this.plans,
    required this.now,
    this.initialChoices = const {},
    this.onChoicesChanged,
    this.autoChoices = const {},
    this.initialNames = const {},
    this.onNamesChanged,
    this.events,
    this.onRefresh,
    this.plansForWeek,
    this.onEditTimes,
    this.selectedKid,
    this.onSelectKid,
    this.showAll = false,
    this.onSelectAll,
    this.viewRequest,
    this.dayRequest,
    this.freeDays = const {},
    this.dayNotes = const {},
    this.notices = const [],
    this.courseOfLesson,
    this.courseOfEvent,
  });

  /// Kursseite zur Stunde [lesson] des Kindes [kid] (Index in [plans]);
  /// null = kein passender Kurs. Wunsch 11.12.26: In Tag und Woche öffnet
  /// das Antippen einer Stunde direkt den Kurs. Ohne Kurs wie bisher: in Tag
  /// die Stunden-Details, in Woche der Tag. Die Details (Lehrernamen
  /// eintragen) bleiben in Tag über langes Drücken erreichbar.
  final VoidCallback? Function(int kid, PlanLesson lesson)? courseOfLesson;

  /// Kursseite zu einer Arbeit in „Termine“ (EventList.courseOf).
  final VoidCallback? Function(WeekItem item)? courseOfEvent;

  /// Ansicht, die von außen verlangt wird (Heute → „Alle Termine“ setzt
  /// [PlanView.events]); die Seite übernimmt sie und setzt den Wert wieder
  /// auf null. Ursache (Rückmeldung 18.10.26): Der Knopf öffnete den
  /// Kalender in der zuletzt gewählten Ansicht, oft „Tag“.
  final ValueNotifier<PlanView?>? viewRequest;

  /// Tag zur Ansicht „Tag“ aus [viewRequest]; null = heute. Ursache
  /// (Abnahme 26.10.26): Nach Schulschluss zeigt die Heute-Karte den
  /// nächsten Schultag, „Ganzer Tag ›“ muss dann diesen öffnen. Wird wie
  /// [viewRequest] nach der Übernahme auf null gesetzt.
  final ValueNotifier<DateTime?>? dayRequest;

  /// Schulfreie Tage je Kind (Index in [plans]) → Titel (freeDaysFrom);
  /// die Tagesansicht nennt dann den Grund statt „kein Unterricht“. Die
  /// Pläne selbst sind an diesen Tagen schon leer (planWithSubstitutions).
  final Map<int, Map<DateTime, String>> freeDays;

  /// Nachrichten der Schule je Kind (Index in [plans]) und Tag aus dem
  /// Vertretungsplan (today_from_lanis.dart schoolInfosOf, Wunsch
  /// 12.12.26); stehen in der Tagesansicht über den Stunden.
  final Map<int, Map<DateTime, List<String>>> dayNotes;

  /// Hinweise über dem Inhalt (z. B. „Portal nicht erreichbar“,
  /// stale_notice.dart) – in Tag und Terminen oben in der Liste, in der
  /// Woche zwischen Kopf und Raster.
  final List<Widget> notices;

  /// Von außen gewähltes Kind (Index in [plans], FamilyData); null = eigene
  /// Wahl der Seite.
  final int? selectedKid;
  final ValueChanged<int>? onSelectKid;

  /// Gemeinsame Wahl „Alle“ (FamilyData.showAll) für „Termine“; Tag und
  /// Woche zeigen immer ein Kind ([selectedKid]). Ohne [onSelectAll]
  /// (Tests, eine Familie ohne FamilyScope) eigene Wahl in „Termine“.
  final bool showAll;
  final VoidCallback? onSelectAll;

  /// Stundenzeiten des Kindes [kid] (Index in [plans]) eintragen; null =
  /// ohne Knopf (Vorschau, Tests).
  final void Function(int kid)? onEditTimes;

  final List<KidPlan> plans;

  /// Pläne für eine andere Woche (Vertretungen jener Tage); null = immer
  /// [plans]. Gleiche Reihenfolge und Länge wie [plans].
  final List<KidPlan> Function(List<DateTime> week)? plansForWeek;
  final DateTime now;

  /// Termine der Schule für die Ansicht „Termine“; null = Ansicht fehlt
  /// (Schule ohne Kalender).
  final List<WeekItem>? events;

  /// Ziehen zum Aktualisieren (Tag und Termine); null = ohne.
  final Future<void> Function()? onRefresh;

  /// Automatisch erkannte Gruppen je Kind (autoGroupChoice); die eigene Wahl
  /// geht vor, siehe effectiveChoice.
  final Map<int, GroupChoice> autoChoices;

  /// Von Hand eingetragene Lehrernamen je Kind (Kürzel → Name).
  final Map<int, Map<String, String>> initialNames;
  final void Function(Map<int, Map<String, String>> names)? onNamesChanged;

  /// Gewählte Gruppen je Kind (Index in [plans]).
  final Map<int, GroupChoice> initialChoices;

  /// Meldet jede neue Gruppenwahl nach außen (Vorschau: bleibt beim
  /// Wechsel der Leiste erhalten; später: Speicherung je Konto).
  final void Function(Map<int, GroupChoice> choices)? onChoicesChanged;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  int _kid = 0;
  PlanView _view = PlanView.day;

  /// Filter in „Termine“ ohne gemeinsame Wahl: -1 = alle Kinder, sonst Index
  /// in [PlanPage.plans].
  int _eventsKid = -1;

  /// Filter in „Termine“: gemeinsame Wahl (Kind oder „Alle“), sonst die
  /// eigene. Ursache (Rückmeldung 20.10.26): Die eigene Wahl sprang beim
  /// Öffnen von „Termine“ auf „Alle“, während die anderen Reiter ein Kind
  /// zeigten.
  int get _eventsSel =>
      widget.onSelectAll == null ? _eventsKid : (widget.showAll ? -1 : _kid);
  late int _day;
  late final Map<int, GroupChoice> _choices = {
    for (final e in widget.initialChoices.entries) e.key: {...e.value},
  };
  late final Map<int, Map<String, String>> _names = {
    for (final e in widget.initialNames.entries) e.key: {...e.value},
  };

  /// Wochen vor (+) bzw. zurück (−) ab der Schulwoche von [PlanPage.now].
  /// Ursache (Rückmeldung 17.10.26): Vorher war nur die laufende bzw.
  /// kommende Woche erreichbar. Grenze: Der Stundenplan gilt für jede Woche
  /// gleich (Portal: „gültig ab …“); Ferien und künftige Planwechsel kennt
  /// die App nicht, Vertretungen nur, soweit das Portal sie schon zeigt.
  int _weekOffset = 0;

  List<DateTime> get _week => weekAtOffset(widget.now, _weekOffset);

  List<KidPlan> get _plans => _weekOffset == 0
      ? widget.plans
      : (widget.plansForWeek?.call(_week) ?? widget.plans);

  void _shiftWeek(int by) => setState(() {
    _weekOffset += by;
    _day = _weekOffset == 0 ? (_todayIndex ?? 0) : 0;
  });

  Future<void> _pickWeek() async {
    final first = DateTime(widget.now.year - 1, widget.now.month);
    final last = DateTime(widget.now.year + 1, widget.now.month, 28);
    final initial = _week[_day];
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first
          : (initial.isAfter(last) ? last : initial),
      firstDate: first,
      lastDate: last,
      helpText: context.t.pickWeek,
    );
    if (picked == null || !mounted) return;
    final base = schoolWeek(widget.now).first;
    final target = schoolWeek(picked).first;
    setState(() {
      _weekOffset = (dayDiff(base, target) / 7).round();
      _day = picked.weekday <= 5 ? picked.weekday - 1 : 0;
    });
  }

  /// Index des heutigen Tages in [_week], sonst null (Wochenende).
  int? get _todayIndex {
    for (var i = 0; i < 5; i++) {
      if (dayDiff(_week[i], widget.now) == 0) return i;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _day = _todayIndex ?? 0;
    _kid = _validKid(widget.selectedKid) ?? 0;
    widget.viewRequest?.addListener(_onRequest);
    _takeRequest();
  }

  @override
  void dispose() {
    widget.viewRequest?.removeListener(_onRequest);
    super.dispose();
  }

  void _onRequest() {
    if (widget.viewRequest?.value != null) setState(_takeRequest);
  }

  /// Verlangte Ansicht übernehmen; „Termine“ beginnt dann mit allen Kindern.
  void _takeRequest() {
    final r = widget.viewRequest;
    final v = r?.value;
    if (r == null || v == null) return;
    if (v != PlanView.events || widget.events != null) _view = v;
    // „Tag“ von „Heute“: immer der heutige Tag der laufenden Woche.
    if (v == PlanView.day) {
      final want = widget.dayRequest?.value;
      widget.dayRequest?.value = null;
      if (want == null) {
        _weekOffset = 0;
        _day = _todayIndex ?? 0;
      } else {
        final base = schoolWeek(widget.now).first;
        _weekOffset = (dayDiff(base, schoolWeek(want).first) / 7).round();
        _day = want.weekday <= 5 ? want.weekday - 1 : 0;
      }
    }
    if (v == PlanView.events && widget.onSelectAll == null) _eventsKid = -1;
    r.value = null;
  }

  int? _validKid(int? i) =>
      i != null && i >= 0 && i < widget.plans.length ? i : null;

  @override
  void didUpdateWidget(covariant PlanPage old) {
    super.didUpdateWidget(old);
    if (old.viewRequest != widget.viewRequest) {
      old.viewRequest?.removeListener(_onRequest);
      widget.viewRequest?.addListener(_onRequest);
      _takeRequest();
    }
    if (_eventsKid >= widget.plans.length) _eventsKid = -1;
    final k = _validKid(widget.selectedKid);
    if (k != null && k != _kid) _kid = k;
    if (_kid >= widget.plans.length) _kid = 0;
    // Eigene Namen von anderswo übernehmen (Prüfbefund 10.11.26): „Name
    // korrigieren“ in „Neue Nachricht“ ändert sie, während diese Seite im
    // Reiterstapel weiterlebt. Ohne Abgleich zeigte sie den alten Namen und
    // schrieb ihn beim nächsten eigenen Eintrag (onNamesChanged, ganze Map)
    // zurück. LiveSnapshot.ownNames ist nach jeder Änderung ein neues
    // Objekt, daher genügt identical.
    for (final e in widget.initialNames.entries) {
      if (!identical(old.initialNames[e.key], e.value)) {
        _names[e.key] = {...e.value};
      }
    } // Gruppenwahl ebenso (Prüfbefund 12.12.26): Eine im Blatt gewählte
    // Gruppe kann über onChoicesChanged gespeichert werden, während diese
    // Seite schon neu gebaut ist; ohne Abgleich schrieb die nächste Wahl
    // den veralteten Stand zurück. LiveSnapshot.userChoice ist nach jeder
    // Änderung ein neues Objekt (live_data.dart setUserChoice).
    for (final e in widget.initialChoices.entries) {
      if (!identical(old.initialChoices[e.key], e.value)) {
        _choices[e.key] = {...e.value};
      }
    }
  }

  KidPlan get _plan => _plans[_kid].withTeacherNames(_names[_kid] ?? const {});

  /// Eigene Wahl (gespeichert); '' = bewusst alle zeigen.
  GroupChoice get _userChoice => _choices.putIfAbsent(_kid, () => {});
  GroupChoice get _auto => widget.autoChoices[_kid] ?? const {};

  /// Was der Plan tatsächlich anwendet.
  GroupChoice get _choice => effectiveChoice(_auto, _userChoice);

  Future<void> _openGroupSheet(String short) async {
    // Kind beim Öffnen festhalten: Das Blatt liegt im App-Navigator und
    // überlebt einen Neuaufbau dieser Seite (live_plan_page.dart schlüsselt
    // PlanPage nach den gezeigten Konten, z. B. wenn der Plan eines zweiten
    // Kindes nachlädt).
    final kid = _kid;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: Kit.of(context).p.card,
      builder: (sheet) => GroupSheet(
        plan: _plan,
        short: short,
        chosen: chosenOption(_plan, _choice, short),
        autoChosen: chosenOption(_plan, _auto, short),
        onChoose: (lesson) {
          var next = applyGroupChoice(_plan, _userChoice, short, lesson);
          if (lesson == null) {
            // „Alle zeigen“ muss auch eine automatische Wahl aufheben.
            next = {
              ...next,
              for (final o in groupOptions(_plan, short))
                if (_auto.containsKey(o.short)) o.short: '',
            };
          }
          // Wahl auch nach einem Neuaufbau der Seite speichern und das Blatt
          // schließen. Ursache (Prüfbefund 12.12.26): setState nach dispose
          // warf – die Wahl ging verloren, das Blatt blieb offen.
          if (mounted) {
            setState(() => _choices[kid] = next);
          } else {
            _choices[kid] = next;
          }
          widget.onChoicesChanged?.call(_choices);
          // Kontext des Blatts: Es liegt im App-Navigator, die Seite im
          // Navigator ihres Reiters – pop über die Seite schlösse den Reiter.
          Navigator.of(sheet).pop();
        },
      ),
    );
  }

  Future<void> _nameTeacher(String kuerzel) async {
    final kid = _kid;
    final current =
        _names[kid]?[kuerzel] ?? widget.plans[kid].teacherNames[kuerzel] ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (_) => TeacherNameDialog(kuerzel: kuerzel, initial: current),
    );
    if (name == null) return;
    // Auch nach einem Neuaufbau der Seite speichern (Prüfbefund 12.12.26:
    // vorher ging der eingegebene Name dann still verloren).
    if (mounted) {
      setState(() => (_names[kid] ??= {})[kuerzel] = name);
    } else {
      (_names[kid] ??= {})[kuerzel] = name;
    }
    widget.onNamesChanged?.call(_names);
  }

  /// Kursseite zur Stunde des gezeigten Kindes (PlanPage.courseOfLesson).
  VoidCallback? Function(PlanLesson lesson)? get _courseOf {
    final f = widget.courseOfLesson;
    if (f == null) return null;
    final kid = _kid;
    return (l) => f(kid, l);
  }

  Future<void> _openLesson(PlanLesson lesson, String time) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: Kit.of(context).p.card,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheet) => LessonSheet(
          plan: _plan,
          lesson: lesson,
          time: time,
          onNameTeacher: (kz) async {
            await _nameTeacher(kz);
            setSheet(() {});
          },
        ),
      ),
    );
  }

  /// Kind-Pillen fest oben, an derselben Stelle wie in Unterricht,
  /// Nachrichten und Mehr (FamilySwitch, family.dart). Ursache
  /// (Rückmeldung 20.10.26): Im Kalender standen sie unter der Überschrift
  /// und scrollten mit. In „Termine“ mit „Alle“ vorn.
  @override
  Widget build(BuildContext context) {
    if (widget.plans.length < 2) return _body(context);
    final events = _view == PlanView.events;
    return PinnedKidChips(
      chips: KidChips(
        allLabel: events ? context.t.forEveryone : null,
        kids: [
          for (final p in widget.plans)
            (name: p.firstName, color: p.colorIndex),
        ],
        selected: events ? _eventsSel : _kid,
        onSelect: (i) {
          if (i < 0) {
            final all = widget.onSelectAll;
            if (all != null) {
              all();
            } else {
              setState(() => _eventsKid = -1);
            }
            return;
          }
          setState(() {
            _kid = i;
            _eventsKid = i;
          });
          widget.onSelectKid?.call(i);
        },
      ),
      child: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final k = Kit.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final open = openGroupSubjects(_plan, _choice).toList()..sort();

    final head = <Widget>[
      Padding(
        // Quer (Handy und Tablet) oben Sp.m wie die übrigen Seiten (PinnedPage kürzt
        // nur ihren eigenen Rand, dieser liegt innen; Prüfbefund 14.11.26).
        padding: EdgeInsets.fromLTRB(
          Sp.page + Sp.xs,
          compactHeader(context) ? Sp.m : Sp.xl,
          Sp.page,
          0,
        ),
        child: Row(
          children: [
            // Ab „Groß“ brach der Titel neben dem Umschalter mitten im Wort
            // um („Stundenpla/n“, Bildschirmfoto 16.10.26) – lieber kleiner.
            // Quer (Handy und Tablet) die Kind-Pillen direkt hinter der Überschrift
            // (TitleChips, Wunsch 14.11.26), sonst stehen sie darüber. Die
            // Pillen in natürlicher Breite auf EINER Zeile (höchstens 75 %
            // neben dem Umschalter, sonst verkleinert; vorher 65 % – drei
            // Kinder schrumpften am Pixel 9a quer auf rund zwei Drittel,
            // Nachprüfung 14.11.26; „Kalender“ verkleinert sich zuerst per
            // FittedBox): Mit zwei lockeren Flexibles bekamen sie
            // nur die halbe Breite und brachen untereinander um
            // (Bildschirmfoto Pixel 9a quer, 14.11.26).
            Expanded(
              child: LayoutBuilder(
                builder: (c, box) => Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          context.t.navCalendar,
                          style: k.pageTitle,
                          maxLines: 1,
                        ),
                      ),
                    ),
                    // Builder: Dieser Kopf entsteht im Zustand der Seite, also
                    // ÜBER PinnedKidChips; erst der Builder liegt darunter und
                    // sieht HeaderChips.
                    Builder(
                      builder: (c2) => TitleChips.shows(c2)
                          ? ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: box.maxWidth * 0.75,
                              ),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: TitleChips(),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: Sp.m),
            // Höchstens gut zwei Drittel der Breite, sonst verkleinert: Mit
            // drei Ansichten (Tag/Woche/Termine) und „Sehr groß“ wäre der
            // Umschalter sonst über den Rand gelaufen.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.68,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: _ViewToggle(
                  value: _view,
                  withEvents: widget.events != null,
                  onChanged: (v) => setState(() => _view = v),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_view != PlanView.events)
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.s, Sp.s, Sp.s, 0),
          child: _WeekNav(
            week: _week,
            current: _weekOffset == 0,
            onPrev: () => _shiftWeek(-1),
            onNext: () => _shiftWeek(1),
            onPick: _pickWeek,
            onToday: () => setState(() {
              _weekOffset = 0;
              _day = _todayIndex ?? 0;
            }),
          ),
        ),
      if (open.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, 0),
          child: _OpenGroupsHint(
            plan: _plan,
            shorts: open,
            onChoose: _openGroupSheet,
          ),
        ),
    ];

    if (_view == PlanView.week) {
      // Woche ohne Scrollen: Raster bekommt die ganze Resthöhe und teilt sie
      // auf die Stunden auf (WeekGrid). Seitenrand schmaler als sonst, damit
      // die fünf Spalten breiter werden.
      return SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Hinweise direkt unter der Titelzeile wie in der Tagesansicht.
            head.first,
            for (final n in widget.notices)
              Padding(
                padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, 0),
                child: n,
              ),
            ...head.skip(1),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(Sp.s, Sp.ml, Sp.s, bottom + Sp.s),
                child: _Swipe(
                  onPrev: () => _shiftWeek(-1),
                  onNext: () => _shiftWeek(1),
                  child: WeekGrid(
                    plan: _plan,
                    week: _week,
                    today: _todayIndex,
                    now: widget.now,
                    choice: _choice,
                    onOpenGroup: _openGroupSheet,
                    courseOf: _courseOf,
                    onOpenDay: (d) => setState(() {
                      _day = d;
                      _view = PlanView.day;
                    }),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_view == PlanView.events) {
      final many = widget.plans.length > 1;
      final events = [
        for (final e in widget.events ?? const <WeekItem>[])
          if (_eventsSel < 0 ||
              e.childIndex == null ||
              e.childIndex == _eventsSel)
            e,
      ];
      // Kopf fest, Termine scrollen darunter (PinnedPage).
      return PinnedPage(
        headerPadding: const EdgeInsets.only(bottom: Sp.s),
        bodyPadding: const EdgeInsets.fromLTRB(Sp.page, Sp.ml, Sp.page, Sp.xl),
        onRefresh: widget.onRefresh,
        placesChips: true,
        header: [head.first],
        children: [
          for (final n in widget.notices)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.m),
              child: n,
            ),
          EventList(
            items: events,
            now: widget.now,
            kidColor: _plan.colorIndex,
            kids: [
              for (final p in widget.plans)
                (name: p.firstName, color: p.colorIndex),
            ],
            showKid: many && _eventsSel < 0,
            courseOf: widget.courseOfEvent,
          ),
        ],
      );
    }

    // Nur die Überschriftzeile (Kalender, Tag/Woche/Termine) steht fest;
    // Wochenwahl, Gruppenwahl und Tagesleiste scrollen mit den Stunden.
    // Ursache (Rückmeldung 21.10.26): Fest stand sonst knapp die halbe
    // Höhe, bei großer Schrift blieben vier Stunden sichtbar.
    return PinnedPage(
      headerPadding: const EdgeInsets.only(bottom: Sp.s),
      bodyPadding: const EdgeInsets.only(bottom: Sp.xl),
      onRefresh: widget.onRefresh,
      placesChips: true,
      header: [head.first],
      children: [
        for (final n in widget.notices)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, 0),
            child: n,
          ),
        ...head.skip(1),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.page, Sp.ml, Sp.page, 0),
          child: _Swipe(
            onPrev: () => _shiftWeek(-1),
            onNext: () => _shiftWeek(1),
            child: _DayPicker(
              week: _week,
              selected: _day,
              today: _todayIndex,
              onSelect: (i) => setState(() => _day = i),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.page, Sp.ml, Sp.page, 0),
          child: DayPlan(
            plan: _plan,
            day: _day,
            choice: _choice,
            freeLabel: widget.freeDays[_kid]?[_week[_day]],
            notes: widget.dayNotes[_kid]?[_week[_day]] ?? const [],
            now: _day == _todayIndex ? widget.now : null,
            onOpenGroup: _openGroupSheet,
            onOpenLesson: _openLesson,
            courseOf: _courseOf,
            onEditTimes: widget.onEditTimes == null
                ? null
                : () => widget.onEditTimes!(_kid),
          ),
        ),
      ],
    );
  }
}

// ---- Kopf ---------------------------------------------------------------

/// Wischen nach links/rechts blättert die Woche (Raster und Tagesauswahl).
class _Swipe extends StatelessWidget {
  const _Swipe({
    required this.child,
    required this.onPrev,
    required this.onNext,
  });

  final Widget child;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragEnd: (d) {
      final v = d.primaryVelocity ?? 0;
      if (v > 300) onPrev();
      if (v < -300) onNext();
    },
    child: child,
  );
}

/// „‹  19.10.–23.10. · KW 43  ›“ – Woche blättern; Antippen der Mitte wählt
/// ein Datum (auch Monate weiter), „Diese Woche“ führt zurück.
class _WeekNav extends StatelessWidget {
  const _WeekNav({
    required this.week,
    required this.current,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
    required this.onToday,
  });

  final List<DateTime> week;
  final bool current;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onPick;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final range =
        '${formatDate(t, t.dateDayMonth, week.first)}–'
        '${formatDate(t, t.dateDayMonth, week.last)}';
    return Row(
      children: [
        IconButton(
          tooltip: t.prevWeek,
          onPressed: onPrev,
          icon: Icon(Icons.chevron_left, color: k.p.ink),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(Rad.pill),
            onTap: onPick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Sp.s),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  t.weekLabel(range, isoWeek(week.first).week),
                  style: k.planSubject(k.p.ink),
                  maxLines: 1,
                ),
              ),
            ),
          ),
        ),
        if (!current)
          TextButton(
            onPressed: onToday,
            child: Text(t.thisWeek, style: k.link),
          ),
        IconButton(
          tooltip: t.nextWeek,
          onPressed: onNext,
          icon: Icon(Icons.chevron_right, color: k.p.ink),
        ),
      ],
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({
    required this.value,
    required this.onChanged,
    this.withEvents = false,
  });

  final PlanView value;
  final ValueChanged<PlanView> onChanged;
  final bool withEvents;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    Widget seg(PlanView v, String label) {
      final sel = v == value;
      return Semantics(
        selected: sel,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(Rad.pill),
          onTap: () => onChanged(v),
          child: Container(
            height: Sz.buttonSmall - Sp.s,
            padding: const EdgeInsets.symmetric(horizontal: Sp.ml),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: sel ? k.p.strong : null,
              borderRadius: BorderRadius.circular(Rad.pill),
            ),
            child: Text(label, style: k.chipLabel(sel, k.p.onStrong)),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(Sp.xs),
      decoration: BoxDecoration(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.pill + Sp.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg(PlanView.day, context.t.viewDay),
          seg(PlanView.week, context.t.viewWeek),
          if (withEvents) seg(PlanView.events, context.t.viewEvents),
        ],
      ),
    );
  }
}

/// Eine Zeile „Gruppe wählen: [Textil] [ER / KR / Eth]“. Die Erklärung
/// steht erst in der Auswahl selbst (GroupSheet). Ursache: Der Hinweis als
/// Karte mit Text nahm im ersten Entwurf ~130 dp über dem Raster ein.
class _OpenGroupsHint extends StatelessWidget {
  const _OpenGroupsHint({
    required this.plan,
    required this.shorts,
    required this.onChoose,
  });

  final KidPlan plan;
  final List<String> shorts;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Icon(Icons.group_work_outlined, size: Sz.icon, color: k.p.muted),
          const SizedBox(width: Sp.xs + Sp.xxs),
          Text(context.t.chooseGroupLabel, style: k.meta),
          for (final s in shorts) ...[
            const SizedBox(width: Sp.s),
            // Blau statt Gelb wie die Zelle „Wahl“ (_GridCell).
            Material(
              color: k.p.navSelected,
              borderRadius: BorderRadius.circular(Rad.pill),
              child: InkWell(
                borderRadius: BorderRadius.circular(Rad.pill),
                onTap: () => onChoose(s),
                child: Container(
                  height: Sz.buttonSmall - Sp.s,
                  padding: const EdgeInsets.symmetric(horizontal: Sp.ml),
                  alignment: Alignment.center,
                  child: Text(
                    groupShortLabel(plan, s),
                    style: k.button(k.p.onNavSelected),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayPicker extends StatelessWidget {
  const _DayPicker({
    required this.week,
    required this.selected,
    required this.today,
    required this.onSelect,
  });

  final List<DateTime> week;
  final int selected;
  final int? today;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Row(
      children: [
        for (var i = 0; i < 5; i++) ...[
          if (i > 0) const SizedBox(width: Sp.xs + Sp.xxs),
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(Rad.day),
                onTap: () => onSelect(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: Sp.s),
                  decoration: BoxDecoration(
                    color: i == selected ? k.p.strong : null,
                    borderRadius: BorderRadius.circular(Rad.day),
                  ),
                  child: Column(
                    children: [
                      Text(
                        weekdayShort(context.t, week[i]),
                        style: k.weekDay(i == selected),
                      ),
                      Text('${week[i].day}', style: k.weekNum(i == selected)),
                      const SizedBox(height: Sp.xxs),
                      Container(
                        width: Sz.dotSmall,
                        height: Sz.dotSmall,
                        decoration: BoxDecoration(
                          // Punkt markiert „heute“, wenn ein anderer Tag
                          // gewählt ist.
                          color: i == today && i != selected ? k.p.ink : null,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ---- Tagesansicht -----------------------------------------------------------

/// Ein Tag als Liste: Uhrzeit links, Abschnitt rechts; Pausen ab 30 Min.
class DayPlan extends StatelessWidget {
  const DayPlan({
    super.key,
    required this.plan,
    required this.day,
    required this.choice,
    required this.onOpenGroup,
    this.onOpenLesson,
    this.courseOf,
    this.now,
    this.onEditTimes,
    this.freeLabel,
    this.notes = const [],
  });

  /// Nachrichten der Schule für diesen Tag (PlanPage.dayNotes).
  final List<String> notes;

  /// Kursseite zur Stunde (PlanPage.courseOfLesson); null = kein Kurs.
  final VoidCallback? Function(PlanLesson lesson)? courseOf;

  final KidPlan plan;
  final int day;

  /// Schulfrei an diesem Tag („Herbstferien“), sonst null.
  final String? freeLabel;

  /// Stundenzeiten eintragen/ändern (nur Schulen ohne Uhrzeiten); null =
  /// ohne Knopf.
  final VoidCallback? onEditTimes;
  final GroupChoice choice;
  final ValueChanged<String> onOpenGroup;

  /// Antippen einer Stunde ohne Kurs bzw. langes Drücken: Details mit
  /// „Name eintragen“.
  final void Function(PlanLesson lesson, String time)? onOpenLesson;

  /// Nur gesetzt, wenn [day] heute ist; dann „läuft“ und erledigt.
  final DateTime? now;

  static const pauseRowMinutes = 30;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final blocks = dayBlocks(plan, day, choice);
    final noteCards = [
      for (final n in notes)
        Padding(
          padding: const EdgeInsets.only(bottom: Sp.s),
          child: Container(
            padding: const EdgeInsets.all(Sp.m),
            decoration: BoxDecoration(
              color: k.p.card,
              borderRadius: BorderRadius.circular(Rad.row),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.campaign_outlined, size: Sz.icon, color: k.p.muted),
                const SizedBox(width: Sp.m),
                Expanded(child: Text(n, style: k.body)),
              ],
            ),
          ),
        ),
    ];
    if (blocks.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...noteCards,
          Padding(
            padding: const EdgeInsets.all(Sp.xl),
            child: Text(
              freeLabel == null
                  ? context.t.noLessonsThisDay
                  : '${context.t.kindFree} · $freeLabel',
              style: k.meta,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }
    final rows = <Widget>[
      ...noteCards,
      if (plan.customTimes)
        Padding(
          padding: const EdgeInsets.only(left: Sp.xs, bottom: Sp.s),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  plan.schoolTimes
                      ? context.t.schoolLessonTimes
                      : context.t.ownLessonTimes,
                  style: k.meta,
                ),
              ),
              if (onEditTimes != null)
                TextButton(
                  onPressed: onEditTimes,
                  child: Text(context.t.changeAction, style: k.link),
                ),
            ],
          ),
        )
      else if (!plan.timed)
        // Hinweis über die ganze Breite, Knopf darunter: neben dem Knopf
        // brach der lange Hinweis Wort für Wort um (Bildschirmfoto-Test).
        Padding(
          padding: const EdgeInsets.only(left: Sp.xs, bottom: Sp.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t.noTimesHint, style: k.meta),
              if (onEditTimes != null)
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: onEditTimes,
                  child: Text(context.t.enterLessonTimes, style: k.link),
                ),
            ],
          ),
        ),
    ];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (i > 0) {
        final gap =
            minutesOf(plan.slots[b.firstSlot].start).minutes -
            minutesOf(plan.slots[blocks[i - 1].lastSlot].end).minutes;
        if (gap >= pauseRowMinutes) {
          rows.add(
            Padding(
              padding: const EdgeInsets.only(
                left: Sz.slotColumn + Sp.m,
                top: Sp.xs,
                bottom: Sp.xs,
              ),
              child: Text(
                context.t.pauseUntil(plan.slots[b.firstSlot].start),
                style: k.rowPause,
              ),
            ),
          );
        }
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: Sp.s),
          child: _DayRow(
            plan: plan,
            block: b,
            now: now,
            onOpenGroup: onOpenGroup,
            onOpenLesson: onOpenLesson,
            courseOf: courseOf,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.plan,
    required this.block,
    required this.now,
    required this.onOpenGroup,
    this.onOpenLesson,
    this.courseOf,
  });

  final KidPlan plan;
  final DayBlock block;
  final DateTime? now;
  final ValueChanged<String> onOpenGroup;
  final void Function(PlanLesson lesson, String time)? onOpenLesson;
  final VoidCallback? Function(PlanLesson lesson)? courseOf;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    // Ohne Uhrzeiten der Schule (KidPlan.timed): Stundennummer statt Zeit,
    // kein „läuft“/„vorbei“ – die Ersatzzeiten stimmen nicht.
    final start = plan.timed ? plan.slots[block.firstSlot].start : '';
    final end = plan.timed ? plan.slots[block.lastSlot].end : '';
    final s = minutesOf(start).minutes;
    final e = minutesOf(end).minutes;
    final t = now == null || !plan.timed ? null : now!.hour * 60 + now!.minute;
    final running = t != null && t >= s && t < e;
    final label = slotText(context.t, blockLabel(plan, block));

    Color bg = k.p.card;
    Color ink = k.p.ink;
    Color sub = k.p.muted;
    String title;
    String? meta;
    String? teacher;
    String? second;
    Widget? trailing;
    VoidCallback? onTap;
    VoidCallback? onLongPress;
    var strike = false;

    switch (block.content) {
      case ResolvedNone():
        bg = k.p.bg;
        ink = sub = k.p.faint;
        title = context.t.freePeriod;
      case ResolvedOpen o:
        bg = k.p.inset;
        title = isSameSubjectChoice(o.options)
            ? context.t.subjectGroups(o.subject, o.options.length)
            : groupShortLabel(plan, o.short);
        meta = context.t.notChosenYet(label);
        trailing = TextButton(
          onPressed: () => onOpenGroup(o.short),
          child: Text(context.t.choose, style: k.link),
        );
      case ResolvedLesson r:
        final x = r.lesson;
        title = x.subject;
        meta = x.room;
        teacher = plan.teacherFull(x.teacher);
        final open = onOpenLesson;
        final details = open == null
            ? null
            : () => open(x, plan.timed ? '$start–$end' : label);
        // Wunsch 11.12.26: Antippen öffnet den Kurs; die Details (Lehrkraft,
        // Namen eintragen) dann über langes Drücken, ohne Kurs wie bisher
        // beim Antippen.
        final course = courseOf?.call(x);
        onTap = course ?? details;
        if (course != null) onLongPress = details;
        if (x.change == ChangeKind.cancelled) {
          bg = k.p.cancel.bg;
          ink = sub = k.p.cancel.ink;
          strike = true;
          second = context.t.cancelledCap;
        } else if (x.change != null) {
          bg = k.p.change.bg;
          ink = sub = k.p.change.ink;
          final what = switch (x.change!) {
            ChangeKind.substitution => context.t.changeSubstitution,
            ChangeKind.roomChange => context.t.changeRoom,
            // Unsicher: „Bitte prüfen: Ausfall für Kurs XYZ“.
            _ => context.t.changeUnclear,
          };
          second = [what, ?x.changeDetail].join(': ');
        }
        // Vorbei heißt nicht mehr grau: Heute sieht aus wie jeder andere
        // Tag, nur die laufende Stunde ist umrandet. Ursache (Rückmeldung
        // 21.10.26): An allen anderen Tagen stehen die Stunden normal da,
        // am heutigen waren die vergangenen ausgegraut.
        final swap = _isParallelSubject(plan, x.short)
            ? IconButton(
                tooltip: context.t.otherGroup,
                onPressed: () => onOpenGroup(x.short),
                icon: Icon(Icons.swap_horiz, size: Sz.icon, color: sub),
              )
            : null;
        // Sichtbarer Weg zu den Details, wenn Antippen den Kurs öffnet
        // (Entscheidung 11.12.26 nach Prüfbefund 9565: langes Drücken allein
        // findet man nicht).
        final info = course != null && details != null
            ? IconButton(
                tooltip: context.t.lessonDetailsHint,
                onPressed: details,
                icon: Icon(Icons.info_outline, size: Sz.icon, color: sub),
              )
            : null;
        if (swap != null || info != null) {
          trailing = Row(
            mainAxisSize: MainAxisSize.min,
            children: [?swap, ?info],
          );
        }
    }

    final progress = running ? (t - s) / (e - s) : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: Sz.slotColumn,
          child: Padding(
            padding: const EdgeInsets.only(top: Sp.ml),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (plan.timed) ...[
                  _FitTime(start, style: k.timeStart),
                  _FitTime(end, style: k.timeEnd),
                ] else
                  Text(
                    plan.slots[block.firstSlot].label.split(' ').first,
                    style: k.timeStart,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: Sp.m),
        Expanded(
          child: Material(
            color: bg,
            // Laufende Stunde: kräftiger dunkler Rahmen (Sz.runningBorder),
            // auch über der Signalfläche einer Vertretung. Ursache
            // (Rückmeldung 21.10.26): Sie soll am heutigen Tag klar zu
            // sehen sein, auch wenn sie gelb oder rot ist.
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Rad.signal),
              side: running
                  ? BorderSide(color: k.p.strong, width: Sz.runningBorder)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            // Langes Drücken (Details, Lehrkraft) für TalkBack benannt
            // (Prüfbefund 9565: sonst nur „doppeltippen und halten“).
            child: Semantics(
              onLongPressHint: onLongPress == null
                  ? null
                  : context.t.lessonDetailsHint,
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Sp.ml,
                        Sp.m,
                        Sp.s,
                        Sp.m,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        title,
                                        style: k
                                            .planSubject(ink)
                                            .copyWith(
                                              decoration: strike
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                              decorationColor: ink,
                                            ),
                                      ),
                                    ),
                                    // Bei offener Wahl steht rechts „Wählen“;
                                    // die Stunde zusätzlich drückte den Titel
                                    // zusammen („Textil · 4 Gruppen1. Block“).
                                    if (block.content is! ResolvedOpen) ...[
                                      Text(
                                        running
                                            ? context.t.lessonRunning
                                            : label,
                                        style: k.planMeta(sub),
                                      ),
                                      const SizedBox(width: Sp.xs),
                                    ],
                                  ],
                                ),
                                // Raum unauffällig, Lehrkraft kräftig („mehr
                                // Kontur“, Rückmeldung 16.10.26).
                                if ((meta ?? '').isNotEmpty || teacher != null)
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        if ((meta ?? '').isNotEmpty)
                                          TextSpan(
                                            text: meta,
                                            style: k.planMeta(sub),
                                          ),
                                        if ((meta ?? '').isNotEmpty &&
                                            teacher != null)
                                          TextSpan(
                                            text: ' · ',
                                            style: k.planMeta(sub),
                                          ),
                                        if (teacher != null)
                                          TextSpan(
                                            text: teacher,
                                            style: k.planTeacher(ink),
                                          ),
                                      ],
                                    ),
                                  ),
                                if (second != null)
                                  Text(second, style: k.planMeta(ink)),
                              ],
                            ),
                          ),
                          ?trailing,
                        ],
                      ),
                    ),
                    if (progress != null)
                      SizedBox(
                        height: Sz.progress,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: progress.clamp(0, 1),
                          child: ColoredBox(color: k.p.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Uhrzeit in der schmalen Spalte (Sz.slotColumn): verkleinern statt
/// umbrechen. Ursache (Prüfbild 21.10.26, Schrift ×1,29): Die laufende
/// Stunde (fett) brach „09:50“ in „09:5“ / „0“.
class _FitTime extends StatelessWidget {
  const _FitTime(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(text, style: style, maxLines: 1, softWrap: false),
  );
}

bool _isParallelSubject(KidPlan plan, String short) => plan.days.any(
  (d) => d.any((c) => c.isParallel && c.options.any((o) => o.short == short)),
);

// ---- Wochenraster -------------------------------------------------------

/// Woche als Raster, das die verfügbare Höhe ganz ausfüllt.
///
/// Zeilenhöhe = (freie Höhe − Kopf − Abstände) / Stunden, zwischen
/// [Sz.gridRowMin] und [Sz.gridRowMax]; unter dem Minimum wird gescrollt. Pausen ab 15 Minuten sind
/// eine größere Lücke ([Sz.gridBreak]), damit Vormittagsblöcke erkennbar
/// sind. Heute: Spalte grau hinterlegt, Jetzt-Linie und laufende Stunde
/// dunkel (KitPalette.strong) statt in Kinderfarbe (Abnahme 21.10.26).
class WeekGrid extends StatelessWidget {
  const WeekGrid({
    super.key,
    required this.plan,
    required this.week,
    required this.today,
    required this.now,
    required this.choice,
    required this.onOpenGroup,
    required this.onOpenDay,
    this.courseOf,
  });

  final KidPlan plan;
  final List<DateTime> week;

  /// Kursseite zur Stunde (PlanPage.courseOfLesson); ohne Kurs öffnet die
  /// Zelle wie bisher den Tag ([onOpenDay], auch über den Wochentag oben).
  final VoidCallback? Function(PlanLesson lesson)? courseOf;
  final int? today;
  final DateTime now;
  final GroupChoice choice;
  final ValueChanged<String> onOpenGroup;
  final ValueChanged<int> onOpenDay;

  static const breakMinutes = 15;
  static const headHeight = Sz.buttonSmall - Sp.s;

  @override
  Widget build(BuildContext context) {
    final used = usedSlots(plan);
    if (used.isEmpty) return const SizedBox.shrink();

    // Lücke VOR jeder benutzten Stunde (erste: 0).
    final gaps = <double>[
      for (var i = 0; i < used.length; i++)
        i == 0
            ? 0
            : (minutesOf(plan.slots[used[i]].start).minutes -
                          minutesOf(plan.slots[used[i - 1]].end).minutes >=
                      breakMinutes
                  ? Sz.gridBreak
                  : Sz.gridGap),
    ];
    final gapSum = gaps.fold<double>(0, (a, b) => a + b);

    return LayoutBuilder(
      builder: (context, c) {
        final free = c.maxHeight - headHeight - Sp.s - gapSum;
        final rowH = (free / used.length).clamp(Sz.gridRowMin, Sz.gridRowMax);
        final tops = <int, double>{};
        var y = 0.0;
        for (var i = 0; i < used.length; i++) {
          y += gaps[i];
          tops[used[i]] = y;
          y += rowH;
        }
        final bodyH = y;
        final grid = _grid(context, used, tops, rowH, bodyH);
        final needed = headHeight + Sp.s + bodyH;
        return needed > c.maxHeight + 0.5
            ? SingleChildScrollView(child: grid)
            : grid;
      },
    );
  }

  Widget _grid(
    BuildContext context,
    List<int> used,
    Map<int, double> tops,
    double rowH,
    double bodyH,
  ) {
    final k = Kit.of(context);

    Widget head(int d) {
      final sel = d == today;
      return InkWell(
        borderRadius: BorderRadius.circular(Rad.day),
        onTap: () => onOpenDay(d),
        child: Container(
          height: headHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? k.p.strong : null,
            borderRadius: BorderRadius.circular(Rad.day),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(weekdayShort(context.t, week[d]), style: k.gridHead(sel)),
                const SizedBox(width: Sp.xs),
                Text('${week[d].day}.', style: k.gridHeadDate(sel)),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: Sz.gridLabel + Sz.gridGap),
            for (var d = 0; d < 5; d++) ...[
              if (d > 0) const SizedBox(width: Sz.gridGap),
              Expanded(child: head(d)),
            ],
          ],
        ),
        const SizedBox(height: Sp.s),
        SizedBox(
          height: bodyH,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: Sz.gridLabel,
                child: Stack(
                  children: [
                    for (final s in used)
                      Positioned(
                        top: tops[s],
                        height: rowH,
                        left: 0,
                        right: 0,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                plan.slots[s].label.split(' ').first,
                                style: k.gridSlot,
                              ),
                            ),
                            if (plan.timed)
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  plan.slots[s].start,
                                  style: k.gridTime,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Sz.gridGap),
              for (var d = 0; d < 5; d++) ...[
                if (d > 0) const SizedBox(width: Sz.gridGap),
                Expanded(
                  child: _dayColumn(context, d, used, tops, rowH, bodyH),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _dayColumn(
    BuildContext context,
    int d,
    List<int> used,
    Map<int, double> tops,
    double rowH,
    double bodyH,
  ) {
    final k = Kit.of(context);
    final isToday = d == today;
    final blocks = _blocks(d, used);
    final nowY = isToday && plan.timed ? _nowY(used, tops, rowH) : null;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (isToday)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: k.p.line,
                borderRadius: BorderRadius.circular(Rad.cell),
              ),
            ),
          ),
        for (final b in blocks)
          if (b.content is! ResolvedNone)
            Positioned(
              top: tops[b.firstSlot],
              height: tops[b.lastSlot]! + rowH - tops[b.firstSlot]!,
              left: 0,
              right: 0,
              child: _GridCell(
                plan: plan,
                block: b,
                isToday: isToday,
                now: now,
                onOpenGroup: onOpenGroup,
                onOpenDay: () => onOpenDay(d),
                courseOf: courseOf,
              ),
            ),
        if (nowY != null)
          Positioned(
            top: nowY - Sz.nowLine / 2,
            left: -Sz.gridGap,
            right: -Sz.gridGap,
            height: Sz.nowLine,
            child: IgnorePointer(child: ColoredBox(color: k.p.strong)),
          ),
      ],
    );
  }

  /// Senkrechte Lage von „jetzt“ in der Spalte; null vor Beginn/nach Ende.
  double? _nowY(List<int> used, Map<int, double> tops, double rowH) {
    final t = now.hour * 60 + now.minute;
    for (var i = 0; i < used.length; i++) {
      final slot = plan.slots[used[i]];
      final s = minutesOf(slot.start).minutes;
      final e = minutesOf(slot.end).minutes;
      if (t >= s && t < e) return tops[used[i]]! + (t - s) / (e - s) * rowH;
      if (t < s) {
        // In einer Pause: Linie mittig in die Lücke davor.
        if (i == 0) return null;
        return tops[used[i]]! -
            (tops[used[i]]! - tops[used[i - 1]]! - rowH) / 2;
      }
    }
    return null;
  }

  /// Gleiche aufeinanderfolgende Stunden werden EIN hoher Block.
  List<DayBlock> _blocks(int day, List<int> used) {
    final res = [for (final s in used) resolveCell(plan.days[day][s], choice)];
    bool same(Resolved a, Resolved b) => switch ((a, b)) {
      (ResolvedLesson x, ResolvedLesson y) => x.lesson.sameAs(y.lesson),
      (ResolvedOpen x, ResolvedOpen y) => x.short == y.short,
      _ => false,
    };
    final out = <DayBlock>[];
    for (var i = 0; i < used.length; i++) {
      if (out.isNotEmpty &&
          used[i] == out.last.lastSlot + 1 &&
          same(out.last.content, res[i])) {
        final b = out.removeLast();
        out.add(
          DayBlock(
            firstSlot: b.firstSlot,
            lastSlot: used[i],
            content: b.content,
          ),
        );
      } else {
        out.add(
          DayBlock(firstSlot: used[i], lastSlot: used[i], content: res[i]),
        );
      }
    }
    return out;
  }
}

class _GridCell extends StatelessWidget {
  const _GridCell({
    required this.plan,
    required this.block,
    required this.isToday,
    required this.now,
    required this.onOpenGroup,
    required this.onOpenDay,
    this.courseOf,
  });

  final KidPlan plan;
  final DayBlock block;
  final bool isToday;
  final DateTime now;
  final ValueChanged<String> onOpenGroup;
  final VoidCallback onOpenDay;
  final VoidCallback? Function(PlanLesson lesson)? courseOf;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final s = minutesOf(plan.slots[block.firstSlot].start).minutes;
    final e = minutesOf(plan.slots[block.lastSlot].end).minutes;
    final t = now.hour * 60 + now.minute;
    final running = isToday && plan.timed && t >= s && t < e;

    Color bg;
    Color ink;
    Color? border;
    final lines = <(String, TextStyle)>[];
    var strike = false;
    VoidCallback onTap = onOpenDay;

    switch (block.content) {
      case ResolvedNone():
        return const SizedBox.shrink();
      case ResolvedOpen o:
        // Offene Wahl in Blau (Farbe für „hier tippen“, wie die gewählte
        // Leiste) statt Gelb: Gelb heißt seit 21.10.26 nur Vertretung,
        // Raumwechsel oder Essen (KidCard-Hinweise).
        bg = k.p.navSelected;
        ink = k.p.onNavSelected;
        border = k.p.onNavSelected;
        final same = isSameSubjectChoice(o.options);
        final t = context.t;
        lines.add((same ? o.subject : t.cellChoice, k.cellShort(ink)));
        lines.add((
          same
              ? t.cellGroups(o.options.length)
              : t.cellSubjects(o.options.length),
          k.cellRoom(ink),
        ));
        lines.add((t.cellChoose, k.cellTeacher(ink)));
        onTap = () => onOpenGroup(o.short);
      case ResolvedLesson r:
        final x = r.lesson;
        // Wunsch 11.12.26: Stunde antippen öffnet den Kurs, ohne Kurs den
        // Tag. Geänderte Stunden (Ausfall, Vertretung, Raum, „bitte prüfen“)
        // öffnen den Tag: Nur dort steht, was sich geändert hat
        // (changeDetail) – Entscheidung 11.12.26 nach Prüfbefund 9565.
        onTap = x.change != null ? onOpenDay : courseOf?.call(x) ?? onOpenDay;
        // Schlicht ohne Fachfarbe (Abnahme 21.10.26, Variante A): Farbe
        // tragen nur Ausfall, Vertretung und offene Wahl. Ursache: Mit den
        // Fachfarben fielen Signalfarben im Raster kaum auf. Ein Fachstreifen
        // (Variante B) wurde verworfen – der Fachname steht in jeder Zelle.
        bg = k.p.card;
        ink = k.p.ink;
        if (x.change == ChangeKind.cancelled) {
          bg = k.p.cancel.bg;
          ink = k.p.cancel.ink;
          border = k.p.cancel.dot;
          strike = true;
        } else if (x.change != null) {
          bg = k.p.change.bg;
          ink = k.p.change.ink;
          border = k.p.change.dot;
        }
        lines.add((gridName(x), k.cellShort(ink)));
        if (x.change == ChangeKind.cancelled) {
          lines.add((context.t.lessonCancelled, k.cellRoom(ink)));
        } else {
          if (x.change == ChangeKind.roomChange && x.changeDetail != null) {
            lines.add((x.room ?? '', k.cellRoom(ink)));
          } else if (x.room != null) {
            lines.add((x.room!, k.cellRoom(ink)));
          }
          if (x.change == ChangeKind.substitution) {
            lines.add((context.t.changeSubstitution, k.cellTeacher(ink)));
          } else if (x.change == ChangeKind.unclear) {
            lines.add((context.t.cellUnclear, k.cellTeacher(ink)));
          } else if (x.change == ChangeKind.roomChange) {
            lines.add((context.t.changeRoom, k.cellTeacher(ink)));
          } else if (x.teacher != null) {
            lines.add((plan.teacherCell(x.teacher)!, k.cellTeacher(ink)));
          }
        }
    }
    if (running) border = k.p.strong;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Rad.cell),
        side: border == null
            ? BorderSide.none
            : BorderSide(color: border, width: Sz.cellBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Sp.xs + Sp.xxs,
            Sp.xs + Sp.xxs,
            Sp.xs,
            Sp.xs,
          ),
          // Nur ganze Zeilen, soweit Platz ist (kurze Einzelstunden: Fach +
          // Raum, Doppelstunden zusätzlich die Lehrkraft). Ursache
          // (Bildschirmfoto 17.10.26, 10 Stunden je Tag): Vorher wurde die
          // letzte Zeile mitten durchgeschnitten (Name halb sichtbar).
          // Die erste Zeile (Fach) bleibt immer.
          child: LayoutBuilder(
            builder: (context, box) {
              final scaler = MediaQuery.textScalerOf(context);
              var used = 0.0;
              var fit = 0;
              for (final (_, style) in lines) {
                final h = (TextPainter(
                  text: TextSpan(text: 'Ag', style: style),
                  textDirection: TextDirection.ltr,
                  textScaler: scaler,
                  maxLines: 1,
                )..layout()).height;
                if (fit > 0 && used + h > box.maxHeight) break;
                used += h;
                fit++;
              }
              // Scroll-Hülle nur als Überlaufschutz (erste Zeile höher als
              // die Zelle, z. B. Schrift „Groß“): nie sichtbar scrollbar.
              return SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Zu breite Zeilen werden verkleinert statt mit „…“
                    // gekürzt (erster Wurf: „Deuts…“, „Biolog…“ bei Schrift
                    // ×1,15 und ~60 dp Zellbreite).
                    for (final (i, (text, style)) in lines.take(fit).indexed)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          text,
                          maxLines: 1,
                          softWrap: false,
                          style: i == 0 && strike
                              ? style.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: ink,
                                )
                              : style,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---- Gruppenwahl --------------------------------------------------------

/// Auswahl der eigenen Gruppe (oder des eigenen Fachs bei Religion/Ethik);
/// gilt für die ganze Woche.
class GroupSheet extends StatelessWidget {
  const GroupSheet({
    super.key,
    required this.plan,
    required this.short,
    required this.chosen,
    required this.onChoose,
    this.autoChosen,
  });

  final KidPlan plan;
  final String short;
  final PlanLesson? chosen;

  /// Von der App erkannte Gruppe (Kurs-Lehrkraft), zur Kennzeichnung.
  final PlanLesson? autoChosen;

  /// null = Wahl aufheben (wieder alle Gruppen zeigen).
  final ValueChanged<PlanLesson?> onChoose;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final base = groupOptions(plan, short);
    // Team-Wahl (beide Kurs-Lehrkräfte) ist keine einzelne Gruppe des
    // Plans, steht aber als eigene Zeile oben, damit sie sichtbar bleibt.
    bool listed(PlanLesson t) =>
        base.any((o) => o.short == t.short && o.groupKey == t.groupKey);
    final team = [?autoChosen, ?chosen].where((t) => !listed(t)).firstOrNull;
    final options = [?team, ...base];
    final label = groupLabel(plan, short);
    final sameSubject = options.map((o) => o.subject).toSet().length == 1;
    bool isChosen(PlanLesson o) =>
        chosen != null &&
        chosen!.short == o.short &&
        chosen!.groupKey == o.groupKey;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.xl, 0, Sp.xl, Sp.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sameSubject
                  ? context.t.groupSheetTitle(label)
                  : context.t.whichSubject,
              style: k.sheetTitle,
            ),
            const SizedBox(height: Sp.xs),
            Text(
              sameSubject
                  ? context.t.groupSheetSame(label, plan.firstName)
                  : context.t.groupSheetParallel(label, plan.firstName),
              style: k.meta,
            ),
            const SizedBox(height: Sp.m),
            for (final g in options)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.s),
                child: Material(
                  color: isChosen(g) ? k.kid(plan.colorIndex).tint : k.p.inset,
                  borderRadius: BorderRadius.circular(Rad.signal),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Rad.signal),
                    onTap: () => onChoose(g),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Sp.l,
                        vertical: Sp.m,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sameSubject
                                      ? context.t.groupOf(
                                          plan.teacherFull(g.teacher) ??
                                              g.groupKey,
                                        )
                                      : g.subject,
                                  style: k.planSubject(k.p.ink),
                                ),
                                Text(
                                  sameSubject
                                      ? [
                                          if (g.room != null)
                                            context.t.roomValue(g.room!),
                                        ].join()
                                      : [
                                          ?plan.teacherFull(g.teacher),
                                          ?g.room,
                                        ].join(' · '),
                                  style: k.planMeta(k.p.muted),
                                ),
                                if (autoChosen != null &&
                                    autoChosen!.short == g.short &&
                                    autoChosen!.groupKey == g.groupKey)
                                  Text(
                                    context.t.detectedViaCourse,
                                    style: k.planMeta(
                                      k.kid(plan.colorIndex).label,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (isChosen(g))
                            Icon(
                              Icons.check,
                              size: Sz.icon,
                              color: k.kid(plan.colorIndex).label,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (chosen != null)
              TextButton(
                onPressed: () => onChoose(null),
                child: Text(context.t.showAllAgain, style: k.link),
              ),
          ],
        ),
      ),
    );
  }
}

/// Details einer Stunde mit „Name eintragen“ je Lehrkraft.
class LessonSheet extends StatelessWidget {
  const LessonSheet({
    super.key,
    required this.plan,
    required this.lesson,
    required this.time,
    required this.onNameTeacher,
  });

  final KidPlan plan;
  final PlanLesson lesson;
  final String time;
  final ValueChanged<String> onNameTeacher;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final kuerzel = KidPlan.kuerzelOf(lesson.teacher);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.xl, 0, Sp.xl, Sp.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(lesson.subject, style: k.sheetTitle),
            const SizedBox(height: Sp.xs),
            Text(
              [
                time,
                if (lesson.room != null) context.t.roomValue(lesson.room!),
              ].join(' · '),
              style: k.meta,
            ),
            const SizedBox(height: Sp.l),
            for (final kz in kuerzel)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.s),
                child: Material(
                  color: k.p.inset,
                  borderRadius: BorderRadius.circular(Rad.signal),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Rad.signal),
                    onTap: () => onNameTeacher(kz),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Sp.l,
                        vertical: Sp.m,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  plan.teacherNames[kz] ??
                                      context.t.nameUnknown,
                                  style: k.planTeacher(k.p.ink),
                                ),
                                Text(context.t.teacherCode(kz), style: k.meta),
                                // Wunsch 10.11.26: Namen mit „�“ vom Portal,
                                // die das Kürzel nicht auflöst
                                // (repairWithKuerzel), hier anstoßen.
                                if (plan.teacherNames[kz]?.contains(
                                      replacementChar,
                                    ) ??
                                    false)
                                  Text(context.t.fixTeacherName, style: k.link),
                              ],
                            ),
                          ),
                          Icon(
                            plan.teacherNames.containsKey(kz)
                                ? Icons.edit_outlined
                                : Icons.person_add_alt,
                            size: Sz.icon,
                            color: k.p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (kuerzel.isEmpty) Text(context.t.noTeacherGiven, style: k.meta),
            Text(context.t.tapToNameTeacher, style: k.meta),
          ],
        ),
      ),
    );
  }
}

/// Eingabe eines Lehrernamens zu einem Kürzel. Leer = eigenen Eintrag
/// löschen (dann gilt wieder der Name aus dem Portal bzw. das Kürzel).
class TeacherNameDialog extends StatefulWidget {
  const TeacherNameDialog({
    super.key,
    required this.kuerzel,
    required this.initial,
  });

  final String kuerzel;
  final String initial;

  @override
  State<TeacherNameDialog> createState() => _TeacherNameDialogState();
}

class _TeacherNameDialogState extends State<TeacherNameDialog> {
  /// Mit „�“ im Namen ist das erste „�“ markiert: Den richtigen Buchstaben
  /// tippen ersetzt es (Wunsch 10.11.26). Sonst steht der Cursor am Ende.
  late final _c = () {
    final at = widget.initial.indexOf(replacementChar);
    return TextEditingController.fromValue(
      TextEditingValue(
        text: widget.initial,
        selection: at < 0
            ? TextSelection.collapsed(offset: widget.initial.length)
            : TextSelection(baseOffset: at, extentOffset: at + 1),
      ),
    );
  }();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t.nameFor(widget.kuerzel)),
      content: TextField(
        controller: _c,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: context.t.teacherNameHint,
          helperText: widget.initial.contains(replacementChar)
              ? context.t.fixTeacherNameHint
              : null,
          helperMaxLines: 3,
        ),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _c.text.trim()),
          child: Text(context.t.save),
        ),
      ],
    );
  }
}
