import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:lanis/utils/safe_launch.dart';

import '../../error_log.dart';
import '../../l10n/l10n.dart';
import '../../mensa_store.dart' show forgetMensaOwners;
import '../../school_apps.dart';
import '../file_open.dart';
import '../kid_chips.dart';
import '../kit.dart';
import '../pinned_page.dart';
import '../portal_link.dart';

/// Ein Angebot der Schule (school_apps.dart) in der App, angemeldet mit dem
/// Konto des Kindes und direkt auf seiner Seite.
///
/// Ursache (Wunsch 14.11.26): Wahltool, Videokonferenz, Kurswahl und die
/// fremden Angebote sollten aus der App erreichbar sein. liblanis liefert
/// nur eine Anmeldeadresse, die auf der Startseite landet
/// (Session.getLoginURL); deshalb hier in zwei Schritten: anmelden, dann –
/// sobald das Portal geladen ist – die Seite des Angebots.
///
/// Fremde Angebote (bettermarks u. Ä.) bleiben seit 09.12.26 in der App.
/// Ursache (Rückmeldung 09.12.26): Gab die Seite sie an Chrome ab, fragte
/// der Anbieter dort beim Schulportal nach, wer angemeldet ist – Chrome
/// kannte aber nur die zuletzt dort benutzte Schule (eines anderen Kindes)
/// und zeigte deren Anmeldeseite. Die Anmeldung des gewählten Kindes steckt
/// nur in dieser Ansicht. Damit die Ansicht nichts verliert, was der
/// Browser kann: Downloads lädt die App mit denselben Cookies selbst
/// ([_download]), „Datei auswählen“ öffnet die Auswahl des Geräts
/// (flutter_inappwebview eingebaut), neue Fenster öffnen sich hier
/// ([InAppWebView.onCreateWindow]). Die Kinder trennt [claimPortalWeb].
/// Google erlaubt die Anmeldung in eingebetteten Ansichten nicht – solche
/// Links gehen mit Hinweis an den Browser ([PortalNav.google]).
///
/// Fehler gehen ohne Namen ins Fehlerprotokoll (ErrorLog.notice, Bereich =
/// bekanntes Modul wie „wahl.php“, sonst „App“ – ein selbst vergebener
/// Dateiname könnte die Schule verraten): Anmeldung gescheitert, Hauptseite
/// nicht ladbar (Fehler- oder HTTP-Code nur der Hauptseite), unerwartet
/// zurück auf der Anmeldeseite, Download gescheitert.
/// Grenzen: Abmelden im Portal ist gesperrt (wie Moodle,
/// lib/view/moodle.dart): Es beendete alle Sitzungen des Kontos, auch die
/// der App. Ein Download, den eine Seite per Formular (POST) anfordert,
/// kommt als einfacher Abruf (GET) – das kann scheitern; dann bleibt „Im
/// Browser öffnen“ (dort ohne Anmeldung). Wie sich einzelne Anbieter in der
/// Ansicht verhalten, ist je Anbieter am Gerät zu prüfen.
class PortalAppPage extends ConsumerStatefulWidget {
  const PortalAppPage({
    super.key,
    required this.app,
    required this.session,
    this.foreignInBrowser = false,
  });

  final SchoolApp app;
  final LanisSession session;

  /// Fremde Seiten im Hauptrahmen an den Browser geben und die Seite
  /// schließen (Verhalten bis 9548). Nur für „Raum betreten“ der
  /// Videokonferenz (video_conference_page.dart): Kamera und Mikrofon laufen
  /// im Browser zuverlässig (Entwurf abgenommen 07.12.26), die eingebettete
  /// Ansicht fragt sie nicht ab.
  final bool foreignInBrowser;

  @override
  ConsumerState<PortalAppPage> createState() => _PortalAppPageState();
}

/// Konto, für das die eingebetteten Seiten zuletzt Cookies gesammelt haben.
const portalWebOwnerKey = 'fork-portal/web-owner';

/// Größte Datei, die die App aus einem Angebot lädt (Speicher, Datenvolumen).
const portalDownloadMaxBytes = 100 * 1024 * 1024;

/// Vor dem Laden für [owner] (Konto): Waren die eingebetteten Seiten zuletzt
/// für ein anderes Konto angemeldet, alle Cookies leeren. Ursache
/// (09.12.26): Alle eingebetteten Ansichten der App teilen einen Cookie-
/// Speicher; ohne Leeren bliebe die Anmeldung beim Anbieter (bettermarks
/// u. Ä.) des einen Kindes hängen, und das Geschwister landete in dessen
/// Konto. Fürs selbe Kind bleibt man angemeldet. Die Essensseite vergisst
/// dabei, wer beim Caterer angemeldet war (forgetMensaOwners) und meldet
/// sich bei hinterlegtem Zugang selbst neu an – sonst bliebe der Caterer
/// beim Kindwechsel angemeldet, was die Essensseite ohnehin selbst so
/// handhabt (meal_fetcher.dart: Cookies leeren bei anderem Kind).
/// Grenze: Beim ersten Öffnen nach dem Update ist kein Konto vermerkt –
/// dann wird einmal geleert, auch die Anmeldung beim Caterer.
Future<void> claimPortalWeb(
  TypedSettings settings,
  String owner, {
  required Future<void> Function() clearAll,
}) async {
  if (settings.getString(portalWebOwnerKey) == owner) return;
  await clearAll();
  forgetMensaOwners(settings);
  settings.setString(portalWebOwnerKey, owner);
}

/// Dateiname eines Downloads: Vorschlag der Seite, sonst aus
/// Content-Disposition (filename* vor filename), sonst letzter Pfadteil.
String downloadFileName({
  String? suggested,
  String? contentDisposition,
  required Uri url,
}) {
  String? name = suggested;
  final cd = contentDisposition;
  if ((name == null || name.isEmpty) && cd != null) {
    final star = RegExp(
      r"filename\*\s*=\s*([^']*)'[^']*'([^;]+)",
      caseSensitive: false,
    ).firstMatch(cd);
    if (star != null) {
      try {
        name = Uri.decodeComponent(star.group(2)!.trim());
      } catch (_) {}
    }
    name ??= RegExp(
      r'filename\s*=\s*"?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(cd)?.group(1)?.trim();
  }
  if ((name == null || name.isEmpty) &&
      (url.scheme == 'http' || url.scheme == 'https')) {
    name = url.pathSegments.where((p) => p.isNotEmpty).lastOrNull;
  }
  return safeFileName(name ?? '', fallback: 'download');
}

class _PortalAppPageState extends ConsumerState<PortalAppPage> {
  InAppWebViewController? _c;
  int _progress = 0;
  bool _failed = false;

  /// Nach der Anmeldung einmal zur Seite des Angebots.
  bool _sent = false;

  /// Hauptadresse des Portals erreicht (sonst hing die Anmeldung).
  bool _inPortal = false;

  /// Seite schließt sich (Kindwechsel, Zurück): nichts mehr laden oder
  /// öffnen.
  bool _leaving = false;

  /// Ein Download läuft (Ladebalken ohne Wert).
  bool _downloading = false;

  /// Zuletzt gestartete Hauptadresse (onLoadStart) – nur deren HTTP-Fehler
  /// zählen.
  String? _main;

  void _report(String what, [Map<String, int> counts = const {}]) =>
      ErrorLog.instance.notice(
        knownModules.contains(widget.app.module) ? widget.app.module : 'App',
        what,
        counts,
      );

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(text)));
  }

  // Auch beim Schließen von außen (Kindwechsel: popUntil umgeht PopScope)
  // nichts mehr nachladen oder im Browser öffnen (Prüfbefund 14.11.26).
  @override
  void deactivate() {
    _leaving = true;
    super.deactivate();
  }

  Future<void> _start() async {
    final c = _c;
    if (c == null) return;
    setState(() {
      _failed = false;
      _sent = false;
      _inPortal = false;
    });
    try {
      final cookies = CookieManager.instance();
      await claimPortalWeb(
        ref.read(sharedOverAccountSettingsProvider),
        '${widget.session.account.localId}',
        clearAll: () => cookies.deleteAllCookies(),
      );
      // Portal-Sitzung immer frisch: Ob die Anmeldeadresse eine bestehende
      // Sitzung ersetzt, ist nicht belegt (Prüfbefund 14.11.26).
      await cookies.deleteCookie(
        url: WebUri('https://start.schulportal.hessen.de'),
        name: 'sid',
      );
      final config = ref.read(lanisConfigProvider);
      final login = await LanisSession.getLoginURL(
        widget.session.account,
        config,
      );
      if (!mounted || _leaving) return;
      if (login.isEmpty) throw StateError('leer');
      await c.loadUrl(urlRequest: URLRequest(url: WebUri(login)));
    } catch (_) {
      _report('PortalAppLogin');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _finished(WebUri? url) {
    if (url == null || _leaving) return;
    // Wieder auf der Anmeldeseite: Die Anmeldeadresse wurde abgelehnt.
    if (url.host == 'login.schulportal.hessen.de' && !_inPortal) {
      _report('PortalAppLoginPage');
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (url.host == 'start.schulportal.hessen.de') _inPortal = true;
    final target = widget.app.uri;
    if (_inPortal && !_sent) {
      if (target == null) {
        _report('PortalAppLink');
        if (mounted) setState(() => _failed = true);
        return;
      }
      _sent = true;
      _c?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(target)));
    }
  }

  Future<NavigationActionPolicy> _navigate(NavigationAction a) async {
    final u = a.request.url;
    if (u == null || _leaving) return NavigationActionPolicy.CANCEL;
    final nav = portalNavigation(u, mainFrame: a.isForMainFrame);
    if (widget.foreignInBrowser &&
        a.isForMainFrame &&
        nav == PortalNav.stay &&
        u.scheme == 'https' &&
        !_isPortal(u)) {
      if (mounted) {
        safeLaunchUrl(
          u,
          context: context,
          mode: LaunchMode.externalApplication,
        );
        _leaving = true;
        Navigator.of(context).pop();
      }
      return NavigationActionPolicy.CANCEL;
    }
    switch (nav) {
      case PortalNav.stay:
        return NavigationActionPolicy.ALLOW;
      case PortalNav.device || PortalNav.browser:
        if (mounted) {
          safeLaunchUrl(
            u,
            context: context,
            mode: LaunchMode.externalApplication,
          );
        }
      case PortalNav.google:
        if (mounted) {
          safeLaunchUrl(
            u,
            context: context,
            mode: LaunchMode.externalApplication,
          );
          _snack(context.t.portalGoogleHint);
        }
      case PortalNav.block:
        break;
    }
    return NavigationActionPolicy.CANCEL;
  }

  /// Download aus dem Angebot: mit den Cookies dieser Ansicht selbst laden,
  /// in den Zwischenspeicher legen und mit einer passenden App öffnen (sonst
  /// Teilen). Ursache: Die eingebettete Ansicht lädt Dateien nicht selbst,
  /// und der Browser hätte die Anmeldung nicht. blob:-Adressen (von der
  /// Seite erzeugte Dateien) liest die Seite selbst aus, data:-Adressen
  /// enthalten die Datei schon. Weiterleitungen folgt die App selbst
  /// (höchstens fünf), je Schritt nur mit den Cookies dieser Adresse.
  /// Grenze: höchstens [portalDownloadMaxBytes].
  Future<void> _download(DownloadStartRequest r) async {
    if (_downloading || _leaving) return;
    setState(() => _downloading = true);
    final t = context.t;
    try {
      final url = r.url;
      final name = downloadFileName(
        suggested: r.suggestedFilename,
        contentDisposition: r.contentDisposition,
        url: url,
      );
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/angebote/'
        '${DateTime.now().millisecondsSinceEpoch}',
      );
      await dir.create(recursive: true);
      final f = File('${dir.path}/$name');
      if (url.scheme == 'data') {
        await f.writeAsBytes(
          UriData.fromUri(url).contentAsBytes(),
          flush: true,
        );
      } else if (url.scheme == 'blob') {
        final res = await _c?.callAsyncJavaScript(
          functionBody: '''
const r = await fetch(u);
const b = await r.blob();
if (b.size > max) return null;
return await new Promise((ok, no) => {
  const f = new FileReader();
  f.onload = () => ok(f.result);
  f.onerror = () => no(f.error);
  f.readAsDataURL(b);
});''',
          arguments: {'u': url.toString(), 'max': portalDownloadMaxBytes},
        );
        final v = res?.value;
        if (v is! String) throw StateError('blob');
        await f.writeAsBytes(UriData.parse(v).contentAsBytes(), flush: true);
      } else if (url.scheme == 'https' || url.scheme == 'http') {
        final current = await _c?.getUrl();
        final dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 60),
            // Weiterleitungen selbst: Sonst schickte Dio die Cookies dieses
            // Hosts an den nächsten mit (Nachprüfung 09.12.26).
            followRedirects: false,
            validateStatus: (c) => c != null && c < 400,
          ),
        );
        final cancel = CancelToken();
        try {
          var hop = url;
          for (var i = 0; ; i++) {
            if (i > 5 || (hop.scheme != 'https' && hop.scheme != 'http')) {
              throw StateError('redirect');
            }
            // Je Schritt nur die Cookies dieser Adresse.
            final cookies = await CookieManager.instance().getCookies(
              url: hop,
              webViewController: _c,
            );
            final res = await dio.download(
              hop.toString(),
              f.path,
              cancelToken: cancel,
              onReceiveProgress: (got, _) {
                if (got > portalDownloadMaxBytes) cancel.cancel();
              },
              options: Options(
                headers: {
                  if (cookies.isNotEmpty)
                    'Cookie': cookies
                        .map((c) => '${c.name}=${c.value}')
                        .join('; '),
                  'User-Agent': ?r.userAgent,
                  if (current != null) 'Referer': current.toString(),
                },
              ),
            );
            final code = res.statusCode ?? 0;
            final loc = res.headers.value('location');
            if (code < 300 || code >= 400 || loc == null) break;
            hop = WebUri.uri(hop.resolve(loc));
          }
        } finally {
          dio.close();
        }
      } else {
        throw StateError('scheme');
      }
      if (_leaving || !mounted) return;
      final ok = await openOrShareFile(f, mimeType: r.mimeType);
      if (!ok) _snack(t.portalDownloadFailed);
    } catch (e) {
      _report('PortalAppDownload');
      _snack(t.portalDownloadFailed);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  /// „Im Browser öffnen“: Im Portal mit Anmeldung des Kindes
  /// (openPortalFor), auf einer fremden Seite deren Adresse – dort ohne
  /// Anmeldung, daher der Hinweis (Abnahme 09.12.26).
  Future<void> _openInBrowser() async {
    final u = await _c?.getUrl();
    if (!mounted) return;
    final portal =
        u == null ||
        u.host == 'schulportal.hessen.de' ||
        u.host.endsWith('.schulportal.hessen.de');
    if (portal || _failed) {
      openPortalFor(context, widget.session);
      return;
    }
    safeLaunchUrl(u, context: context, mode: LaunchMode.externalApplication);
    _snack(context.t.portalBrowserHint);
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    // Zurück erst innerhalb der Seiten des Angebots, dann aus der Seite
    // (wie Moodle).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final c = _c;
        if (!_failed && c != null && await c.canGoBack()) {
          await c.goBack();
        } else if (context.mounted) {
          _leaving = true;
          Navigator.of(context).pop();
        }
      },
      // Kopf wie die übrigen Unterseiten (PinnedPage): Überschrift groß,
      // Zurück und Kind-Pillen oben bzw. quer in der Kopfzeile. Ursache
      // (Nachprüfung 14.11.26): Mit eigener AppBar sah die Seite anders aus
      // und zeigte nicht, welches Kind angemeldet ist.
      child: Scaffold(
        backgroundColor: k.p.bg,
        body: PinnedPage(
          leading: BackInChips.of(context)
              ? null
              : IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.arrow_back, color: k.p.ink),
                  tooltip: t.back,
                ),
          headerPadding: const EdgeInsets.fromLTRB(
            Sp.page,
            Sp.xl,
            Sp.page - Sp.xs,
            Sp.s,
          ),
          header: [
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.app.name,
                      style: k.pageTitle,
                      maxLines: 1,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t.portalOpenInBrowser,
                  icon: Icon(Icons.open_in_browser, color: k.p.ink),
                  onPressed: _openInBrowser,
                ),
              ],
            ),
          ],
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Immer gleich hoch, damit die Seite beim Fertigladen nicht
              // springt. Farben der App (wie Noten laden, absences_page.dart)
              // statt Material-Lila (Rückmeldung 14.11.26 zum Entwurf).
              SizedBox(
                height: Sz.progress,
                // Download: ohne Wert, bis die Datei da ist.
                child: _downloading || (_progress < 100 && !_failed)
                    ? LinearProgressIndicator(
                        value: _downloading ? null : _progress / 100,
                        minHeight: Sz.progress,
                        color: k.p.ink,
                        backgroundColor: k.p.inset,
                      )
                    : null,
              ),
              Expanded(
                child: _failed
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(Sp.xl),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                t.portalAppFailed,
                                style: k.body,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: Sp.l),
                              FilledButton(
                                // Wie die Knöpfe der App (demo_entry.dart).
                                style: FilledButton.styleFrom(
                                  backgroundColor: k.p.strong,
                                  foregroundColor: k.p.onStrong,
                                ),
                                onPressed: _start,
                                child: Text(t.retry),
                              ),
                              TextButton(
                                onPressed: () =>
                                    openPortalFor(context, widget.session),
                                child: Text(t.portalInBrowser, style: k.link),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _view(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _view() => InAppWebView(
    initialSettings: InAppWebViewSettings(
      useShouldOverrideUrlLoading: true,
      useOnDownloadStart: true,
      // window.open und target="_blank" kommen als onCreateWindow.
      supportMultipleWindows: true,
      javaScriptCanOpenWindowsAutomatically: true,
      // Anmeldung beim Anbieter läuft teils in eingebetteten Rahmen.
      thirdPartyCookiesEnabled: true,
    ),
    onWebViewCreated: (c) {
      _c = c;
      _start();
    },
    onProgressChanged: (_, p) {
      if (mounted) setState(() => _progress = p);
    },
    onLoadStart: (_, url) {
      _main = url?.toString();
      if (mounted) setState(() => _failed = false);
    },
    onLoadStop: (_, url) => _finished(url),
    onReceivedError: (_, req, e) {
      if (req.isForMainFrame == false) return;
      // Abgebrochen (eigenes CANCEL, Download statt Seite): kein Fehler.
      if (e.type == WebResourceErrorType.CANCELLED) return;
      _report('PortalAppFailed', {'web': (e.type.toNativeValue() ?? 0).abs()});
      if (mounted) setState(() => _failed = true);
    },
    onReceivedHttpError: (_, req, res) {
      final code = res.statusCode ?? 0;
      if (code >= 400 && req.url.toString() == _main) {
        _report('PortalAppHttp', {'status': code});
      }
    },
    shouldOverrideUrlLoading: (_, a) => _navigate(a),
    // Android und iOS: kein eigener Dialog, die App lädt selbst (null).
    onDownloadStarting: (_, r) {
      _download(r);
      return null;
    },
    // Neues Fenster in derselben Ansicht, mit Zurück. Ursache: Ohne
    // zweite Ansicht verwürfe die Seite den Link stumm.
    onCreateWindow: (c, a) async {
      final u = a.request.url;
      if (u != null && !_leaving) {
        final nav = portalNavigation(u, mainFrame: true);
        if (nav == PortalNav.stay) {
          await c.loadUrl(urlRequest: URLRequest(url: u));
        } else {
          await _navigate(a);
        }
      }
      return false;
    },
  );
}

bool _isPortal(Uri u) =>
    u.host == 'schulportal.hessen.de' ||
    u.host.endsWith('.schulportal.hessen.de');

/// Was ein Link in einem Angebot tut ([portalNavigation]).
enum PortalNav {
  /// In der Ansicht laden.
  stay,

  /// Nicht laden (Abmelden, unbekannte Schemata, unsichere Rahmen).
  block,

  /// An eine App des Geräts (E-Mail, Telefon).
  device,

  /// Im Browser öffnen (unverschlüsselte Seite im Hauptrahmen).
  browser,

  /// Google-Anmeldung: nur im Browser erlaubt – mit Hinweis.
  google,
}

/// Entscheidung je Link in [PortalAppPage], ohne Seite prüfbar.
///
/// Portal, Login-Server und Landes-Moodle (*.schulportal.hessen.de, nur
/// https) bleiben; Abmelden ist gesperrt (wie lib/view/moodle.dart: es
/// beendete alle Sitzungen des Kontos, auch die der App). Fremde
/// https-Seiten bleiben seit 09.12.26 ebenfalls in der Ansicht, in jedem
/// Rahmen – Ursache: Die Anmeldung beim Anbieter läuft über das Portal und
/// gelingt nur hier mit dem gewählten Kind (Rückmeldung 09.12.26: in
/// Chrome landete man bei der Schule des Geschwisters); eingebettete Rahmen
/// fremder Anbieter (Videos, Aufgaben) brauchen das ebenso.
/// accounts.google.com geht an den Browser: Google sperrt die Anmeldung in
/// eingebetteten Ansichten. E-Mail und Telefon gehen an das Gerät
/// (Nachprüfung 14.11.26: solche Links liefen ins Leere), unverschlüsselte
/// Seiten aus dem Hauptrahmen an den Browser – beides nur aus dem
/// Hauptrahmen, ein eingebetteter Rahmen soll weder Browser noch
/// Telefon-App ohne Antippen öffnen (Prüfbefund 14.11.26). about:, blob:
/// und data: bleiben (leere Rahmen, von der Seite erzeugte Inhalte;
/// Dateien fängt der Download ab). Grenze: sms:, intent:// und andere
/// Schemata bleiben gesperrt – safeLaunchUrl öffnet nur Web, E-Mail und
/// Telefon (lib/utils/safe_launch.dart), intent:// könnte beliebige Apps
/// starten.
PortalNav portalNavigation(Uri u, {required bool mainFrame}) {
  final portal =
      u.scheme == 'https' &&
      (u.host == 'schulportal.hessen.de' ||
          u.host.endsWith('.schulportal.hessen.de'));
  if (portal) {
    final logout =
        u.queryParameters.containsKey('logout') ||
        u.path == '/login/logout.php';
    return logout ? PortalNav.block : PortalNav.stay;
  }
  if (u.scheme == 'https') {
    if (u.host == 'accounts.google.com') {
      return mainFrame ? PortalNav.google : PortalNav.block;
    }
    return PortalNav.stay;
  }
  if (u.scheme == 'about' || u.scheme == 'blob' || u.scheme == 'data') {
    return PortalNav.stay;
  }
  if (!mainFrame) return PortalNav.block;
  if (u.scheme == 'mailto' || u.scheme == 'tel') return PortalNav.device;
  if (u.scheme == 'http') return PortalNav.browser;
  return PortalNav.block;
}
