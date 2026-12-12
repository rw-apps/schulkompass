import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../fork/l10n/emergency_text.dart';
import 'file_operations.dart';

class MonoTextViewer extends StatelessWidget {
  const MonoTextViewer({
    super.key,
    required this.report,
    required this.title,
    required this.fileNameStart,
  });

  final String report;
  final String title;
  final String fileNameStart;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(
          left: 8.0,
          right: 8.0,
          top: 8.0,
          bottom: 100.0,
        ),
        child: SelectableText(
          report,
          style: TextStyle(fontFamily: 'monospace', fontSize: 10),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        label: Text(EmergencyText.saveReport.text()),
        icon: Icon(Icons.save_alt),
        onPressed: () async {
          final fileName =
              '${fileNameStart}_${DateTime.now().toIso8601String()}.txt';
          // Fork (Nachprüfung 9562): Zwischenspeicher der App statt
          // Directory.systemTemp. Ursache: systemTemp ist unter Android
          // code_cache, den der FileProvider (res/xml/filepaths.xml, nur
          // cache-path) seit 9559 nicht mehr freigibt – „Öffnen“ scheiterte
          // still.
          final dir = await getTemporaryDirectory();
          if (!context.mounted) return;
          // Fork (Sicherheitsprüfung 17.10.26): Frühere Berichte entfernen –
          // sie enthalten Portal-Antworten mit persönlichen Daten und
          // blieben sonst unbegrenzt im App-Speicher liegen.
          removeOldReports(dir, fileNameStart);
          removeOldReports(Directory.systemTemp, fileNameStart);
          final file = File('${dir.path}/$fileName');
          // Erst fertig schreiben, dann das Blatt zeigen – „Öffnen“ träfe
          // sonst eine leere Datei (Nachprüfung 9562).
          try {
            await file.writeAsString(report);
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('${EmergencyText.saveFailed.text()}: $e'),
                ),
              );
            }
            return;
          }
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${EmergencyText.savedTo.text()}: ${file.path}'),
            ),
          );
          showFileModal(
            context,
            DownloadableFile.local(
              filePath: file.path,
              name: fileName,
              size: "",
            ),
          );
        },
      ),
    );
  }
}

/// Löscht ältere Berichtsdateien `<prefix>_*.txt` in [dir]. Fehler werden
/// ignoriert (der neue Bericht ist wichtiger als das Aufräumen).
void removeOldReports(Directory dir, String prefix) {
  try {
    for (final f in dir.listSync()) {
      final name = f.path.split('/').last;
      if (f is File && name.startsWith('${prefix}_') && name.endsWith('.txt')) {
        f.deleteSync();
      }
    }
  } catch (_) {}
}
