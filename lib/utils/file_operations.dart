import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lanis/generated/l10n.dart';
import 'package:lanis/utils/safe_launch.dart';
import 'package:liblanis/liblanis.dart'
    show
        NetworkException,
        StorageManager,
        TypedSettings,
        lanisDatabaseProvider,
        storageManagerProvider;
import 'package:open_file/open_file.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';

import 'file_icons.dart';
import 'root_nav.dart';
import 'package:lanis/fork_identity.dart';
import 'package:lanis/fork/error_log.dart' show ErrorLog;
import 'package:lanis/fork/login_guard.dart' show guardedLogin;
import 'package:lanis/fork/portal_fault.dart' show FaultKind, portalFault;

Future<String> _downloadRemote(
  BuildContext context,
  String url,
  String filename,
) async {
  final container = ProviderScope.containerOf(context);
  final storage = container.read(storageManagerProvider);
  if (storage == null) return '';
  final account = storage.session.account;
  final db = container.read(lanisDatabaseProvider);
  return downloadWithRelogin(
    storage,
    url,
    filename,
    // Über die Anmeldesperre (login_guard.dart): Ein schon abgelehntes
    // Passwort wird nicht bei jedem Tippen erneut ans Portal geschickt.
    relogin: () => guardedLogin(
      TypedSettings.account(db, account.localId),
      account.password,
      () => storage.session.authenticate(),
    ),
  );
}

/// [downloadRevalidated], bei abgelaufener Sitzung einmal neu anmelden und
/// erneut laden.
///
/// Ursache (Rückmeldung 11.12.26: Bild einer Lehrkraft öffnete erst nach
/// Neustart der App): Endet die Sitzung im Portal, während die App offen
/// ist, antwortet der Datei-Abruf mit einer Umleitung zur Anmeldung (302,
/// StorageManager.downloadFile → NetworkException „status 302“). Die App
/// zeigte nur „Fehler“; erst der Neustart meldete neu an. Mögliche
/// Auslöser: Abmelden desselben Kontos anderswo (`index.php?logout=all` von
/// der Webseite, einem anderen Gerät mit älterer App-Version oder beim
/// Entfernen des Kontos dort; Hintergrundlauf, Kontowechsel und Familie
/// melden seit 9567 nicht mehr ab) oder ein von Android eingefrorener
/// Keep-Alive (session_guard.dart). Welcher es am 11.12.26 war, ist nicht
/// belegt. Kursseiten-Noten machen es schon so (grades_view.dart, reauth).
///
/// Grenze: Nur bei 302 von einer Adresse des Schulportals
/// (*.schulportal.hessen.de), einmal je Abruf – eine Moodle-Umleitung
/// würde sonst eine volle Portal-Anmeldung auslösen und dabei auch die
/// Moodle-Cookies leeren (Prüfbefund 9566). Zeitüberschreitung oder ein
/// abgelehntes Passwort bleiben ein Fehler. Liegt eine ältere Kopie vor,
/// kommt die ohne Neuanmeldung (downloadRevalidated). Laufen gleichzeitig
/// Feed-Abrufe, kann deren eigene Neuanmeldung (jar.deleteAll in
/// session.dart) den zweiten Versuch selten noch einmal scheitern lassen.
Future<String> downloadWithRelogin(
  StorageManager storage,
  String url,
  String filename, {
  required Future<void> Function() relogin,
}) async {
  try {
    return await downloadRevalidated(storage, url, filename);
  } on NetworkException catch (e) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (!e.cause.contains('status 302') ||
        !(host == 'schulportal.hessen.de' ||
            host.endsWith('.schulportal.hessen.de'))) {
      rethrow;
    }
    // Im Fehlerbericht sichtbar, wie oft das vorkommt (Rückmeldung
    // 11.12.26: Ursache des Neustart-Falls war nicht belegbar).
    ErrorLog.instance.notice('datei', 'session-302', {});
    await relogin();
    return downloadRevalidated(storage, url, filename);
  }
}

/// Wie lange eine gespeicherte Datei ohne neuen Abruf geöffnet wird.
const cachedFileMaxAge = Duration(hours: 1);

/// StorageManager.downloadFile, aber eine gespeicherte Kopie älter als
/// [maxAge] wird neu geladen.
///
/// Ursache (Prüfung 27.10.26, liblanis storage/storage_manager.dart:107–109):
/// Die Bibliothek liefert eine einmal geladene Datei für immer aus dem
/// Speicher (Schlüssel: Adresse + Name). Ersetzt eine Lehrkraft die Datei
/// unter derselben Adresse und demselben Namen, sah man weiter die alte –
/// bis zur Bereinigung nach 30 Tagen (pruneOldFiles, lanis_bootstrap.dart).
/// Jetzt: Ist die Kopie älter als [maxAge], wird sie beiseitegelegt und neu
/// geladen; scheitert das (offline, Sitzung weg), kommt die alte Kopie
/// zurück und wird geöffnet.
///
/// Grenze: Innerhalb von [maxAge] nach dem letzten Laden bleibt es bei der
/// gespeicherten Kopie. Das Portal nennt kein Änderungsdatum je Datei, das
/// sich vergleichen ließe.
Future<String> downloadRevalidated(
  StorageManager storage,
  String url,
  String filename, {
  Duration maxAge = cachedFileMaxAge,
  DateTime? now,
}) async {
  final File cached;
  try {
    cached = File(storage.resolvePath(url, filename));
  } catch (_) {
    return storage.downloadFile(url, filename);
  }
  if (!cached.existsSync() ||
      (now ?? DateTime.now()).difference(cached.lastModifiedSync()) <= maxAge) {
    return storage.downloadFile(url, filename);
  }
  final aside = File('${cached.path}.old');
  try {
    if (aside.existsSync()) aside.deleteSync();
    cached.renameSync(aside.path);
  } catch (_) {
    return storage.downloadFile(url, filename);
  }
  try {
    final path = await storage.downloadFile(url, filename);
    try {
      aside.deleteSync();
    } catch (_) {}
    return path;
  } catch (_) {
    try {
      if (cached.existsSync()) cached.deleteSync();
      aside.renameSync(cached.path);
      return cached.path;
    } catch (_) {}
    rethrow;
  }
}

class DownloadableFile {
  String? name;

  /// The size + the unit. Often enclosed with parentheses.
  String? size;

  /// Remote file URL - null if this is a local file
  Uri? url;

  /// Local file path - null if this is a remote file
  String? localPath;

  /// Gets the file extension from either name or local path
  String get extension {
    if (name != null && name!.contains('.')) {
      return name!.split('.').last;
    } else if (localPath != null && localPath!.contains('.')) {
      return localPath!.split('/').last.split('.').last;
    }
    return "";
  }

  /// Create a file info for a remote file.
  ///
  /// Fork (Sicherheitsprüfung 17.10.26): Der Name kommt vom Server (Portal,
  /// Moodle) und wird Teil des Speicherpfads (StorageManager.resolvePath);
  /// [safeFileName] entfernt Pfadanteile wie „../“.
  DownloadableFile({String? name, this.size, this.url})
    : name = name == null ? null : safeFileName(name, 'datei'),
      localPath = null;

  /// Create a file info for a local file
  DownloadableFile.local({String? name, String? size, required String filePath})
    : this.name = name ?? filePath.split('/').last,
      this.size = size,
      this.localPath = filePath,
      this.url = null;

  /// Returns true if this represents a local file
  bool get isLocal => localPath != null;
}

void showFileModal(BuildContext context, DownloadableFile file) {
  showRootModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 22.0),
                    Icon(getIconByFileExtension(file.extension)),
                    const SizedBox(width: 10.0),
                    Expanded(
                      child: Text(
                        file.name ?? AppLocalizations.of(context).unknownFile,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      file.size ?? "",
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(width: 22.0),
                  ],
                ),
                SizedBox(height: 8),
                Divider(),
                MenuItemButton(
                  onPressed: () => {launchFile(context, file, () {})},
                  child: Row(
                    children: [
                      Padding(padding: EdgeInsets.only(left: 10.0)),
                      Icon(Icons.open_in_new),
                      Padding(padding: EdgeInsets.only(right: 8.0)),
                      Text(AppLocalizations.of(context).openFile),
                    ],
                  ),
                ),
                if (!Platform.isIOS && !file.isLocal)
                  (MenuItemButton(
                    onPressed: () => {saveFile(context, file, () {})},
                    child: Row(
                      children: [
                        Padding(padding: EdgeInsets.only(left: 10.0)),
                        Icon(Icons.save_alt_rounded),
                        Padding(padding: EdgeInsets.only(right: 8.0)),
                        Text(AppLocalizations.of(context).saveFile),
                      ],
                    ),
                  )),
                if (!Platform.isLinux)
                  (MenuItemButton(
                    onPressed: () => {shareFile(context, file, () {})},
                    child: Row(
                      children: [
                        Padding(padding: EdgeInsets.only(left: 10.0)),
                        Icon(Icons.share_rounded),
                        Padding(padding: EdgeInsets.only(right: 8.0)),
                        Text(AppLocalizations.of(context).shareFile),
                      ],
                    ),
                  )),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Ladedialog zeigen; die Rückgabe schließt ihn höchstens einmal.
///
/// Ursache (Prüfbefund 9566 für Öffnen, 12.12.26 für Speichern/Teilen):
/// Warf nach dem Schließen noch etwas (Öffnen, Teilen-Fenster schon offen,
/// callback), schloss catchError erneut – und traf dann eine andere Route
/// des Root-Navigators (Datei-Blatt, „Nachricht schreiben“ samt Entwurf).
/// Schließt der Nutzer den Dialog mit Zurück, schließt ihn die App nicht
/// noch einmal. Kursseiten im Reiter-Navigator (pushInTab) betraf das nicht.
VoidCallback _showLoading(BuildContext context, String? size) {
  var loading = true;
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) => downloadDialog(context, size),
  ).whenComplete(() => loading = false);
  return () {
    if (loading && context.mounted) popRootDialog(context);
    loading = false;
  };
}

/// Abgehängter [context]: nichts tun, aber im Fehlerprotokoll vermerken.
///
/// Sicherheitsnetz nach Fehlerbericht 23 (9565, „_TypeError“ in
/// StatefulElement.state über showDialog → Navigator.of): Die Kursseite
/// reichte den Context der abgebauten Liste herein. Die Ursache ist mit
/// openCourseDetail (live_courses_page.dart) behoben; kommt ein solcher Weg
/// wieder, stürzt die App nicht ab, und der Bericht zeigt „context-weg“.
/// Grenze: Das Tippen bleibt dann ohne Wirkung.
bool _detached(BuildContext context, String what) {
  if (context.mounted) return false;
  ErrorLog.instance.notice('datei', 'context-weg-$what', {});
  return true;
}

void launchFile(
  BuildContext context,
  DownloadableFile file,
  Function callback,
) {
  if (_detached(context, 'open')) return;
  final String filename = file.name ?? AppLocalizations.of(context).unknownFile;

  if (file.isLocal) {
    // For local files, open directly
    // Fork (Nachprüfung 09.12.26): Fehler abfangen – open_file wirft bei
    // einem Pfad außerhalb der freigegebenen Ordner (res/xml/filepaths.xml,
    // nur Zwischenspeicher) eine PlatformException statt eines Ergebnisses.
    OpenFile.open(file.localPath)
        .catchError(
          (Object e) => OpenResult(type: ResultType.error, message: '$e'),
        )
        .then((result) {
          //sketchy, but "open_file" left us no other choice
          if (result.message.contains("No APP found to open this file") &&
              context.mounted) {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text("${AppLocalizations.of(context).error}!"),
                icon: const Icon(Icons.error),
                content: Text(AppLocalizations.of(context).noAppToOpen),
                actions: [
                  FilledButton(
                    child: Text(AppLocalizations.of(context).ok),
                    onPressed: () {
                      popRootDialog(context);
                    },
                  ),
                ],
              ),
            );
          } else if (result.type != ResultType.done && context.mounted) {
            // Fork (Nachprüfung 9562): Andere Fehler (z. B. Pfad nicht
            // freigegeben) nicht still schlucken.
            showDialog(
              context: context,
              builder: (context) => errorDialog(context),
            );
          }
          callback();
        });
    return;
  }

  // For remote files, download then open
  final closeLoading = _showLoading(context, file.size);

  _downloadRemote(context, file.url.toString(), filename)
      .then((filepath) async {
        closeLoading();

        if (filepath == "" && context.mounted) {
          showDialog(
            context: context,
            builder: (context) => errorDialog(context),
          );
        } else {
          // Fehler beim Öffnen selbst hier abfangen und als Ergebnis
          // behandeln (Fehlerdialog unten), statt im catchError zu landen.
          final result = await OpenFile.open(filepath).catchError(
            (Object e) => OpenResult(type: ResultType.error, message: '$e'),
          );
          //sketchy, but "open_file" left us no other choice
          if (result.message.contains("No APP found to open this file") &&
              context.mounted) {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text("${AppLocalizations.of(context).error}!"),
                icon: const Icon(Icons.error),
                content: Text(AppLocalizations.of(context).noAppToOpen),
                actions: [
                  FilledButton(
                    child: Text(AppLocalizations.of(context).ok),
                    onPressed: () {
                      popRootDialog(context);
                    },
                  ),
                ],
              ),
            );
          } else if (result.type != ResultType.done) {
            // Nur die Art (ErrorLog: nie Text oder Pfade aus Portal/Datei).
            ErrorLog.instance.notice('datei', 'open-${result.type.name}', {});
            if (context.mounted) {
              showDialog(
                context: context,
                builder: (context) => errorDialog(context),
              );
            }
          }
          callback();
        }
      })
      .catchError((Object e, StackTrace st) {
        // Ins Protokoll, damit der nächste Bericht die Ursache zeigt (302,
        // Anmeldung, Datei) statt nur „Fehler“ (Rückmeldung 11.12.26). Wie
        // bei der Familie (family.dart) ohne Funkloch, Portalstörung und
        // abgelehntes Passwort – die sind kein Fehler der App.
        if (portalFault(e).kind == FaultKind.other) {
          ErrorLog.instance.record('datei', e, st);
        }
        closeLoading();
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (context) => errorDialog(context),
          );
        }
      });
}

void saveFile(BuildContext context, DownloadableFile file, Function callback) {
  if (_detached(context, 'save')) return;
  const platform = MethodChannel('io.github.lanis-mobile/storage');
  final String filename = file.name ?? AppLocalizations.of(context).unknownFile;

  // Ergebnis der Plattform: "ok" | "cancel" | "error" (MainActivity.kt,
  // pendingSave). Ursache (Prüfbefund 12.12.26): Vorher kam nie eine
  // Antwort, Schreibfehler blieben unsichtbar.
  Future<void> save(String path) async {
    final answer = await platform.invokeMethod<String>('saveFile', {
      'fileName': filename,
      'mimeType': lookupMimeType(path) ?? "*/*",
      'filePath': path,
    });
    if (answer == 'error') {
      ErrorLog.instance.notice('datei', 'save-error', {});
      if (context.mounted) {
        showDialog(context: context, builder: (c) => errorDialog(c));
      }
      return;
    }
    callback();
  }

  if (file.isLocal) {
    // For local files, just save directly
    save(file.localPath!).catchError((Object e, StackTrace st) {
      ErrorLog.instance.record('datei', e, st);
      if (context.mounted) {
        showDialog(context: context, builder: (c) => errorDialog(c));
      }
    });
    return;
  }

  // For remote files, download then save
  final closeLoading = _showLoading(context, file.size);

  _downloadRemote(context, file.url.toString(), filename)
      .then((filepath) async {
        closeLoading();
        if (filepath == "") {
          if (context.mounted) {
            showDialog(
              context: context,
              builder: (context) => errorDialog(context),
            );
          }
          return;
        }
        await save(filepath);
      })
      .catchError((Object e, StackTrace st) {
        if (portalFault(e).kind == FaultKind.other) {
          ErrorLog.instance.record('datei', e, st);
        }
        closeLoading();
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (context) => errorDialog(context),
          );
        }
      });
}

void shareFile(BuildContext context, DownloadableFile file, Function callback) {
  if (_detached(context, 'share')) return;
  final String filename = file.name ?? AppLocalizations.of(context).unknownFile;

  if (file.isLocal) {
    // For local files, share directly
    Share.shareXFiles([XFile(file.localPath!)]).then((_) {
      callback();
    });
    return;
  }

  // For remote files, download then share
  final closeLoading = _showLoading(context, file.size);

  _downloadRemote(context, file.url.toString(), filename)
      .then((filepath) async {
        closeLoading();
        if (filepath == "") {
          if (context.mounted) {
            showDialog(
              context: context,
              builder: (context) => errorDialog(context),
            );
          }
          return;
        }
        await Share.shareXFiles([XFile(filepath)]);
        callback();
      })
      .catchError((Object e, StackTrace st) {
        if (portalFault(e).kind == FaultKind.other) {
          ErrorLog.instance.record('datei', e, st);
        }
        closeLoading();
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (context) => errorDialog(context),
          );
        }
      });
}

AlertDialog errorDialog(BuildContext context) => AlertDialog(
  title: Text("${AppLocalizations.of(context).error}!"),
  icon: const Icon(Icons.error),
  content: Text(AppLocalizations.of(context).reportError),
  actions: [
    TextButton(
      onPressed: () {
        safeLaunchUrl(Uri.parse(forkIssuesUrl), context: context);
      },
      child: const Text("GitHub"),
    ),
    FilledButton(
      child: Text(AppLocalizations.of(context).ok),
      onPressed: () {
        popRootDialog(context);
      },
    ),
  ],
);

AlertDialog downloadDialog(BuildContext context, String? fileSize) =>
    AlertDialog(
      title: Text(
        [
          AppLocalizations.of(context).downloading,
          if (fileSize != null && fileSize.isNotEmpty) fileSize,
        ].join(' '),
      ),
      content: const Center(
        heightFactor: 1.1,
        child: CircularProgressIndicator(),
      ),
    );

Future<File> moveFile(String originPath, String targetPath) async {
  final originFile = File.fromUri(Uri.file(originPath));
  try {
    return await originFile.rename(targetPath);
  } on FileSystemException catch (_) {
    final newFile = await originFile.copy(targetPath);
    await originFile.delete();
    return newFile;
  }
}

/// Dateiname ohne Pfadanteile und Steuerzeichen; leer, „.“ oder „..“ →
/// [fallback]. Siehe [DownloadableFile] (Fork, Sicherheitsprüfung 17.10.26).
String safeFileName(String raw, String fallback) {
  var n = raw.replaceAll('\\', '/').split('/').last;
  n = n.replaceAll(RegExp(r'[\x00-\x1f]'), '').trim();
  if (n.isEmpty || n == '.' || n == '..') return fallback;
  return n;
}
