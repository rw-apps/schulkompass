import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../ui/kit.dart';
import 'scan_pdf.dart';

/// Was die Abgabe annimmt und wie das Ergebnis heißen soll
/// (upload_page.dart baut es aus UploadInfo).
class ScanUploadOptions {
  const ScanUploadOptions({
    required this.pdf,
    required this.imageExtension,
    required this.maxFiles,
    required this.name,
    this.maxBytes,
  });

  /// true = ein PDF; false = Einzelbilder (Abgabe erlaubt kein PDF).
  final bool pdf;

  /// Endung der Einzelbilder, wie die Abgabe sie schreibt („jpg“, „jpeg“).
  final String imageExtension;

  /// Noch freie Dateien der Abgabe (für Einzelbilder die Seitengrenze).
  final int maxFiles;

  /// Vorschlag für den Namen ohne Endung („Englisch 10.12.“).
  final String name;

  /// Grenze je Datei in Byte (upload_dates.dart parseMaxFileSizeBytes).
  final num? maxBytes;

  /// Höchstens so viele Seiten in einem Scan.
  int get pageLimit => pdf ? 30 : maxFiles;
}

/// Fertige Datei aus der Vorschau.
typedef ScanFile = ({String name, Uint8List bytes});

/// Vorschau nach dem Scannen (Entwurf 10.12.26, abgenommen): Seiten hoch
/// oder quer wie im Ergebnis, je Seite Drehen und Löschen, Halten und
/// Ziehen zum Sortieren, Name, „Seite dazu“ und „Übernehmen“.
///
/// Gibt die fertigen Dateien zurück (ein PDF oder Einzelbilder), null bei
/// Abbruch. Das Bauen läuft in einem eigenen Isolate (scan_pdf.dart), damit
/// die Seite beim Verkleinern nicht hängt.
class ScanReviewPage extends StatefulWidget {
  const ScanReviewPage({
    super.key,
    required this.initial,
    required this.options,
    required this.scanMore,
  });

  final List<String> initial;
  final ScanUploadOptions options;

  /// Weitere Seiten scannen (höchstens [int] Stück); null = abgebrochen.
  final Future<List<String>?> Function(int limit) scanMore;

  @override
  State<ScanReviewPage> createState() => _ScanReviewPageState();
}

class _ScanReviewPageState extends State<ScanReviewPage> {
  late final List<ScanPage> _pages = [
    for (final p in widget.initial) ScanPage(p),
  ];
  late final _name = TextEditingController(text: widget.options.name);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _room => widget.options.pageLimit - _pages.length;

  Future<void> _more() async {
    if (_busy || _room <= 0) return;
    final more = await widget.scanMore(_room);
    if (!mounted || more == null) return;
    setState(() => _pages.addAll([for (final p in more) ScanPage(p)]));
  }

  Future<void> _take() async {
    if (_busy || _pages.isEmpty) return;
    final t = context.t;
    setState(() => _busy = true);
    final o = widget.options;
    // Punkt am Ende weg, sonst „Englisch 10.12..pdf“.
    final base = (_name.text.trim().isEmpty ? o.name : _name.text.trim())
        .replaceFirst(RegExp(r'\.+$'), '');
    try {
      final pages = [
        for (final p in _pages)
          (bytes: await File(p.path).readAsBytes(), turns: p.turns),
      ];
      final max = o.maxBytes;
      final List<ScanFile>? files;
      if (o.pdf) {
        final r = await _pdfInIsolate(pages, max);
        files = r.fits ? [(name: '$base.pdf', bytes: r.bytes)] : null;
      } else {
        final r = await _imagesInIsolate(pages, max);
        files = r == null
            ? null
            : [
                for (final (i, b) in r.indexed)
                  (
                    name: r.length == 1
                        ? '$base.${o.imageExtension}'
                        : '$base ${i + 1}.${o.imageExtension}',
                    bytes: b,
                  ),
              ];
      }
      if (!mounted) return;
      if (files == null) {
        setState(() => _busy = false);
        _snack(t.scanTooBig);
        return;
      }
      Navigator.of(context).pop(files);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(t.scanFailed);
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final o = widget.options;
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        foregroundColor: k.p.ink,
        title: Text(t.scanTitle, style: k.sheetTitle),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, 0),
                children: [
                  SizedBox(
                    height: Sz.scanThumb + kMinInteractiveDimension + Sp.s,
                    child: ReorderableListView.builder(
                      scrollDirection: Axis.horizontal,
                      buildDefaultDragHandles: false,
                      itemCount: _pages.length,
                      onReorderItem: (from, to) => setState(
                        () => _pages.insert(to, _pages.removeAt(from)),
                      ),
                      itemBuilder: (_, i) =>
                          ReorderableDelayedDragStartListener(
                            key: ValueKey(_pages[i].path),
                            index: i,
                            child: _Thumb(
                              page: _pages[i],
                              number: i + 1,
                              onRotate: _busy
                                  ? null
                                  : () => setState(
                                      () => _pages[i] = _pages[i].rotated(),
                                    ),
                              onDelete: _busy
                                  ? null
                                  : () => setState(() => _pages.removeAt(i)),
                            ),
                          ),
                    ),
                  ),
                  const SizedBox(height: Sp.m),
                  Text(
                    o.pdf
                        ? t.scanPagesPdf(_pages.length)
                        : t.scanPagesImages(_pages.length),
                    style: k.planMeta(k.p.muted),
                  ),
                  if (_pages.length > 1)
                    Text(t.scanSortHint, style: k.planMeta(k.p.muted)),
                  const SizedBox(height: Sp.m),
                  TextField(
                    controller: _name,
                    enabled: !_busy,
                    style: k.body,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: t.scanName,
                      labelStyle: k.planMeta(k.p.muted),
                      filled: true,
                      fillColor: k.p.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Rad.row),
                        borderSide: BorderSide(color: k.p.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Rad.row),
                        borderSide: BorderSide(color: k.p.line),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, Sp.m),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: k.p.ink,
                        side: BorderSide(color: k.p.line),
                        minimumSize: const Size.fromHeight(Sz.button),
                        textStyle: k.tileTitle,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Rad.button),
                        ),
                      ),
                      onPressed: _busy || _room <= 0 ? null : _more,
                      icon: const Icon(Icons.add),
                      label: Text(t.scanAddPage),
                    ),
                  ),
                  const SizedBox(width: Sp.s),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: k.p.strong,
                        foregroundColor: k.p.onStrong,
                        disabledBackgroundColor: k.p.line,
                        disabledForegroundColor: k.p.faint,
                        minimumSize: const Size.fromHeight(Sz.button),
                        textStyle: k.tileTitle,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Rad.button),
                        ),
                      ),
                      onPressed: _busy || _pages.isEmpty ? null : _take,
                      child: _busy
                          ? SizedBox.square(
                              dimension: Sz.navIcon,
                              child: CircularProgressIndicator(
                                strokeWidth: Sz.cellBorder,
                                color: k.p.faint,
                              ),
                            )
                          : Text(t.scanTake),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Eine Seite: Bild wie im Ergebnis gedreht, darunter Nummer, Drehen,
/// Löschen.
class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.page,
    required this.number,
    this.onRotate,
    this.onDelete,
  });

  final ScanPage page;
  final int number;
  final VoidCallback? onRotate;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(right: Sp.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: Sz.scanThumb,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Rad.row),
              child: RotatedBox(
                quarterTurns: page.turns,
                child: Image.file(
                  File(page.path),
                  // Nur so groß wie nötig dekodieren (Speicher bei vielen
                  // Seiten in Kameraauflösung).
                  cacheHeight: (Sz.scanThumb * 3).round(),
                  fit: BoxFit.contain,
                  // Platzhalter, solange das Bild lädt – sonst hätte die
                  // Seite noch keine Breite und die Leiste spränge.
                  frameBuilder: (_, child, frame, sync) =>
                      frame == null && !sync
                      ? Container(width: Sz.scanThumb * 0.7, color: k.p.card)
                      : child,
                  errorBuilder: (_, _, _) => Container(
                    width: Sz.scanThumb * 0.7,
                    color: k.p.card,
                    child: Icon(Icons.broken_image_outlined, color: k.p.faint),
                  ),
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$number', style: k.planMeta(k.p.muted)),
              IconButton(
                tooltip: t.scanRotate,
                onPressed: onRotate,
                icon: Icon(Icons.rotate_right, color: k.p.ink),
              ),
              IconButton(
                tooltip: t.scanDeletePage,
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline, color: k.p.ink),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Auf oberster Ebene: Ein Abschluss in einer Methode schleppt deren
// Kontext (State, BuildContext) mit, und Isolate.run lehnt ihn ab.
Future<ScanPdf> _pdfInIsolate(
  List<({Uint8List bytes, int turns})> pages,
  num? max,
) => Isolate.run(() => buildScanPdf(pages, maxBytes: max));

Future<List<Uint8List>?> _imagesInIsolate(
  List<({Uint8List bytes, int turns})> pages,
  num? max,
) => Isolate.run(() => buildScanImages(pages, maxBytes: max));
