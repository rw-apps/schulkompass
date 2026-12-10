import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../utils/logger.dart';
import '../l10n/l10n.dart';
import '../ui/nav.dart' show KeepOnLaunch;
import '../ui/kit.dart';
import 'scan_pdf.dart';

/// Was die Abgabe annimmt und wie das Ergebnis heißen soll
/// (upload_page.dart scanOptionsFor baut es aus UploadInfo).
class ScanUploadOptions {
  const ScanUploadOptions({
    required this.pdf,
    required this.imageExtension,
    required this.maxFiles,
    required this.name,
    this.maxBytes,
    this.taken = const {},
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

  /// Schon gewählte Dateinamen der Abgabe – ein neuer bekommt „ (2)“.
  /// Ursache (Nachprüfung 10.12.26): Zwei Aufnahmen am selben Tag hießen
  /// gleich, und upload_page.dart lehnte die zweite erst nach dem Bauen ab.
  final Set<String> taken;

  /// Höchstens so viele Seiten. 30 für ein PDF: mehr dauert auf dem Handy
  /// zu lange und passt selten unter die Größengrenze.
  int get pageLimit => pdf ? 30 : maxFiles;
}

/// Fertige Datei aus der Vorschau.
typedef ScanFile = ({String name, Uint8List bytes});

/// Warum das Bauen scheiterte.
enum ScanBuildError { unreadable, tooBig, imageTooBig }

class ScanBuildException implements Exception {
  const ScanBuildException(this.error);
  final ScanBuildError error;
}

/// Dateiname ohne Pfadzeichen und ohne Punkt am Ende (sonst
/// „Englisch 10.12..pdf“); leer → [fallback]. Ein „/“ (z. B. „Deutsch/
/// Ethik“) wird zu „-“, statt den Namen abzuschneiden. Höchstens 60
/// Zeichen wie safeFileName (fork/ui/file_open.dart).
String scanBaseName(String raw, String fallback) {
  String clean(String s) {
    final c = s.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '-').trim();
    final short = c.characters.take(60).toString();
    return short.replaceFirst(RegExp(r'[.\s]+$'), '');
  }

  final a = clean(raw);
  if (a.isNotEmpty) return a;
  final b = clean(fallback);
  return b.isEmpty ? 'Abgabe' : b;
}

/// [base].[ext], bei Kollision mit [taken] „ (2)“, „ (3)“ …
String uniqueScanName(String base, String ext, Set<String> taken) {
  var name = '$base.$ext';
  for (var i = 2; taken.contains(name); i++) {
    name = '$base ($i).$ext';
  }
  return name;
}

/// Dateien aus den Seiten bauen – Seite für Seite in einem Isolate
/// (scan_pdf.dart encodeScanPage), damit nie alle Seiten gleichzeitig als
/// Bild im Speicher liegen und die Oberfläche nicht hängt. Wird es zu
/// groß, schätzt die zweite Runde die passende Stufe (pickLevel) statt
/// alle durchzuprobieren. [progress] meldet (fertig, gesamt).
///
/// Wirft [ScanBuildException].
Future<List<ScanFile>> buildScanFiles(
  List<ScanPage> pages,
  ScanUploadOptions o,
  String base, {
  void Function(int done, int total)? progress,
}) async {
  final max = o.maxBytes;
  final last = scanLevels.length - 1;
  Future<ScanJpeg> page(ScanPage p, int level) async {
    final (side, quality, _) = scanLevels[level];
    final r = await _encodeInIsolate(p.path, p.turns, side, quality);
    if (r == null) throw const ScanBuildException(ScanBuildError.unreadable);
    return r;
  }

  int next(int level, int size, num max) =>
      level == 0 ? pickLevel(size, max).clamp(1, last) : level + 1;

  if (o.pdf) {
    var level = 0;
    while (true) {
      final jpgs = <ScanJpeg>[];
      for (final (i, p) in pages.indexed) {
        progress?.call(i, pages.length);
        jpgs.add(await page(p, level));
      }
      progress?.call(pages.length, pages.length);
      final pdf = await _pdfInIsolate(jpgs);
      if (max == null || pdf.length <= max) {
        return [(name: uniqueScanName(base, 'pdf', o.taken), bytes: pdf)];
      }
      if (level == last) throw const ScanBuildException(ScanBuildError.tooBig);
      level = next(level, pdf.length, max);
    }
  }

  final out = <ScanFile>[];
  final taken = {...o.taken};
  for (final (i, p) in pages.indexed) {
    progress?.call(i, pages.length);
    var level = 0;
    var jpg = await page(p, level);
    while (max != null && jpg.bytes.length > max) {
      if (level == last) {
        throw const ScanBuildException(ScanBuildError.imageTooBig);
      }
      level = next(level, jpg.bytes.length, max);
      jpg = await page(p, level);
    }
    final name = uniqueScanName(
      pages.length == 1 ? base : '$base ${i + 1}',
      o.imageExtension,
      taken,
    );
    taken.add(name);
    out.add((name: name, bytes: jpg.bytes));
  }
  progress?.call(pages.length, pages.length);
  return out;
}

// Auf oberster Ebene: Ein Abschluss in einer Methode schleppt deren
// Kontext (State, BuildContext) mit, und Isolate.run lehnt ihn ab.
Future<ScanJpeg?> _encodeInIsolate(
  String path,
  int turns,
  int side,
  int quality,
) => Isolate.run(() => encodeScanPage(path, turns, side, quality));

Future<Uint8List> _pdfInIsolate(List<ScanJpeg> pages) =>
    Isolate.run(() => assembleScanPdf(pages));

/// Vorschau nach dem Fotografieren (Entwurf 10.12.26, abgenommen; ohne
/// Google-Scanner, Entscheidung 10.12.26): Seiten hoch oder quer wie im
/// Ergebnis, je Seite Drehen und Löschen, Halten und Ziehen am Bild zum
/// Sortieren, Name, „Seite dazu“ und „Übernehmen“.
///
/// Gibt die fertigen Dateien zurück (ein PDF oder Einzelbilder), null bei
/// Abbruch.
class ScanReviewPage extends StatefulWidget {
  const ScanReviewPage({
    super.key,
    required this.initial,
    required this.options,
    required this.addPage,
  });

  final List<String> initial;
  final ScanUploadOptions options;

  /// Eine weitere Seite fotografieren; null = abgebrochen.
  final Future<String?> Function() addPage;

  @override
  State<ScanReviewPage> createState() => _ScanReviewPageState();
}

class _ScanReviewPageState extends State<ScanReviewPage> with KeepOnLaunch {
  /// Ein Tipp im Widget oder auf eine Benachrichtigung schließt sonst die
  /// Vorschau samt Fotos (nav.dart closeForLaunch nimmt pop, PopScope
  /// greift nicht). Ab der ersten Seite bleibt sie (Nachprüfung 9562).
  @override
  bool get keepOnLaunch => _busy || _pages.isNotEmpty;

  late final List<ScanPage> _pages = [
    for (final p in widget.initial) ScanPage(p),
  ];
  late final _name = TextEditingController(text: widget.options.name);
  bool _busy = false;
  bool _adding = false;
  (int, int)? _progress;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _room => widget.options.pageLimit - _pages.length;

  Future<void> _more() async {
    if (_busy || _adding || _room <= 0) return;
    setState(() => _adding = true);
    try {
      final p = await widget.addPage();
      if (!mounted || p == null) return;
      setState(() => _pages.add(ScanPage(p)));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _take() async {
    if (_busy || _adding || _pages.isEmpty) return;
    final t = context.t;
    final o = widget.options;
    setState(() => _busy = true);
    try {
      final files = await buildScanFiles(
        List.of(_pages),
        o,
        scanBaseName(_name.text, o.name),
        progress: (d, n) {
          if (mounted) setState(() => _progress = (d, n));
        },
      );
      if (!mounted) return;
      Navigator.of(context).pop(files);
    } on ScanBuildException catch (e) {
      if (!mounted) return;
      _snack(switch (e.error) {
        ScanBuildError.unreadable => t.scanFailed,
        ScanBuildError.tooBig => t.scanTooBig,
        ScanBuildError.imageTooBig => t.scanImageTooBig,
      });
    } catch (e) {
      logger.w('Scan build failed: ${e.runtimeType}');
      if (mounted) _snack(t.scanFailed);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  /// Ab 2 Seiten erst fragen (Entscheidung 10.12.26): Eine versehentliche
  /// Zurück-Geste löschte sonst alle Fotos ohne Rückfrage.
  Future<void> _leave() async {
    if (_busy) return;
    final k = Kit.of(context);
    final t = context.t;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.scanDiscardQuestion, style: k.sheetTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t.cancel, style: k.link),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t.scanDiscard, style: k.link),
          ),
        ],
      ),
    );
    if (discard == true && mounted && !_busy) Navigator.of(context).pop();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final o = widget.options;
    final progress = _progress;
    // Während des Bauens nicht verlassen (Nachprüfung 10.12.26): Die Seite
    // schlösse, das Bauen liefe ungesehen weiter.
    return PopScope(
      canPop: !_busy && _pages.length < 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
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
                        itemBuilder: (_, i) => _Thumb(
                          key: ValueKey(_pages[i].path),
                          page: _pages[i],
                          index: i,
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
                padding: const EdgeInsets.fromLTRB(
                  Sp.page,
                  Sp.s,
                  Sp.page,
                  Sp.m,
                ),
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
                        onPressed: _busy || _adding || _room <= 0
                            ? null
                            : _more,
                        icon: const Icon(Icons.add_a_photo_outlined),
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
                        onPressed: _busy || _adding || _pages.isEmpty
                            ? null
                            : _take,
                        child: Text(
                          !_busy
                              ? t.scanTake
                              : progress == null
                              ? '…'
                              : t.scanProgress(
                                  progress.$1 < progress.$2
                                      ? progress.$1 + 1
                                      : progress.$2,
                                  progress.$2,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Eine Seite: Bild wie im Ergebnis gedreht, darunter Nummer, Drehen,
/// Löschen. Gezogen wird nur am Bild – sonst startete langes Drücken auf
/// „Drehen“ zugleich das Ziehen (Nachprüfung 10.12.26).
class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.page,
    required this.index,
    this.onRotate,
    this.onDelete,
  });

  final ScanPage page;
  final int index;
  final VoidCallback? onRotate;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final cache = (Sz.scanThumb * MediaQuery.devicePixelRatioOf(context))
        .round();
    return Padding(
      padding: const EdgeInsets.only(right: Sp.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReorderableDelayedDragStartListener(
            index: index,
            // Während des Bauens nicht sortieren: Gebaut wird die Reihenfolge
            // vom Tipp auf „Übernehmen“, die Anzeige wiche sonst ab.
            enabled: onRotate != null,
            child: SizedBox(
              height: Sz.scanThumb,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Rad.row),
                child: RotatedBox(
                  quarterTurns: page.turns,
                  child: Image.file(
                    File(page.path),
                    // Nur so groß wie nötig dekodieren (Speicher bei vielen
                    // Seiten in Kameraauflösung).
                    // Gedreht (ungerade Viertel) wird die Bildbreite zur
                    // Höhe – dann die Breite begrenzen, sonst wäre die
                    // Vorschau hochskaliert und unscharf.
                    cacheHeight: page.turns.isOdd ? null : cache,
                    cacheWidth: page.turns.isOdd ? cache : null,
                    fit: BoxFit.contain,
                    // Beim Drehen ändern sich die Decode-Maße, das Bild wird
                    // neu geladen – das alte bleibt bis dahin stehen, sonst
                    // spränge die Leiste (Nachprüfung 10.12.26).
                    gaplessPlayback: true,
                    // Platzhalter, solange das Bild lädt – sonst hätte die
                    // Seite noch keine Breite und die Leiste spränge.
                    frameBuilder: (_, child, frame, sync) =>
                        frame == null && !sync
                        ? Container(
                            width: Sz.scanThumbWidth,
                            height: Sz.scanThumb,
                            color: k.p.card,
                          )
                        : child,
                    errorBuilder: (_, _, _) => Container(
                      width: Sz.scanThumbWidth,
                      height: Sz.scanThumb,
                      color: k.p.card,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: k.p.faint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${index + 1}', style: k.planMeta(k.p.muted)),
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
