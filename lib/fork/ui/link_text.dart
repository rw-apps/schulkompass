import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Teile eines Textes: Webadressen mit Ziel, Rest ohne. Erkannt werden
/// „http(s)://…“ und „www.…“ (geöffnet über https); andere Schemata und
/// E-Mail-Adressen bleiben Text (eine Lehrkraft schreibt man über
/// „Nachricht“). Adressen ohne beides („uebung.example/x“) bleiben Text,
/// sonst würden Dateinamen wie „blatt.pdf“ zu Links.
///
/// Satzzeichen am Ende (.,;:!?"'…’), typografische Anführungszeichen
/// („“ »« ‹›) und eine schließende runde oder eckige Klammer ohne
/// öffnende gehören nicht zur Adresse. Ursache (Nachprüfung 09.12.26):
/// Mit linkify wurden „(Material: https://x/a)“ und „…/x, dann“ samt
/// Klammer bzw. Komma verlinkt und „www.“ als http angezeigt.
List<(String text, Uri? url)> linkParts(String text) {
  final out = <(String, Uri?)>[];
  var last = 0;
  for (final m in _url.allMatches(text)) {
    var link = m.group(0)!;
    // Satzzeichen und unpaarige Klammern am Ende abschneiden.
    while (link.isNotEmpty) {
      final c = link[link.length - 1];
      final unpaired =
          (c == ')' &&
              '('.allMatches(link).length < ')'.allMatches(link).length) ||
          (c == ']' &&
              '['.allMatches(link).length < ']'.allMatches(link).length);
      if ('.,;:!?"\'…’'.contains(c) || unpaired) {
        link = link.substring(0, link.length - 1);
      } else {
        break;
      }
    }
    final target = link.toLowerCase().startsWith('www.')
        ? 'https://$link'
        : link;
    final u = Uri.tryParse(target);
    final ok =
        u != null &&
        (u.scheme == 'http' || u.scheme == 'https') &&
        u.host.contains('.');
    if (!ok) continue;
    if (m.start > last) out.add((text.substring(last, m.start), null));
    out.add((link, u));
    last = m.start + link.length;
  }
  if (last < text.length) out.add((text.substring(last), null));
  return out;
}

final _url = RegExp(
  r'(?<![\w@/.])(?:https?://|www\.)[^\s<>"“”„«»‹›]+',
  caseSensitive: false,
);

/// Text, in dem Webadressen antippbar sind (Wunsch 09.12.26: Links in
/// Kurseinträgen und Hausaufgaben waren nur Text). Öffnet über [onOpen]
/// (safeLaunchUrl beim Aufrufer). Ohne [onOpen] oder ohne Adresse ein
/// schlichtes Text-Widget.
class LinkText extends StatefulWidget {
  const LinkText(
    this.text, {
    super.key,
    required this.style,
    required this.linkStyle,
    this.onOpen,
  });

  final String text;
  final TextStyle style;
  final TextStyle linkStyle;
  final void Function(Uri url)? onOpen;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
  }

  TapGestureRecognizer _tap(VoidCallback f) {
    final r = TapGestureRecognizer()..onTap = f;
    _taps.add(r);
    return r;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final parts = linkParts(widget.text);
    final open = widget.onOpen;
    if (open == null || parts.every((p) => p.$2 == null)) {
      return Text(widget.text, style: widget.style);
    }
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final (text, url) in parts)
            if (url == null)
              TextSpan(text: text)
            else
              TextSpan(
                text: text,
                style: widget.linkStyle.copyWith(
                  decoration: TextDecoration.underline,
                ),
                recognizer: _tap(() => open(url)),
              ),
        ],
      ),
    );
  }
}
