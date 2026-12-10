import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/ui/nav.dart';

class _Input extends StatefulWidget {
  const _Input({required this.keep});
  final bool keep;
  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> with KeepOnLaunch {
  @override
  bool get keepOnLaunch => widget.keep;
  @override
  Widget build(BuildContext context) => Text(widget.keep ? 'Eingabe' : 'leer');
}

void main() {
  late BuildContext home;
  Future<NavigatorState> start(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        navigatorObservers: [launchRoutes],
        home: Builder(
          builder: (c) {
            home = c;
            return const Text('App');
          },
        ),
      ),
    );
    return Navigator.of(home, rootNavigator: true);
  }

  void push(NavigatorState nav, Widget w) =>
      nav.push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: w)));

  // Prüfung 06.12.26: Die Seite des Caterers blieb über dem Sprungziel.
  testWidgets('schließt Seiten über der App, auch mit eigenem Zurück', (
    t,
  ) async {
    final nav = await start(t);
    push(nav, const Text('Caterer'));
    push(nav, const PopScope(canPop: false, child: Text('Moodle')));
    push(nav, const _Input(keep: false));
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isTrue);
    await t.pumpAndSettle();
    expect(find.text('App'), findsOneWidget);
    expect(find.text('Caterer'), findsNothing);
    expect(find.text('Moodle'), findsNothing);
  });

  testWidgets('Eingabe darunter: nichts schließen, auch keine Rückfrage', (
    t,
  ) async {
    final nav = await start(t);
    push(nav, const Text('Caterer'));
    push(nav, const _Input(keep: true));
    await t.pumpAndSettle();
    showDialog<void>(
      context: nav.context,
      builder: (_) => const AlertDialog(content: Text('Gesendet')),
    );
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isFalse);
    await t.pumpAndSettle();
    // Ergebnis-Dialog bleibt lesbar (Nachprüfung 06.12.26).
    expect(find.text('Gesendet'), findsOneWidget);
  });

  testWidgets('nicht wegtippbarer Dialog (Herunterladen) bleibt', (t) async {
    final nav = await start(t);
    push(nav, const Text('Kurs'));
    await t.pumpAndSettle();
    showDialog<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(content: Text('Lädt …')),
    );
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isFalse);
    await t.pumpAndSettle();
    expect(find.text('Lädt …'), findsOneWidget);
  });

  // Nachprüfung 9562: Seiten im Navigator eines Reiters (pushInTab), etwa
  // eine Unterhaltung mit Entwurf, schloss das Sprungziel ungeprüft.
  testWidgets('Eingabe in einem Reiter-Navigator: nicht springen', (t) async {
    final tabKey = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorObservers: [launchRoutes],
        home: Builder(
          builder: (c) {
            home = c;
            return Navigator(
              key: tabKey,
              onGenerateRoute: (_) =>
                  MaterialPageRoute<void>(builder: (_) => const Text('Reiter')),
            );
          },
        ),
      ),
    );
    tabKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: _Input(keep: true)),
      ),
    );
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isFalse);
    tabKey.currentState!.pop();
    await t.pumpAndSettle();
    tabKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: _Input(keep: false)),
      ),
    );
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isTrue);
  });
}
