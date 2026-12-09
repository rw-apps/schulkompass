import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:linkify/linkify.dart';

/// Teile eines Textes: Webadressen mit Ziel, Rest ohne. Nur http(s) –
/// E-Mail-Adressen bleiben Text (eine Lehrkraft schreibt man über
/// „Nachricht“). Adressen ohne Schema („uebung.example/x“) erkennt
/// UrlLinkifier nicht; das ist gewollt, sonst würden Dateinamen wie
/// „blatt.pdf“ zu Links.
List<(String text, Uri? url)> linkParts(String text) {
  final out = <(String, Uri?)>[];
  for (final e in linkify(
    text,
    options: const LinkifyOptions(humanize: false, looseUrl: false),
    linkifiers: const [UrlLinkifier()],
  )) {
    final u = e is UrlElement ? Uri.tryParse(e.url) : null;
    final ok = u != null && (u.scheme == 'http' || u.scheme == 'https');
    out.add((e.text, ok ? u : null));
  }
  return out;
}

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
