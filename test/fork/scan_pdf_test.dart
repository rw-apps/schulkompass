import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lanis/fork/upload/scan_pdf.dart';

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

/// Seitengrößen (Breite, Höhe in pt) aus dem PDF-Text.
List<(double, double)> mediaBoxes(Uint8List pdf) {
  final s = String.fromCharCodes(pdf);
  return [
    for (final m in RegExp(
      r'/MediaBox ?\[0 0 ([\d.]+) ([\d.]+)\]',
    ).allMatches(s))
      (double.parse(m[1]!), double.parse(m[2]!)),
  ];
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('scan_pdf'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String name, List<int> bytes) {
    final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    return f.path;
  }

  test('Seite: eigene Drehung, verkleinert auf die Stufe', () async {
    final p = file('a.jpg', photo(2400, 1600));
    final r = (await encodeScanPage(p, 1, 2000, 80))!;
    expect((r.width, r.height), (1333, 2000));
    final im = img.decodeJpg(r.bytes)!;
    expect((im.width, im.height), (1333, 2000));
    final same = (await encodeScanPage(p, 4, 3000, 80))!;
    expect((same.width, same.height), (2400, 1600), reason: '4 = 0');
  });

  test(
    'Seite: Aufnahmeort und Kamera fliegen raus, auch aus dem PDF',
    () async {
      final im = img.Image(width: 300, height: 200);
      im.exif.imageIfd['Model'] = img.IfdValueAscii('TestCam');
      im.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(50, 1);
      im.exif.gpsIfd['GPSLatitudeRef'] = img.IfdValueAscii('N');
      final r = (await encodeScanPage(
        file('gps.jpg', img.encodeJpg(im)),
        0,
        2000,
        80,
      ))!;
      final back = img.decodeJpg(r.bytes)!;
      expect(back.exif.gpsIfd.isEmpty, isTrue);
      expect(back.exif.imageIfd['Model'], isNull);
      final pdf = String.fromCharCodes(
        await assembleScanPdf([r], compress: false),
      );
      expect(pdf.contains('TestCam'), isFalse);
      expect(pdf.contains('Exif'), isFalse);
    },
  );

  test('Dünne Striche überleben das Verkleinern (average)', () async {
    // 2 px breite schwarze Linien alle 7 px; nearest träfe manche nicht.
    final im = img.Image(width: 2100, height: 100);
    img.fill(im, color: img.ColorRgb8(255, 255, 255));
    for (var x = 0; x < 2100; x += 7) {
      img.fillRect(
        im,
        x1: x,
        y1: 0,
        x2: x + 1,
        y2: 99,
        color: img.ColorRgb8(0, 0, 0),
      );
    }
    final r = (await encodeScanPage(
      file('linien.png', img.encodePng(im)),
      0,
      700,
      95,
    ))!;
    final back = img.decodeJpg(r.bytes)!;
    // Jede der 300 Linien bleibt als dunklerer Streifen zählbar.
    var lines = 0;
    var inLine = false;
    for (var x = 0; x < back.width; x++) {
      final dark = back.getPixel(x, back.height ~/ 2).r < 200;
      if (dark && !inLine) lines++;
      inLine = dark;
    }
    expect(lines, 300);
  });

  // Bei JPEG dreht schon der Decoder (image) – geprüft wird, dass nicht
  // doppelt gedreht wird.
  test('Seite: EXIF-Drehung wird genau einmal übernommen', () async {
    final im = img.Image(width: 40, height: 30)..exif.imageIfd.orientation = 6;
    final r = (await encodeScanPage(
      file('e.jpg', img.encodeJpg(im)),
      0,
      2000,
      80,
    ))!;
    expect((r.width, r.height), (30, 40));
  });

  test('Seite: unlesbar oder fehlend → null', () async {
    expect(await encodeScanPage(file('x.jpg', [1, 2, 3]), 0, 2000, 80), isNull);
    expect(await encodeScanPage('${dir.path}/fehlt.jpg', 0, 2000, 80), isNull);
  });

  test('PDF: je Seite hoch oder quer nach dem Bild', () async {
    final pages = [
      (await encodeScanPage(file('h.jpg', photo(300, 400)), 0, 2000, 80))!,
      (await encodeScanPage(file('q.jpg', photo(400, 300)), 0, 2000, 80))!,
      (await encodeScanPage(file('d.jpg', photo(400, 300)), 1, 2000, 80))!,
    ];
    final pdf = await assembleScanPdf(pages, compress: false);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final boxes = mediaBoxes(pdf);
    expect(boxes, hasLength(3));
    expect(boxes[0].$1 < boxes[0].$2, isTrue, reason: 'hoch');
    expect(boxes[1].$1 > boxes[1].$2, isTrue, reason: 'quer');
    expect(boxes[2].$1 < boxes[2].$2, isTrue, reason: 'gedreht → hoch');
  });

  test('Stufe schätzen: passt → 0, zu groß → kleinere, nie dahinter', () {
    expect(pickLevel(1000, 2000), 0);
    expect(pickLevel(1000, 800), greaterThan(0));
    expect(pickLevel(1000, 1), scanLevels.length - 1);
    for (var i = 1; i < scanLevels.length; i++) {
      expect(levelShare(i), lessThan(levelShare(i - 1)));
    }
  });

  test('Drehen läuft im Kreis', () {
    var p = const ScanPage('/x.jpg');
    for (var i = 0; i < 4; i++) {
      p = p.rotated();
    }
    expect(p.turns, 0);
  });
}
