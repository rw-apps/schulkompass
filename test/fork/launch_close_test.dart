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

  testWidgets('Eingabe bleibt stehen, Rückfrage darüber schließt', (t) async {
    final nav = await start(t);
    push(nav, const Text('Caterer'));
    push(nav, const _Input(keep: true));
    await t.pumpAndSettle();
    showDialog<void>(
      context: nav.context,
      builder: (_) => const AlertDialog(content: Text('Verwerfen?')),
    );
    await t.pumpAndSettle();
    expect(closeForLaunch(home), isFalse);
    await t.pumpAndSettle();
    expect(find.text('Verwerfen?'), findsNothing);
    expect(find.text('Eingabe'), findsOneWidget);
    // Darunter bleibt alles, wie es war.
    nav.pop();
    await t.pumpAndSettle();
    expect(find.text('Caterer'), findsOneWidget);
  });
}
