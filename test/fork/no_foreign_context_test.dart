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
/// Prüft den ersten Seiten-Builder `(x) => …` nach pushInTab,
/// pushFullScreen, MaterialPageRoute, showDialog, showModalBottomSheet und
/// pushCourseDetail. Eigener Context/ref zählt nur als Parameter eines
/// Lambdas im Builder (`(context) =>`, `(c, ref, _) =>`), nicht als
/// Argument eines Aufrufs (Prüfbefund 12.12.26: `launchFile(context, …)`
/// galt vorher als „eigener“ Context). Erlaubt: `portalBackend(ref)` –
/// nav.dart `_once` baut die Seite genau einmal direkt nach dem Öffnen, der
/// Wert wird dabei gelesen und nicht festgehalten, und ein Rumpf mit
/// mounted-Prüfung. Grenze: Textsuche;
/// Hilfsfunktionen, die `context` in eine Route weiterreichen
/// (showMensaSheet u. ä.), prüft sie nicht.
List<String> foreignContext(String source) {
  // Kommentare ausblenden (gleiche Länge, Zeilennummern bleiben): Ein
  // erwähntes „pushFullScreen“ im Kommentar ist kein Aufruf.
  final s = source.replaceAllMapped(
    RegExp(r'//[^\n]*'),
    (m) => ' ' * m[0]!.length,
  );
  final call = RegExp(
    r'\b(pushInTab|pushFullScreen|MaterialPageRoute|showDialog|'
    r'showModalBottomSheet|PageRouteBuilder|pushCourseDetail)\b',
  );
  final builder = RegExp(r'\((\w+)\)\s*=>');
  final found = <String>[];
  for (final m in call.allMatches(s)) {
    final window = s.substring(m.end, (m.end + 400).clamp(0, s.length));
    final b = builder.firstMatch(window);
    if (b == null) continue;
    final param = b[1]!;
    final body = _argument(window.substring(b.end));
    final ownContext =
        param == 'context' ||
        RegExp(r'\(\s*context\s*(,\s*\w+\s*)*\)\s*(=>|\{)').hasMatch(body);
    final ownRef = RegExp(
      r'\(\s*\w+\s*,\s*ref\s*(,\s*\w+\s*)*\)\s*(=>|\{)',
    ).hasMatch(body);
    final usesContext = RegExp(r'\bcontext\b').hasMatch(body);
    final usesRef = RegExp(
      r'\bref\b',
    ).hasMatch(body.replaceAll('portalBackend(ref)', ''));
    // Eine mounted-Prüfung im Builder gilt als bewusst abgesichert.
    final guarded = RegExp(r'\bmounted\b').hasMatch(body);
    if (!guarded && ((usesContext && !ownContext) || (usesRef && !ownRef))) {
      found.add('${'\n'.allMatches(s.substring(0, m.start)).length + 1}');
    }
  }
  return found;
}

void main() {
  test('kein fremder context/ref in Seiten-Buildern', () {
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.contains('/l10n/gen/')) continue;
      for (final line in foreignContext(f.readAsStringSync())) {
        found.add('${f.path}:$line');
      }
    }
    expect(found, isEmpty, reason: 'Context/ref der öffnenden Seite');
  });

  test('erkennt die Formen aus Fehlerbericht 23 (Positiv-Proben)', () {
    expect(
      foreignContext(
        'pushInTab(context, (_) => liveCourseDetail(context, ref, s), '
        'kidChips: true);',
      ),
      isNotEmpty,
    );
    expect(
      foreignContext(
        'pushInTab(context, (_) => Page(onOpen: (f) => '
        'fo.launchFile(context, f, () {})));',
      ),
      isNotEmpty,
    );
    expect(
      foreignContext(
        'pushFullScreen(context, (c) => Page(go: () => '
        'editMensa(context, s)));',
      ),
      isNotEmpty,
    );
    // Richtig: Context der neuen Route.
    expect(
      foreignContext(
        'pushInTab(context, (_) => Consumer(builder: (c, ref, _) => '
        'Page(c, ref)));',
      ),
      isEmpty,
    );
    expect(
      foreignContext(
        'pushFullScreen(context, (c) => Page(go: () => '
        'editMensa(c, s)));',
      ),
      isEmpty,
    );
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
