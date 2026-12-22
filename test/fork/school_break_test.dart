import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/today/today_from_lanis.dart' show freeDayName;
import 'package:lanis/fork/widget/home_widget_data.dart' show widgetFreeDays;
import 'package:liblanis/liblanis.dart' show CalendarEvent;
import 'package:lanis/fork/ui/today/kid_hints.dart' show nextSchoolDayFree;
import 'package:lanis/fork/ui/today/live_today_page.dart'
    show freeNote, schoolBreakEnd;
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:lanis/fork/ui/today/today_page.dart';

/// Ferienkopf der Karte auf „Heute“ (Rückmeldung 22.12.26): schoolBreakEnd und
/// _BreakHead statt „Nächster Schultag“.
const _lessons = [
  DayLesson(
    slot: '1.–2.',
    subject: 'Ev. Religion',
    start: '08:00',
    end: '09:30',
    room: 'M103',
  ),
  DayLesson(slot: '3.–4.', subject: 'Chemie', start: '09:50', end: '11:20'),
];

Map<DateTime, String> _free(DateTime a, DateTime b, String label) => {
  for (var d = a; !d.isAfter(b); d = DateTime(d.year, d.month, d.day + 1))
    if (d.weekday <= DateTime.friday) d: label,
};

final _ferien = _free(DateTime(2026, 12, 23), DateTime(2027, 1, 12), 'Ferien');

ChildToday _kid({List<DayLesson> lessons = _lessons, String? free}) =>
    ChildToday(
      firstName: 'Lena',
      school: 'Musterschule',
      className: '9C',
      colorIndex: 0,
      lessons: lessons,
      freeLabel: free,
      mensaUrl: 'https://example.org',
    );

Widget _page(
  DateTime now,
  Map<DateTime, String> free, {
  bool planKnown = true,
  double scale = 1,
  bool noLessonsToday = false,
  bool nextPlanKnown = true,
  Map<DateTime, String>? secondKid,
}) {
  final de = forkL10nFor('de');
  final label = free[DateTime(now.year, now.month, now.day)];
  final off = label != null || now.weekday > DateTime.friday;
  final next = nextSchoolDayFree(now, free);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: ForkL10n.localizationsDelegates,
    supportedLocales: ForkL10n.supportedLocales,
    locale: const Locale('de'),
    theme: ThemeData(brightness: Brightness.dark),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: TodayPage(
        data: FamilyToday(
          now: now,
          kids: [
            _kid(
              lessons: off || noLessonsToday ? const [] : _lessons,
              free: label,
            ),
            if (secondKid != null) _kid(),
          ],
          week: const [],
          next: [
            _kid(lessons: planKnown ? _lessons : const []),
            if (secondKid != null) _kid(),
          ],
          nextDates: [
            next,
            if (secondKid case final f?) nextSchoolDayFree(now, f),
          ],
          nextNotes: [
            freeNote(de, free, now, next, skip: label),
            if (secondKid case final f?)
              freeNote(de, f, now, nextSchoolDayFree(now, f)),
          ],
          nextPlanKnown: [nextPlanKnown],
          breaks: [
            schoolBreakEnd(free, now, next),
            if (secondKid case final f?)
              schoolBreakEnd(f, now, nextSchoolDayFree(now, f)),
          ],
        ),
        onOpenDay: (_, _) {},
        onOrderMeal: (_) {},
      ),
    ),
  );
}

void _pixel(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2424);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

void main() {
  test('schoolBreakEnd: nur Ferien, letzter freier Schultag', () {
    DateTime? at(DateTime now, Map<DateTime, String> free) =>
        schoolBreakEnd(free, now, nextSchoolDayFree(now, free));
    final end = DateTime(2027, 1, 12);
    for (final now in [
      DateTime(2026, 12, 22, 21), // letzter Schultag
      DateTime(2026, 12, 24, 10), // in den Ferien
      DateTime(2027, 1, 9, 10), // Samstag in den Ferien
      DateTime(2027, 1, 11, 23), // vorletzter Ferientag
    ]) {
      expect(at(now, _ferien), end, reason: '$now');
    }
    // Letzter Ferientag: morgen ist Schule, wieder der normale Kopf.
    expect(at(DateTime(2027, 1, 12, 10), _ferien), isNull);
    // Einzelne freie Tage sind keine Ferien.
    final fri = DateTime(2026, 11, 6, 15);
    for (final label in ['Studientag', 'Beweglicher Ferientag']) {
      expect(at(fri, {DateTime(2026, 11, 9): label}), isNull);
    }
    expect(at(fri, const {}), isNull);
  });

  testWidgets('letzter Schultag abends: Ferien groß, erster Tag als Zeile', (
    t,
  ) async {
    _pixel(t);
    await t.pumpWidget(_page(DateTime(2026, 12, 22, 21, 3), _ferien));
    await t.pumpAndSettle();
    expect(find.text('Unterricht vorbei seit 11:20'), findsOneWidget);
    expect(find.text('AB MORGEN'), findsOneWidget);
    expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
    expect(find.text('SCHULE WIEDER AB'), findsOneWidget);
    expect(find.text('Mittwoch, 13. Januar'), findsOneWidget);
    expect(find.text('Beginn 08:00 · Ev. Religion'), findsOneWidget);
    expect(find.text('NÄCHSTER SCHULTAG'), findsNothing);
    expect(find.text('Stundenplan'), findsNothing);
  });

  testWidgets('Ferientag: Ende bleibt stehen, auch ohne Plan', (t) async {
    _pixel(t);
    for (final known in [true, false]) {
      await t.pumpWidget(
        _page(DateTime(2026, 12, 28, 10), _ferien, planKnown: known),
      );
      await t.pumpAndSettle();
      expect(find.text('HEUTE'), findsOneWidget);
      expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
      expect(find.text('Mittwoch, 13. Januar'), findsOneWidget);
      expect(
        find.text('Beginn 08:00 · Ev. Religion'),
        known ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('letzter Ferientag: wieder MORGEN mit ganzem Plan', (t) async {
    _pixel(t);
    await t.pumpWidget(_page(DateTime(2027, 1, 12, 10), _ferien));
    await t.pumpAndSettle();
    expect(find.text('MORGEN'), findsOneWidget);
    expect(find.text('Stundenplan'), findsOneWidget);
    expect(find.text('SCHULE WIEDER AB'), findsNothing);
  });

  test('Titel der Schule: Ferien ja, Ferientag und Betreuung nein', () {
    final de = forkL10nFor('de');
    for (final x in [
      'Ferien',
      'Schöne Ferien!',
      'Weihnachtsferien 2026/27',
      'Osterferien (Hort geöffnet)',
      'Unterrichtsfrei (Ferien)',
      'Frühjahrsferien',
    ]) {
      expect(freeDayName(de, x), 'Ferien');
    }
    for (final x in [
      'Beweglicher Ferientag',
      'Bewegliche Ferientage',
      'Ferienbetreuung',
      'Ferien-Betreuung',
      'Studientag',
      // Nachprüfung 22.12.26: ein einzelner freier Tag mit „Ferien“ im Satz.
      'Unterrichtsfrei (Brückentag vor den Ferien)',
      'Letzter Schultag vor den Ferien',
      'Erster Schultag nach den Ferien',
      'Betreuung in den Ferien',
    ]) {
      expect(freeDayName(de, x), x);
    }
  });

  testWidgets('Schultag ohne Unterricht vor den Ferien: „AB MORGEN“, nicht '
      '„HEUTE · Ferien“ (Nachprüfung 22.12.26)', (t) async {
    _pixel(t);
    await t.pumpWidget(
      _page(DateTime(2026, 12, 22, 7), _ferien, noLessonsToday: true),
    );
    await t.pumpAndSettle();
    expect(find.text('HEUTE'), findsOneWidget);
    expect(find.text('Kein Unterricht'), findsOneWidget);
    expect(find.text('AB MORGEN'), findsOneWidget);
    expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
  });

  testWidgets('zwei Kinder, zwei Schulen: jede Karte mit ihren Ferien', (
    t,
  ) async {
    _pixel(t);
    // Kind 2: Ferien erst ab Donnerstag, dafür bis Freitag, 15.1.
    final other = _free(
      DateTime(2026, 12, 24),
      DateTime(2027, 1, 15),
      'Ferien',
    );
    await t.pumpWidget(
      _page(DateTime(2026, 12, 22, 21), _ferien, secondKid: other),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('MORGEN'), 200);
    // Kind 1 in den Ferien ab morgen, Kind 2 hat morgen noch Schule.
    expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
    expect(find.text('Mittwoch, 23. Dezember'), findsOneWidget);
    expect(find.text('Ferien bis Freitag, 15. Januar'), findsNothing);
    // Mittwochabend: beide in den Ferien, mit eigenem Ende.
    await t.pumpWidget(
      _page(DateTime(2026, 12, 23, 21), _ferien, secondKid: other),
    );
    await t.pumpAndSettle();
    expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Ferien bis Freitag, 15. Januar'),
      200,
    );
    expect(find.text('Montag, 18. Januar'), findsOneWidget);
  });

  testWidgets('Sommerferien, neuer Plan noch nicht da: „Stundenplan folgt“ '
      'statt erster Stunde und statt Plan (Wunsch 22.12.26)', (t) async {
    _pixel(t);
    final summer = _free(
      DateTime(2027, 6, 28),
      DateTime(2027, 8, 6),
      'Sommerferien',
    );
    // In den Ferien: Kasten ohne Beginn und Fach.
    await t.pumpWidget(
      _page(DateTime(2027, 7, 20, 10), summer, nextPlanKnown: false),
    );
    await t.pumpAndSettle();
    expect(find.text('Ferien bis Freitag, 6. August'), findsOneWidget);
    expect(find.text('Montag, 9. August'), findsOneWidget);
    expect(find.text('Stundenplan folgt'), findsOneWidget);
    expect(find.textContaining('Beginn'), findsNothing);
    // Letzter Ferientag und Sonntag davor: Kopf mit dem Tag, kein alter Plan.
    for (final (now, head) in [
      (DateTime(2027, 8, 6, 10), 'NÄCHSTER SCHULTAG'),
      (DateTime(2027, 8, 8, 18), 'MORGEN'),
    ]) {
      await t.pumpWidget(_page(now, summer, nextPlanKnown: false));
      await t.pumpAndSettle();
      expect(find.text(head), findsOneWidget, reason: '$now');
      expect(find.text('Montag, 9. August'), findsOneWidget, reason: '$now');
      expect(find.text('Stundenplan folgt'), findsOneWidget, reason: '$now');
      expect(find.text('Stundenplan'), findsNothing, reason: '$now');
      expect(find.text('Ev. Religion'), findsNothing, reason: '$now');
      expect(find.text('SCHULE WIEDER AB'), findsNothing, reason: '$now');
    }
    // Neuer Plan da: wieder Beginn und Fach bzw. der ganze Plan.
    await t.pumpWidget(_page(DateTime(2027, 7, 20, 10), summer));
    await t.pumpAndSettle();
    expect(find.text('Beginn 08:00 · Ev. Religion'), findsOneWidget);
    expect(find.text('Stundenplan folgt'), findsNothing);
    await t.pumpWidget(_page(DateTime(2027, 8, 8, 18), summer));
    await t.pumpAndSettle();
    expect(find.text('Stundenplan'), findsOneWidget);
    expect(find.text('Stundenplan folgt'), findsNothing);
  });

  test('Studientag direkt nach den Ferien zählt zum Ende', () {
    final free = {
      ..._free(DateTime(2026, 10, 5), DateTime(2026, 10, 16), 'Herbstferien'),
      DateTime(2026, 10, 19): 'Studientag',
    };
    final fri = DateTime(2026, 10, 2, 15);
    final next = nextSchoolDayFree(fri, free);
    expect(next, DateTime(2026, 10, 20));
    expect(schoolBreakEnd(free, fri, next), DateTime(2026, 10, 19));
    // Letzter Ferientag: nur noch der Studientag dazwischen – keine Ferien
    // mehr, normaler Kopf mit Hinweis.
    final last = DateTime(2026, 10, 16, 10);
    expect(schoolBreakEnd(free, last, next), isNull);
    expect(
      freeNote(forkL10nFor('de'), free, last, next, skip: 'Herbstferien'),
      'Studientag am Mo 19.10.',
    );
  });

  testWidgets('„Schöne Ferien“ heißt überall „Ferien“ (Rückmeldung 22.12.26)', (
    t,
  ) async {
    _pixel(t);
    final free = _free(
      DateTime(2026, 12, 23),
      DateTime(2027, 1, 12),
      'Schöne Ferien',
    );
    await t.pumpWidget(_page(DateTime(2026, 12, 22, 21), free));
    await t.pumpAndSettle();
    expect(find.text('Ferien bis Dienstag, 12. Januar'), findsOneWidget);
    // Letzter Ferientag: „HEUTE · Ferien“ über „MORGEN“.
    await t.pumpWidget(_page(DateTime(2027, 1, 12, 10), free));
    await t.pumpAndSettle();
    expect(find.text('Ferien'), findsOneWidget);
    expect(find.textContaining('Schöne'), findsNothing);
  });

  test('Widget: laufende Ferien bis zum echten Ende', () {
    final events = [
      CalendarEvent(
        id: '1',
        title: 'Schöne Ferien',
        startTime: DateTime(2026, 12, 23),
        endTime: DateTime(2027, 1, 13),
        allDay: true,
        description: '',
        secret: false,
        isNew: false,
        public: true,
        private: false,
      ),
      // Beginnt nach Tag 7: der Hintergrund lädt es nicht, also nie zählen.
      CalendarEvent(
        id: '2',
        title: 'Beweglicher Ferientag',
        startTime: DateTime(2027, 2, 8),
        endTime: DateTime(2027, 2, 9),
        allDay: true,
        description: '',
        secret: false,
        isNew: false,
        public: true,
        private: false,
      ),
    ];
    final free = widgetFreeDays(events, DateTime(2026, 12, 22, 21));
    expect(free[DateTime(2026, 12, 28)], 'Schöne Ferien');
    expect(free[DateTime(2027, 1, 12)], 'Schöne Ferien');
    expect(free.containsKey(DateTime(2027, 1, 13)), isFalse);
    expect(free.containsKey(DateTime(2027, 2, 8)), isFalse);
  });

  testWidgets('große Schrift ohne Überlauf', (t) async {
    _pixel(t);
    final free = _free(
      DateTime(2026, 12, 23),
      DateTime(2027, 1, 12),
      'Weihnachtsferien',
    );
    for (final scale in [1.0, 1.3, 2.0]) {
      await t.pumpWidget(_page(DateTime(2026, 12, 22, 21), free, scale: scale));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '×$scale');
    }
  });
}
