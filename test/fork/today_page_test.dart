import 'package:flutter/material.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/ui/preview/demo_family.dart';
import 'package:lanis/fork/ui/preview/preview_shell.dart';
import 'package:lanis/fork/ui/today/kid_hints.dart' show examSubjectOf;
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:lanis/fork/ui/today/today_page.dart';

final de = forkL10nFor('de');

/// Hinweiszeile „Fach  Art“ (_HintLine, ein Text.rich).
Finder _hint(String s) => find.text(s, findRichText: true);

/// Pixel 9a: 1080 × 2424 px bei 2.625 → ca. 411 × 923 dp.
Future<void> _pixel(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2424);
  t.view.devicePixelRatio = 2.625;
  t.view.padding = const FakeViewPadding(top: 120, bottom: 63);
  addTearDown(t.view.reset);
}

Widget _app({required Brightness b, double scale = 1.0}) => MaterialApp(
  localizationsDelegates: ForkL10n.localizationsDelegates,
  supportedLocales: ForkL10n.supportedLocales,
  locale: const Locale('de'),

  theme: ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.deepPurple,
      brightness: b,
    ),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: const PreviewShell(),
);

const _day = [
  DayLesson(slot: '1.', subject: 'A', start: '08:00', end: '08:45'),
  DayLesson(
    slot: '2.',
    subject: 'B',
    start: '08:45',
    end: '09:30',
    change: ChangeKind.cancelled,
  ),
  DayLesson(slot: '3.', subject: 'C', start: '09:50', end: '10:35'),
];
DateTime _at(int h, int m) => DateTime(2026, 10, 20, h, m);

void main() {
  group('dayStatus', () {
    test('vor Schulbeginn: erste Stunde', () {
      final s = dayStatus(_day, _at(7, 30));
      expect(s.phase, DayPhase.before);
      expect(s.next, 0);
    });
    test('läuft: Restminuten, Fortschritt, Ausfall übersprungen', () {
      final s = dayStatus(_day, _at(8, 15));
      expect(s.phase, DayPhase.running);
      expect(s.current, 0);
      expect(s.minutesLeft, 30);
      expect(s.progress, closeTo(15 / 45, 1e-9));
      expect(s.next, 2, reason: 'Stunde 2 fällt aus, Danach ist 3.');
    });
    test('ausgefallene Stunde läuft nie', () {
      final s = dayStatus(_day, _at(9, 0));
      expect(s.phase, DayPhase.gap);
      expect(s.next, 2);
    });
    test('Schulschluss und freier Tag', () {
      expect(dayStatus(_day, _at(11, 0)).phase, DayPhase.over);
      expect(dayStatus(const [], _at(9, 0)).phase, DayPhase.noLessons);
    });
    test('Pause vor Abschnitt', () {
      expect(gapBefore(_day, 2), 20);
      expect(gapBefore(_day, 0), 0);
    });
  });

  test('Datumstexte und Schulwoche', () {
    final now = DateTime(2026, 10, 20, 10, 50);
    expect(relativeDay(de, DateTime(2026, 10, 20), now), 'Heute');
    expect(relativeDay(de, DateTime(2026, 10, 21), now), 'Morgen');
    expect(relativeDay(de, DateTime(2026, 10, 22), now), 'Do 22.10.');
    expect(dateCaps(de, now), 'DIENSTAG, 20. OKTOBER');
    expect(greetingFor(de, now), 'Guten Morgen');
    expect(schoolWeek(now).first, DateTime(2026, 10, 19));
    // Samstag: schon die nächste Woche
    expect(schoolWeek(DateTime(2026, 10, 24)).first, DateTime(2026, 10, 26));
  });

  testWidgets('Heute: Hinweise und Stundenplan an der Karte, Tablet', (
    t,
  ) async {
    final opened = <String>[];
    Widget page() => MaterialApp(
      localizationsDelegates: ForkL10n.localizationsDelegates,
      supportedLocales: ForkL10n.supportedLocales,
      locale: const Locale('de'),
      home: Scaffold(
        body: TodayPage(
          data: demoFamily(),
          onOpenDay: (c, _) => opened.add(c.firstName),
        ),
      ),
    );
    await _pixel(t);
    await t.pumpWidget(page());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    // Hinweise je Tag gruppiert (Abnahme 30.10.26): heute die Vertretung,
    // morgen Ausfall und Arbeit – je eine Zeile, Anzahl rechts im Kopf.
    expect(find.text('HEUTE'), findsOneWidget);
    expect(find.text('MITTWOCH, 21. OKT.'), findsOneWidget);
    expect(_hint('Deutsch  Vertretung'), findsOneWidget);
    expect(_hint('Sport  fällt aus'), findsOneWidget);
    expect(_hint('Englisch  Klassenarbeit'), findsOneWidget);
    expect(find.textContaining('Morgen · '), findsNothing);
    // Die Lehrkraft steht nicht mehr in der Zeile, bleibt aber für den
    // Bildschirmleser erreichbar.
    final sem = t.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Tim Sommer')), findsOneWidget);
    sem.dispose();
    expect(find.text('Hinweise'), findsWidgets);
    expect(find.text('Stundenplan'), findsNWidgets(2));
    // Die umrandete Fläche, „Ganzer Tag“ und eine Hinweiszeile öffnen den
    // Tag.
    await t.tap(
      find
          .byWidgetPredicate((w) => w.runtimeType.toString() == '_NowPanel')
          .first,
    );
    await t.tap(find.text('Ganzer Tag').first);
    await t.tap(_hint('Deutsch  Vertretung'));
    expect(opened, ['Lena', 'Lena', 'Lena']);
    // Die Leiste selbst öffnet nicht den Tag: Antippen nennt die Stunde
    // (Wunsch 10.12.26), nach 5 s wieder „Danach …“.
    await t.tap(find.textContaining('Danach').first);
    await t.pump();
    expect(opened, hasLength(3));
    expect(find.textContaining('Danach'), findsNWidgets(1));
    await t.pump(const Duration(seconds: 6));
    expect(find.textContaining('Danach'), findsNWidgets(2));
    // Rand der Leiste: erster bzw. letzter Abschnitt (segmentAt).
    final bar = t.getRect(
      find
          .byWidgetPredicate((w) => w.runtimeType.toString() == '_DayBar')
          .first,
    );
    await t.tapAt(Offset(bar.left + 2, bar.top + 4));
    await t.pump();
    expect(find.textContaining(RegExp(r'^08:00–')), findsOneWidget);
    await t.tapAt(Offset(bar.right - 2, bar.top + 4));
    await t.pump();
    expect(find.textContaining(RegExp(r'–15:30 ')), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    // Tablet quer: Termine neben den Kindern, ohne Scrollen sichtbar
    // (hoch: Kinder nebeneinander, Termine darunter – today_tablet_test).
    t.view.physicalSize = const Size(2560, 1600);
    t.view.devicePixelRatio = 2.0;
    await t.pumpWidget(page());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final lena = t.getTopLeft(find.text('Lena').first);
    final soon = t.getTopLeft(find.text('Demnächst'));
    expect(soon.dx, greaterThan(lena.dx + 200));
  });

  for (final b in Brightness.values) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('Heute: $b, Schrift ×$scale ohne Überlauf', (t) async {
        await _pixel(t);
        await t.pumpWidget(_app(b: b, scale: scale));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Lena'), findsOneWidget);
        expect(_hint('Deutsch  Vertretung'), findsOneWidget);
        expect(find.textContaining('NOCH 30 MIN.'), findsOneWidget);

        await t.drag(find.byType(Scrollable).first, const Offset(0, -6000));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Demnächst'), findsOneWidget);
      });
    }
  }

  testWidgets('Zahlung: eigene Gruppe über HEUTE, Antippen öffnet Übersicht', (
    t,
  ) async {
    final opened = <String>[];
    final now = DateTime(2026, 12, 9, 10);
    await _pixel(t);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: TodayPage(
            onOpenPayments: (c) => opened.add(c.firstName),
            data: FamilyToday(
              now: now,
              week: const [],
              kids: [
                ChildToday(
                  firstName: 'Lena',
                  school: 'Musterschule',
                  className: '7b',
                  colorIndex: 0,
                  lessons: const [
                    DayLesson(
                      slot: '3.',
                      subject: 'Mathe',
                      start: '09:50',
                      end: '10:35',
                    ),
                    DayLesson(
                      slot: '5.',
                      subject: 'Englisch',
                      start: '11:40',
                      end: '12:25',
                    ),
                  ],
                  changes: [
                    ChangeItem(
                      day: DateTime(2026, 12, 9),
                      slot: '5.',
                      subject: 'Englisch',
                      kind: ChangeKind.substitution,
                    ),
                  ],
                  payments: [
                    OpenPayment(
                      title: 'Skifahrt',
                      cents: 28000,
                      due: DateTime(2026, 12, 1),
                      address: 'a',
                      id: '1',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('ZAHLUNG'), findsOneWidget);
    expect(find.text('HEUTE'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('ZAHLUNG')).dy,
      lessThan(t.getTopLeft(find.text('HEUTE')).dy),
    );
    final line = find.textContaining('Frist war', findRichText: true);
    expect(line, findsOneWidget);
    await t.tap(line);
    expect(opened, ['Lena']);
  });

  Widget todayWith({
    required List<String> log,
    required bool found,
    List<ChildToday>? kids,
    int? examKid = 0,
    List<WeekItem> extra = const [],
  }) {
    final now = DateTime(2026, 12, 9, 10);
    ChildToday kid(String name, int color) => ChildToday(
      firstName: name,
      school: 'Musterschule',
      className: '7b',
      colorIndex: color,
      lessons: const [
        DayLesson(slot: '5.', subject: 'Deutsch', start: '11:40', end: '12:25'),
      ],
      changes: [
        ChangeItem(
          day: DateTime(2026, 12, 9),
          slot: '5.',
          subject: 'Deutsch',
          kind: ChangeKind.substitution,
        ),
      ],
    );
    return MaterialApp(
      localizationsDelegates: ForkL10n.localizationsDelegates,
      supportedLocales: ForkL10n.supportedLocales,
      locale: const Locale('de'),
      home: Scaffold(
        body: TodayPage(
          courseFor: (c, subject, {courseId}) => found
              ? () => log.add(
                  'kurs ${c.firstName}:$subject'
                  '${courseId == null ? '' : '#$courseId'}',
                )
              : null,
          onOpenDay: (c, day) => log.add('tag ${c.firstName}'),
          onOpenExams: (c) => log.add('arbeiten ${c.firstName}'),
          data: FamilyToday(
            now: now,
            week: [
              WeekItem(
                day: DateTime(2026, 12, 15),
                title: 'Englisch: Arbeit',
                kind: WeekKind.exam,
                childIndex: examKid,
              ),
              ...extra,
            ],
            kids: kids ?? [kid('Lena', 0)],
          ),
        ),
      ),
    );
  }

  testWidgets('Fach-Hinweis und Arbeit unter Demnächst öffnen das Fach '
      '(Wunsch 11.12.26)', (t) async {
    final log = <String>[];
    await _pixel(t);
    await t.pumpWidget(todayWith(log: log, found: true, examKid: null));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.textContaining('Deutsch', findRichText: true).first);
    await t.tap(find.text('Englisch: Arbeit'));
    expect(log, ['kurs Lena:Deutsch', 'kurs Lena:Englisch']);
  });

  testWidgets('Arbeit aus der Kursmappe: Fach und Kurs-ID statt Titel '
      '(Rückmeldung 11.12.26)', (t) async {
    final log = <String>[];
    await _pixel(t);
    await t.pumpWidget(
      todayWith(
        log: log,
        found: true,
        extra: [
          WeekItem(
            day: DateTime(2026, 12, 16),
            title: 'Q2 Physik LK: Klausur',
            kind: WeekKind.exam,
            childIndex: 0,
            subject: 'Physik',
            courseId: 'k42',
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Q2 Physik LK: Klausur'));
    expect(log, ['kurs Lena:Physik#k42']);
  });

  testWidgets('ohne passenden Kurs: Tag bzw. Arbeiten & Noten', (t) async {
    final log = <String>[];
    await _pixel(t);
    await t.pumpWidget(todayWith(log: log, found: false));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Deutsch', findRichText: true).first);
    await t.tap(find.text('Englisch: Arbeit'));
    expect(log, ['tag Lena', 'arbeiten Lena']);
  });

  testWidgets('Arbeit ohne Kindzuordnung bei zwei Kindern: nicht antippbar', (
    t,
  ) async {
    final log = <String>[];
    ChildToday kid(String name, int color) => ChildToday(
      firstName: name,
      school: 'Musterschule',
      className: '7b',
      colorIndex: color,
      lessons: const [],
    );
    await _pixel(t);
    await t.pumpWidget(
      todayWith(
        log: log,
        found: true,
        examKid: null,
        kids: [kid('Lena', 0), kid('Tom', 1)],
      ),
    );
    await t.pumpAndSettle();
    final row = find.text('Englisch: Arbeit');
    if (row.evaluate().isNotEmpty) await t.tap(row, warnIfMissed: false);
    expect(log, isEmpty);
  });

  test('examSubjectOf: Kindvorsatz fällt weg (Prüfbefund 9564)', () {
    expect(examSubjectOf(de, 'Lena: Mathematik: Arbeit', 'Lena'), 'Mathematik');
    expect(examSubjectOf(de, 'Mathematik: Arbeit', 'Lena'), 'Mathematik');
    expect(examSubjectOf(de, 'Tom: Mathematik: Arbeit', 'Lena'), 'Tom');
  });

  testWidgets('Krankmeldung nur bei Schule mit Modul', (t) async {
    await _pixel(t);
    await t.pumpWidget(_app(b: Brightness.dark));
    expect(demoFamily().kids.where((k) => k.canReportAbsence), hasLength(1));
    final btn = find.text('Krank melden');
    await t.scrollUntilVisible(
      btn,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(btn, findsOneWidget);
    await t.ensureVisible(btn);
    await t.pumpAndSettle();
    await t.tap(btn, warnIfMissed: true);
    await t.pump();
    expect(find.textContaining('noch ohne Funktion'), findsOneWidget);
  });

  testWidgets('Leiste: Ziele wechseln, Platzhalter', (t) async {
    await _pixel(t);
    await t.pumpWidget(_app(b: Brightness.light));
    // Leiste nach Konzept 17.10.26 (Variante A).
    for (final l in ['Heute', 'Kalender', 'Unterricht', 'Post', 'Mehr']) {
      expect(find.text(l), findsWidgets);
    }
    await t.tap(find.text('Mehr'));
    await t.pumpAndSettle();
    expect(find.text('Mehr'), findsNWidgets(2), reason: 'Titel und Leiste');
    await t.tap(find.text('Kalender'));
    await t.pumpAndSettle();
    await t.tap(find.text('Termine'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Zurück führt erst nach „Heute“', (t) async {
    await _pixel(t);
    await t.pumpWidget(_app(b: Brightness.light));
    await t.tap(find.text('Mehr'));
    await t.pumpAndSettle();
    expect(find.text('Mehr'), findsNWidgets(2));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Mehr'), findsOneWidget);
    expect(find.text('Dienstag, 20. Oktober'), findsOneWidget);
  });
}
