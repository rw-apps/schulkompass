import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;

import '../../utils/logger.dart';
import '../l10n/l10n.dart';
import 'scan_pdf.dart' show scanLevels;
import 'scan_review_page.dart';

export 'scan_review_page.dart' show ScanUploadOptions, ScanFile;

/// „Fotografieren“ in der Abgabe (Wunsch 10.12.26): Seite für Seite mit der
/// Kamera des Geräts aufnehmen, prüfen ([ScanReviewPage]) und als ein PDF
/// – oder, wenn die Abgabe kein PDF nimmt, als Einzelbilder – zurückgeben.
///
/// Ursache: Mehrseitige Abgaben gingen nur als einzelne Fotos (je Foto
/// eine Datei, höchstens 5, oft nur 1 erlaubt). Das PDF legt jede Seite
/// hoch oder quer.
/// Bewusst ohne den Dokumentenscanner der Google-Play-Dienste
/// (Entscheidung 10.12.26): Die App schließt Google-Bibliotheken aus
/// (android/app/build.gradle), und dessen Bibliothek meldet Diagnosedaten
/// an Google. Grenze: keine Kantenerkennung oder Entzerrung – das Blatt
/// möglichst gerade fotografieren.
/// Grenze (Nachprüfung 10.12.26): Beendet Android die App, während die
/// Kamera vorne ist (wenig Speicher), sind die bisherigen Seiten weg –
/// image_picker.retrieveLostData holt nur das letzte Foto, und die Liste
/// lebt nur in der Vorschau.
///
/// [copy] legt ein Foto in den Abgabe-Ordner der App (file_picker.dart,
/// damit clearPickedUploadFiles es aufräumt) und gibt den neuen Pfad
/// zurück.
Future<List<ScanFile>> scanForUpload(
  BuildContext context,
  ScanUploadOptions options, {
  required Future<String> Function(String path, int index) copy,
}) async {
  // Doppeltipp auf „Fotografieren“ öffnete sonst zwei Kameras.
  if (_active) return const [];
  _active = true;
  try {
    var seq = 0;
    final t = context.t;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Future<String?> capture() async {
      try {
        // Schon beim Aufnehmen auf die erste Stufe verkleinern (nativ,
        // schnell; scan_pdf.dart scanLevels): größer wird es nie, und bei
        // genau dieser Größe verkleinert encodeScanPage nicht ein zweites
        // Mal (Android skaliert ohne Filter, ImageResizer).
        final side = scanLevels.first.$1.toDouble();
        final x = await ImagePicker().pickImage(
          source: ImageSource.camera,
          maxWidth: side,
          maxHeight: side,
          imageQuality: 90,
        );
        if (x == null) return null;
        return await copy(x.path, seq++);
      } on PlatformException catch (e) {
        logger.w('Scan camera failed: ${e.code}');
        final denied = e.code == 'camera_access_denied';
        messenger?.showSnackBar(
          SnackBar(
            content: Text(denied ? t.scanNoCamera : t.scanFailed),
            // Einmal abgelehnt fragt Android nicht mehr – der Weg zur
            // Erlaubnis führt dann nur über die App-Einstellungen.
            action: denied
                ? SnackBarAction(
                    label: t.scanOpenSettings,
                    onPressed: openAppSettings,
                  )
                : null,
          ),
        );
        return null;
      } catch (e) {
        logger.w('Scan camera failed: ${e.runtimeType}');
        messenger?.showSnackBar(SnackBar(content: Text(t.scanFailed)));
        return null;
      }
    }

    final first = await capture();
    if (first == null || !context.mounted) return const [];
    final files = await Navigator.of(context, rootNavigator: true)
        .push<List<ScanFile>>(
          MaterialPageRoute(
            builder: (_) => ScanReviewPage(
              initial: [first],
              options: options,
              addPage: capture,
            ),
          ),
        );
    return files ?? const [];
  } finally {
    _active = false;
  }
}

bool _active = false;
