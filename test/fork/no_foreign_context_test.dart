import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (Fehlerbericht 23, 12.12.26): Eine neu geöffnete Seite darf
/// weder `context` noch `ref` der öffnenden Seite festhalten.
///
/// Ursache: Die Kursseite bekam den Context der Liste „Unterricht“. Wurde
/// die Liste im Hintergrund neu gebaut (Kindwahl in einem anderen Reiter,
/// zweites Konto meldet sich an), stürzten Datei öffnen, teilen und
/// speichern ab (`_TypeError` in StatefulElement.state). Richtig: den
/// Context der neuen Route nehmen – `(c) => Seite(… c …)` oder ein Consumer
/// darin (openCourseDetail, live_courses_page.dart).
///
/// Prüft jeden Seiten-Builder `(_) => …` nach pushInTab, pushFullScreen,
/// MaterialPageRoute, showDialog und showModalBottomSheet. Erlaubt:
/// `portalBackend(ref)` – nav.dart `_once` baut die Seite genau einmal
/// direkt nach dem Öffnen, der Wert wird dabei gelesen und nicht
/// festgehalten. Grenze: Es ist eine Textsuche; ein Builder mit eigenem
/// Namen (statt `_`) oder eine Hilfsfunktion, die `context` weiterreicht,
/// rutscht durch.
void main() {
  test('kein fremder context/ref in Seiten-Buildern', () {
    final call = RegExp(
      r'\b(pushInTab|pushFullScreen|MaterialPageRoute|showDialog|'
      r'showModalBottomSheet|PageRouteBuilder|pushCourseDetail)\b',
    );
    final builder = RegExp(r'\(_\)\s*=>');
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.contains('/l10n/gen/')) continue;
      final s = f.readAsStringSync();
      for (final m in call.allMatches(s)) {
        final window = s.substring(m.end, (m.end + 600).clamp(0, s.length));
        final b = builder.firstMatch(window);
        if (b == null) continue;
        final body = _argument(window.substring(b.end));
        final ownContext = RegExp(r'\(\s*context\b').hasMatch(body);
        final ownRef = RegExp(r'\(\s*\w+\s*,\s*ref\b').hasMatch(body);
        final usesContext = RegExp(r'\bcontext\b').hasMatch(body);
        final usesRef = RegExp(
          r'\bref\b',
        ).hasMatch(body.replaceAll('portalBackend(ref)', ''));
        if ((usesContext && !ownContext) || (usesRef && !ownRef)) {
          final line = '\n'.allMatches(s.substring(0, m.start)).length + 1;
          found.add('${f.path}:$line');
        }
      }
    }
    expect(found, isEmpty, reason: 'Context/ref der öffnenden Seite');
  });
}

/// Text bis zum Ende des Arguments (Komma oder schließende Klammer auf
/// gleicher Ebene).
String _argument(String s) {
  var depth = 0;
  final out = StringBuffer();
  for (final ch in s.split('')) {
    if ('([{'.contains(ch)) depth++;
    if (')]}'.contains(ch)) {
      if (depth == 0) break;
      depth--;
    }
    if (ch == ',' && depth == 0) break;
    out.write(ch);
  }
  return out.toString();
}
