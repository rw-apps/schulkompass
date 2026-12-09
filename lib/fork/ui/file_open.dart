import 'dart:io';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:open_file/open_file.dart';
import 'package:share_plus/share_plus.dart';

/// Dateiname, der sicher im Zwischenspeicher liegt: Pfadteile und
/// Steuerzeichen ersetzt, Länge begrenzt (Dateisysteme erlauben 255 Byte;
/// Umlaute zählen doppelt). Die Endung bleibt, damit das passende Programm
/// öffnet. Gekürzt in Zeichen (Graphemen), damit kein Emoji zerschnitten
/// wird; 60 Zeichen bleiben auch mit 4-Byte-Zeichen unter 255 Byte.
/// Herausgelöst aus der Mailansicht (mail_detail_page.dart, Anhänge), damit
/// Downloads aus Angeboten der Schule (portal_app_page.dart) dieselbe
/// Regel nutzen.
String safeFileName(String name, {String fallback = 'datei'}) {
  var safe = name.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_').trim();
  if (safe == '.' || safe == '..') safe = '';
  if (safe.characters.length > 60) {
    final dot = safe.lastIndexOf('.');
    final ext = dot > 0 && safe.length - dot <= 10 ? safe.substring(dot) : '';
    safe = safe.characters.take(60 - ext.characters.length).toString() + ext;
  }
  return safe.isEmpty ? fallback : safe;
}

/// Datei mit einer passenden App öffnen; gibt es keine, das Teilen-Menü
/// (Speichern in Dateien, an eine andere App). false nur, wenn beides
/// scheitert.
Future<bool> openOrShareFile(File f, {String? mimeType}) async {
  try {
    final r = await OpenFile.open(f.path, type: mimeType);
    if (r.type == ResultType.done) return true;
  } catch (_) {}
  try {
    final r = await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path, mimeType: mimeType)]),
    );
    return r.status != ShareResultStatus.unavailable;
  } catch (_) {
    return false;
  }
}
