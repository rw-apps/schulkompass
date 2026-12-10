import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'scan_review_page.dart';

export 'scan_review_page.dart' show ScanUploadOptions, ScanFile;

/// „Fotografieren“ in der Abgabe (Wunsch 10.12.26): Seiten mit dem
/// Dokumentenscanner des Geräts aufnehmen (Android: ML Kit aus den
/// Google-Diensten, iOS: VisionKit), prüfen ([ScanReviewPage]) und als
/// ein PDF – oder, wenn die Abgabe kein PDF nimmt, als Einzelbilder –
/// zurückgeben.
///
/// Ursache: Mehrseitige Abgaben gingen nur als einzelne Fotos (je Foto
/// eine Datei, höchstens 5, oft nur 1 erlaubt), schief und mit Rand. Der
/// Scanner erkennt Kanten, schneidet zu und entzerrt; das PDF legt jede
/// Seite hoch oder quer.
/// Grenzen: Auf Android lädt der Scanner beim ersten Mal ein Modul der
/// Google-Dienste (ohne Google-Dienste: einfacher Ersatz des Plugins). Die
/// Bilder bleiben auf dem Gerät; die App schickt nichts an eigene Server.
///
/// [copy] legt eine Scan-Datei in den Abgabe-Ordner der App
/// (file_picker.dart, damit clearPickedUploadFiles sie aufräumt) und gibt
/// den neuen Pfad zurück.
Future<List<ScanFile>> scanForUpload(
  BuildContext context,
  ScanUploadOptions options, {
  required Future<String> Function(String path, int index) copy,
}) async {
  var seq = 0;
  Future<List<String>?> scan(int limit) async {
    if (limit <= 0) return null;
    final t = context.t;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final r = await CunningDocumentScanner.scanDocuments(
        noOfPages: limit,
        scannerSource: ScannerSource.camera,
        output: ScanOutput.images,
      );
      if (r == null || r.images.isEmpty) return null;
      final out = <String>[];
      for (final p in r.images) {
        out.add(await copy(p, seq++));
      }
      try {
        await CunningDocumentScanner.cleanCache();
      } catch (_) {}
      return out;
    } on CunningDocumentScannerException catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            e.code == 'permission_denied' ? t.scanNoCamera : t.scanFailed,
          ),
        ),
      );
      return null;
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(t.scanFailed)));
      return null;
    }
  }

  final first = await scan(options.pageLimit);
  if (first == null || !context.mounted) return const [];
  final files = await Navigator.of(context, rootNavigator: true)
      .push<List<ScanFile>>(
        MaterialPageRoute(
          builder: (_) =>
              ScanReviewPage(initial: first, options: options, scanMore: scan),
        ),
      );
  return files ?? const [];
}
