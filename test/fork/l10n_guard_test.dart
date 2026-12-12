import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter: Alle Texte der Oberfläche stehen zentral in den
/// Übersetzungsdateien (Wunsch 12.12.26) – und dort vollständig in allen
/// Sprachen.
///
/// Zentrale Orte (siehe lib/fork/l10n/README.md):
/// - lib/fork/l10n/fork_{de,en,tr}.arb – alle Texte des Forks,
/// - lib/l10n/intl_{de,en,tr}.arb – Texte aus Lanis-Mobile,
/// - lib/fork/l10n/emergency_text.dart – Notfallansichten ohne geladene
///   Übersetzungen,
/// - android/app/src/main/res/values{,-de,-tr}/widget_strings.xml –
///   Namen und Beschreibungen der Startbildschirm-Widgets.
///
/// Grenze: Der Text-Wächter findet Zeichenketten direkt an Textstellen
/// (siehe [uiLiterals]). Nicht erkannt werden Texte, die erst in einer
/// Variablen landen, Positionsargumente eigener Widgets und Funktionen
/// (z. B. `show(id, 'Titel', …)`) und Ersatzwerte hinter Aufrufen mit
/// Argumenten (`f(x) ?? '…'`).
void main() {
  group('Übersetzungsdateien vollständig', () {
    for (final base in ['lib/fork/l10n/fork', 'lib/l10n/intl']) {
      test(base, () {
        final langs = {
          for (final l in ['de', 'en', 'tr'])
            l: (jsonDecode(File('${base}_$l.arb').readAsStringSync()) as Map)
                .cast<String, Object?>(),
        };
        Set<String> keys(Map<String, Object?> m) => {
          for (final k in m.keys)
            if (!k.startsWith('@')) k,
        };
        final de = keys(langs['de']!);
        for (final l in ['en', 'tr']) {
          final other = keys(langs[l]!);
          expect(de.difference(other), isEmpty, reason: '$l fehlt');
          expect(other.difference(de), isEmpty, reason: '$l zu viel');
          for (final k in de) {
            final a = '${langs['de']![k]}', b = '${langs[l]![k]}';
            expect(b.trim(), isNotEmpty, reason: '$l $k leer');
            expect(
              topLevelArgs(b),
              topLevelArgs(a),
              reason: '$l $k: Platzhalter weichen ab',
            );
          }
        }
      });
    }

    // Türkisch siezt (Wunsch 12.12.26, Eltern und Schüler). Grenze: findet
    // Pronomen und häufige Verbendungen der du-Form, nicht jeden Imperativ –
    // Knopf-Beschriftungen („Kaydet“) dürfen ohnehin kurz bleiben.
    test('Türkisch ohne du-Form', () {
      final tr =
          (jsonDecode(File('lib/fork/l10n/fork_tr.arb').readAsStringSync())
                  as Map)
              .cast<String, Object?>();
      final du = RegExp(
        r'(^|[^\wçğıöşüÇĞİÖŞÜ])(sen|senin|sana|seni|kendin|kendine)'
        r'($|[^\wçğıöşüÇĞİÖŞÜ])|(yorsun|ebilirsin|abilirsin|mısın|misin|'
        r'musun|müsün)($|[^\wçğıöşüÇĞİÖŞÜ])',
        caseSensitive: false,
      );
      expect([
        for (final e in tr.entries)
          if (!e.key.startsWith('@') && du.hasMatch('${e.value}')) e.key,
      ], isEmpty);
    });

    test('Widget-Texte (Android) in allen Sprachen', () {
      // translatable="false" (App-Name) steht nur in values/.
      Set<String> names(String dir) =>
          RegExp(r'<string name="([^"]+)"(?![^>]*translatable="false")')
              .allMatches(
                File(
                  'android/app/src/main/res/$dir/widget_strings.xml',
                ).readAsStringSync(),
              )
              .map((m) => m.group(1)!)
              .toSet();
      final en = names('values');
      expect(en, isNotEmpty);
      expect(names('values-de'), en);
      expect(names('values-tr'), en);
    });

    test('Prüfhilfe erkennt Platzhalter', () {
      expect(topLevelArgs('{count, plural, =1{1 {x}} other{{count} y}}'), {
        'count',
      });
      expect(topLevelArgs('Hallo {name}, {n}'), {'name', 'n'});
    });
  });

  test('keine festen Texte in der Oberfläche', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll('\\', '/');
      if (path.contains('/gen/') ||
          path.contains('/generated/') ||
          path.endsWith('.g.dart') ||
          _excludedFiles.containsKey(path)) {
        continue;
      }
      for (final lit in uiLiterals(f.readAsStringSync())) {
        if (_allowed.contains('$path|${lit.text}')) continue;
        if (_names.contains(lit.text)) continue;
        hits.add('$path:${lit.line}: ${lit.text}');
      }
    }
    expect(
      hits,
      isEmpty,
      reason:
          'Feste Texte gehören in lib/fork/l10n/fork_de.arb (mit en/tr) – '
          'oder mit Begründung in _excludedFiles/_allowed.',
    );
  });

  test('Prüfhilfe findet Texte, übersieht Kommentare und Platzhalter', () {
    const src = '''
// Text('Kommentar')
final a = Text('Hallo Welt');
final b = Text('\$x · \${y.z(1)}');
final c = IconButton(tooltip: "Mehr", onPressed: null);
final d = Text(t.ok); /* Text('Block') /* Text('innen') */ */
final e = FilledButton(child: const Text('Speichern'));
Widget f() {
  return Text(r'Roh');
}
final g = SelectableText('Kopierbar');
final h = Text(url?.toString() ?? 'Unbekannt');
final i = Text(on ? 'An' : 'Aus');
final j = Details(channelDescription: 'Kanal');
final k = Text('\${xs.map((e) { return e; }).join(', ')}');
final l = foo('nicht', 'gemeint');
''';
    expect(uiLiterals(src).map((l) => l.text), [
      'Hallo Welt',
      'Mehr',
      'Speichern',
      'Roh',
      'Kopierbar',
      'Unbekannt',
      'An',
      'Aus',
      'Kanal',
    ]);
  });
}

/// Ganze Dateien ohne Prüfung – mit Ursache.
const _excludedFiles = {
  // Entwicklerwerkzeug, erst nach siebenmaligem Tippen sichtbar; richtet
  // sich an die Person, die die App betreut.
  'lib/view/settings/subsettings/debug_export.dart': 'Entwicklerwerkzeug',
  // Beispieldaten (Demo und Vorschau): Schulinhalte bleiben wie im Portal in
  // der Sprache der Schule (fork_de.arb languageNote).
  'lib/fork/demo/demo_mode.dart': 'Beispieldaten',
  'lib/fork/demo/demo_meals.dart': 'Beispieldaten',
  'lib/fork/demo/demo_pages.dart': 'Beispieldaten',
  'lib/fork/demo/demo_school.dart': 'Beispieldaten',
  'lib/fork/ui/preview/demo_courses.dart': 'Beispieldaten',
  'lib/fork/ui/preview/demo_family.dart': 'Beispieldaten',
  'lib/fork/ui/preview/demo_plan.dart': 'Beispieldaten',
  // Text geht an die Schule und ist immer Deutsch.
  'lib/fork/data/message_templates.dart': 'Nachricht an die Schule',
};

/// Einzelne Stellen „Datei|Text“ – mit Ursache.
const _allowed = {
  // Messtext für die Zeilenhöhe, wird nicht angezeigt.
  'lib/fork/ui/plan/plan_page.dart|Ag',
  // Portal-Format der Stunde; slotText (slot_text.dart) übersetzt es bei der
  // Anzeige.
  r'lib/fork/ui/plan/plan_from_lanis.dart|$n. Stunde',
  // Nur in Tests (PreviewShell liveData false), nie für Nutzer.
  r'lib/fork/ui/preview/preview_shell.dart|$what – in der Vorschau noch ohne Funktion',
};

/// Eigennamen, die in jeder Sprache gleich bleiben.
const _names = {'GitHub', 'Moodle', 'URL', 'Schulkompass'};

/// Platzhalter der obersten Ebene („{count, plural, …}“ → count).
Set<String> topLevelArgs(String s) {
  final out = <String>{};
  var depth = 0;
  for (var i = 0; i < s.length; i++) {
    // Apostrophe gelten wörtlich (l10n.yaml ohne use-escaping).
    final c = s[i];
    if (c == '{') {
      if (depth == 0) {
        final m = RegExp(r'\{\s*(\w+)\s*[,}]').matchAsPrefix(s, i);
        if (m != null) out.add(m.group(1)!);
      }
      depth++;
    } else if (c == '}') {
      depth--;
    }
  }
  return out;
}

typedef UiLiteral = ({String text, int line});

/// Zeichenketten an Textstellen der Oberfläche, die Buchstaben enthalten
/// (ohne Platzhalter `$x`/`${…}`). Erkannt werden `Text('…')` (auch mit
/// `const`/`return`, `SelectableText`, Raw-Strings), `TextSpan(text: '…')`,
/// benannte Text-Parameter (`tooltip:`, `label:`, `channelDescription:` …)
/// sowie der Ersatzwert nach `??` oder `? … :`. Kommentare (auch
/// verschachtelte Blockkommentare) werden übersprungen.
/// Ursache der breiten Form (Nachprüfung 9573): Die erste Fassung entfernte
/// alle Leerzeichen und übersah dadurch `const Text('…')`, die häufigste
/// Form.
List<UiLiteral> uiLiterals(String src) {
  final out = <UiLiteral>[];
  const named =
      'tooltip|hintText|labelText|helperText|semanticLabel|semanticsLabel|'
      'message|title|subtitle|label|content|text|errorText|counterText|'
      'prefixText|suffixText|placeholder|channelDescription|channelName|body';
  final ctx = RegExp(
    r'(?:(?<![\w.$])(?:SelectableText|Text)\(\s*'
    r'|\bTextSpan\(\s*text:\s*'
    '|\\b(?:$named)\\s*:\\s*(?:const\\s+)?(?:(?:Selectable)?Text\\(\\s*)?)'
    // Ersatzwert: „a ?? '…'“, „b ? '…' : '…'“ (leere Klammern erlaubt).
    r'(?:(?:[^,;(){}]|\(\))*(?:\?\??|:)\s*)?$',
  );
  final code = StringBuffer(); // Code ohne Kommentare, Strings als „S“
  var i = 0;
  var line = 1;
  var space = false;
  while (i < src.length) {
    final c = src[i];
    if (src.startsWith('//', i)) {
      final e = src.indexOf('\n', i);
      i = e < 0 ? src.length : e;
      continue;
    }
    if (src.startsWith('/*', i)) {
      var depth = 0;
      var j = i;
      while (j < src.length) {
        if (src.startsWith('/*', j)) {
          depth++;
          j += 2;
        } else if (src.startsWith('*/', j)) {
          depth--;
          j += 2;
          if (depth == 0) break;
        } else {
          j++;
        }
      }
      line += '\n'.allMatches(src.substring(i, j)).length;
      i = j;
      continue;
    }
    if (c == "'" || c == '"') {
      var raw = false;
      final cs = code.toString();
      if (cs.endsWith('r') &&
          (cs.length == 1 || !RegExp(r'[\w$]').hasMatch(cs[cs.length - 2]))) {
        raw = true;
        code.clear();
        code.write(cs.substring(0, cs.length - 1));
      }
      final triple = src.startsWith(c * 3, i);
      final q = triple ? c * 3 : c;
      var j = i + q.length;
      final buf = StringBuffer();
      var depth = 0;
      while (j < src.length) {
        if (!raw && src[j] == r'\') {
          buf.write(src.substring(j, j + 2));
          j += 2;
          continue;
        }
        if (!raw && src.startsWith(r'${', j)) {
          depth++;
          buf.write(r'${');
          j += 2;
          continue;
        }
        if (depth > 0 && src[j] == '{') depth++;
        if (depth > 0 && src[j] == '}') depth--;
        if (depth == 0 && src.startsWith(q, j)) break;
        buf.write(src[j]);
        j++;
      }
      final text = buf.toString();
      final before = code.toString();
      final tail = before.length > 160
          ? before.substring(before.length - 160)
          : before;
      if (ctx.hasMatch(tail)) {
        final bare = _stripInterpolation(text);
        if (RegExp(r'[A-Za-zÄÖÜäöüß]{2,}').hasMatch(bare)) {
          out.add((text: text, line: line));
        }
      }
      line += '\n'.allMatches(text).length;
      code.write('S');
      space = false;
      i = j + q.length;
      continue;
    }
    if (c == '\n') line++;
    if (c.trim().isEmpty) {
      if (!space) code.write(' ');
      space = true;
    } else {
      code.write(c);
      space = false;
    }
    i++;
  }
  return out;
}

String _stripInterpolation(String s) {
  final b = StringBuffer();
  var i = 0;
  while (i < s.length) {
    if (s.startsWith(r'${', i)) {
      var depth = 1;
      i += 2;
      while (i < s.length && depth > 0) {
        if (s[i] == '{') depth++;
        if (s[i] == '}') depth--;
        i++;
      }
      continue;
    }
    if (s[i] == r'$') {
      i++;
      while (i < s.length && RegExp(r'\w').hasMatch(s[i])) {
        i++;
      }
      continue;
    }
    b.write(s[i]);
    i++;
  }
  return b.toString();
}
