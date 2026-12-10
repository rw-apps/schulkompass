import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lanis/applets/lessons/student/upload_page.dart'
    show scanOptionsFor;
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/courses/upload_view.dart';
import 'package:lanis/fork/upload/scan_review_page.dart';

void main() {
  final now = DateTime(2026, 12, 10);

  test('PDF, wenn erlaubt oder keine Typen; sonst JPG; sonst nichts', () {
    var o = scanOptionsFor(
      const UploadInfo(allowedTypes: ['PDF', 'DOCX'], multipleFiles: true),
      picked: 1,
      name: 'Englisch',
      now: now,
    )!;
    expect(o.pdf, isTrue);
    expect(o.name, 'Englisch 10.12.');
    expect(o.maxFiles, 4);
    expect(o.pageLimit, 30);
    o = scanOptionsFor(
      const UploadInfo(allowedTypes: ['JPEG', 'PNG'], maxFileSize: '2 MB'),
      picked: 0,
      name: '',
      now: now,
    )!;
    expect(o.pdf, isFalse);
    expect(o.imageExtension, 'jpeg');
    expect(o.pageLimit, 1);
    expect(o.maxBytes, 2000000);
    expect(o.name, '10.12.');
    expect(
      scanOptionsFor(
        const UploadInfo(allowedTypes: ['DOCX']),
        picked: 0,
        name: 'x',
        now: now,
      ),
      isNull,
    );
    expect(
      scanOptionsFor(const UploadInfo(), picked: 1, name: 'x', now: now),
      isNull,
      reason: 'keine Datei mehr frei',
    );
  });

  testWidgets('Vorschau: drehen, löschen, Seite dazu, Übernehmen', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('scan_test'),
    );
    addTearDown(() => dir!.deleteSync(recursive: true));
    Future<String> page(String n, int w, int h) async {
      final f = File('${dir!.path}/$n.jpg');
      await f.writeAsBytes(img.encodeJpg(img.Image(width: w, height: h)));
      return f.path;
    }

    final a = (await t.runAsync(() => page('a', 30, 40)))!;
    final b = (await t.runAsync(() => page('b', 40, 30)))!;
    final c = (await t.runAsync(() => page('c', 30, 40)))!;
    List<ScanFile>? result;
    var more = 0;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async =>
                result = await Navigator.of(ctx).push<List<ScanFile>>(
                  MaterialPageRoute(
                    builder: (_) => ScanReviewPage(
                      initial: [a, b],
                      options: const ScanUploadOptions(
                        pdf: true,
                        imageExtension: 'jpg',
                        maxFiles: 1,
                        name: 'Englisch 10.12.',
                      ),
                      scanMore: (limit) async {
                        more++;
                        return [c];
                      },
                    ),
                  ),
                ),
            child: const Text('öffnen'),
          ),
        ),
      ),
    );
    await t.tap(find.text('öffnen'));
    await t.pumpAndSettle();
    expect(find.text('2 Seiten · PDF'), findsOneWidget);
    await t.tap(find.text('Seite dazu'));
    await t.pumpAndSettle();
    expect(more, 1);
    expect(find.text('3 Seiten · PDF'), findsOneWidget);
    await t.tap(find.byTooltip('Seite löschen').last);
    await t.pump();
    expect(find.text('2 Seiten · PDF'), findsOneWidget);
    await t.tap(find.byTooltip('Drehen').first);
    await t.pump();
    expect(
      t.widgetList<RotatedBox>(find.byType(RotatedBox)).first.quarterTurns,
      1,
    );
    // Dateien lesen und Bauen im Isolate brauchen echte Zeit.
    await t.runAsync(() async {
      await t.tap(find.text('Übernehmen'));
      for (var i = 0; i < 50 && result == null; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    });
    await t.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.single.name, 'Englisch 10.12.pdf');
    final pdf = String.fromCharCodes(result!.single.bytes);
    expect(pdf.startsWith('%PDF'), isTrue);
    expect(Uint8List.fromList(result!.single.bytes).length, greaterThan(100));
  });
}
