import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/plan_seen.dart';
import 'package:lanis/fork/ui/plan/plan_model.dart';
import 'package:lanis/fork/ui/today/kid_hints.dart'
    show nextSchoolDay, nextSchoolDayFree;
import 'package:lanis/fork/ui/today/live_today_page.dart'
    show freeNote, schoolBreakEnd;
import 'package:lanis/fork/ui/today/today_from_lanis.dart';
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:lanis/fork/ui/today/today_page.dart';
import 'package:lanis/fork/widget/home_widget_data.dart';
import 'package:liblanis/liblanis.dart';

/// Durchlauf eines Schuljahres, Tag für Tag (Prüfung 22.12.26): Karte
/// „Heute“ und Widget-Datei vom 18.12.2026 bis 12.8.2027 gegen eine eigene,
/// einfache Rechnung der freien Tage ([_off]).
///
/// Ursache: Ferien, Brückentage und der Schuljahreswechsel kommen nur wenige
/// Male im Jahr vor; Fehler dort fielen erst am Tag selbst auf (Ferienende
/// fehlte an Ferientagen, Widget kannte Ferien nur drei Tage voraus).
/// Erfundene Schule; die Termine liegen wie in Hessen 2026/27. Grenze: Die
/// Zusammensetzung folgt live_today_page.dart von Hand ([_family]) – ändert
/// sie sich dort, muss sie hier nachgezogen werden.
final _de = forkL10nFor('de');
final _cat = CalendarEventCategory(
  id: 1,
  colorArgb: 0,
  name: 'Ferien/Schulfreie Tage',
);

CalendarEvent _ev(String title, DateTime a, DateTime b, {bool allDay = true}) =>
    CalendarEvent(
      startTime: a,
      endTime: b,
      secret: false,
      id: '$title$a',
      isNew: false,
      public: true,
      private: false,
      allDay: allDay,
      category: _cat,
      description: '',
      title: title,
    );

/// Wie Schulen eintragen: ganztägig bis 0 Uhr des Folgetags, einmal mit
/// Uhrzeiten über mehrere Tage, einmal nur ein Teil des Tages.
final _events = [
  _ev('Schöne Ferien', DateTime(2026, 12, 23), DateTime(2027, 1, 13)),
  _ev('Beweglicher Ferientag', DateTime(2027, 2, 8), DateTime(2027, 2, 9)),
  _ev('Beweglicher Ferientag', DateTime(2027, 2, 9), DateTime(2027, 2, 10)),
  _ev(
    'Osterferien',
    DateTime(2027, 3, 22, 11),
    DateTime(2027, 4, 2, 12),
    allDay: false,
  ),
  _ev('Beweglicher Ferientag', DateTime(2027, 5, 7), DateTime(2027, 5, 8)),
  _ev('Beweglicher Ferientag', DateTime(2027, 5, 28), DateTime(2027, 5, 29)),
  _ev('Studientag', DateTime(2027, 6, 16), DateTime(2027, 6, 17)),
  _ev(
    'Unterrichtsschluss nach der 3. Stunde',
    DateTime(2027, 6, 25),
    DateTime(2027, 6, 26),
  ),
  _ev('Sommerferien', DateTime(2027, 6, 28), DateTime(2027, 8, 7)),
];

// ---- Eigene Rechnung (ohne freeDaysFrom) ----------------------------------

final _breaks = [
  (DateTime(2026, 12, 23), DateTime(2027, 1, 12)),
  (DateTime(2027, 3, 22), DateTime(2027, 4, 2)),
  (DateTime(2027, 6, 28), DateTime(2027, 8, 6)),
];

/// Einzelne freie Tage: bewegliche Ferientage, Studientag, Himmelfahrt,
/// Pfingstmontag, Fronleichnam.
final _single = {
  DateTime(2027, 2, 8),
  DateTime(2027, 2, 9),
  DateTime(2027, 5, 6),
  DateTime(2027, 5, 7),
  DateTime(2027, 5, 17),
  DateTime(2027, 5, 27),
  DateTime(2027, 5, 28),
  DateTime(2027, 6, 16),
};

DateTime _plus(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
bool _inBreak(DateTime d) =>
    _breaks.any((b) => !d.isBefore(b.$1) && !d.isAfter(b.$2));
bool _off(DateTime d) => d.weekday > 5 || _inBreak(d) || _single.contains(d);
DateTime _nextSchool(DateTime d) {
  var n = _plus(d, 1);
  while (_off(n)) {
    n = _plus(n, 1);
  }
  return n;
}

Iterable<DateTime> _days() sync* {
  for (
    var d = DateTime(2026, 12, 18);
    d.isBefore(DateTime(2027, 8, 13));
    d = _plus(d, 1)
  ) {
    yield d;
  }
}

// ---- App ------------------------------------------------------------------

KidPlan _plan() {
  const slots = [
    PlanSlot(label: '1.', start: '08:00', end: '08:45'),
    PlanSlot(label: '2.', start: '08:45', end: '09:30'),
    PlanSlot(label: '3.', start: '09:50', end: '10:35'),
  ];
  PlanCell c(String s) =>
      PlanCell([PlanLesson(subject: s, short: s, room: 'R1', teacher: 'AAA')]);
  return KidPlan(
    firstName: 'Lena',
    colorIndex: 0,
    slots: slots,
    days: [
      for (final d in ['Mo', 'Di', 'Mi', 'Do', 'Fr'])
        [c('${d}1'), c('${d}2'), c('${d}3')],
    ],
  );
}

/// Plan des Portals: das ganze Jahr derselbe, auch über die Sommerferien –
/// die Schule hat den neuen noch nicht eingestellt.
final _tt = TimeTable(
  planForAll: [
    [
      TimetableSubject(
        id: 'm',
        name: 'Mathe',
        raum: 'R1',
        lehrer: 'AAA',
        badge: null,
        duration: 1,
        startTime: SphTimeOfDay(hour: 8, minute: 0),
        endTime: SphTimeOfDay(hour: 8, minute: 45),
        stunde: 1,
      ),
    ],
  ],
  hours: const [],
  validFrom: DateTime(2026, 8, 17),
);

/// Stand, den App und Hintergrund bis [now] gemerkt hätten: der letzte
/// Schultag bis einschließlich heute (plan_seen.dart planSeenAfter).
PlanSeen? _seen(DateTime now) {
  var d = DateTime(now.year, now.month, now.day);
  while (_off(d)) {
    d = _plus(d, -1);
  }
  return planSeenAfter(null, _tt, d, schoolDay: true);
}

/// Erster Schultag des neuen Schuljahres in diesem Durchlauf.
final _newYear = DateTime(2027, 8, 9);

/// Wie LiveTodayPage (nextOf, _kidOf, FamilyToday): freie Tage 60 Tage
/// voraus für den nächsten Schultag, [freeDaysAhead] für die Karte.
FamilyToday _family(DateTime now) {
  final free = freeDaysFrom(_events, now, days: 60);
  final next = nextSchoolDayFree(now, free);
  ChildToday kid(DateTime at) => childTodayFromLanis(
    plan: _plan(),
    choice: const {},
    substitutions: const [],
    now: at,
    school: 'Schule',
    t: _de,
    free: freeDaysFrom(_events, at, days: freeDaysAhead),
  );
  final today = kid(now);
  return FamilyToday(
    now: now,
    kids: [today],
    week: const [],
    next: [kid(next)],
    nextDate: nextSchoolDay(now),
    nextDates: [next],
    nextNotes: [freeNote(_de, free, now, next, skip: today.freeLabel)],
    breaks: [schoolBreakEnd(free, now, next)],
    nextPlanKnown: [planKnownOn(next, planUnknownFrom(_tt, _seen(now), now))],
  );
}

void main() {
  testWidgets('Heute: jeder Tag vormittags und nachmittags', (t) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    String long(DateTime d) => formatDate(_de, _de.dateLong, d);
    for (final d in _days()) {
      for (final h in [9, 16]) {
        final now = DateTime(d.year, d.month, d.day, h);
        await t.pumpWidget(
          MaterialApp(
            localizationsDelegates: ForkL10n.localizationsDelegates,
            supportedLocales: ForkL10n.supportedLocales,
            locale: const Locale('de'),
            home: Scaffold(
              body: TodayPage(key: ValueKey(now), data: _family(now)),
            ),
          ),
        );
        await t.pump();
        expect(t.takeException(), isNull, reason: '$now');
        final next = _nextSchool(d);
        final lastFree = _plus(next, next.weekday == DateTime.monday ? -3 : -1);
        // Ferien zwischen heute und dem nächsten Schultag (heute selbst
        // nicht: am letzten Ferientag steht wieder der ganze Plan).
        final ahead = [
          for (var x = _plus(d, 1); x.isBefore(next); x = _plus(x, 1))
            if (x.weekday <= 5 && _inBreak(x)) x,
        ].isNotEmpty;
        // Neues Schuljahr, Plan des Portals noch der alte: vom Nachmittag des
        // letzten Schultags bis zum Sonntag vor Schulbeginn kein Plan und
        // keine erste Stunde für den 9.8., sonst nie „Stundenplan folgt“.
        final follows = next == _newYear && (_off(d) || h == 16);
        expect(
          find.text('Stundenplan folgt'),
          follows ? findsOneWidget : findsNothing,
          reason: '$now',
        );
        expect(
          find.textContaining('Beginn 08:00'),
          ahead && (_off(d) || h == 16) && !follows
              ? findsOneWidget
              : findsNothing,
          reason: '$now',
        );
        if (!_off(d) && h == 9) {
          // Unterricht läuft: heutiger Plan, kein Kopf.
          expect(find.text('Stundenplan'), findsOneWidget, reason: '$now');
          expect(find.textContaining('Ferien'), findsNothing, reason: '$now');
          expect(find.text('HEUTE'), findsNothing, reason: '$now');
        } else if (ahead) {
          expect(
            find.text('Ferien bis ${long(lastFree)}'),
            findsOneWidget,
            reason: '$now',
          );
          expect(find.text('SCHULE WIEDER AB'), findsOneWidget, reason: '$now');
          expect(find.text(long(next)), findsOneWidget, reason: '$now');
          expect(find.text('Stundenplan'), findsNothing, reason: '$now');
          expect(
            find.text(_off(d) ? 'HEUTE' : 'AB MORGEN'),
            findsOneWidget,
            reason: '$now',
          );
        } else {
          expect(find.text(long(next)), findsOneWidget, reason: '$now');
          expect(
            find.text('Stundenplan'),
            follows ? findsNothing : findsOneWidget,
            reason: '$now',
          );
          expect(find.text('SCHULE WIEDER AB'), findsNothing, reason: '$now');
          expect(
            find.text(_plus(d, 1) == next ? 'MORGEN' : 'NÄCHSTER SCHULTAG'),
            findsOneWidget,
            reason: '$now',
          );
        }
      }
    }
  });

  test('Widget-Datei: freie Tage und erster Schultag nach langen Ferien', () {
    final date = DateFormat(_de.widgetFreeDate, _de.localeName);
    for (final d in _days()) {
      final now = DateTime(d.year, d.month, d.day, 7);
      final days = widgetDays(
        plan: _plan(),
        choice: const {},
        days: const [],
        now: now,
        t: _de,
        free: widgetFreeDays(_events, now),
        planUnknownFrom: planUnknownFrom(_tt, _seen(now), now),
      );
      // Schultage des neuen Schuljahres tragen „Stundenplan folgt“ statt
      // Zeiten, alle anderen nie.
      for (final x in days) {
        final school = x['free'] == null;
        final late = !DateTime.parse('${x['date']}').isBefore(_newYear);
        expect(
          x['note'],
          school && late && d.isBefore(_newYear) ? 'Stundenplan folgt' : null,
          reason: '$d → ${x['date']}',
        );
      }
      final window = [
        for (var i = 0; i <= widgetDaysAhead; i++)
          if (_plus(d, i).weekday <= 5) _plus(d, i),
      ];
      // Jeder Werktag der nächsten sieben Tage steht darin, frei genau dann,
      // wenn er es ist.
      for (final (i, x) in window.indexed) {
        expect(days[i]['date'], isoDate(x), reason: '$d');
        expect(days[i]['free'] != null, _off(x), reason: '$d → $x');
        if (_inBreak(x)) {
          var end = x;
          while (_off(_plus(end, 1))) {
            end = _plus(end, 1);
          }
          while (end.weekday > 5) {
            end = _plus(end, -1);
          }
          expect(
            days[i]['free'],
            'Ferien bis ${date.format(end)}',
            reason: '$d → $x',
          );
        }
      }
      // Endet das Fenster frei, folgt der erste Schultag danach – sonst
      // hielte Kotlin die Datei für veraltet (WidgetModel.kt shownDay).
      // Grenze (widgetFreeDays): Hinter dem Fenster zählen nur Ferien, die
      // darin begonnen haben. Ein eigener freier Termin direkt dahinter
      // (zweiter beweglicher Ferientag, Brückentag nach Himmelfahrt) ist
      // erst am Folgetag bekannt; bis dahin steht er als Schultag am Ende
      // der Datei, acht Tage voraus und damit nie im Bild.
      if (_off(window.last)) {
        final run = _breaks.where(
          (b) => !window.last.isBefore(b.$1) && !window.last.isAfter(b.$2),
        );
        var known = _plus(window.last, 1);
        while (known.weekday > 5 || run.any((b) => !known.isAfter(b.$2))) {
          known = _plus(known, 1);
        }
        expect(days.length, window.length + 1, reason: '$d');
        expect(days.last['date'], isoDate(known), reason: '$d');
        expect(days.last['free'], isNull);
        if (run.isNotEmpty) expect(known, _nextSchool(window.last));
      } else {
        expect(days.length, window.length, reason: '$d');
      }
    }
  });

  test('Hintergrund ohne Abruf: gemerkte freie Tage wie die App', () {
    // Erster Lauf des Tages um 6 Uhr mit Kalender (merkt), ein späterer ohne.
    for (final d in _days()) {
      final early = DateTime(d.year, d.month, d.day, 6);
      final late = DateTime(d.year, d.month, d.day, 15);
      final memo = decodeWidgetFree(
        encodeWidgetFree(widgetFreeDays(_events, early), early),
        late,
      );
      expect(memo.today, isTrue);
      expect(
        {...widgetFreeDays(const [], late), ...memo.days},
        widgetFreeDays(_events, late),
        reason: '$d',
      );
      // Am nächsten Tag gilt das Gemerkte nicht mehr als frisch.
      expect(
        decodeWidgetFree(
          encodeWidgetFree(widgetFreeDays(_events, early), early),
          _plus(late, 1),
        ).today,
        isFalse,
      );
    }
    expect(decodeWidgetFree(null, DateTime(2027)).today, isFalse);
    expect(decodeWidgetFree('kaputt', DateTime(2027)).days, isEmpty);
    expect(
      decodeWidgetFree('{"at":1,"days":[]}', DateTime(2027)).days,
      isEmpty,
    );
  });
}
