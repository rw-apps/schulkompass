import 'package:flutter/material.dart';
import 'package:lanis/fork/ui/nav.dart' show KeepOnLaunch;
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/kit.dart';

/// Fork: true = gesendet (Feld wird geleert), false = nicht gesendet
/// (Text bleibt stehen).
typedef SendMessageCallback = Future<bool> Function(String message);
typedef EditorSizeChangeCallback = void Function(double height);

/// Nur Leerzeichen/Zeilenumbrüche – nicht senden. Ursache (Prüfung
/// 27.10.26): Der Senden-Knopf prüfte nur `text.isEmpty`, eine Nachricht
/// aus Leerzeilen ging als leere Antwort an alle Empfänger.
bool chatTextIsBlank(String text) => text.trim().isEmpty;

/// Eingabe unter einer Unterhaltung: ein Feld, ein Senden-Knopf (Entwurf
/// 09.12.26, Variante A „Nur Text“).
///
/// Ursache: Der übernommene Formatier-Editor (flutter_quill, ¶-Taste mit
/// Leiste) brachte 22 Pakete in App und Lizenzliste; Eltern formatieren
/// Nachrichten an die Schule kaum, und „Neue Nachricht“ (compose_page.dart)
/// war schon ein schlichtes Feld. Grenze: Selbst formatieren geht nicht
/// mehr; formatierte Nachrichten der Lehrkräfte zeigt FormattedText
/// weiter richtig an. Wer Portal-Zeichen („**fett**“) tippt, schickt sie
/// wie bisher unverändert mit.
class ChatComposer extends StatefulWidget {
  final String tooltip;
  final SendMessageCallback sendMessage;
  final VoidCallback scrollToBottom;
  final EditorSizeChangeCallback editorSizeChangeCallback;

  const ChatComposer({
    super.key,
    required this.tooltip,
    required this.sendMessage,
    required this.scrollToBottom,
    required this.editorSizeChangeCallback,
  });

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> with KeepOnLaunch {
  /// Angefangene Nachricht: Ein Tipp auf eine Benachrichtigung schließt die
  /// Unterhaltung sonst samt Entwurf (nav.dart closeForLaunch; Versprechen
  /// aus 9538, Prüfung 10.12.26).
  @override
  bool get keepOnLaunch => _sending || _text.text.trim().isNotEmpty;

  final _text = TextEditingController();
  final _key = GlobalKey();

  /// Senden läuft – Knopf gesperrt, damit derselbe Text nicht zweimal geht
  /// (das Feld wird erst nach Erfolg geleert).
  bool _sending = false;
  double _lastHeight = -1;

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _notifyHeight();
  }

  // Auch Schriftgröße oder Drehen ändern die Höhe ohne Texteingabe
  // (Nachprüfung 09.12.26).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Abhängig machen: Ohne diese Abfragen lief didChangeDependencies bei
    // Schriftgröße und Drehen gar nicht (Prüfung 10.12.26).
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _notifyHeight();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _notifyHeight();
  }

  /// Höhe an die Unterhaltung melden (Abstand unter der letzten Nachricht,
  /// chat.dart richTextEditorSize) – nur bei Änderung.
  void _notifyHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final h = box.size.height;
      if (h == _lastHeight) return;
      _lastHeight = h;
      widget.editorSizeChangeCallback(h);
    });
  }

  @override
  void dispose() {
    _text.removeListener(_changed);
    _text.dispose();
    super.dispose();
  }

  // Erst nach Erfolg leeren. Ursache (Prüfung 27.10.26): Der Editor wurde
  // vor dem Senden geleert – scheiterte replyToConversation (chat.dart,
  // sendMessage), war der Text verloren. Grenze: Was während des Sendens
  // getippt wird, leert der Erfolg mit.
  Future<void> _send() async {
    final text = _text.text;
    if (_sending || chatTextIsBlank(text)) return;
    setState(() => _sending = true);
    final bool sent;
    try {
      sent = await widget.sendMessage(text.trimRight());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (!mounted) return;
    if (sent) _text.clear();
    widget.scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final ready = !_sending && !chatTextIsBlank(_text.text);
    return Padding(
      key: _key,
      padding: const EdgeInsets.fromLTRB(Sp.m, Sp.s, Sp.m, Sp.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 6,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: k.body,
              decoration: InputDecoration(
                hintText: widget.tooltip,
                hintStyle: k.body.copyWith(color: k.p.faint),
                filled: true,
                fillColor: k.p.card,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: Sp.m,
                  vertical: Sp.m,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Rad.row),
                  borderSide: BorderSide(color: k.p.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Rad.row),
                  borderSide: BorderSide(color: k.p.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Rad.row),
                  borderSide: BorderSide(color: k.p.muted),
                ),
              ),
            ),
          ),
          const SizedBox(width: Sp.s),
          SizedBox(
            width: Sz.avatar + Sp.xs,
            height: Sz.avatar + Sp.xs,
            child: IconButton.filled(
              tooltip: t.send,
              onPressed: ready ? _send : null,
              style: IconButton.styleFrom(
                backgroundColor: k.p.strong,
                foregroundColor: k.p.onStrong,
                disabledBackgroundColor: k.p.card,
                disabledForegroundColor: k.p.faint,
              ),
              icon: _sending
                  ? SizedBox(
                      width: Sz.icon,
                      height: Sz.icon,
                      child: CircularProgressIndicator(
                        strokeWidth: Sz.spinnerStroke,
                        color: k.p.faint,
                      ),
                    )
                  : const Icon(Icons.send),
            ),
          ),
        ],
      ),
    );
  }
}
