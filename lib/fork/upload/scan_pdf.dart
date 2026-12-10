import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Aufgenommene Seite: Bild-Datei und eigene Drehung in Vierteln (0–3, im
/// Uhrzeigersinn wie RotatedBox) aus der Vorschau (scan_review_page.dart).
class ScanPage {
  const ScanPage(this.path, {this.turns = 0});

  final String path;
  final int turns;

  ScanPage rotated() => ScanPage(path, turns: (turns + 1) % 4);
}

/// Stufen für Größe und Qualität: erst gut lesbar, dann kleiner, bis die
/// Grenze der Abgabe passt (lange Seite in Pixeln, JPEG-Qualität, ungefähre
/// Dateigröße gegenüber gleicher Fläche bei Qualität 80 – für pickLevel).
///
/// Ursache: Abgaben haben oft eine Grenze (z. B. „5 MB“, upload_dates.dart
/// parseMaxFileSizeBytes); ein Foto in voller Kameraauflösung liegt bei
/// mehreren MB je Seite. Auf A4 (11,7 Zoll lang) sind 2000 px rund 170 dpi,
/// 1600 px rund 137 dpi. Grenze (Nachprüfung 10.12.26): Die kleinste Stufe
/// (800 px, rund 68 dpi) ist für Handschrift kaum noch lesbar – lieber
/// weniger Seiten je Abgabe.
const scanLevels = [
  (2000, 80, 1.0),
  (1600, 72, 0.85),
  (1300, 62, 0.7),
  (1000, 55, 0.6),
  (800, 50, 0.55),
];

/// Ungefährer Anteil der Dateigröße einer Stufe an Stufe 1 (Pixelfläche
/// mal Qualitätsfaktor) – zum Überspringen von Stufen statt alle zu bauen.
double levelShare(int level) {
  final (side, _, factor) = scanLevels[level];
  final (side0, _, factor0) = scanLevels.first;
  return math.pow(side / side0, 2) * factor / factor0;
}

/// Erste Stufe, die nach Schätzung unter [maxBytes] bleibt, wenn Stufe 1
/// [firstSize] Byte groß war (mit 10 % Reserve); sonst die letzte.
int pickLevel(int firstSize, num maxBytes) {
  for (var i = 0; i < scanLevels.length; i++) {
    if (firstSize * levelShare(i) <= maxBytes * 0.9) return i;
  }
  return scanLevels.length - 1;
}

/// Eine fertige Seite: JPEG und seine Maße (für hoch/quer).
typedef ScanJpeg = ({Uint8List bytes, int width, int height});

/// Eine Seite aus der Datei [path] lesen, EXIF-Drehung übernehmen, eigene
/// Drehung [turns], auf [side] Pixel verkleinern, als JPEG kodieren.
/// null = Bild nicht lesbar.
///
/// Ursache für „je Seite“ (Nachprüfung 10.12.26): Alle Seiten gleichzeitig
/// dekodiert brauchten bei 30 Fotos über 700 MB; jetzt liegt immer nur
/// eine Seite als Bild im Speicher, die übrigen als JPEG. Läuft rein in
/// Dart, ohne Flutter – für Isolate.run und Tests.
Future<ScanJpeg?> encodeScanPage(
  String path,
  int turns,
  int side,
  int quality,
) async {
  final Uint8List bytes;
  try {
    bytes = await File(path).readAsBytes();
  } catch (_) {
    return null;
  }
  img.Image? im;
  try {
    im = img.decodeImage(bytes);
  } catch (_) {
    // Kaputte Datei: Manche Decoder werfen statt null (psd_image.dart).
    return null;
  }
  if (im == null) return null;
  // EXIF-Drehung: Der JPEG-Decoder (image 4.10, _jpeg_quantize_io.dart)
  // dreht schon selbst und löscht das Feld; das hier greift nur bei anderen
  // Formaten, falls die Kamera-App etwa PNG liefert. Android lässt die
  // Pixel ungedreht (image_picker übernimmt nur das Feld).
  final o = im.exif.imageIfd.orientation;
  if (o != null && o != 1) im = img.bakeOrientation(im);
  // EXIF ganz weg (Nachprüfung 10.12.26): image_picker kopiert beim
  // Verkleinern alle EXIF-Felder mit, auch GPS (ExifDataCopier), und
  // encodeJpg schriebe sie wieder hinein – die Lehrkraft bekäme den
  // Aufnahmeort, wenn die Kamera-App ihn speichert.
  im.exif = img.ExifData();
  if (turns % 4 != 0) im = img.copyRotate(im, angle: 90 * (turns % 4));
  final long = math.max(im.width, im.height);
  if (long > side) {
    // average statt nearest (Vorgabe von copyResize): nearest ließ beim
    // Verkleinern 2400 → 800 px ein Drittel dünner Striche verschwinden
    // (Nachprüfung 10.12.26, Messung mit 343 Linien zu 2 px).
    im = im.width >= im.height
        ? img.copyResize(
            im,
            width: side,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            im,
            height: side,
            interpolation: img.Interpolation.average,
          );
  }
  return (
    bytes: img.encodeJpg(im, quality: quality),
    width: im.width,
    height: im.height,
  );
}

/// PDF aus fertigen Seiten, je Seite A4 hoch oder quer nach dem Bild
/// (Wunsch 10.12.26: „automatische Ausrichtung auf das jeweils korrekte
/// Format“). Die JPEGs werden unverändert eingebettet.
/// Grenze: Die Ausrichtung folgt dem Bild – ein quer fotografiertes
/// Hochformat-Blatt liegt quer, bis man es in der Vorschau dreht.
Future<Uint8List> assembleScanPdf(
  List<ScanJpeg> pages, {
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress);
  for (final p in pages) {
    doc.addPage(
      pw.Page(
        pageFormat: p.width > p.height
            ? PdfPageFormat.a4.landscape
            : PdfPageFormat.a4.portrait,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Center(
          child: pw.Image(pw.MemoryImage(p.bytes), fit: pw.BoxFit.contain),
        ),
      ),
    );
  }
  return doc.save();
}
