import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lanis/applets/lessons/student/upload_page.dart'
    show scanOptionsFor, uploadTypeAllowed;
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/courses/upload_view.dart';
import 'package:lanis/fork/upload/scan_pdf.dart';
import 'package:lanis/fork/upload/scan_review_page.dart';

/// Erfundenes Testbild mit Rauschen (komprimiert schlecht wie ein Foto).
Uint8List photo(int w, int h, {int seed = 1}) {
  final im = img.Image(width: w, height: h);
  var x = seed;
  for (final p in im) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    p
      ..r = x & 255
      ..g = (x >> 8) & 255
      ..b = (x >> 16) & 255;
  }
  return img.encodeJpg(im, quality: 95);
}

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
    o = scanOptionsFor(
      const UploadInfo(multipleFiles: true),
      picked: 0,
      name: 'Mathe',
      now: now,
      taken: {'Mathe 10.12.pdf'},
    )!;
    expect(o.pdf, isTrue, reason: 'keine Typen genannt');
    expect(o.taken, {'Mathe 10.12.pdf'});
  });

  test('Leere Typliste erlaubt alles, sonst ohne Groß/klein', () {
    expect(uploadTypeAllowed(const [], 'pdf'), isTrue);
    expect(uploadTypeAllowed(const ['PDF'], 'pdf'), isTrue);
    expect(uploadTypeAllowed(const ['jpg'], 'JPG'), isTrue);
    expect(uploadTypeAllowed(const ['PDF'], 'jpg'), isFalse);
  });

  test('Name: Pfadzeichen, Punkt am Ende, leer, Länge, doppelt', () {
    expect(scanBaseName('Englisch 10.12.', 'x'), 'Englisch 10.12');
    expect(scanBaseName('Deutsch/Ethik 1.2.', 'x'), 'Deutsch-Ethik 1.2');
    expect(scanBaseName('  ', 'Mathe 3.4.'), 'Mathe 3.4');
    expect(scanBaseName('', ''), 'Abgabe');
    expect(scanBaseName('a' * 80, 'x').length, 60);
    expect(uniqueScanName('A', 'pdf', {}), 'A.pdf');
    expect(uniqueScanName('A', 'pdf', {'A.pdf', 'A (2).pdf'}), 'A (3).pdf');
  });

  group('Bauen', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('scan_build'));
    tearDown(() => dir.deleteSync(recursive: true));
    ScanPage page(String n, List<int> bytes) {
      final f = File('${dir.path}/$n')..writeAsBytesSync(bytes);
      return ScanPage(f.path);
    }

    const pdf = ScanUploadOptions(
      pdf: true,
      imageExtension: 'jpg',
      maxFiles: 1,
      name: 'A',
    );
    const jpgs = ScanUploadOptions(
      pdf: false,
      imageExtension: 'jpeg',
      maxFiles: 5,
      name: 'A',
      taken: {'A 1.jpeg'},
    );

    test('PDF: wird kleiner, bis die Grenze passt; sonst tooBig', () async {
      final pages = [
        for (var i = 0; i < 3; i++) page('$i.jpg', photo(900, 1200, seed: i)),
      ];
      final steps = <(int, int)>[];
      final big = await buildScanFiles(
        pages,
        pdf,
        'A',
        progress: (d, n) => steps.add((d, n)),
      );
      expect(big.single.name, 'A.pdf');
      expect(steps.first, (0, 3));
      expect(steps.last, (3, 3));
      final limit = big.single.bytes.length ~/ 3;
      final small = await buildScanFiles(pages, pdf.copyWithMax(limit), 'A');
      expect(small.single.bytes.length, lessThanOrEqualTo(limit));
      await expectLater(
        buildScanFiles(pages, pdf.copyWithMax(1000), 'A'),
        throwsA(
          isA<ScanBuildException>().having(
            (e) => e.error,
            'error',
            ScanBuildError.tooBig,
          ),
        ),
      );
    });

    test('Einzelbilder: Namen je Seite, belegte übersprungen', () async {
      final out = await buildScanFiles(
        [page('a.jpg', photo(60, 80)), page('b.jpg', photo(80, 60))],
        jpgs,
        'A',
      );
      expect(out.map((f) => f.name), ['A 1 (2).jpeg', 'A 2.jpeg']);
      await expectLater(
        buildScanFiles(
          [page('c.jpg', photo(900, 1200))],
          jpgs.copyWithMax(10),
          'A',
        ),
        throwsA(
          isA<ScanBuildException>().having(
            (e) => e.error,
            'error',
            ScanBuildError.imageTooBig,
          ),
        ),
      );
    });

    test('Unlesbare Seite bricht ab statt still zu fehlen', () async {
      await expectLater(
        buildScanFiles(
          [
            page('a.jpg', photo(60, 80)),
            page('kaputt.jpg', [1, 2, 3]),
          ],
          pdf,
          'A',
        ),
        throwsA(
          isA<ScanBuildException>().having(
            (e) => e.error,
            'error',
            ScanBuildError.unreadable,
          ),
        ),
      );
    });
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
                      addPage: () async {
                        more++;
                        return c;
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
      for (var i = 0; i < 150 && result == null; i++) {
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
  testWidgets('Zurück fragt ab 2 Seiten nach', (t) async {
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('scan_leave'),
    );
    addTearDown(() => dir!.deleteSync(recursive: true));
    final paths = (await t.runAsync(() async {
      final out = <String>[];
      for (final n in ['a', 'b']) {
        final f = File('${dir!.path}/$n.jpg');
        await f.writeAsBytes(img.encodeJpg(img.Image(width: 30, height: 40)));
        out.add(f.path);
      }
      return out;
    }))!;
    var closed = false;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              await Navigator.of(ctx).push<List<ScanFile>>(
                MaterialPageRoute(
                  builder: (_) => ScanReviewPage(
                    initial: paths,
                    options: const ScanUploadOptions(
                      pdf: true,
                      imageExtension: 'jpg',
                      maxFiles: 1,
                      name: 'A',
                    ),
                    addPage: () async => null,
                  ),
                ),
              );
              closed = true;
            },
            child: const Text('öffnen'),
          ),
        ),
      ),
    );
    await t.tap(find.text('öffnen'));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Seiten verwerfen?'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await t.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.text('2 Seiten · PDF'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Verwerfen'));
    await t.pumpAndSettle();
    expect(closed, isTrue);
  });
}

extension on ScanUploadOptions {
  ScanUploadOptions copyWithMax(num max) => ScanUploadOptions(
    pdf: pdf,
    imageExtension: imageExtension,
    maxFiles: maxFiles,
    name: name,
    maxBytes: max,
    taken: taken,
  );
}
