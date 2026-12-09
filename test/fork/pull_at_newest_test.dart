import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/utils/pull_at_newest.dart';

void main() {
  Future<int Function()> pump(WidgetTester t) async {
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PullAtNewest(
            onRefresh: () async => calls++,
            child: ListView.builder(
              reverse: true,
              physics: const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
              itemCount: 100,
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text('m$i')),
            ),
          ),
        ),
      ),
    );
    return () => calls;
  }

  testWidgets('Unten an der neuesten Nachricht nach oben ziehen lädt neu', (
    t,
  ) async {
    final calls = await pump(t);
    await t.drag(find.text('m1'), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(calls(), 1);
  });

  testWidgets('In der Mitte und nach unten ziehen lädt nicht', (t) async {
    final calls = await pump(t);
    // Erst weg vom Ende, dann zurück – kein Weiterziehen an der Kante.
    await t.drag(find.text('m1'), const Offset(0, 600));
    await t.pumpAndSettle();
    await t.drag(find.text('m12'), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(calls(), 0);
  });
}
