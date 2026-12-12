import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/generated/l10n.dart';
import 'package:lanis/utils/file_operations.dart';

/// „Speichern“ meldet sich zurück (Prüfbefund 12.12.26): Die Plattform
/// antwortet "ok" | "cancel" | "error" (MainActivity.kt pendingSave); bei
/// "error" sieht der Nutzer einen Fehler, der callback läuft nur bei Erfolg
/// oder Abbruch.
void main() {
  const channel = MethodChannel('io.github.lanis-mobile/storage');

  Future<(bool, BuildContext)> pump(WidgetTester t, String answer) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => answer,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    return (false, ctx);
  }

  testWidgets('Fehler beim Speichern zeigt einen Fehler', (t) async {
    final (_, ctx) = await pump(t, 'error');
    final f = File('${Directory.systemTemp.path}/sk_save_test.txt')
      ..writeAsStringSync('x');
    addTearDown(() => f.existsSync() ? f.deleteSync() : null);
    var called = false;
    saveFile(
      ctx,
      DownloadableFile.local(name: 'a.txt', filePath: f.path),
      () => called = true,
    );
    await t.pumpAndSettle();
    expect(called, isFalse);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('Erfolg ruft callback, kein Dialog', (t) async {
    final (_, ctx) = await pump(t, 'ok');
    final f = File('${Directory.systemTemp.path}/sk_save_test2.txt')
      ..writeAsStringSync('x');
    addTearDown(() => f.existsSync() ? f.deleteSync() : null);
    var called = false;
    saveFile(
      ctx,
      DownloadableFile.local(name: 'a.txt', filePath: f.path),
      () => called = true,
    );
    await t.pumpAndSettle();
    expect(called, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
