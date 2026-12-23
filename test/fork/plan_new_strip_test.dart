import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:lanis/fork/ui/today/today_page.dart';

/// Band „Neuer Stundenplan“ auf der Karte „Heute“ (Wunsch 23.12.26;
/// today_page.dart _PlanNewStrip, Regel in plan_seen.dart planNewSince –
/// dort die Tests zur Regel selbst).
const _lessons = [
  DayLesson(slot: '1.–2.', subject: 'Physik', start: '08:00', end: '09:30'),
  DayLesson(slot: '3.–4.', subject: 'Chemie', start: '09:50', end: '11:20'),
];

ChildToday _kid({List<DayLesson> lessons = _lessons}) => ChildToday(
  firstName: 'Lena',
  school: 'Musterschule',
  className: '9C',
  colorIndex: 0,
  lessons: lessons,
);

Widget _page(
  DateTime now, {
  DateTime? planNew,
  bool nextPlanKnown = true,
  DateTime? breakEnd,
  DateTime? nextDate,
  void Function(DateTime day)? onOpenDay,
  double scale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  localizationsDelegates: ForkL10n.localizationsDelegates,
  supportedLocales: ForkL10n.supportedLocales,
  locale: const Locale('de'),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: TodayPage(
      data: FamilyToday(
        now: now,
        kids: [_kid(lessons: breakEnd == null ? _lessons : const [])],
        week: const [],
        next: [_kid()],
        nextDates: [nextDate ?? DateTime(now.year, now.month, now.day + 1)],
        nextPlanKnown: [nextPlanKnown],
        breaks: [breakEnd],
        planNew: [planNew],
      ),
      onOpenDay: onOpenDay == null ? null : (_, day) => onOpenDay(day),
    ),
  ),
);

void _pixel(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2424);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

void main() {
  // Montag, 1.2.2027, 7 Uhr.
  final mon = DateTime(2027, 2, 1, 7);

  testWidgets('ohne Hinweis kein Band', (t) async {
    _pixel(t);
    await t.pumpWidget(_page(mon));
    expect(find.text('Neuer Stundenplan', findRichText: true), findsNothing);
    expect(
      find.textContaining('Neuer Stundenplan', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('seit heute, seit einem Datum, ab einem Datum', (t) async {
    _pixel(t);
    await t.pumpWidget(_page(mon, planNew: DateTime(2027, 2, 1)));
    expect(
      find.textContaining('Neuer Stundenplan  seit heute', findRichText: true),
      findsOneWidget,
    );
    await t.pumpWidget(
      _page(DateTime(2027, 2, 3, 7), planNew: DateTime(2027, 2, 1)),
    );
    expect(
      find.textContaining(
        'Neuer Stundenplan  seit Mo 1.2.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    await t.pumpWidget(
      _page(DateTime(2027, 1, 28, 7), planNew: DateTime(2027, 2, 1)),
    );
    expect(
      find.textContaining('Neuer Stundenplan  ab Mo 1.2.', findRichText: true),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('Antippen öffnet den Tag der Karte', (t) async {
    _pixel(t);
    DateTime? opened;
    await t.pumpWidget(
      _page(mon, planNew: DateTime(2027, 2, 1), onOpenDay: (d) => opened = d),
    );
    await t.tap(find.textContaining('Neuer Stundenplan', findRichText: true));
    expect(opened, mon);
  });

  testWidgets('in den Ferien über „Schule wieder ab“; nicht neben '
      '„Stundenplan folgt“', (t) async {
    _pixel(t);
    // Ferien bis Fr. 5.2., Plan bekannt: Band über dem Kasten.
    final off = DateTime(2027, 2, 2, 10);
    await t.pumpWidget(
      _page(
        off,
        planNew: DateTime(2027, 2, 1),
        breakEnd: DateTime(2027, 2, 5),
        nextDate: DateTime(2027, 2, 8),
      ),
    );
    final band = find.textContaining('Neuer Stundenplan', findRichText: true);
    expect(band, findsOneWidget);
    expect(
      t.getTopLeft(band).dy,
      lessThan(t.getTopLeft(find.text('SCHULE WIEDER AB')).dy),
    );
    // Plan des nächsten Schultags unbekannt (Sommer): kein Band.
    await t.pumpWidget(
      _page(
        off,
        planNew: DateTime(2027, 2, 1),
        breakEnd: DateTime(2027, 2, 5),
        nextDate: DateTime(2027, 2, 8),
        nextPlanKnown: false,
      ),
    );
    expect(band, findsNothing);
    expect(find.text('Stundenplan folgt'), findsOneWidget);
  });

  testWidgets('große Schrift: kein Überlauf', (t) async {
    _pixel(t);
    await t.pumpWidget(
      _page(DateTime(2027, 2, 3, 7), planNew: DateTime(2027, 2, 1), scale: 1.6),
    );
    expect(t.takeException(), isNull);
  });
}
