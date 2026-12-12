import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (Prüfbefund 12.12.26): Ein Ladedialog, den nur der Code
/// schließt (`barrierDismissible: false`), braucht `PopScope(canPop:
/// false)` oder ein `.whenComplete`, das sein Schließen mitverfolgt.
///
/// Ursache: barrierDismissible sperrt nur das Tippen daneben, nicht
/// Android-Zurück. Schloss Zurück den Dialog, schloss das spätere pop des
/// Codes eine andere Seite (Anmeldeseite, „Nachricht schreiben“ samt
/// Entwurf). Grenze: Textsuche in den 700 Zeichen um die Fundstelle.
void main() {
  test('Ladedialoge verfolgen Zurück', () {
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final s = f.readAsStringSync();
      for (final m in RegExp(r'barrierDismissible:\s*false').allMatches(s)) {
        final around = s.substring(
          (m.start - 200).clamp(0, s.length),
          (m.end + 500).clamp(0, s.length),
        );
        if (!around.contains('PopScope') && !around.contains('whenComplete')) {
          found.add(
            '${f.path}:${'\n'.allMatches(s.substring(0, m.start)).length + 1}',
          );
        }
      }
    }
    expect(found, isEmpty);
  });
}
