import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/plan/plan_model.dart';
import 'package:lanis/fork/ui/plan/plan_page.dart';
import 'package:lanis/fork/ui/preview/demo_plan.dart';
import 'package:lanis/fork/ui/today/today_model.dart';

/// Kalender: Stunde bzw. Arbeit antippen öffnet den Kurs (Wunsch 11.12.26,
/// „Tag, Woche und Termine – in allen drei Fällen“). Ohne Kurs bleibt der
/// bisherige Weg.
void main() {
  Future<List<String>> pump(
    WidgetTester t, {
    List<WeekItem>? events,
    Set<String> withCourse = const {'Englisch'},
  }) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final log = <String>[];
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: PlanPage(
            plans: [demoPlans().first],
            // Montag: Deutsch, Englisch, Chemie (demo_plan.dart).
            now: DateTime(2026, 10, 19, 7),
            events: events,
            courseOfLesson: (kid, l) => withCourse.contains(l.subject)
                ? () => log.add('kurs $kid:${l.short}')
                : null,
            courseOfEvent: (w) => w.courseId == null
                ? null
                : () => log.add('arbeit ${w.courseId}'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return log;
  }

  testWidgets('Tag: Antippen öffnet den Kurs, langes Drücken die Details', (
    t,
  ) async {
    final log = await pump(t);
    await t.tap(find.text('Englisch'));
    await t.pumpAndSettle();
    expect(log, ['kurs 0:E']);
    expect(find.text('Lukas Mayer'), findsNothing);

    await t.longPress(find.text('Englisch'));
    await t.pumpAndSettle();
    expect(find.text('Lukas Mayer'), findsOneWidget);
    Navigator.of(t.element(find.text('Lukas Mayer'))).pop();
    await t.pumpAndSettle();

    // Ohne Kurs wie bisher: Details beim Antippen.
    await t.tap(find.text('Deutsch'));
    await t.pumpAndSettle();
    expect(find.text('Petra Klemm'), findsWidgets);
    expect(log, ['kurs 0:E']);
  });

  testWidgets('Tag: Info-Knopf nur bei Stunden mit Kurs, öffnet die Details '
      '(Entscheidung 11.12.26)', (t) async {
    final log = await pump(t);
    // Montag: nur Englisch (zwei Stunden, ein Block) hat einen Kurs.
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    await t.tap(find.byIcon(Icons.info_outline));
    await t.pumpAndSettle();
    expect(find.text('Lukas Mayer'), findsOneWidget);
    expect(log, isEmpty);
  });

  testWidgets('Woche: Stunde öffnet den Kurs, ohne Kurs den Tag', (t) async {
    final log = await pump(t);
    await t.tap(find.text('Woche'));
    await t.pumpAndSettle();
    const english = PlanLesson(subject: 'Englisch', short: 'E');
    await t.tap(find.text(gridName(english)).first);
    await t.pumpAndSettle();
    expect(log, ['kurs 0:E']);

    const physics = PlanLesson(subject: 'Physik', short: 'Ph');
    await t.tap(find.text(gridName(physics)).first);
    await t.pumpAndSettle();
    // Donnerstag in der Tagesansicht (wie „Woche: Tag antippen“).
    expect(find.text('Physik'), findsOneWidget);
    expect(log, ['kurs 0:E']);
  });

  testWidgets('Woche: geänderte Stunde öffnet den Tag, nicht den Kurs '
      '(Entscheidung 11.12.26)', (t) async {
    final log = await pump(t, withCourse: {'Deutsch'});
    await t.tap(find.text('Woche'));
    await t.pumpAndSettle();
    // Dienstag 5. Stunde: Deutsch mit Vertretung (demo_plan.dart).
    expect(find.text('Vertretung'), findsWidgets);
    await t.tap(find.text('Vertretung').first);
    await t.pumpAndSettle();
    expect(log, isEmpty);
    expect(find.textContaining('Tim Sommer'), findsWidgets);
  });

  testWidgets('Termine: Arbeit mit Kurs antippbar, andere Termine nicht', (
    t,
  ) async {
    final log = await pump(
      t,
      events: [
        WeekItem(
          day: DateTime(2026, 10, 21),
          title: 'Englisch: Arbeit',
          kind: WeekKind.exam,
          childIndex: 0,
          subject: 'Englisch',
          courseId: 'e1',
        ),
        WeekItem(
          day: DateTime(2026, 10, 21),
          title: 'Chor: Test',
          kind: WeekKind.exam,
          childIndex: 0,
        ),
        WeekItem(
          day: DateTime(2026, 10, 22),
          title: 'Elternabend',
          kind: WeekKind.event,
          childIndex: 0,
        ),
      ],
    );
    await t.tap(find.text('Termine'));
    await t.pumpAndSettle();
    // Nur die Arbeit mit Kurs trägt den Pfeil („Chor: Test“ ohne Kurs nicht).
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await t.tap(find.text('Englisch: Arbeit'));
    await t.tap(find.text('Elternabend'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(log, ['arbeit e1']);
    expect(t.takeException(), isNull);
  });
}
