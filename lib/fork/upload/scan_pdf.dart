import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Gescannte Seite: Bild-Datei und eigene Drehung in Vierteln (0–3, im
/// Uhrzeigersinn) aus der Vorschau (scan_review_page.dart).
class ScanPage {
  const ScanPage(this.path, {this.turns = 0});

  final String path;
  final int turns;

  ScanPage rotated() => ScanPage(path, turns: (turns + 1) % 4);
}

/// Stufen für Größe und Qualität: erst gut lesbar, dann kleiner, bis die
/// Grenze der Abgabe passt (lange Seite in Pixeln, JPEG-Qualität).
/// Ursache: Abgaben haben oft eine Grenze (z. B. „5 MB“, upload_dates.dart
/// parseMaxFileSizeBytes); ein Scan in voller Kameraauflösung liegt bei
/// mehreren MB je Seite. 1600 px Länge sind auf A4 rund 190 dpi – Schrift
/// bleibt gut lesbar.
const scanLevels = [(2000, 80), (1600, 72), (1300, 62), (1000, 55), (800, 50)];

/// Eine Seite fertig machen: EXIF-Drehung übernehmen, eigene Drehung,
/// verkleinern. null = Bild nicht lesbar.
img.Image? preparePage(Uint8List bytes, int turns, int longSide) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    // Kaputte Datei: Manche Decoder werfen statt null (psd_image.dart).
    return null;
  }
  if (decoded == null) return null;
  var im = img.bakeOrientation(decoded);
  if (turns % 4 != 0) im = img.copyRotate(im, angle: 90 * (turns % 4));
  final long = im.width > im.height ? im.width : im.height;
  if (long > longSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: longSide)
        : img.copyResize(im, height: longSide);
  }
  return im;
}

/// Ergebnis von [buildScanPdf]: Datei-Inhalt und ob die Grenze passt.
typedef ScanPdf = ({Uint8List bytes, bool fits});

/// PDF aus den Seiten, je Seite A4 hoch oder quer nach dem Bild (Wunsch
/// 10.12.26: „automatische Ausrichtung auf das jeweils korrekte Format“).
/// Versucht die [scanLevels] der Reihe nach, bis [maxBytes] passt; sonst
/// die kleinste Stufe mit fits = false. Grenze: Die Ausrichtung folgt dem
/// Bild – ein quer fotografiertes Hochformat-Blatt liegt quer, bis man es
/// in der Vorschau dreht (der Scanner des Geräts richtet meist selbst aus).
///
/// Läuft rein in Dart, ohne Flutter – für Isolate.run und Tests.
Future<ScanPdf> buildScanPdf(
  List<({Uint8List bytes, int turns})> pages, {
  num? maxBytes,
  bool compress = true,
}) async {
  // Jede Seite nur einmal voll dekodieren und drehen (teuer bei
  // Kamerabildern), die weiteren Stufen verkleinern von dort.
  final base = [
    for (final p in pages) ?preparePage(p.bytes, p.turns, scanLevels.first.$1),
  ];
  Uint8List? last;
  for (final (side, quality) in scanLevels) {
    final doc = pw.Document(compress: compress);
    for (final b in base) {
      final im = _fit(b, side);
      final jpg = img.encodeJpg(im, quality: quality);
      final landscape = im.width > im.height;
      doc.addPage(
        pw.Page(
          pageFormat: landscape
              ? PdfPageFormat.a4.landscape
              : PdfPageFormat.a4.portrait,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(
            child: pw.Image(pw.MemoryImage(jpg), fit: pw.BoxFit.contain),
          ),
        ),
      );
    }
    last = await doc.save();
    if (maxBytes == null || last.length <= maxBytes) {
      return (bytes: last, fits: true);
    }
  }
  return (bytes: last!, fits: false);
}

img.Image _fit(img.Image im, int longSide) {
  final long = im.width > im.height ? im.width : im.height;
  if (long <= longSide) return im;
  return im.width >= im.height
      ? img.copyResize(im, width: longSide)
      : img.copyResize(im, height: longSide);
}

/// Einzelbilder statt PDF (Abgabe erlaubt kein PDF): je Seite ein JPEG in
/// der ersten Stufe, die mit allen Bildern einzeln unter [maxBytes] bleibt.
Future<List<Uint8List>?> buildScanImages(
  List<({Uint8List bytes, int turns})> pages, {
  num? maxBytes,
}) async {
  final base = [
    for (final p in pages) ?preparePage(p.bytes, p.turns, scanLevels.first.$1),
  ];
  List<Uint8List> out = const [];
  for (final (side, quality) in scanLevels) {
    out = [
      for (final b in base) img.encodeJpg(_fit(b, side), quality: quality),
    ];
    if (maxBytes == null || out.every((b) => b.length <= maxBytes)) {
      return out;
    }
  }
  return null;
}
