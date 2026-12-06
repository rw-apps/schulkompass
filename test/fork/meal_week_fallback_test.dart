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

MealWeek week(DateTime monday, String dish) => MealWeek(
  label: '${monday.day}.${monday.month}.',
  days: [
    MealDay(
      day: monday,
      state: MealState.ordered,
      ordered: MealOption(line: 'A', name: dish),
    ),
  ],
);

void main() {
  final de = forkL10nFor('de');

  // Bildschirmfoto 06.12.26: Im Dezember stand der Plan vom 9.11., weil die
  // laufende Woche fehlte und die älteste gespeicherte gezeigt wurde.
  testWidgets('fehlt die laufende Woche: jüngste davor mit Hinweis', (t) async {
    MealCache.instance.demo = (_) => MealEntry(
      at: DateTime(2026, 11, 20),
      weeks: [
        week(DateTime(2026, 11, 9), 'Alt'),
        week(DateTime(2026, 11, 16), 'Neuer'),
      ],
    );
    addTearDown(() => MealCache.instance.demo = null);
    await t.pumpWidget(
      ProviderScope(
        child: app(
          MealWeekPage(
            url: 'https://essen.example/',
            owner: '1:11',
            now: DateTime(2026, 12, 2, 9),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Neuer'), findsOneWidget);
    expect(find.text('Alt'), findsNothing);
    expect(find.text(de.mealNotCurrent), findsOneWidget);
  });

  testWidgets('alter Stand: kein Abbestellen', (t) async {
    final old = MealWeek(
      label: 'alt',
      days: [
        MealDay(
          day: DateTime(2026, 11, 16),
          state: MealState.ordered,
          ordered: const MealOption(line: 'A', name: 'Alt'),
          cancelUntil: '16.11.26 08:30',
          canCancel: true,
        ),
      ],
    );
    MealCache.instance.demo = (_) => MealEntry(at: old.start, weeks: [old]);
    addTearDown(() => MealCache.instance.demo = null);
    await t.pumpWidget(
      ProviderScope(
        child: app(
          MealWeekPage(
            url: 'https://essen.example/',
            owner: '1:11',
            now: DateTime(2026, 12, 2, 9),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Alt'), findsOneWidget);
    expect(find.text(de.mealCancelAction), findsNothing);
  });

  testWidgets('laufende Woche da: kein Hinweis', (t) async {
    MealCache.instance.demo = (_) => MealEntry(
      at: DateTime(2026, 12, 1),
      weeks: [
        week(DateTime(2026, 11, 23), 'Vorher'),
        week(DateTime(2026, 11, 30), 'Jetzt'),
      ],
    );
    addTearDown(() => MealCache.instance.demo = null);
    await t.pumpWidget(
      ProviderScope(
        child: app(
          MealWeekPage(
            url: 'https://essen.example/',
            owner: '1:11',
            now: DateTime(2026, 12, 2, 9),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Jetzt'), findsOneWidget);
    expect(find.text(de.mealNotCurrent), findsNothing);
  });

  testWidgets('nur spätere Wochen: die erste danach', (t) async {
    MealCache.instance.demo = (_) => MealEntry(
      at: DateTime(2026, 12, 1),
      weeks: [
        week(DateTime(2026, 12, 14), 'Später'),
        week(DateTime(2026, 12, 7), 'Nächste'),
      ],
    );
    addTearDown(() => MealCache.instance.demo = null);
    await t.pumpWidget(
      ProviderScope(
        child: app(
          MealWeekPage(
            url: 'https://essen.example/',
            owner: '1:11',
            now: DateTime(2026, 12, 2, 9),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Nächste'), findsOneWidget);
    expect(find.text(de.mealNotCurrent), findsOneWidget);
  });
}
