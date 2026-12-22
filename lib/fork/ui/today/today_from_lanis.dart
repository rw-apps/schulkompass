import 'dart:typed_data';

import 'package:html/parser.dart' as html_parser;
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../data/holidays_hessen.dart';
import 'package:liblanis/liblanis.dart';

import '../../courses_scan.dart';
import '../../exams.dart';
import '../../l10n/l10n.dart';
import '../plan/plan_model.dart';
import 'today_model.dart';
import '../../data/portal_rules.dart';
import '../../report_terms.dart' show TermLog;

/// Übersetzt Stundenplan, Vertretungsplan und Kalender eines Kontos in die
/// Datenform von „Heute“ ([ChildToday], [WeekItem]).
///
/// Grundlage ist der schon aufbereitete [KidPlan] samt Gruppenwahl – also
/// dieselben Stunden, die „Plan“ zeigt (gleiche Doppelstunden, gleiche
/// Gruppe, gleiche Lehrernamen). Der Vertretungsplan wird darübergelegt.

/// Abschnitte eines Wochentags (0 = Montag) als [DayLesson]s. Gruppen ohne
/// Wahl erscheinen mit dem Hinweis „Gruppe im Plan wählen“, statt still zu
/// fehlen – sonst sähe ein Tag mit Ästhetik kürzer aus, als er ist.
List<DayLesson> dayLessonsFor(
  KidPlan plan,
  int weekday,
  GroupChoice choice, {
  required ForkL10n t,
}) {
  if (weekday < 0 || weekday > 4 || weekday >= plan.days.length) {
    return const [];
  }
  return [
    for (final b in dayBlocks(plan, weekday, choice))
      ?_lessonOfBlock(t, plan, b),
  ];
}

DayLesson? _lessonOfBlock(ForkL10n t, KidPlan plan, DayBlock b) {
  // Ohne Uhrzeiten der Schule (KidPlan.timed) leer statt Ersatzzeit.
  final start = plan.timed ? plan.slots[b.firstSlot].start : '';
  final end = plan.timed ? plan.slots[b.lastSlot].end : '';
  final slot = blockLabel(plan, b);
  return switch (b.content) {
    ResolvedNone() => null,
    ResolvedLesson(:final lesson) => DayLesson(
      slot: slot,
      subject: lesson.subject,
      start: start,
      end: end,
      room: lesson.room,
      teacher: plan.teacherFull(lesson.teacher),
      change: lesson.change,
      changeDetail: lesson.changeDetail,
    ),
    final ResolvedOpen open => DayLesson(
      slot: slot,
      subject: groupShortLabel(plan, open.short),
      start: start,
      end: end,
      teacher: t.chooseGroupInPlan,
    ),
  };
}

/// „3 Blöcke heute“ / „6 Stunden heute“ – gezählt wie die Schule (Slots),
/// vor dem Zusammenfassen der Doppelstunden.
String? periodsLabelFor(
  KidPlan plan,
  int weekday,
  GroupChoice choice, {
  required ForkL10n t,
}) {
  if (weekday < 0 || weekday > 4 || weekday >= plan.days.length) return null;
  final n = dayBlocks(plan, weekday, choice)
      .where((b) => b.content is! ResolvedNone)
      .fold<int>(0, (sum, b) => sum + b.span);
  if (n == 0) return null;
  // „Block“ ist das Wort der Schule in der Zeilenbeschriftung (Portaldaten).
  final blocks = plan.slots.any((s) => s.label.contains('Block'));
  return blocks ? t.blocksToday(n) : t.periodsToday(n);
}

// ---- Vertretungsplan --------------------------------------------------------

/// HTML-Reste entfernen („<del>R101</del>“), leer = null.
/// Zelle des Vertretungsplans bereinigt (HTML, &nbsp;, „---“/„-“ = leer).
/// Öffentlich für die Krankmeldung (substitutesOnDays, compose_model.dart).
String? plainCell(String? s) => _plain(s);

String? _plain(String? s) {
  if (s == null) return null;
  final t = s
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .trim();
  return t.isEmpty || t == '---' || t == '-' ? null : t;
}

/// Führende Zahl einer Zeilenbeschriftung („2. Block“ → 2).
int? slotNumber(String label) =>
    int.tryParse(RegExp(r'^\s*(\d+)').firstMatch(label)?.group(1) ?? '');

/// „3“ → {3}; „3 - 4“ → {3, 4}.
Set<int> hoursOf(String stunde) {
  final nums = RegExp(r'\d+').allMatches(stunde).map((m) => int.parse(m[0]!));
  if (nums.isEmpty) return const {};
  final a = nums.first;
  final b = nums.last;
  return {for (var i = a; i <= (b < a ? a : b); i++) i};
}

/// Art einer Vertretungszeile mit kurzer Angabe für die Anzeige.
///
/// Ursache der Wortlisten: Das Portal liefert die Spalte „Art“ als Freitext
/// der Schule („Entfall“, „Raumvertretung“, „Vertretung“ …). Grenze: Ein
/// unbekannter Ausdruck gilt als Vertretung, nie als Ausfall – lieber eine
/// gelbe Zeile zu viel als ein Kind, das zu Hause bleibt.
({ChangeKind kind, String? detail}) classifySubstitution(
  Substitution s, {
  required ForkL10n t,
  String? lessonRoom,
  List<String> lessonTeachers = const [],
  String Function(String kuerzel)? nameOf,
}) {
  String name(String k) => nameOf?.call(k) ?? k;
  final art = (_plain(s.art) ?? '').toLowerCase();
  final hint = _plain(s.hinweis);
  final room = _plain(s.raum);
  final roomBefore = _plain(s.raum_alt) ?? lessonRoom;
  final absent = _plain(s.Lehrerkuerzel);
  final sub = _plain(s.Vertreterkuerzel);
  final subText = _plain(s.vertreter);

  final cancelled =
      PortalRules.cancelKind.hasMatch(art) ||
      (hint != null && PortalRules.cancelHint.hasMatch(hint.toLowerCase()));
  if (cancelled) {
    // Doppelbesetzung: Fehlt nur eine von zwei Lehrkräften, findet die
    // Stunde statt (Schule A: D, M, E zu zweit). Ohne diese Grenze zeigte „Heute“
    // einen Ausfall, obwohl die zweite Lehrkraft unterrichtet.
    // Mehrere Kürzel in der Zeile („AAA, BBB“) einzeln (KidPlan.kuerzelOf).
    // Ursache (Prüfung 27.10.26): Verglichen wurde die ganze Angabe mit
    // einzelnen Kürzeln; fehlten zwei von drei Lehrkräften, galt die
    // Stunde als ausgefallen.
    final gone = KidPlan.kuerzelOf(absent);
    final others = lessonTeachers.where((t) => !gone.contains(t)).toList();
    if (absent != null &&
        gone.any(lessonTeachers.contains) &&
        others.isNotEmpty) {
      return (
        kind: ChangeKind.substitution,
        detail: t.teacherAbsent(name(absent)),
      );
    }
    return (kind: ChangeKind.cancelled, detail: hint);
  }

  // Freisetzung (PortalRules.releaseKind): kein Ausfall, aber auch keine
  // Vertretung durch jemanden – Vertreter- und Raumspalten nennen dort die
  // freigesetzte Lehrkraft bzw. den alten Raum (Rückmeldung 06.11.26).
  if (PortalRules.releaseKind.hasMatch(art)) {
    return (kind: ChangeKind.substitution, detail: hint ?? _plain(s.art));
  }

  // Unbekanntes Wort in „Art“ melden (report_terms.dart, nur mit
  // erweiterter Zustimmung gesendet); die Zeile gilt weiter als Vertretung.
  if (art.isNotEmpty && !PortalRules.knownArt.hasMatch(art)) {
    TermLog.instance.note('vertretungsplan.php', 'Art', _plain(s.art));
  }
  final sameTeacher = (sub == null && subText == null) || sub == absent;
  final roomMoved = room != null && room != roomBefore;
  if (art.contains('raum') || (sameTeacher && roomMoved)) {
    return (
      kind: ChangeKind.roomChange,
      detail: room == null
          ? hint
          : (roomBefore != null && roomBefore != room
                ? t.roomInsteadOf(room, roomBefore)
                : room),
    );
  }

  // Auch die Spalte „Vertreter“ über das Namensverzeichnis: Der Plan als
  // HTML-Tabelle (liblanis substitutions/parser.dart, Zweig ohne AJAX) füllt
  // nur „Vertreter“/„Lehrer“, keine Kürzel-Spalten – bei Schule A steht dort
  // das Kürzel selbst (Bildschirmfoto 21.10.26: Vertretung mit Kürzel,
  // obwohl der Name aus „Mein Unterricht“ bekannt war). Grenze: Steht dort
  // schon ein Name, bleibt er unverändert (KidPlan.teacherFull übersetzt nur
  // bekannte Kürzel); unbekannte Kürzel bleiben Kürzel.
  final who = sub != null
      ? name(sub)
      : (subText == null ? null : name(subText));
  final parts = [?who, if (roomMoved) room];
  return (
    kind: ChangeKind.substitution,
    detail: parts.isEmpty ? (hint ?? _plain(s.art)) : parts.join(', '),
  );
}

/// Nennt die Zeile einen anderen Kurs, den die Klasse in dieser Stunde hat
/// ([classCodes], KidPlan.classCodes)? Dann betrifft sie sicher den
/// Parallelkurs, nicht die Stunde [o]. Ursache (Rückmeldung 21.10.26):
/// Schule B kürzt Ethik „ETHI“ ab – kein Eintrag in SubjectNames.known,
/// [_otherSubject] allein hätte den Ausfall weiter Religion zugeordnet.
bool _otherCourse(Set<String> codes, PlanLesson o, Set<String> classCodes) {
  final own = o.short.toUpperCase();
  if (codes.isEmpty || codes.contains(own)) return false;
  return codes.any((c) => c != own && classCodes.contains(c));
}

/// Nennt die Zeile (Fächer [codes], Fach und altes Fach) sicher ein anderes
/// Fach als die Stunde [o]? Ja nur, wenn KEIN Kürzel zur Stunde passt und
/// JEDES Kürzel einem Fachnamen zugeordnet ist (Plan des Kindes, sonst
/// SubjectNames.known), der vom Fach der Stunde abweicht – z. B. „ETH“
/// (Ethik) neben „Ev. Religion“. Unbekannte Kürzel ergeben nein.
bool _otherSubject(
  Set<String> codes,
  PlanLesson o,
  Map<String, String> planNames,
) {
  if (codes.isEmpty) return false;
  String norm(String s) => s.trim().toLowerCase();
  for (final c in codes) {
    if (c == o.short.toUpperCase()) return false;
    final base = c.replaceAll(RegExp(r'\d+$'), '');
    final name =
        planNames[c] ?? SubjectNames.known[c] ?? SubjectNames.known[base];
    if (name == null || norm(name) == norm(o.subject)) return false;
  }
  return true;
}

/// Betrifft die Zeile die Stunde des Kindes? Bei Parallelgruppen stehen
/// auch die Vertretungen der ANDEREN Gruppen im Klassenplan (Lehrkraft der
/// anderen Gruppe fehlt). Grenze: Ohne Lehrerkürzel in der Zeile wird sie
/// angenommen – sonst ginge ein echter Ausfall verloren.
///
/// Mehrere Kürzel („AAA, BBB“) werden einzeln verglichen (KidPlan.kuerzelOf),
/// es genügt eines. Ursache (Prüfung 27.10.26): Die ganze Angabe wurde mit
/// den einzelnen Kürzeln der Stunde verglichen – fehlte eine Doppelbesetzung
/// ganz, ging der Ausfall still verloren.
bool _concerns(Substitution s, PlanLesson? lesson) {
  final absent = KidPlan.kuerzelOf(_plain(s.Lehrerkuerzel));
  if (lesson == null || absent.isEmpty || lesson.teacher == null) return true;
  return _namesTeacher(absent, lesson);
}

/// Nennt die Zeile ([absent], Kürzel aus „Lehrer“) eine Lehrkraft der
/// Stunde [o]? Dann gehört sie sicher zu dieser Stunde – auch wenn „Fach“
/// ein anderes nennt (Fachwechsel ohne „altes Fach“, siehe [_overlay]).
bool _namesTeacher(List<String> absent, PlanLesson o) {
  final own = KidPlan.kuerzelOf(o.teacher);
  return absent.any(own.contains);
}

/// Der Plan mit den Vertretungen der angezeigten Woche ([week], Mo–Fr) –
/// für Tag und Woche im Kalender, und (über [applySubstitutions]) für
/// Heute, den Kasten „Morgen“, das „!“ am Reiter und die Hinweise.
///
/// Ursache: Mit dem Wegfall der bisherigen Ansicht (Entscheidung 17.10.26)
/// gab es den Vertretungsplan sonst nur noch auszugsweise in „Heute“.
/// Zuordnung je Stunde über die Stundennummer und die Lehrkraft der Gruppe
/// (_concerns), Art über classifySubstitution. Grenze: Bei offener
/// Gruppenwahl („2 Gruppen – wählen“) wird die Zeile jeder passenden Gruppe
/// angehängt – ohne Lehrerkürzel als „bitte prüfen“, weil offen ist,
/// welche gemeint ist; Tage außerhalb von [week] bleiben unberührt.
///
/// [free]: schulfreie Tage (freeDaysFrom) – an ihnen bleibt der Tag leer.
KidPlan planWithSubstitutions({
  required KidPlan plan,
  required List<SubstitutionDay> days,
  required List<DateTime> week,
  required ForkL10n t,
  Map<DateTime, String> free = const {},
  String className = '',
}) => _overlay(
  plan: plan,
  days: days,
  week: week,
  t: t,
  free: free,
  className: className,
).plan;

/// [planWithSubstitutions] samt den Zeilen, die keine Stunde des Plans
/// trafen (für [applySubstitutions]).
///
/// Fach der Zeile: Bei parallelen Gruppen verschiedener Fächer
/// (Religion/Ethik) muss Fach ODER altes Fach (Fachwechsel: „Fach“ ist das
/// neue) dem Kürzel der Gruppe gleichen. Ursache (Prüfung 20.10.26):
/// Bisher verlangte der Kalender, dass „Fach“ dem Kürzel im Plan gleicht –
/// ein Fachwechsel fiel so durch, Heute zeigte ihn.
///
/// Eine einzelne Stunde wird verworfen, wenn die Zeile sicher ein ANDERES
/// Fach nennt ([_otherSubject]). Ursache (Rückmeldung 21.10.26): Im
/// eigenen Stundenplan eines Schülerkontos steht nur der eigene Kurs
/// (Ev. Religion), nicht die Parallelkurse; der Vertretungsplan von
/// Schule B hat keine Spalte Lehrerkürzel, also prüft [_concerns] nichts –
/// der Ausfall des Ethikkurses erschien als Ausfall von Religion. Grenze:
/// Ein unbekanntes Kürzel verwirft nichts (lieber ein Hinweis zu viel als
/// ein verpasster Ausfall); nennt die Zeile eine Lehrkraft der Stunde,
/// verwirft das Fach nichts (Fachwechsel ohne „altes Fach“).
///
/// Unsicher = „bitte prüfen“ (ChangeKind.unclear), nie sicherer Ausfall:
/// Zeile ohne Lehrerkürzel für mehrere Gruppen, Einzelstunde mit eigenem
/// Fach, aber fremder Lehrkraft, Parallelkurs nicht genannt.
({KidPlan plan, List<(DateTime, Substitution)> unmatched}) _overlay({
  required KidPlan plan,
  required List<SubstitutionDay> days,
  required List<DateTime> week,
  required ForkL10n t,
  Map<DateTime, String> free = const {},
  String className = '',
  bool? mixed,
}) {
  final unmatched = <(DateTime, Substitution)>[];
  final freeIdx = [
    for (var i = 0; i < week.length && i < plan.days.length; i++)
      if (free.containsKey(DateTime(week[i].year, week[i].month, week[i].day)))
        i,
  ];
  if (days.isEmpty && freeIdx.isEmpty) {
    return (plan: plan, unmatched: unmatched);
  }
  final out = [
    for (final d in plan.days) [for (final c in d) List.of(c.options)],
  ];
  String nameOf(String k) => plan.teacherFull(k) ?? k;
  // Kürzel → Fach aus dem Plan des Kindes (für _otherSubject).
  final planNames = {
    for (final d in plan.days)
      for (final c in d)
        for (final o in c.options) o.short.toUpperCase(): o.subject,
  };
  var changed = false;
  // Nur ein Plan mit mehreren Klassen wird gefiltert. Ursache (Export
  // 28.10.26): Ein Elternkonto mit einem Kind bekommt nur dessen Klasse
  // („Vertretungsplan für 06 XY“), dort brächte der Filter nichts – nur
  // das Risiko, bei falsch erkannter Klasse echte Ausfälle zu verlieren.
  // [mixed] von außen: applySubstitutions ruft je Tag auf und bestimmt den
  // Plan-weiten Wert vorher (Prüfung 28.10.26: je Tag gerechnet galt ein
  // Tag mit nur der fremden Klasse als „nicht gemischt“).
  final isMixed = mixed ?? mixedClassPlan(days, className);
  for (final i in freeIdx) {
    for (final c in out[i]) {
      c.clear();
    }
    changed = true;
  }
  for (final d in days) {
    final date = DateTime(d.dateTime.year, d.dateTime.month, d.dateTime.day);
    final wd = week.indexWhere(
      (w) => w.year == date.year && w.month == date.month && w.day == date.day,
    );
    if (wd < 0 || wd >= out.length || freeIdx.contains(wd)) continue;
    for (final s in d.substitutions) {
      // Zeilen anderer Klassen (Spalte „Klasse“) gehören nicht zum Kind
      // (substitutionForClass, Ursache dort) – nur bei gemischtem Plan.
      if (isMixed && !substitutionForClass(s.klasse, className)) continue;
      final hours = hoursOf(s.stunde);
      final codes = {
        for (final c in [_plain(s.fach), _plain(s.fach_alt)])
          if (c != null) c.toUpperCase(),
      };
      final absent = KidPlan.kuerzelOf(_plain(s.Lehrerkuerzel));
      var hit = false;
      for (var i = 0; i < plan.slots.length && i < out[wd].length; i++) {
        if (!hours.contains(slotNumber(plan.slots[i].label))) continue;
        final opts = out[wd][i];
        final cls = plan.classCodesAt(wd, i);
        // Erst alle passenden Gruppen sammeln, dann eintragen: Ob die Zeile
        // eindeutig ist, hängt davon ab, wie viele sie trifft.
        final fits = <(int, bool)>[];
        for (var j = 0; j < opts.length; j++) {
          final o = opts[j];
          final own = o.short.toUpperCase();
          // Nennt die Zeile eine Lehrkraft der Stunde, gehört sie dazu –
          // Fach und Kurs entscheiden dann nicht mehr. Ursache (Prüfung
          // 27.10.26): Ein Fachwechsel ohne „altes Fach“ („D“ statt „M“,
          // Lehrkraft der Mathestunde) fiel durch _otherSubject, landete
          // bei den Zeilen ohne Stunde und entfiel dort (Klasse hat
          // Unterricht).
          final byTeacher = _namesTeacher(absent, o);
          if (!byTeacher) {
            if (opts.length > 1 && codes.isNotEmpty && !codes.contains(own)) {
              continue;
            }
            if (opts.length == 1 &&
                (_otherCourse(codes, o, cls) ||
                    _otherSubject(codes, o, planNames))) {
              continue;
            }
          }
          // Lehrkraft passt nicht: bei einer einzelnen Stunde mit genau
          // diesem Fach „bitte prüfen“ statt verwerfen (Prüfung 27.10.26 –
          // der Plan kann eine andere Lehrkraft nennen als das Portal).
          // Grenze: Parallelgruppen und Zeilen ohne eigenes Fach verwerfen
          // weiter, dort gehört die Zeile zur Gruppe der genannten Lehrkraft.
          if (!_concerns(s, o)) {
            if (opts.length == 1 && codes.contains(own)) fits.add((j, true));
            continue;
          }
          fits.add((j, false));
        }
        // Trifft die Zeile ohne Lehrerkürzel mehrere Gruppen (Projekt Text
        // bei CCC und DDD), ist offen, welche gemeint ist: „bitte prüfen“.
        // Ursache (Prüfung 27.10.26): Jede Gruppe galt als sicher
        // ausgefallen, damit auch die gewählte. Grenze: Nennt die Zeile ein
        // Fach, das nur EINE Gruppe hat, bleibt sie eindeutig.
        final ambiguous = fits.length > 1 && absent.isEmpty;
        for (final (j, teacherOff) in fits) {
          final o = opts[j];
          hit = true;
          final c = classifySubstitution(
            s,
            t: t,
            lessonRoom: o.room,
            lessonTeachers: KidPlan.kuerzelOf(o.teacher),
            nameOf: nameOf,
          );
          // Unsicher (ChangeKind.unclear): Die Klasse hat in dieser Stunde
          // Parallelkurse, die Zeile nennt aber nicht den des Kindes –
          // sondern keinen oder einen unbekannten (Rückmeldung 21.10.26:
          // „als zu prüfen kennzeichnen“ statt sicherem Ausfall). Nennt sie
          // eine Lehrkraft der Stunde, ist sie sicher (_namesTeacher).
          final own = o.short.toUpperCase();
          final unclear =
              ambiguous ||
              teacherOff ||
              (opts.length == 1 &&
                  !_namesTeacher(absent, o) &&
                  !codes.contains(own) &&
                  cls.any((x) => x != own));
          final kind = unclear ? ChangeKind.unclear : c.kind;
          // Sichere Angabe schlägt unsichere, Ausfall schlägt alles; sonst
          // bleibt die erste.
          final old = o.change;
          final replace =
              old == null ||
              (old == ChangeKind.unclear && kind != ChangeKind.unclear) ||
              (kind == ChangeKind.cancelled && old != ChangeKind.cancelled);
          if (!replace) continue;
          String what() => switch (c.kind) {
            ChangeKind.cancelled => t.changeCancelledNoun,
            ChangeKind.roomChange => t.changeRoom,
            _ => t.changeSubstitution,
          };
          final code = _plain(s.fach) ?? _plain(s.fach_alt);
          opts[j] = PlanLesson(
            subject: o.subject,
            short: o.short,
            room: kind == ChangeKind.roomChange
                ? (_plain(s.raum) ?? o.room)
                : o.room,
            teacher: o.teacher,
            change: kind,
            changeDetail: unclear
                ? (code == null
                      ? t.unclearNoCourse(what())
                      : t.unclearCourse(what(), code))
                : c.detail,
            changeRoom: _plain(s.raum),
          );
          changed = true;
        }
      }
      if (!hit) unmatched.add((date, s));
    }
  }
  if (!changed) return (plan: plan, unmatched: unmatched);
  return (
    plan: KidPlan(
      firstName: plan.firstName,
      colorIndex: plan.colorIndex,
      slots: plan.slots,
      days: [
        for (final d in out) [for (final o in d) PlanCell(o)],
      ],
      teacherNames: plan.teacherNames,
      timed: plan.timed,
      customTimes: plan.customTimes,
      schoolTimes: plan.schoolTimes,
      classCodes: plan.classCodes,
    ),
    unmatched: unmatched,
  );
}

/// Vertretungen eines Kindes: als [ChangeItem]s (Kasten, Wochenleiste,
/// „!“, Hinweise) und für [today] eingearbeitet in die Abschnitte des Tages
/// – beides aus dem überlagerten Plan wie im Kalender ([_overlay]).
///
/// Ursache (Prüfung 20.10.26): Bisher ordnete Heute eine Zeile dem ganzen
/// Abschnitt zu, in dem ihre erste Stunde liegt. Fiel nur die 6. Stunde
/// einer Doppelstunde 5–6 aus, galt auf Heute die ganze Doppelstunde als
/// ausgefallen und das Schulende lag eine Stunde zu früh; der Kalender
/// zeigte richtig nur die 6. Jetzt teilt dayBlocks die Doppelstunde
/// (PlanLesson.sameAs vergleicht die Änderung mit).
///
/// Zeilen ohne passende Stunde des Kindes: Trifft die Stundennummer keine
/// Zeile des Plans (Zählweise unbekannt), bleiben sie im Kasten – sonst
/// ginge ein echter Ausfall verloren. Ist die Stunde im Klassenplan leer
/// (Zusatz- oder verlegte Stunde), bleiben sie ohne Ausfall. Hat die
/// Klasse dort Unterricht, aber nicht in der Gruppe des Kindes, betreffen
/// sie ein anderes Kind und entfallen – bisher erschienen sie als Ausfall
/// im Kasten, im „!“ und als Hinweis.
///
/// Grenze: Zählt eine Schule im Vertretungsplan Einzelstunden, im
/// Stundenplan aber Blöcke, verschiebt sich die Zuordnung – noch
/// ungeprüft, an Schule A standen bisher keine Vertretungen im Plan.
({List<ChangeItem> changes, List<DayLesson> today}) applySubstitutions({
  required KidPlan plan,
  required GroupChoice choice,
  required List<SubstitutionDay> days,
  required DateTime now,
  required ForkL10n t,
  String Function(String code)? subjectName,
  Map<DateTime, String> free = const {},
  String className = '',
}) {
  final todayWd = now.weekday - 1;
  final todayDate = DateTime(now.year, now.month, now.day);
  // Schulfrei (freeDaysFrom): kein Unterricht, keine Vertretungen.
  var today = free.containsKey(todayDate)
      ? const <DayLesson>[]
      : dayLessonsFor(plan, todayWd, choice, t: t);

  final subjects = <String, String>{
    for (final d in plan.days)
      for (final c in d)
        for (final o in c.options) o.short.toUpperCase(): o.subject,
  };

  final changes = <(DateTime, int, ChangeItem)>[];
  final seen = <String>{};
  void add(int order, ChangeItem c) {
    if (!seen.add('${c.day}|${c.slot}|${c.kind}|${c.detail}')) return;
    changes.add((c.day, order, c));
  }

  final mixed = mixedClassPlan(days, className);
  for (final d in days) {
    final date = DateTime(d.dateTime.year, d.dateTime.month, d.dateTime.day);
    final wd = date.weekday - 1;
    if (wd > 4 || wd >= plan.days.length || free.containsKey(date)) continue;
    final week = [
      for (var i = 0; i < 5; i++)
        DateTime(date.year, date.month, date.day - wd + i),
    ];
    final o = _overlay(
      plan: plan,
      days: [d],
      week: week,
      t: t,
      className: className,
      mixed: mixed,
    );
    for (final b in dayBlocks(o.plan, wd, choice)) {
      final changed = switch (b.content) {
        ResolvedLesson(:final lesson) => [lesson],
        ResolvedOpen(:final options) => options,
        ResolvedNone() => const <PlanLesson>[],
      }.where((l) => l.change != null);
      for (final l in changed) {
        add(
          b.firstSlot,
          ChangeItem(
            day: date,
            slot: blockLabel(o.plan, b),
            subject: l.subject,
            kind: l.change!,
            detail: l.changeDetail,
            room: l.changeRoom ?? l.room,
          ),
        );
      }
    }
    if (date == todayDate) today = dayLessonsFor(o.plan, wd, choice, t: t);

    for (final (_, s) in o.unmatched) {
      final hours = hoursOf(s.stunde);
      final slotIdx = [
        for (var i = 0; i < plan.slots.length; i++)
          if (hours.contains(slotNumber(plan.slots[i].label))) i,
      ];
      final c = classifySubstitution(
        s,
        t: t,
        nameOf: (k) => plan.teacherFull(k) ?? k,
      );
      if (slotIdx.isNotEmpty) {
        // Klassenplan: Stammt plan.days aus dem persönlichen Plan, stehen
        // die Kurse der Klasse in KidPlan.classCodes. Ursache (Prüfung
        // 27.10.26): Geprüft wurde nur plan.days – in einer Freistunde des
        // Kindes, in der die Klasse WPU hat, erschien die Vertretung des
        // WPU-Kurses als Zusatzstunde. Grenze: Ohne Klassenplan (leere
        // classCodes) zählt weiter nur plan.days.
        final classHasLesson = slotIdx.any(
          (i) =>
              (i < plan.days[wd].length && !plan.days[wd][i].isEmpty) ||
              plan.classCodesAt(wd, i).isNotEmpty,
        );
        // Freisetzung: wie ein Ausfall nie eine Zusatzstunde (Prüfung
        // 06.11.26, PortalRules.releaseKind).
        final released = PortalRules.releaseKind.hasMatch(
          (_plain(s.art) ?? '').toLowerCase(),
        );
        if (classHasLesson || c.kind == ChangeKind.cancelled || released) {
          continue;
        }
      }
      final code = _plain(s.fach) ?? _plain(s.fach_alt) ?? '';
      add(
        slotIdx.isEmpty ? 99 : slotIdx.first,
        ChangeItem(
          day: date,
          slot: slotIdx.isNotEmpty
              ? plan.slots[slotIdx.first].label
              : '${s.stunde.trim()}.',
          subject:
              subjects[code.toUpperCase()] ??
              (code.isEmpty
                  ? t.lessonFallback
                  : (subjectName?.call(code) ?? code)),
          kind: c.kind,
          detail: c.detail,
          room: _plain(s.raum),
        ),
      );
    }
  }
  changes.sort((a, b) {
    final d = a.$1.compareTo(b.$1);
    return d != 0 ? d : a.$2.compareTo(b.$2);
  });
  return (changes: [for (final c in changes) c.$3], today: today);
}

/// Ein Kind für „Heute“.
ChildToday childTodayFromLanis({
  required KidPlan plan,
  required GroupChoice choice,
  required List<SubstitutionDay> substitutions,
  required DateTime now,
  required String school,
  required ForkL10n t,
  String className = '',
  bool canReportAbsence = false,
  String Function(String code)? subjectName,
  String? mealHint,
  String? mensaUrl,
  int openHomework = 0,
  List<({String subject, String name, DateTime? until})> submissions = const [],
  int unreadMessages = 0,
  Uint8List? photo,
  Map<DateTime, String> free = const {},
  String? lunch,
  DateTime? mealUnordered,
  String? lowBalance,
  List<OpenPayment> payments = const [],
  ({String kind, String detail})? reportedAbsence,
  Set<DateTime> sickDays = const {},
  List<({DateTime day, String until})> mealCancel = const [],
}) {
  final r = applySubstitutions(
    plan: plan,
    choice: choice,
    days: substitutions,
    now: now,
    t: t,
    subjectName: subjectName,
    free: free,
    className: className,
  );
  final freeLabel = free[DateTime(now.year, now.month, now.day)];
  return ChildToday(
    firstName: plan.firstName,
    school: school,
    className: className,
    colorIndex: plan.colorIndex,
    lessons: r.today,
    periodsLabel: freeLabel != null
        ? null
        : periodsLabelFor(plan, now.weekday - 1, choice, t: t),
    changes: r.changes,
    canReportAbsence: canReportAbsence,
    mealHint: freeLabel != null ? null : mealHint,
    mensaUrl: mensaUrl,
    openHomework: openHomework,
    submissions: submissions,
    unreadMessages: unreadMessages,
    photo: photo,
    freeLabel: freeLabel,
    lunch: freeLabel != null ? null : lunch,
    mealUnordered: mealUnordered,
    lowBalance: lowBalance,
    payments: payments,
    reportedAbsence: reportedAbsence,
    sickDays: sickDays,
    mealCancel: mealCancel,
    schoolInfos: schoolInfosOf(substitutions),
  );
}

/// Nachrichten der Schule je Tag aus dem Vertretungsplan
/// ([ChildToday.schoolInfos]): Zeilen der Tabelle `.infos` als Text, ohne
/// Überschrift („Allgemein“) und ohne leere Zeilen; doppelte Texte eines
/// Tages einmal. Grenze: Formatierung (fett, Listen) geht verloren.
List<({DateTime day, String text})> schoolInfosOf(List<SubstitutionDay> days) {
  final out = <({DateTime day, String text})>[];
  for (final d in days) {
    final infos = d.infos;
    if (infos == null || infos.isEmpty) continue;
    final DateTime date;
    try {
      date = d.dateTime;
    } catch (_) {
      continue;
    }
    final day = DateTime(date.year, date.month, date.day);
    for (final text in _schoolInfoTexts[infos] ??= _parseSchoolInfos(infos)) {
      out.add((day: day, text: text));
    }
  }
  return out;
}

/// Zwischenspeicher je Liste `SubstitutionDay.infos`. Ursache (Prüfbefund
/// 9570): Der Kalender (live_plan_page.dart dayNotes) las das HTML bei
/// jedem Neuaufbau neu aus. Grenze: Schlüssel ist das Listenobjekt – ein
/// neuer Abruf liefert neue Listen und wird neu gelesen; die Ablage
/// (substitution_history.dart) gibt dieselben Objekte zurück. Expando hält
/// die Liste nicht fest. Beleg: school_info_test.dart „liest einmal“.
final _schoolInfoTexts = Expando<List<String>>('schoolInfoTexts');

@visibleForTesting
int schoolInfoParses = 0;

List<String> _parseSchoolInfos(List<SubstitutionInfo> infos) {
  schoolInfoParses++;
  final seen = <String>{};
  final out = <String>[];
  for (final info in infos) {
    for (final v in info.values) {
      final text = html_parser
          .parseFragment(v)
          .text!
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty || !seen.add(text)) continue;
      out.add(text);
    }
  }
  return List.unmodifiable(out);
}

/// [schoolInfosOf] je Tag (Kalender, Tagesansicht).
Map<DateTime, List<String>> schoolInfosByDay(List<SubstitutionDay> days) {
  final out = <DateTime, List<String>>{};
  for (final i in schoolInfosOf(days)) {
    (out[i.day] ??= []).add(i.text);
  }
  return out;
}

/// „Musterschule (Frankfurt)“ → „Musterschule“.
String shortSchoolName(String name) =>
    name.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '').trim();

/// Klasse aus den Kursnamen von „Mein Unterricht“ („Naturwissenschaften
/// 06 xy (061BSP05-XYZ)“ → „06 XY“), häufigster Treffer gewinnt.
///
/// Ursache: Elternkonten liefern die Klasse nicht in den Benutzerdaten, und
/// Stundenplan/Vertretungsplan nennen sie nur im Seitentitel, den liblanis
/// nicht weitergibt. Grenze: Ohne Kurs mit Klassenangabe bleibt sie leer.
String classFromCourses(List<String> courseNames) {
  final count = <String, int>{};
  for (final c in courseNames) {
    final m = RegExp(r'\b(\d{2})\s+([a-zA-Z]{1,3})\b').firstMatch(c);
    if (m == null) continue;
    final k = '${m[1]} ${m[2]!.toUpperCase()}';
    count[k] = (count[k] ?? 0) + 1;
  }
  if (count.isEmpty) return '';
  return (count.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
}

// ---- Kalender ---------------------------------------------------------------

/// Hinweis zum Mittagessen („Kein Essen für alle Jg.!“)? Solche Einträge
/// stehen an Schule A fast jede Woche im Kalender (Kategorie „Erinnerung“,
/// Export 16.10.26: 6 von 23 Terminen). Als Kachel unter „Demnächst“
/// verdrängten sie die echten Termine; sie erscheinen stattdessen als
/// Hinweis am Tag neben „Essen bestellen“ ([mealHintFor]). Grenze: Nur das
/// Wort „Essen“/„Mittagessen“/„Mensa“ als ganzes Wort („Interessen“ nicht).
bool isMealNote(String title) => PortalRules.meal.hasMatch(title);

/// Allgemeiner Feiertag ohne Bezug zur Schule („Reformationstag“), siehe
/// PortalRules.plainHoliday; Satzzeichen am Ende zählen nicht.
bool isPlainHoliday(String title) => PortalRules.plainHoliday.hasMatch(
  title.toLowerCase().trim().replaceAll(RegExp(r'[\s!.:]+$'), ''),
);

/// Letzter Tag eines Termins. Ganztägige Einträge enden oft um 0 Uhr des
/// Folgetags (exklusiv) – dann zählt der Vortag. EINE Regel für
/// [freeDaysFrom], [weekItemsFromCalendar] und [mealHintFor]. Ursache
/// (Prüfung 27.10.26): Nur freeDaysFrom kannte sie; ein eintägiger Termin
/// stand in „Demnächst“ als „bis morgen“, ein Essenshinweis galt einen Tag
/// zu lang. Grenze: Endet ein Termin um 0 Uhr seines Anfangstags, bleibt
/// es dieser Tag.
DateTime lastDayOf(CalendarEvent e) {
  final a = DateTime(e.startTime.year, e.startTime.month, e.startTime.day);
  final b = DateTime(e.endTime.year, e.endTime.month, e.endTime.day);
  final midnight = e.endTime.hour == 0 && e.endTime.minute == 0;
  return midnight && b.isAfter(a) ? DateTime(b.year, b.month, b.day - 1) : b;
}

/// Schulfreie Schultage (Mo–Fr) ab heute laut Schulkalender: Tag → Titel
/// des Eintrags („Herbstferien“). Heute, Kalender und Kursseite leeren an
/// diesen Tagen den Stundenplan (planWithSubstitutions, applySubstitutions,
/// nextLessonOf).
///
/// Ursache (Prüfung 20.10.26): Freie Tage wirkten nirgends auf den Plan –
/// in den Ferien zeigte Heute „Jetzt Mathe“, während „Demnächst“ schon
/// „Schulfrei“ sagte.
///
/// Was zählt: Kategorie der Schule für Ferien/freie Tage
/// (PortalRules.freeCategories) oder ein Titel, der nur den freien Tag
/// nennt (PortalRules.freeDayTitle – „Ferienbetreuung“ zählt nicht);
/// ganztägig oder über mehrere Tage; nicht nur für einen Teil des Tages
/// (PortalRules.partialDay); für die eigene Klasse ([forClass]). Grenzen:
/// Allgemeine Feiertage in der Ferien-Kategorie („Reformationstag“, an
/// Schule B so eingetragen) zählen nicht – manche sind Schultage. Ein
/// Ferieneintrag mit Uhrzeit über mehrere Tage (Schule A: 05.10. 11:00 bis
/// 16.10. 12:00) gilt an allen seinen Tagen ganz. Gesetzliche Feiertage in
/// Hessen kommen unabhängig vom Kalender hinzu (hessenHolidays, 06.11.26).
Map<DateTime, String> freeDaysFrom(
  List<CalendarEvent> events,
  DateTime now, {
  String className = '',
  int days = 400,
}) {
  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  final today = dayOf(now);
  final last = DateTime(today.year, today.month, today.day + days);
  final out = <DateTime, String>{};
  for (final e in events) {
    final title = e.title.trim();
    if (title.isEmpty) continue;
    final cat = (e.category?.name ?? '').toLowerCase();
    final named = PortalRules.freeDayTitle.hasMatch(title);
    if (!named && !PortalRules.freeCategories.any(cat.contains)) continue;
    if (!named && isPlainHoliday(title)) continue;
    if (PortalRules.partialDay.hasMatch(title)) continue;
    if (!forClass(title, className)) continue;
    final a = dayOf(e.startTime);
    final b = lastDayOf(e);
    final endsAtMidnight = e.endTime.hour == 0 && e.endTime.minute == 0;
    final startsAtMidnight = e.startTime.hour == 0 && e.startTime.minute == 0;
    final whole =
        e.allDay ||
        b.isAfter(a) ||
        (startsAtMidnight && (endsAtMidnight || e.endTime.hour >= 23));
    if (!whole) continue;
    for (
      var d = a.isBefore(today) ? today : a;
      !d.isAfter(b) && !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (d.weekday <= DateTime.friday) out.putIfAbsent(d, () => title);
    }
  }
  // Gesetzliche Feiertage in Hessen (holidays_hessen.dart): immer frei,
  // auch wenn die Schule sie nicht einträgt. Ein Eintrag der Schule am
  // selben Tag (z. B. „Herbstferien“) geht vor.
  for (var y = today.year; y <= last.year; y++) {
    for (final h in hessenHolidays(y).entries) {
      if (h.key.isBefore(today) || h.key.isAfter(last)) continue;
      if (h.key.weekday <= DateTime.friday) {
        out.putIfAbsent(h.key, () => h.value);
      }
    }
  }
  return out;
}

/// Name eines freien Tags für „Heute“ und das Widget: Ferien immer mit
/// demselben Wort (PortalRules.schoolBreak), sonst der Titel der Schule.
String freeDayName(ForkL10n t, String title) =>
    PortalRules.schoolBreak.hasMatch(title) ? t.schoolBreakName : title;

/// Spanne der schulfreien Tage (freeDaysFrom, `days`) für Heute und die
/// Sammelmeldung: heute bis zum nächsten Schultag, auch Freitag → Montag.
/// EIN Wert für die App (live_today_page.dart) und den Hintergrund
/// (notify_task.dart). Ursache (Prüfung 27.10.26): Der Hintergrund rechnete
/// ohne freie Tage – eine Änderung am freien Tag kam dort hinzu, die App
/// nahm sie heraus, der nächste Lauf meldete sie mit Ton erneut.
const freeDaysAhead = 3;

/// Termine ab jetzt für die nächsten [days] Tage.
///
/// [includeMeals] = false für „Heute“ (dort steht der Essenshinweis an der
/// Kinderkarte), true für die vollständige Liste im Kalender.
///
/// Art nach Kategorie der Schule (Schule A: „Arbeiten“, „Ferien/Schulfreie
/// Tage“, „Erinnerung“ …) und Stichworten im Titel. Ausgelassen:
/// „Pausenaufsicht“ und „Schulwochen“ (Lehrerdienst bzw. A/B-Wochen, für
/// Eltern nur Rauschen) sowie Termine, die sicher nur andere Klassen oder
/// Jahrgänge betreffen ([forClass]), wenn die Klasse bekannt ist.
///
/// [skipHolidays]: allgemeine Feiertage weglassen (PortalRules.plainHoliday)
/// – für „Demnächst“; der Kalender zeigt alles.
List<WeekItem> weekItemsFromCalendar(
  List<CalendarEvent> events,
  DateTime now, {
  int? childIndex,
  String className = '',
  int days = 14,
  bool includeMeals = false,
  bool skipHolidays = false,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final horizon = DateTime(now.year, now.month, now.day + days);
  final out = <(DateTime, WeekItem)>[];
  for (final e in events) {
    if (e.endTime.isBefore(now) || !e.startTime.isBefore(horizon)) continue;
    final cat = (e.category?.name ?? '').toLowerCase();
    if (PortalRules.skipCategories.any(cat.contains)) continue;
    final title = e.title.trim();
    if (title.isEmpty) continue;
    if (!forClass(title, className)) continue;
    final meal = isMealNote(title);
    if (meal && !includeMeals) continue;
    final lower = title.toLowerCase();
    if (skipHolidays && isPlainHoliday(lower)) continue;
    final kind = meal
        ? WeekKind.meal
        : PortalRules.examCategories.any(cat.contains) ||
              PortalRules.examTitle.hasMatch(lower)
        ? WeekKind.exam
        : (PortalRules.freeCategories.any(cat.contains) ||
                  PortalRules.freeTitle.hasMatch(lower)
              ? WeekKind.free
              : (lower.contains(PortalRules.deadlineWord)
                    ? WeekKind.deadline
                    : WeekKind.event));
    final start = e.startTime;
    final day = start.isBefore(today)
        ? today
        : DateTime(start.year, start.month, start.day);
    final endDay = lastDayOf(e);
    final timed = !e.allDay && !(start.hour == 0 && start.minute == 0);
    out.add((
      start,
      WeekItem(
        day: day,
        title: title,
        kind: kind,
        childIndex: childIndex,
        time: timed ? _hhmm(start) : null,
        until: endDay.isAfter(day) ? endDay : null,
        place: _blank(e.place),
      ),
    ));
  }
  out.sort((a, b) {
    final d = a.$2.day.compareTo(b.$2.day);
    return d != 0 ? d : a.$1.compareTo(b.$1);
  });
  return [for (final x in out) x.$2];
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String? _blank(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// Essenshinweis für die Kinderkarte: die von heute, ab 14 Uhr die von
/// morgen (dann ist das heutige Essen vorbei, das morgige noch planbar).
String? mealHintFor(
  List<CalendarEvent> events,
  DateTime now, {
  required ForkL10n t,
  String className = '',
}) {
  final target = mealHintDay(now);
  final afternoon = target.day != now.day;
  final notes = <String>{};
  for (final e in events) {
    final title = e.title.trim();
    if (!isMealNote(title)) continue;
    if (!forClass(title, className)) continue;
    final a = DateTime(e.startTime.year, e.startTime.month, e.startTime.day);
    final b = lastDayOf(e);
    if (target.isBefore(a) || target.isAfter(b)) continue;
    notes.add(title);
  }
  if (notes.isEmpty) return null;
  final text = notes.join(' · ');
  return afternoon ? t.mealTomorrow(text) : t.mealToday(text);
}

/// Gehört eine Vertretungszeile mit der Spalte „Klasse“ [klasse] zur
/// Klasse [className] („06 XY“, „09C“)?
///
/// Ursache (Prüfung 27.10.26, bestätigt am Export eines Elternkontos vom
/// 28.10.26): Die Spalte wurde nirgends ausgewertet. Bei einem Elternkonto
/// mit zwei Kindern an einer Schule oder einem Plan mit mehreren Klassen
/// erschien „08B, 1., M, Entfall“ beim Kind aus der 6. Das Portal schreibt
/// die Klasse anders als die Benutzerdaten: „6 XY (W)“ zu „06 XY“ –
/// verglichen werden daher Jahrgang (ohne führende Null) und
/// Buchstaben-Anfang (Kürzel „ah“ ↔ „Ahorn“ wie in [forClass]), Zusätze in
/// Klammern zählen nicht.
///
/// Grenze: Nur sicher fremde Klassen fallen weg – leere Spalte, unbekannte
/// eigene Klasse oder eine Angabe ohne Jahrgang (Q1, E-Phase, Kurs-Namen)
/// behalten die Zeile, lieber ein Hinweis zu viel als ein verpasster
/// Ausfall. Mehrere Klassen („07B, 07C“, „7a/7b“) gelten, wenn eine passt.
/// Enthält der Plan Zeilen mehrerer Klassen? Nur dann filtert
/// [substitutionForClass]. Ursache (Export 28.10.26): Ein Elternkonto mit
/// einem Kind bekommt nur dessen Klasse – dort brächte der Filter nichts,
/// nur das Risiko, bei falsch erkannter Klasse echte Ausfälle zu verlieren.
bool mixedClassPlan(List<SubstitutionDay> days, String className) =>
    className.isNotEmpty &&
    {
          for (final d in days)
            for (final s in d.substitutions) ?_classKey(s.klasse),
        }.length >
        1;

/// Vergleichsform der Spalte „Klasse“: ohne Klammerzusatz, Leerzeichen,
/// führende Null, klein; null = leer.
String? _classKey(String? klasse) {
  final k = (klasse ?? '')
      .replaceAll(RegExp(r'\([^)]*\)'), '')
      .replaceAll(RegExp(r'\s+'), '')
      .replaceFirst(RegExp(r'^0+'), '')
      .toLowerCase();
  return k.isEmpty ? null : k;
}

bool substitutionForClass(String? klasse, String className) {
  final raw = (klasse ?? '').replaceAll(RegExp(r'\([^)]*\)'), ' ').trim();
  if (raw.isEmpty) return true;
  final own = RegExp(
    r'^\s*0?(\d{1,2})\s*([a-zA-ZäöüÄÖÜß]+)?',
  ).firstMatch(className);
  if (own == null) return true;
  final grade = int.parse(own[1]!);
  final letters = own[2]?.toLowerCase();
  final part = RegExp(r'^0?(\d{1,2})\s*([a-zA-ZäöüÄÖÜß]*)$');
  for (final p in raw.split(RegExp(r'\s*[,;/+&]\s*'))) {
    final m = part.firstMatch(p.trim());
    // Ohne Jahrgang (Q1, Kursname): nicht entscheidbar, Zeile bleibt.
    if (m == null) return true;
    if (int.parse(m[1]!) != grade) continue;
    final l = m[2]!.toLowerCase();
    if (letters == null || l.isEmpty) return true;
    if (letters.startsWith(l) || l.startsWith(letters)) return true;
    // Zusammengelegte Klassen („6ab“, „6abc“): ein einzelner eigener
    // Buchstabe darin genügt (Prüfung 28.10.26).
    if (letters.length == 1 && l.length <= 4 && l.contains(letters)) {
      return true;
    }
  }
  return false;
}

/// Gilt der Termin [title] für die Klasse [className] („09C“, „06 XY“)?
/// false nur, wenn der Titel sicher und ausschließlich andere nennt.
///
/// Ursache (Wunsch 20.10.26, Schülerin einer 9. Klasse): „Demnächst“ zeigte
/// Termine wie „Elternabend 9D“ oder „Französisch 09A Arbeit“ (Kalender
/// Schule B, Export 17.10.26: 4 von 21 Terminen für andere Klassen).
///
/// false, wenn der Titel
/// - einen Jahrgangsbereich/-liste ohne den eigenen nennt ([forGrade]),
/// - Klassen nennt (PortalRules.classToken), aber nicht die eigene –
///   gleicher Jahrgang mit anderem Buchstaben zählt als andere Klasse,
/// - nur die Oberstufe nennt (Q1–Q4, E-Phase) und das Kind höchstens in
///   Jahrgang 9 ist.
///
/// Klassennamen statt Buchstaben („6 Ahorn“, im Kalender „06 ah“): Kürzel
/// und Name gelten als gleich, wenn eines mit dem anderen beginnt.
///
/// Grenzen: Eine bloße Zahl („Betriebspraktikum 9“) bleibt sichtbar, ebenso
/// alles ohne Klassenangabe und ausgeschriebene fremde Namen („6 Birke“). Ohne bekannte Klasse wird nichts ausgeblendet.
/// Kennt die App nur den Jahrgang, zählt jede Klasse dieses Jahrgangs.
bool forClass(String title, String className) {
  final own = RegExp(
    r'^\s*0?(\d{1,2})\s*([a-zA-ZäöüÄÖÜß]+)?',
  ).firstMatch(className);
  if (own == null) return true;
  final grade = int.parse(own[1]!);
  final letters = own[2]?.toLowerCase();
  if (!forGrade(title, grade)) return false;
  // Eigener Klassenname ausgeschrieben im Titel („6 Ahorn“, „06 Ahorn“):
  // sicher eigene Klasse, auch wenn daneben andere stehen.
  if (letters != null &&
      letters.length > 3 &&
      RegExp(
        '(?<!\\d)0?$grade\\s*${RegExp.escape(letters)}\\b',
        caseSensitive: false,
      ).hasMatch(title)) {
    return true;
  }
  var mentioned = false;
  for (final m in PortalRules.classToken.allMatches(title)) {
    final g = int.parse(m[1] ?? m[3]!);
    final l = (m[2] ?? m[4]!).toLowerCase();
    if (g < 5 || g > 13 || PortalRules.notClassWords.contains(l)) continue;
    if (PortalRules.placeBefore.hasMatch(title.substring(0, m.start))) {
      continue;
    }
    mentioned = true;
    // Kürzel und Name gelten als dieselbe Klasse („ah“ ↔ „Ahorn“), Ursache:
    // Schule A kürzt die Klassennamen im Kalender und in den Kursen ab.
    if (g == grade &&
        (letters == null || letters.startsWith(l) || l.startsWith(letters))) {
      return true;
    }
  }
  if (mentioned) return false;
  if (grade <= 9 && PortalRules.upperSchool.hasMatch(title)) return false;
  return true;
}

/// Gilt der Titel für [grade]? Erkennt Bereiche („5-7 Klassen“, „Jg. 8–10“)
/// und Aufzählungen („nur für 5, 6 und 7 Jg.“). Ohne Angabe: für alle.
bool forGrade(String title, int grade) {
  final range =
      PortalRules.gradeRangeBefore.firstMatch(title) ??
      PortalRules.gradeRangeAfter.firstMatch(title);
  if (range != null) {
    final a = int.parse(range[1]!);
    final b = int.parse(range[2]!);
    return grade >= a && grade <= b;
  }
  final list = PortalRules.gradeList.firstMatch(title);
  if (list != null) {
    final grades = RegExp(
      r'\d{1,2}',
    ).allMatches(list[1]!).map((m) => int.parse(m[0]!)).toSet();
    return grades.contains(grade);
  }
  return true;
}

/// [calendar] mit den Arbeiten nach der gemeinsamen Regel (exams.dart,
/// upcomingExamsOf): Kursmappe zuerst, dazu Kalender-Arbeiten, die in
/// keiner Kursmappe stehen, mit bereinigtem Titel. Alle übrigen Termine
/// bleiben, wie sie sind.
///
/// Ursache (Wunsch 17.10.26): Viele Schulen tragen Arbeiten nur in der
/// Kursmappe ein, nicht im Schulkalender – „Demnächst“ kannte sie nicht.
/// Seit 20.10.26 gewinnt bei doppelter Nennung die Kursmappe (genauer), wie
/// in Unterricht. Grenze: Die Kursmappen-Arbeiten sind so aktuell wie die
/// letzte Auswertung (Noten geöffnet oder täglicher Abruf im Hintergrund).
List<WeekItem> withCourseExams(
  List<WeekItem> calendar,
  CourseScan? scan,
  DateTime now, {
  int? childIndex,
  int days = 14,
}) {
  final exams = upcomingExamsOf(
    scan: scan?.upcoming(now) ?? const [],
    calendar: calendar,
    now: now,
    until: DateTime(now.year, now.month, now.day + days - 1),
  );
  return [
    for (final w in calendar)
      if (w.kind != WeekKind.exam) w,
    for (final e in exams)
      WeekItem(
        day: e.day,
        title: e.title,
        kind: WeekKind.exam,
        childIndex: childIndex,
        time: e.detail,
        subject: e.subject,
        courseId: e.course,
      ),
  ];
}
