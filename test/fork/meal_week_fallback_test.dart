import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mensa_store.dart';
import 'package:lanis/fork/mensa_week.dart';
import 'package:lanis/fork/ui/mensa/meal_week_page.dart';

Widget app(Widget w) => MaterialApp(
  locale: const Locale('de'),
  localizationsDelegates: ForkL10n.localizationsDelegates,
  supportedLocales: ForkL10n.supportedLocales,
  home: Scaffold(body: w),
);

MealWeek week(DateTime monday, String dish, {bool cancel = false}) => MealWeek(
  label: '${monday.day}.${monday.month}.',
  days: [
    MealDay(
      day: monday,
      state: MealState.ordered,
      ordered: MealOption(line: 'A', name: dish),
      cancelUntil: cancel ? '01.01.30 08:30' : null,
      canCancel: cancel,
    ),
  ],
);

const owner = '1:11';

/// Seite ohne Lesen (skipRead) mit gespeicherten Wochen [stored] – wie nach
/// einem Abruf, der nichts geliefert hat.
Future<void> open(WidgetTester t, List<MealWeek> stored, DateTime now) async {
  await t.pumpWidget(
    ProviderScope(
      child: app(
        MealWeekPage(
          url: 'https://essen.example/',
          owner: owner,
          now: now,
          skipRead: true,
        ),
      ),
    ),
  );
  MealCache.instance.put(owner, stored);
  await t.pumpAndSettle();
}

void main() {
  final de = forkL10nFor('de');
  tearDown(() => MealCache.instance.forget(owner));

  // Bildschirmfoto 06.12.26: Im Dezember stand der Plan vom 9.11., weil die
  // laufende Woche fehlte und die älteste gespeicherte gezeigt wurde.
  testWidgets('fehlt die laufende Woche: jüngste davor mit Hinweis', (t) async {
    await open(t, [
      week(DateTime(2026, 11, 9), 'Alt'),
      week(DateTime(2026, 11, 16), 'Neuer', cancel: true),
    ], DateTime(2026, 12, 2, 9));
    expect(find.text('Neuer'), findsOneWidget);
    expect(find.text('Alt'), findsNothing);
    expect(find.text(de.mealNotCurrent), findsOneWidget);
    // Alter Stand: kein Abbestellen in der App.
    expect(find.text(de.mealCancelAction), findsNothing);
  });

  testWidgets('nur spätere Wochen: die erste danach', (t) async {
    await open(t, [
      week(DateTime(2026, 12, 14), 'Später'),
      week(DateTime(2026, 12, 7), 'Nächste'),
    ], DateTime(2026, 12, 2, 9));
    expect(find.text('Nächste'), findsOneWidget);
    expect(find.text(de.mealNotCurrent), findsOneWidget);
  });

  testWidgets('laufende Woche nur gespeichert, nicht gelesen: Hinweis', (
    t,
  ) async {
    await open(t, [
      week(DateTime(2026, 11, 30), 'Jetzt'),
    ], DateTime(2026, 12, 2, 9));
    expect(find.text('Jetzt'), findsOneWidget);
    expect(find.text(de.mealNotCurrent), findsOneWidget);
  });

  testWidgets('Demo: kein Hinweis (nichts zu lesen)', (t) async {
    MealCache.instance.demo = (_) => MealEntry(
      at: DateTime(2026, 12, 1),
      weeks: [week(DateTime(2026, 11, 30), 'Jetzt')],
    );
    addTearDown(() => MealCache.instance.demo = null);
    await t.pumpWidget(
      ProviderScope(
        child: app(
          MealWeekPage(
            url: 'https://essen.example/',
            owner: owner,
            now: DateTime(2026, 12, 2, 9),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Jetzt'), findsOneWidget);
    expect(find.text(de.mealNotCurrent), findsNothing);
  });
}
