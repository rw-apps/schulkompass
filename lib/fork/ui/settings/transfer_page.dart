import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../error_log.dart';
import '../../l10n/l10n.dart';
import '../../mensa.dart' show mensaSameHost;
import '../../mensa_catalog.dart' show mensaCatererForUrl;
import '../../settings_transfer.dart';
import '../kit.dart';
import '../live/live_data.dart' show settingsRevision;

/// „Eingaben übertragen“: Datei mit den Eingaben aller Konten senden bzw.
/// auf diesem Gerät übernehmen (settings_transfer.dart).
///
/// Ursache Datei statt QR-Code: Ein QR-Code braucht zum Lesen die Kamera
/// und ein weiteres Paket; die Datei geht über jeden Messenger, Mail oder
/// Quick Share und reicht, weil sich die Eingaben selten ändern.
class TransferPage extends ConsumerStatefulWidget {
  const TransferPage({super.key});

  @override
  ConsumerState<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends ConsumerState<TransferPage> {
  bool _busy = false;

  /// Datei zum Teilen; liegt unverschlüsselt im Zwischenspeicher. Ursache
  /// (Prüfung 27.10.26): Sie blieb dort nach dem Teilen liegen – mit
  /// Lehrernamen, Klasse, Mensa-Adressen aller Konten. Jetzt gelöscht beim
  /// Verlassen der Seite und vor jedem neuen Senden, wie anon_export_page.
  /// Grenze: Nicht direkt nach dem Teilen – manche Ziel-Apps lesen die
  /// Datei erst, nachdem das Teilen-Fenster schon zurückgekehrt ist.
  File? _file;

  void _deleteFile() {
    try {
      _file?.deleteSync();
    } catch (_) {}
    _file = null;
  }

  @override
  void dispose() {
    _deleteFile();
    super.dispose();
  }

  Future<List<AccountSummary>> _accounts() => ref.read(accountsProvider.future);

  Future<void> _send() async {
    final t = context.t;
    setState(() => _busy = true);
    try {
      final accounts = await _accounts();
      final values = collectTransferValues(
        ref.read(lanisDatabaseProvider),
        accounts,
      );
      final dir = await getTemporaryDirectory();
      _deleteFile();
      final f = File('${dir.path}/schulportal-eingaben.json');
      _file = f;
      await f.writeAsString(
        buildTransfer(
          values,
          now: DateTime.now(),
          names: collectTransferNames(accounts),
        ),
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/json')],
          subject: t.transferTitle,
          text: t.transferShareText,
        ),
      );
    } catch (e, st) {
      ErrorLog.instance.record('fork/eingaben-senden', e, st);
      _snack(t.transferFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive() async {
    final t = context.t;
    String text;
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      final path = files.firstOrNull?.path;
      if (path == null) return;
      text = await File(path).readAsString();
    } catch (e, st) {
      ErrorLog.instance.record('fork/eingaben-lesen', e, st);
      _snack(t.transferFailed);
      return;
    }
    final data = parseTransfer(text);
    if (data == null) {
      _snack(t.transferNotOurs);
      return;
    }
    final accounts = await _accounts();
    final byKey = {
      for (final a in accounts) transferAccountKey(a.schoolID, a.username): a,
    };
    final matched = [
      for (final k in data.keys)
        if (byKey[k] != null && data[k]!.isNotEmpty) byKey[k]!,
    ];
    final skipped = data.keys.where((k) => byKey[k] == null).length;
    if (!mounted) return;
    if (matched.isEmpty) {
      _snack(t.transferNoMatch);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.transferApplyTitle),
        content: Text(
          [
            t.transferApplyText(
              matched
                  .map(
                    (a) =>
                        a.schoolName.isEmpty ? '${a.schoolID}' : a.schoolName,
                  )
                  .join(', '),
            ),
            if (skipped > 0) t.transferSkipped(skipped),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t.transferApply),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final db = ref.read(lanisDatabaseProvider);
    // Neue Essensseite einzeln bestätigen (Entwurf haertung, Abnahme
    // 09.12.26; confirmMensaChanges).
    final skipMensaFor = await confirmMensaChanges(context, db, data, matched);
    if (skipMensaFor == null || !mounted) return;
    applyTransferValues(db, data, matched, skipMensaFor: skipMensaFor);
    settingsRevision.value++;
    _snack(t.transferDone);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        surfaceTintColor: k.p.bg,
        title: Text(t.transferTitle, style: k.section),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, Sp.xl),
        children: [
          Text(t.transferIntro, style: k.body),
          const SizedBox(height: Sp.m),
          Text(t.transferWhat, style: k.meta),
          const SizedBox(height: Sp.xl),
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            style: FilledButton.styleFrom(
              backgroundColor: k.p.strong,
              foregroundColor: k.p.onStrong,
              minimumSize: const Size.fromHeight(Sz.button),
            ),
            icon: const Icon(Icons.ios_share),
            label: Text(t.transferSend),
          ),
          const SizedBox(height: Sp.m),
          OutlinedButton.icon(
            onPressed: _busy ? null : _receive,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(Sz.button),
              side: BorderSide(color: k.p.line),
              foregroundColor: k.p.ink,
            ),
            icon: const Icon(Icons.file_download_outlined),
            label: Text(t.transferReceive),
          ),
          const SizedBox(height: Sp.l),
          Text(t.transferLimit, style: k.meta),
        ],
      ),
    );
  }
}

/// Neue Essensseiten bestätigen (transferMensaChanges); Rückgabe: Konten,
/// deren Essensseite bleibt (applyTransferValues skipMensaFor), null = Seite
/// verlassen. Für Eingaben-Datei, Geräteübertragung und Sicherung.
/// Ursache Rückfrage (Prüfbefund 12.12.26): Die Übertragung per QR-Code
/// übernahm Essensseiten ohne Rückfrage – wer den ersten Code abfotografiert,
/// hätte eigene Daten unterschieben können (nachgemachte Anmeldeseite des
/// Caterers); der Prüfcode belegt nur dem alten Gerät den Schlüssel des
/// neuen. Eine Änderung: Einzelfenster (Entwurf haertung, Abnahme
/// 09.12.26); mehrere: ein Sammelfenster ([MensaChangesDialog], Wunsch
/// 12.12.26 – vorher ein Fenster je Konto beim Umzug auf ein leeres Handy).
Future<Set<String>?> confirmMensaChanges(
  BuildContext context,
  LanisDatabase db,
  Map<String, Map<String, String>> data,
  List<AccountSummary> matched,
) async {
  final changes = transferMensaChanges(db, data, matched);
  if (changes.isEmpty) return {};
  if (!context.mounted) return null;
  String keyOf(MensaChange ch) =>
      transferAccountKey(ch.account.schoolID, ch.account.username);
  if (changes.length > 1) {
    final taken = await showDialog<Set<int>>(
      context: context,
      builder: (_) => MensaChangesDialog(changes: changes),
    );
    return {
      for (final (i, ch) in changes.indexed)
        if (taken == null || !taken.contains(i)) keyOf(ch),
    };
  }
  final ch = changes.single;
  final t = context.t;
  final take = await showDialog<bool>(
    context: context,
    builder: (c) {
      final k = Kit.of(c);
      return AlertDialog(
        title: Text(t.transferMensaTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Benutzername dazu: zwei Konten derselben Schule wären sonst
            // nicht zu unterscheiden (Nachprüfung 9556).
            Text(mensaAccountLine(ch.account), style: k.body),
            if (ch.before.isNotEmpty) ...[
              const SizedBox(height: Sp.s),
              Text(t.transferMensaBefore, style: k.meta),
              Text(ch.before.join(', '), style: k.body),
            ],
            const SizedBox(height: Sp.xs),
            Text(t.transferMensaNew, style: k.meta),
            Text(ch.after.join(', '), style: k.boxStrong(k.p.change)),
            const SizedBox(height: Sp.s),
            Text(t.transferMensaOnlyOwn, style: k.meta),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t.transferMensaKeep),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t.transferApply),
          ),
        ],
      );
    },
  );
  return {if (take != true) keyOf(ch)};
}

typedef MensaChange = ({
  AccountSummary account,
  List<String> before,
  List<String> after,
});

/// „Benutzername · Schule“ (Schulnummer, wenn der Name fehlt).
String mensaAccountLine(AccountSummary a) =>
    '${a.username} · ${a.schoolName.isEmpty ? '${a.schoolID}' : a.schoolName}';

/// Caterer aus der Liste (mensa_catalog.dart) zu einer Seite
/// („https://host“), null = unbekannt. Verlangt denselben Host bis auf
/// „www.“ (mensaSameHost). Ursache (Nachprüfung 9571):
/// MensaCaterer.matches vergleicht nur die Hauptdomain (mensaSameSite) –
/// eine andere Unterdomain derselben Plattform wäre sonst als „bekannt“
/// vorab angehakt worden. Grenze: Mandanten einer geteilten Plattform
/// (prefix) erkennt der Host allein nicht – sie gelten als unbekannt.
/// Beleg: mensa_changes_dialog_test.dart „echter Katalog“.
String? knownMensaCaterer(String site) {
  final c = mensaCatererForUrl(site);
  return c != null && c.prefix == null && mensaSameHost(c.url, site)
      ? c.name
      : null;
}

/// Sammelfenster für mehrere neue Essensseiten (Wunsch 12.12.26): je Konto
/// ein Häkchen. Vorab angehakt nur, wenn alle neuen Seiten des Kontos in
/// der Caterer-Liste stehen; unbekannte Seiten muss man selbst anhaken
/// (Schutz vor nachgemachten Anmeldeseiten, siehe [confirmMensaChanges]).
/// Rückgabe (pop): Nummern der angehakten Konten; Zurück = keine.
class MensaChangesDialog extends StatefulWidget {
  const MensaChangesDialog({
    super.key,
    required this.changes,
    this.catererOf = knownMensaCaterer,
  });

  final List<MensaChange> changes;
  final String? Function(String site) catererOf;

  @override
  State<MensaChangesDialog> createState() => _MensaChangesDialogState();
}

class _MensaChangesDialogState extends State<MensaChangesDialog> {
  bool _known(MensaChange ch) =>
      ch.after.every((s) => widget.catererOf(s) != null);

  late final Set<int> _taken = {
    for (final (i, ch) in widget.changes.indexed)
      if (_known(ch)) i,
  };

  static String _host(String site) =>
      site.replaceFirst(RegExp(r'^https?://'), '');

  // Zwei Gruppen statt Vermerk je Zeile (Rückmeldung 12.12.26: „nicht ganz
  // klar, was bekannt ist“): oben Seiten aus der Caterer-Liste (angehakt),
  // unten unbekannte mit Warnzeichen (nicht angehakt).
  Widget _row(Kit k, int i, MensaChange ch) {
    String line(String s) => switch (widget.catererOf(s)) {
      final n? => '$n · ${_host(s)}',
      null => _host(s),
    };
    void toggle() =>
        setState(() => _taken.contains(i) ? _taken.remove(i) : _taken.add(i));
    // MergeSemantics: Der Screenreader liest Häkchen und Konto zusammen
    // (Nachprüfung 9571).
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(Rad.row),
        onTap: toggle,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: _taken.contains(i),
              activeColor: k.p.strong,
              checkColor: k.p.onStrong,
              onChanged: (_) => toggle(),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Sp.s),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mensaAccountLine(ch.account), style: k.body),
                    for (final s in ch.after) Text(line(s), style: k.meta),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final rows = widget.changes.indexed;
    final known = [
      for (final r in rows)
        if (_known(r.$2)) r,
    ];
    final unknown = [
      for (final r in rows)
        if (!_known(r.$2)) r,
    ];
    Widget head(String text, {IconData? icon}) => Padding(
      padding: const EdgeInsets.fromLTRB(Sp.s, Sp.m, 0, Sp.xxs),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: Sz.iconSmall, color: k.p.cancel.strong),
            const SizedBox(width: Sp.xs),
          ],
          Expanded(child: Text(text, style: k.cardSection)),
        ],
      ),
    );
    return AlertDialog(
      title: Text(t.transferMensaTitleMany),
      contentPadding: const EdgeInsets.fromLTRB(Sp.s, 0, Sp.l, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (known.isNotEmpty) ...[
              head(t.transferMensaKnown),
              for (final (i, ch) in known) _row(k, i, ch),
            ],
            if (unknown.isNotEmpty) ...[
              head(t.transferMensaUnknown, icon: Icons.warning_amber_rounded),
              Padding(
                padding: const EdgeInsets.only(left: Sp.s),
                child: Text(t.transferMensaUnknownHint, style: k.meta),
              ),
              for (final (i, ch) in unknown) _row(k, i, ch),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, <int>{}),
          child: Text(t.transferMensaKeepAll),
        ),
        FilledButton(
          onPressed: _taken.isEmpty
              ? null
              : () => Navigator.pop(context, {..._taken}),
          child: Text(t.transferApply),
        ),
      ],
    );
  }
}
