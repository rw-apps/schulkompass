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
  test('Je Seite hoch oder quer nach dem Bild, eigene Drehung zählt', () async {
    final r = await buildScanPdf([
      (bytes: photo(300, 400), turns: 0),
      (bytes: photo(400, 300), turns: 0),
      (bytes: photo(400, 300), turns: 1),
    ], compress: false);
    expect(r.fits, isTrue);
    final boxes = mediaBoxes(r.bytes);
    expect(boxes, hasLength(3));
    expect(boxes[0].$1 < boxes[0].$2, isTrue, reason: 'hoch');
    expect(boxes[1].$1 > boxes[1].$2, isTrue, reason: 'quer');
    expect(boxes[2].$1 < boxes[2].$2, isTrue, reason: 'gedreht → hoch');
  });

  test('Wird kleiner, bis die Grenze passt; sonst fits = false', () async {
    final pages = [
      for (var i = 0; i < 3; i++) (bytes: photo(900, 1200, seed: i), turns: 0),
    ];
    final big = await buildScanPdf(pages);
    final limit = big.bytes.length ~/ 3;
    final small = await buildScanPdf(pages, maxBytes: limit);
    expect(small.fits, isTrue);
    expect(small.bytes.length, lessThanOrEqualTo(limit));
    final none = await buildScanPdf(pages, maxBytes: 1000);
    expect(none.fits, isFalse);
  });

  test('Einzelbilder: gedreht, verkleinert, unlesbare fallen weg', () async {
    final out = await buildScanImages([
      (bytes: photo(2400, 1600), turns: 1),
      (bytes: Uint8List.fromList([1, 2, 3]), turns: 0),
    ]);
    expect(out, hasLength(1));
    final im = img.decodeJpg(out!.single)!;
    expect(im.height, 2000, reason: 'lange Seite auf Stufe 1');
    expect(im.width, 1333);
    expect(im.width < im.height, isTrue);
    expect(
      await buildScanImages([
        (bytes: photo(3000, 2000), turns: 0),
      ], maxBytes: 10),
      isNull,
    );
  });

  test('Drehen läuft im Kreis', () {
    var p = const ScanPage('/x.jpg');
    for (var i = 0; i < 4; i++) {
      p = p.rotated();
    }
    expect(p.turns, 0);
  });
}
