import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/meal_order_js.dart';
import 'package:lanis/fork/mensa.dart';
import 'package:lanis/fork/mensa_store.dart';
import 'package:lanis/fork/mensa_week.dart';
import 'package:lanis/fork/ui/mensa/meal_fetcher.dart'
    show MealTrace, loginNextUrl, mealPageBlank;
import 'package:lanis/fork/ui/mensa/meal_week_page.dart';
import 'package:lanis/fork/ui/today/kid_hints.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;
import 'package:lanis/fork/ui/today/live_today_page.dart' show mealUnorderedDay;
import 'package:lanis/fork/ui/today/today_model.dart';

/// Essen beim Caterer lesen und zeigen (Kantine Schritt 2, 26.10.26) –
/// synthetische Seiten in test/fork/fixtures.
final de = forkL10nFor('de');

MealWeek load(String f) =>
    parseMealWeek(File('test/fork/fixtures/$f').readAsStringSync())!;

void main() {
  group('Tagesliste', () {
    final w = load('meal_daylist.html');
    test('Woche, Guthaben, Nachbarwochen', () {
      expect(w.label, '26.10. bis 30.10.2026');
      expect(w.balance, '12,50');
      expect(w.prev, isNull);
      expect(w.next, '/kunden/essen/2026/45/');
      expect([for (final d in w.days) d.day.day], [26, 27, 29, 30]);
    });
    test('bestellt, Beilagen, Frist aus der breiten Tabelle', () {
      final mo = w.days[0];
      expect(mo.state, MealState.ordered);
      expect(mo.ordered!.line, 'Veggie');
      expect(mo.ordered!.name, 'Linsencurry mit Reis');
      expect(mo.ordered!.allergens, 'G, Lak');
      expect(mo.sides.single.name, 'Apfel');
      expect(mo.options.length, 2);
      expect(mo.cancelUntil, isNull, reason: 'Abbestellung nicht mehr möglich');
      expect(w.days[2].cancelUntil, '29.10.26 08:30');
    });
    test('geschlossen und noch bestellbar', () {
      expect(w.days[1].state, MealState.closed);
      expect(w.days[1].note, 'Mensa geschlossen');
      expect(w.days[3].state, MealState.open);
      expect(w.days[3].note, 'Bestellbar bis: 30.10.26 08:30');
    });
  });

  group('Reiter je Tag', () {
    final w = load('meal_tabs.html');
    test('Woche und Links', () {
      expect(w.label, '26.10. bis 29.10.2026');
      expect(w.balance, '40,00');
      expect(w.next, endsWith('week=2026_45'));
      expect(w.prev, endsWith('week=2026_43'));
    });
    test('Zustände, Gericht ohne Dessert und Hinweis', () {
      expect(w.days[0].state, MealState.missed);
      expect(w.days[0].options.single.name, 'Gulasch mit Nudeln, grüner Salat');
      final di = w.days[1];
      expect(di.state, MealState.ordered);
      expect(di.ordered!.line, 'vegetarisch');
      expect(di.ordered!.name, 'Gnocchi auf Gemüse');
      expect(di.sides.single.name, 'Joghurt');
      expect(w.days[2].state, MealState.open);
      expect(w.days[2].options.single.name, 'Nudeln mit Soße');
      expect(w.days[3].state, MealState.closed);
    });
  });

  test('Kommas bereinigt', () {
    final w = parseMealWeek(
      File('test/fork/fixtures/meal_tabs.html').readAsStringSync().replaceFirst(
        'Hacksteak mit Reis',
        'Hacksteak mit Reis ,Soße',
      ),
    )!;
    expect(w.days[1].options.first.name, 'Hacksteak mit Reis, Soße');
  });

  test('Bestellbarkeit, Kennungen, Preise, Abbestellen', () {
    final a = load('meal_daylist.html');
    expect(a.kind, MealLayout.dayList);
    expect(a.days[0].options.first.id, '1-101');
    expect(a.days[0].canCancel, isFalse, reason: 'Minus gesperrt');
    expect(a.days[2].canCancel, isTrue);
    expect(a.days[3].options.single.orderable, isTrue);
    expect(a.days[0].options.any((o) => o.orderable), isFalse);
    final b = load('meal_tabs.html');
    expect(b.kind, MealLayout.tabs);
    expect(b.days[1].ordered!.id, '22');
    expect(b.days[1].canCancel, isTrue);
    expect(b.days[2].options.single.orderable, isTrue);
    expect(b.days[0].options.single.orderable, isFalse);
    final back = MealWeek.fromJson(
      b.withUrl('https://x.example/s.php').toJson(),
    )!;
    expect(back.kind, MealLayout.tabs);
    expect(back.url, 'https://x.example/s.php');
    expect(back.days[1].canCancel, isTrue);
    expect(back.days[2].options.single.id, '31');
    expect(back.days[2].options.single.orderable, isTrue);
  });

  test('Adresse der Woche zum Bestellen', () {
    final b = load('meal_tabs.html').withUrl('https://x.example/s.php');
    expect(
      mealWeekPageUrl(b, DateTime(2026, 11, 3), 'https://x.example/s.php'),
      'https://x.example/s.php?week=2026_45',
    );
    final a = load(
      'meal_daylist.html',
    ).withUrl('https://a.example/k/essen/2026/44/');
    expect(
      mealWeekPageUrl(a, DateTime(2026, 11, 3), 'https://a.example/k/'),
      'https://a.example/k/essen/2026/45/',
    );
  });

  test('Bestellskripte: Kennung, Woche, Rückfragen', () {
    final day = DateTime(2026, 10, 28);
    const o = MealOption(line: 'V', name: 'x', id: '1-201');
    final a = mealOrderJs(MealLayout.dayList, day, o);
    expect(a, contains('"1-201"'));
    expect(a, contains('"plus"'));
    expect(a, contains('if (used) return false'), reason: 'nur eine Rückfrage');
    final b = mealOrderJs(
      MealLayout.tabs,
      day,
      const MealOption(line: 'V', name: 'x', id: '31'),
    );
    expect(b, contains('"2026-10-28", "31", "2026_44"'));
    expect(mealCancelJs(MealLayout.tabs, day, null), contains('"2026_44"'));
    expect(mealModalJs(mayConfirm: true), contains('data-fork-pre'));
    expect(mealModalJs(mayConfirm: true), isNot(contains('.btn-primary')));
    // Nur ein Fenster je Auftrag: danach wird nichts mehr gedrückt.
    expect(mealModalJs(mayConfirm: true), contains('if (b && true &&'));
    expect(mealModalJs(mayConfirm: false), contains('if (b && false &&'));
    expect(mealModalJs(mayConfirm: false), isNot(contains('__MAY__')));
  });

  test('unbekannte Seite: null', () {
    expect(parseMealWeek('<html><body>Anmelden</body></html>'), isNull);
  });

  test('Wochenadresse für beide Muster', () {
    const w = (year: 2026, week: 45);
    expect(
      mensaUrlForWeek('https://a.example/kunden/essen/2026/44/', w),
      'https://a.example/kunden/essen/2026/45/',
    );
    expect(
      mensaUrlForWeek('https://b.example/s.php?week=2026_44&x=1', w),
      'https://b.example/s.php?week=2026_45&x=1',
    );
    expect(
      mensaUrlForWeek('https://c.example/s.php', w),
      'https://c.example/s.php',
    );
  });

  test('Speicher: JSON, Zusammenführen, höchstens drei Wochen', () {
    final c = MealCache.instance..reset();
    final a = load('meal_daylist.html');
    final again = MealWeek.fromJson(a.toJson())!;
    expect(again.days[0].ordered!.name, a.days[0].ordered!.name);
    expect(again.days[2].cancelUntil, '29.10.26 08:30');
    MealWeek shifted(int weeks) => MealWeek(
      label: 'x',
      days: [
        for (final d in a.days)
          MealDay(
            day: d.day.add(Duration(days: 7 * weeks)),
            state: d.state,
            ordered: d.ordered,
          ),
      ],
    );
    c.put('k', [a]);
    c.put('k', [shifted(1), shifted(2), shifted(3)]);
    final e = c.of('k')!;
    expect(e.weeks.length, 3);
    expect(e.weeks.first.start, shifted(1).start);
    expect(MealEntry.fromJson(e.toJson())!.weeks.length, 3);
    c.markUnreadable('k');
    expect(c.of('k')!.unreadable, isTrue);
    expect(c.of('k')!.weeks.length, 3, reason: 'alter Stand bleibt');
    c.reset();
  });

  test('Warnung nur, wenn überhaupt bestellt wird', () {
    final w = load('meal_daylist.html');
    final e = MealEntry(at: DateTime(2026, 10, 29), weeks: [w]);
    // Do 29.10. abends: Fr 30.10. ist offen.
    expect(
      mealUnorderedDay(e, DateTime(2026, 10, 29, 17)),
      DateTime(2026, 10, 30),
    );
    final never = MealEntry(
      at: DateTime(2026, 10, 29),
      weeks: [
        MealWeek(
          label: 'x',
          days: [MealDay(day: DateTime(2026, 10, 30), state: MealState.open)],
        ),
      ],
    );
    expect(mealUnorderedDay(never, DateTime(2026, 10, 29)), isNull);
  });

  test('Guthaben unter 15 €: Hinweis, nur wenn bestellt wird', () {
    expect(parseEuro('1.234,50'), 1234.5);
    expect(parseEuro('18,00'), 18.0);
    expect(parseEuro('-3,00'), -3.0);
    final w = load('meal_daylist.html');
    final e = MealEntry(
      at: DateTime(2026, 10, 26),
      weeks: [w],
      balance: '12,50',
    );
    expect(lowMealBalance(e), '12,50');
    expect(
      lowMealBalance(
        MealEntry(at: DateTime(2026, 10, 26), weeks: [w], balance: '15,00'),
      ),
      isNull,
    );
    expect(
      lowMealBalance(MealEntry(at: DateTime(2026, 10, 26), balance: '2,00')),
      isNull,
      reason: 'ohne Bestellungen kein Hinweis',
    );
    final c = MealCache.instance..reset();
    c.put('k', [w]);
    expect(c.of('k')!.balance, '12,50');
    c.reset();
    final kid = ChildToday(
      firstName: 'Lena',
      school: 'S',
      className: '7X',
      colorIndex: 0,
      lowBalance: '12,50',
    );
    final h = kidHints(kid, DateTime(2026, 10, 26, 10), de).single;
    expect(h.kind, HintKind.balance);
    expect(h.title, 'Guthaben 12,50 €');
    expect(h.detail, 'unter 15 € – bitte aufladen');
    // Zeile auf Heute (Abnahme 30.10.26): „Guthaben 12,50 €  bitte
    // aufladen“, an keinen Tag gebunden, Antippen öffnet die Bestellung.
    expect(h.subject, 'Guthaben 12,50 €');
    expect(h.what, 'bitte aufladen');
    expect(h.day, isNull);
    expect(h.slot, isNull);
    expect(h.toMeal, isTrue);
  });

  test('Erinnerung: Frist in 24 h, Wochentage, ohne Frist zwei Schultage', () {
    final w = load('meal_daylist.html');
    final e = MealEntry(at: DateTime(2026, 10, 29), weeks: [w]);
    // Frist Fr 08:30: Do 9:00 noch nicht (23,5 h), Do 8:00 zu früh (24,5 h).
    expect(mealReminderDays(e, DateTime(2026, 10, 29, 9)), [
      DateTime(2026, 10, 30),
    ]);
    expect(mealReminderDays(e, DateTime(2026, 10, 29, 8)), isEmpty);
    expect(
      mealReminderDays(e, DateTime(2026, 10, 30, 9)),
      isEmpty,
      reason: 'Frist vorbei',
    );
    expect(
      mealReminderDays(e, DateTime(2026, 10, 29, 9), weekdays: {1, 2, 3, 4}),
      isEmpty,
      reason: 'Freitag abgeschaltet',
    );
    final noDeadline = MealEntry(
      at: DateTime(2026, 10, 26),
      weeks: [
        MealWeek(
          label: 'x',
          days: [
            MealDay(
              day: DateTime(2026, 10, 26),
              state: MealState.ordered,
              ordered: const MealOption(line: 'a', name: 'b'),
            ),
            MealDay(day: DateTime(2026, 10, 28), state: MealState.open),
            MealDay(day: DateTime(2026, 10, 29), state: MealState.open),
          ],
        ),
      ],
    );
    // Mo: heute + zwei Schultage = bis Mi.
    expect(mealReminderDays(noDeadline, DateTime(2026, 10, 26, 10)), [
      DateTime(2026, 10, 28),
    ]);
    expect(mealRemindDays(null, 'k'), {1, 2, 3, 4, 5});
  });

  test('Hinweis „Kein Essen bestellt“ für morgen', () {
    final kid = ChildToday(
      firstName: 'Lena',
      school: 'S',
      className: '7X',
      colorIndex: 0,
      mealUnordered: DateTime(2026, 10, 30),
    );
    final h = kidHints(kid, DateTime(2026, 10, 29, 17), de);
    expect(h.single.kind, HintKind.meal);
    expect(h.single.title, 'Kein Essen bestellt');
    expect(h.single.when, 'Morgen');
    expect(h.single.subject, 'Essen');
    expect(h.single.what, 'nicht bestellt');
    expect(h.single.day, DateTime(2026, 10, 30));
    expect(h.single.toMeal, isTrue);
  });

  testWidgets('Wochenansicht: alle Zustände', (t) async {
    final w = load('meal_daylist.html');
    var ordered = 0;
    var cancelled = 0;
    String? chosen;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: MealWeekView(
            week: w,
            now: DateTime(2026, 10, 26, 10),
            colorIndex: 0,
            onOrder: () => ordered++,
            onCancel: (_) => cancelled++,
            onOrderOption: (_, o) => chosen = o.name,
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Linsencurry mit Reis'), findsOneWidget);
    expect(find.text('Veggie · bestellt'), findsOneWidget);
    expect(find.text('Dazu: Apfel'), findsOneWidget);
    expect(find.text('Mensa geschlossen'), findsOneWidget);
    expect(
      find.text('Veggie · bestellt · abbestellbar bis 08:30'),
      findsOneWidget,
    );
    expect(find.text('Nichts bestellt'), findsOneWidget);
    // Offener Tag: zugeklappt nur die Zahl, aufgeklappt die Gerichte.
    expect(find.text('noch bestellbar'), findsOneWidget);
    expect(find.text('1 Gericht zur Wahl'), findsOneWidget);
    expect(find.text('Gemüsesuppe'), findsNothing);
    await t.tap(find.text('Nichts bestellt'));
    await t.pump();
    expect(find.text('Gemüsesuppe'), findsOneWidget);
    expect(find.text('VEGGIE'), findsOneWidget);
    expect(find.text('Guthaben 12,50 € · bitte aufladen'), findsOneWidget);
    await t.tap(find.text('Seite des Caterers'));
    expect(ordered, 1);
    // Abbestellen am Do (Frist läuft), Bestellen am Fr (aufgeklappt).
    expect(find.text('Abbestellen'), findsOneWidget);
    await t.tap(find.text('Abbestellen'));
    expect(cancelled, 1);
    await t.tap(find.text('Bestellen'));
    expect(chosen, 'Gemüsesuppe');
  });

  test('Abrufverlauf nennt nur Host und Pfad, keine Abfrage', () {
    expect(
      MealTrace.path('https://essen.beispiel.example/kunden/2026/44/?t=geheim'),
      'essen.beispiel.example/kunden/2026/44/',
    );
    expect(MealTrace.path(null), '');
  });

  test('Nach der Anmeldung: Ziel aus next der Anmeldeseite', () {
    expect(
      loginNextUrl(
        'https://essen.beispiel.example/kunde/login'
        '?next=%2Fkunde%2Fspeiseplan.php%3Fweek%3D2026_44',
      ),
      'https://essen.beispiel.example/kunde/speiseplan.php?week=2026_44',
    );
    expect(
      loginNextUrl('https://essen.beispiel.example/kunde/login'),
      'https://essen.beispiel.example/kunde/login',
    );
    // Fremder Host im Rücksprung: bleibt die eingetragene Seite.
    expect(
      loginNextUrl(
        'https://essen.beispiel.example/login?next=https://x.example/',
      ),
      'https://essen.beispiel.example/login?next=https://x.example/',
    );
    expect(
      loginNextUrl('https://essen.beispiel.example/kunde/2026/44/'),
      'https://essen.beispiel.example/kunde/2026/44/',
    );
  });

  test('Erinnerung nur mit frischem Stand (readAt, 48 h)', () {
    final now = DateTime(2026, 10, 27, 15);
    final w = MealWeek(
      label: 'x',
      days: [
        MealDay(day: DateTime(2026, 10, 27), state: MealState.ordered),
        MealDay(day: DateTime(2026, 10, 28), state: MealState.open),
      ],
    );
    final fresh = MealEntry(at: now, weeks: [w]);
    expect(mealReminderDays(fresh, now), [DateTime(2026, 10, 28)]);
    // Abgemeldet: letzter Versuch jetzt, gelesen vor drei Tagen.
    final stale = MealEntry(
      at: now,
      weeks: [w],
      unreadable: true,
      readAt: now.subtract(const Duration(days: 3)),
    );
    expect(mealReminderDays(stale, now), isEmpty);
    final back = MealEntry.fromJson(stale.toJson())!;
    expect(back.readAt, stale.readAt);
    // Alte Einträge ohne 'r': gelesen = at, außer nicht lesbar.
    expect(MealEntry(at: now).readAt, now);
    expect(MealEntry(at: now, unreadable: true).readAt, isNull);
  });

  test('Zuletzt angemeldetes Kind je Seite', () {
    final m = <String, String?>{};
    final s = TypedSettings(
      read: (k) => m[k],
      write: (k, v) => m[k] = v,
      delete: m.remove,
    );
    expect(mensaLastOwner(s, 'essen.example'), isNull);
    setMensaLastOwner(s, 'essen.example', '1:a', name: 'Mika');
    setMensaLastOwner(s, 'andere.example', '1:b');
    expect(mensaLastOwner(s, 'essen.example'), '1:a');
    expect(mensaLastName(s, 'essen.example'), 'Mika');
    // Gleiches Kind ohne Namen: Name bleibt.
    setMensaLastOwner(s, 'essen.example', '1:a');
    expect(mensaLastName(s, 'essen.example'), 'Mika');
    setMensaLastOwner(s, 'essen.example', '1:c');
    expect(mensaLastName(s, 'essen.example'), '');
  });

  // Rückmeldung 28.10.26: Nach dem Wechsel des Caterers öffnete „Essen“
  // weiter die gemerkte Wochenseite des alten.
  test('mealBaseUrl nimmt nur Wochenseiten desselben Caterers', () {
    MealWeek week(String url, int day) => MealWeek(
      label: 'KW',
      url: url,
      days: [
        MealDay(day: DateTime(2026, 10, day), state: MealState.values.first),
      ],
    );
    final e = MealEntry(
      at: DateTime(2026, 10, 28),
      weeks: [week('https://alt.example/plan/2026/44/', 26)],
    );
    expect(mealBaseUrl('https://neu.example/', e), 'https://neu.example/');
    expect(
      mealBaseUrl('https://alt.example/login', e),
      'https://alt.example/plan/2026/44/',
    );
    expect(mealBaseUrl('https://neu.example/', null), 'https://neu.example/');
  });

  // Rückmeldung 01.11.26 (Tablet): Kurz die Adresse des Geschwisters
  // eingetragen – nach dem Korrigieren zeigte „Essen“ weiter dessen Wochen.
  group('Wochen nur von der eingetragenen Seite', () {
    MealWeek week(String? url, int day, {String? balance}) => MealWeek(
      label: 'KW',
      url: url,
      balance: balance,
      days: [
        MealDay(day: DateTime(2026, 11, day), state: MealState.values.first),
      ],
    );

    test('mensaSameSite: Hauptdomain zählt', () {
      expect(
        mensaSameSite(
          'https://bestellen.example/',
          'https://www.bestellen.example/a/2026/45/',
        ),
        isTrue,
      );
      expect(
        mensaSameSite(
          'https://bestellen.example/',
          'https://plan.anders.example/',
        ),
        isFalse,
      );
      expect(mensaSameSite(null, 'https://a.example/'), isFalse);
      expect(mensaSameSite('kaputt', 'https://a.example/'), isFalse);
    });

    test('mealEntryFor verwirft Wochen einer anderen Seite', () {
      final e = MealEntry(
        at: DateTime(2026, 11, 1),
        balance: '9,00',
        weeks: [week('https://geschwister.example/w/2026/45/', 2)],
      );
      expect(mealEntryFor(e, 'https://eigen.example/'), isNull);
      expect(mealEntryFor(e, null), isNull);
      expect(mealEntryFor(e, 'https://geschwister.example/login'), same(e));
      final mixed = MealEntry(
        at: DateTime(2026, 11, 1),
        weeks: [
          week('https://geschwister.example/w/2026/45/', 2),
          week('https://eigen.example/k/2026/46/', 9),
          week(null, 16),
        ],
      );
      final kept = mealEntryFor(mixed, 'https://www.eigen.example/')!;
      expect(kept.weeks.map((w) => w.url), [
        'https://eigen.example/k/2026/46/',
        null,
      ]);
      // Ohne Wochen (nur „nicht lesbar“) bleibt der Eintrag.
      final bare = MealEntry(at: DateTime(2026, 11, 1), unreadable: true);
      expect(mealEntryFor(bare, 'https://eigen.example/'), same(bare));
    });

    test('put ersetzt Wochen und Guthaben einer anderen Seite', () {
      final c = MealCache.instance..reset();
      c.put('k', [
        week('https://geschwister.example/w/2026/45/', 2, balance: '9,00'),
      ]);
      c.put('k', [week('https://eigen.example/k/2026/46/', 9)]);
      expect(c.of('k')!.weeks.map((w) => w.url), [
        'https://eigen.example/k/2026/46/',
      ]);
      expect(c.of('k')!.balance, isNull);
      // Gleiche Seite: wie bisher zusammenführen.
      c.put('k', [
        week('https://eigen.example/k/2026/47/', 16, balance: '4,00'),
      ]);
      c.put('k', [week('https://eigen.example/k/2026/45/', 2)]);
      expect(c.of('k')!.weeks, hasLength(3));
      expect(c.of('k')!.balance, '4,00');
      expect(c.ofSite('k', 'https://geschwister.example/'), isNull);
      expect(c.ofSite('k', 'https://eigen.example/')!.weeks, hasLength(3));
      c.reset();
    });

    test('Bestätigungsfenster wird nicht vorab markiert', () {
      final js = mealOrderJs(
        MealLayout.dayList,
        DateTime(2026, 11, 3),
        const MealOption(line: 'A', name: 'x', id: '1-2', orderable: true),
      );
      expect(js, contains(".bootbox, .modal.in, .modal.show"));
      expect(js, isNot(contains("querySelectorAll('.modal, .bootbox')")));
      expect(
        mealModalJs(mayConfirm: true),
        contains('.modal-footer .btn-confirm'),
      );
    });
  });

  // Rückmeldung 14.11.26: Mit „In der App bestellen“ aus fehlte jeder
  // Hinweis, warum sich kein Gericht wählen ließ.
  testWidgets('Hinweis „In der App bestellen einschalten“ nur ohne Knöpfe', (
    t,
  ) async {
    final w = load('meal_daylist.html');
    var asked = 0;
    Widget view({bool inApp = false}) => MaterialApp(
      localizationsDelegates: ForkL10n.localizationsDelegates,
      supportedLocales: ForkL10n.supportedLocales,
      locale: const Locale('de'),
      home: Scaffold(
        body: Builder(
          builder: (c) => MealWeekView(
            week: w,
            now: DateTime(2026, 10, 26, 10),
            colorIndex: 0,
            onOrder: () {},
            onOrderOption: inApp ? (_, _) {} : null,
            onEnableInApp: inApp
                ? null
                : () async {
                    asked++;
                    if (await confirmMealOrderInApp(c)) asked += 10;
                  },
          ),
        ),
      ),
    );
    await t.pumpWidget(view());
    // Abbrechen: nichts eingeschaltet.
    await t.tap(find.text('In der App bestellen einschalten'));
    await t.pumpAndSettle();
    await t.tap(find.text('Abbrechen'));
    await t.pumpAndSettle();
    expect(asked, 1);
    asked = 0;
    await t.tap(find.text('In der App bestellen einschalten'));
    await t.pumpAndSettle();
    expect(find.text('In der App bestellen?'), findsOneWidget);
    await t.tap(find.text('Einschalten'));
    await t.pumpAndSettle();
    expect(asked, 11);
    await t.pumpWidget(view(inApp: true));
    await t.pumpAndSettle();
    expect(find.text('In der App bestellen einschalten'), findsNothing);
  });

  test('mealPageBlank: leeres Dokument der Weiterleitung', () {
    // Abrufverlauf 06.12.26: „read …/login/ html=39“.
    expect(mealPageBlank('<html><head></head><body></body></html>'), isTrue);
    expect(mealPageBlank(null), isTrue);
    expect(
      mealPageBlank(
        '<html><body><form><input type="password" name="p">'
        '${'<p>Anmeldung beim Caterer</p>' * 10}</form></body></html>',
      ),
      isFalse,
    );
  });
}
