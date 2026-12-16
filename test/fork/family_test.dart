import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/live/family.dart';
import 'package:lanis/fork/ui/live/live_data.dart';
import 'package:lanis/fork/ui/nav.dart';
import 'package:liblanis/liblanis.dart';

final _checkers = <ConnectionChecker>[];

ConnectionChecker _checker() {
  final c = ConnectionChecker();
  _checkers.add(c);
  return c;
}

/// Erfundenes Konto ohne Portal (nur Name und Schule).
LiveSnapshot _snap(
  int id,
  String first,
  String school, {
  AccountType type = AccountType.student,
  Set<String> supported = const {},
  Feed<TimeTable> timetable = const Feed(),
}) {
  final session = LanisSession(
    account: ClearTextAccount(
      localId: id,
      schoolID: 1000 + id,
      username: 'u$id',
      password: '',
      schoolName: school,
      accountType: type,
    ),
    config: const LanisConfig(),
    connectionChecker: _checker(),
  )..userData = {'vorname': first};
  return LiveSnapshot(
    session: session,
    supported: supported,
    timetable: timetable,
    lessons: const Feed(),
    substitutions: const Feed(),
    calendar: const Feed(),
    conversations: const Feed(),
    userChoice: const {},
    ownNames: const {},
    setUserChoice: (_) {},
    setOwnNames: (_) {},
    nameTeacher: (_, _) {},
    refresh: () async {},
    refreshMessages: () async {},
    setMensaUrl: (_, _) {},
  );
}

void _disposeCheckers() {
  for (final c in _checkers) {
    c.dispose();
  }
  _checkers.clear();
}

void main() {
  testWidgets('Auswahl je Kind: Bereich zeigt das gewählte Konto', (t) async {
    final a = _snap(1, 'Anna', 'Schule A');
    final b = _snap(2, 'Ben', 'Schule B');
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: LiveData(
            snapshot: a,
            child: FamilyData(
              members: [
                FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
                FamilyMember(accountId: 2, snapshot: b, colorIndex: 1),
              ],
              child: FamilySwitch(
                child: Builder(
                  builder: (c) => Text(
                    'Seite von ${LiveData.of(c)!.firstName}'
                    ' ${FamilyMember.around(c)?.accountId}',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Testfläche 800×600 ist quer: Die Pillenzeile erscheint erst nach dem
    // ersten Bild, wenn keine Kopfzeile sie übernimmt (PinnedKidChips).
    await t.pump();
    expect(find.text('Seite von Anna 1'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    await t.tap(find.text('Ben'));
    await t.pump();
    expect(find.text('Seite von Ben 2'), findsOneWidget);
    expect(t.takeException(), isNull);
    _disposeCheckers();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('Ein Konto: keine Auswahl', (t) async {
    final a = _snap(1, 'Anna', 'Schule A');
    await t.pumpWidget(
      MaterialApp(
        home: FamilyData(
          members: [FamilyMember(accountId: 1, snapshot: a, colorIndex: 0)],
          child: const FamilySwitch(child: Text('Seite')),
        ),
      ),
    );
    expect(find.text('Seite'), findsOneWidget);
    expect(find.text('Anna'), findsNothing);
    _disposeCheckers();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'Alle mit Lehrkraft als aktivem Konto: Plan der Kinder (16.12.26)',
    (t) async {
      final teacher = _snap(1, 'Lea', 'Schule A', type: AccountType.teacher);
      final kid = _snap(
        2,
        'Ben',
        'Schule B',
        supported: const {'stundenplan.php'},
        timetable: Feed(content: TimeTable()),
      );
      final members = [
        FamilyMember(accountId: 1, snapshot: teacher, colorIndex: 0),
        FamilyMember(accountId: 2, snapshot: kid, colorIndex: 1),
      ];
      // Der Builder bekommt weiter das aktive Konto (hier die Lehrkraft).
      Widget gate() => LiveGate(builder: (_, s) => Text('Plan ${s.firstName}'));
      Future<void> show(Widget body) => t.pumpWidget(
        MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: Scaffold(
            body: LiveData(
              snapshot: teacher,
              child: FamilyData(members: members, child: body),
            ),
          ),
        ),
      );
      // „Alle“: kein Rahmen eines Kontos – der Plan des Kindes reicht.
      await show(gate());
      expect(find.text('Plan Lea'), findsOneWidget);
      // Lehrkraft gewählt: der Hinweis.
      await show(members.first.scope(gate()));
      expect(find.textContaining('für Lehrkräfte'), findsOneWidget);
      // Nur die Lehrkraft auf dem Gerät: der Hinweis auch ohne Rahmen.
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: Scaffold(
            body: LiveData(snapshot: teacher, child: gate()),
          ),
        ),
      );
      expect(find.textContaining('für Lehrkräfte'), findsOneWidget);
      expect(t.takeException(), isNull);
      _disposeCheckers();
      await t.pump(const Duration(seconds: 1));
    },
  );

  test('Name: Vorname, sonst Schule', () {
    expect(kidLabel(_snap(1, 'Anna', 'Schule A')), 'Anna');
    expect(kidLabel(_snap(2, '', 'Schule B')), 'Schule B');
    _disposeCheckers();
  });

  testWidgets('geöffnete Seite wird nur einmal gebaut', (t) async {
    var builds = 0;
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    pushInTab<void>(ctx, (_) {
      builds++;
      return const Text('Seite');
    });
    await t.pumpAndSettle();
    // Neuaufbau der Route (z. B. Theme-/Daten-Wechsel) baut nicht neu.
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(builder: (c) => const SizedBox()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Seite'), findsOneWidget);
    expect(builds, 1);
  });

  testWidgets('im Rahmen geöffnete Seite sieht den neuen Stand', (t) async {
    // Ursache (Rückmeldung 20.10.26): Archiv blieb nach „Wieder offen“
    // beim Stand vom Öffnen.
    final a = _snap(1, 'Anna', 'Schule A');
    final b1 = _snap(2, 'Ben', 'Schule B');
    final b2 = _snap(2, 'Bernd', 'Schule B');
    late BuildContext ctx;
    Widget app(LiveSnapshot b) => MaterialApp(
      home: LiveData(
        snapshot: a,
        child: FamilyData(
          members: [
            FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
            FamilyMember(accountId: 2, snapshot: b, colorIndex: 1),
          ],
          // Wie in der App: Navigator des Reiters unter FamilyData
          // (preview_shell.dart, FamilyScope über _TabNavigator).
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (c) {
                ctx = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpWidget(app(b1));
    final member = FamilyData.of(ctx).last;
    Navigator.of(ctx).push(
      MaterialPageRoute<void>(
        builder: (_) => member.scope(
          Builder(builder: (c) => Text('Stand ${LiveData.of(c)!.firstName}')),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Stand Ben'), findsOneWidget);
    await t.pumpWidget(app(b2));
    await t.pumpAndSettle();
    expect(find.text('Stand Bernd'), findsOneWidget);
  });

  testWidgets('Kindwahl samt „Alle“ gilt für alle Bereiche', (t) async {
    // Ursache (Rückmeldung 20.10.26): „Alle“ merkte sich jeder Reiter
    // selbst; beim Wechsel sprang die Wahl.
    final a = _snap(1, 'Anna', 'Schule A');
    final b = _snap(2, 'Ben', 'Schule B');
    int? selected;
    var all = true;
    late StateSetter set;
    Widget area(String name) => FamilySwitch(
      all: (_, _) => Text('$name: alle'),
      child: Builder(
        builder: (c) => Text('$name: ${LiveData.of(c)!.firstName}'),
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: StatefulBuilder(
          builder: (c, s) {
            set = s;
            return Scaffold(
              body: LiveData(
                snapshot: a,
                child: FamilyData(
                  members: [
                    FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
                    FamilyMember(accountId: 2, snapshot: b, colorIndex: 1),
                  ],
                  selectedAccount: selected,
                  onSelect: (id) => set(() {
                    selected = id;
                    all = false;
                  }),
                  showAll: all,
                  onSelectAll: () => set(() => all = true),
                  // Zwei Bereiche nebeneinander wie zwei Reiter.
                  child: Row(
                    children: [
                      Expanded(child: area('Heute')),
                      Expanded(child: area('Unterricht')),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await t.pump(); // quer: Pillenzeile nach dem ersten Bild (s. oben)
    expect(find.text('Heute: alle'), findsOneWidget);
    expect(find.text('Unterricht: alle'), findsOneWidget);
    await t.tap(find.text('Ben').first);
    await t.pumpAndSettle();
    expect(find.text('Heute: Ben'), findsOneWidget);
    expect(find.text('Unterricht: Ben'), findsOneWidget);
    await t.tap(find.text('Alle').last);
    await t.pumpAndSettle();
    expect(find.text('Heute: alle'), findsOneWidget);
    expect(find.text('Unterricht: alle'), findsOneWidget);
  });

  testWidgets('Unterseite: Kind-Pillen, anderes Kind führt zurück', (t) async {
    // Entscheidung 21.10.26 („B“): Kinderwahl auch auf der Fachseite usw.
    final a = _snap(1, 'Anna', 'Schule A');
    final b = _snap(2, 'Ben', 'Schule B');
    int? selected;
    var all = false;
    late StateSetter set;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: StatefulBuilder(
          builder: (c, s) {
            set = s;
            return Scaffold(
              body: LiveData(
                snapshot: a,
                child: FamilyData(
                  members: [
                    FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
                    FamilyMember(accountId: 2, snapshot: b, colorIndex: 1),
                  ],
                  selectedAccount: selected,
                  onSelect: (id) => set(() {
                    selected = id;
                    all = false;
                  }),
                  showAll: all,
                  onSelectAll: () => set(() => all = true),
                  // Navigator des Reiters unter FamilyData wie in der App.
                  child: Navigator(
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => FamilySwitch(
                        all: (_, _) => const Text('Übersicht: alle'),
                        child: Builder(
                          builder: (c) => Column(
                            children: [
                              Text('Übersicht: ${LiveData.of(c)!.firstName}'),
                              TextButton(
                                onPressed: () => pushInTab<void>(
                                  c,
                                  (_) => Builder(
                                    builder: (p) => Text(
                                      'Fach von ${LiveData.of(p)!.firstName}',
                                    ),
                                  ),
                                  kidChips: true,
                                ),
                                child: const Text('Öffnen'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    expect(find.text('Übersicht: Anna'), findsOneWidget);
    await t.tap(find.text('Öffnen'));
    await t.pumpAndSettle();
    expect(find.text('Fach von Anna'), findsOneWidget);
    // Pillen auf der Unterseite, samt „Alle“ wie auf der Übersicht, und
    // Zurück in derselben Zeile (BackInChips).
    expect(find.text('Alle'), findsOneWidget);
    final back = t.getCenter(find.byTooltip('Zurück'));
    expect(back.dy, closeTo(t.getCenter(find.text('Alle')).dy, 1));
    await t.tap(find.text('Ben').last);
    await t.pumpAndSettle();
    expect(find.text('Fach von Anna'), findsNothing);
    expect(find.text('Übersicht: Ben'), findsOneWidget);
    await t.tap(find.text('Öffnen'));
    await t.pumpAndSettle();
    expect(find.text('Fach von Ben'), findsOneWidget);
    await t.tap(find.text('Alle').last);
    await t.pumpAndSettle();
    expect(find.text('Übersicht: alle'), findsOneWidget);
    _disposeCheckers();
  });

  testWidgets('Rahmen folgt dem Container: Konto wird aktiv, alter entsorgt', (
    t,
  ) async {
    // Ursache (Prüfung 27.10.26): Eine offene Unterseite von Konto B hielt
    // den Familien-Container vom Öffnen; nach dem Kontowechsel (B aktiv)
    // war er entsorgt – Absturz „disposed container“.
    final who = Provider<String>((ref) => 'ohne');
    final app = ProviderContainer(overrides: [who.overrideWithValue('App')]);
    final familyB = ProviderContainer(
      overrides: [who.overrideWithValue('Familie B')],
    );
    final a = _snap(1, 'Anna', 'Schule A');
    final b = _snap(2, 'Ben', 'Schule B');
    late BuildContext ctx;
    Widget tree(List<FamilyMember> members) => UncontrolledProviderScope(
      container: app,
      child: MaterialApp(
        home: LiveData(
          snapshot: a,
          child: FamilyData(
            members: members,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (c) {
                  ctx = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpWidget(
      tree([
        FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
        FamilyMember(
          accountId: 2,
          snapshot: b,
          colorIndex: 1,
          container: familyB,
        ),
      ]),
    );
    final member = FamilyData.of(ctx).last;
    Navigator.of(ctx).push(
      MaterialPageRoute<void>(
        builder: (_) => member.scope(
          Consumer(builder: (c, ref, _) => Text('Sitzung ${ref.watch(who)}')),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Sitzung Familie B'), findsOneWidget);
    // B ist jetzt aktiv (ohne eigenen Container), sein Familien-Container
    // entsorgt.
    await t.pumpWidget(
      tree([FamilyMember(accountId: 2, snapshot: b, colorIndex: 1)]),
    );
    familyB.dispose();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Sitzung App'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    app.dispose();
    _disposeCheckers();
  });

  test('sameLiveData: gleiche Daten trotz neuem Stand', () {
    final a = _snap(1, 'Anna', 'Schule A');
    LiveSnapshot copy(LiveSnapshot s, {Feed<TimeTable>? timetable}) =>
        LiveSnapshot(
          session: s.session,
          supported: s.supported,
          timetable: timetable ?? s.timetable,
          lessons: s.lessons,
          substitutions: s.substitutions,
          calendar: s.calendar,
          conversations: s.conversations,
          userChoice: s.userChoice,
          ownNames: s.ownNames,
          setUserChoice: (_) {},
          setOwnNames: (_) {},
          nameTeacher: (_, _) {},
          refresh: () async {},
          refreshMessages: () async {},
          setMensaUrl: (_, _) {},
        );
    expect(sameLiveData(a, copy(a)), isTrue);
    // ignore: prefer_const_constructors
    expect(sameLiveData(a, copy(a, timetable: Feed(loading: true))), isFalse);
    _disposeCheckers();
  });
}
