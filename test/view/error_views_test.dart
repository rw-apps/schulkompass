import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/view/startup_error_view.dart';

import '../helpers/test_app.dart';

void main() {
  tearDown(LanisClient.reset);

  testWidgets('StartupErrorView renders critical title and copy button', (
    tester,
  ) async {
    // Notfalltexte folgen der Gerätesprache (fork/l10n/emergency_text.dart).
    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pumpTestApp(
      tester,
      child: StartupErrorView(
        errorDetails: FlutterErrorDetails(
          exception: Exception('startup failed'),
          stack: StackTrace.current,
        ),
      ),
    );

    expect(find.text('Kritischer Fehler'), findsOneWidget);
    expect(find.text('Fehlerbericht kopieren'), findsOneWidget);
    expect(find.textContaining('startup failed'), findsOneWidget);
  });

  testWidgets('StartupErrorView auf Türkisch', (tester) async {
    tester.platformDispatcher.localesTestValue = const [
      Locale('fr', 'FR'),
      Locale('tr', 'TR'),
    ];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: StartupErrorView(
          errorDetails: FlutterErrorDetails(exception: Exception('boom')),
        ),
      ),
    );
    expect(find.text('Kritik hata'), findsOneWidget);
    expect(find.text('Hata raporunu kopyala'), findsOneWidget);
  });
}
