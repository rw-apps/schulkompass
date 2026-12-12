import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart'
    show Permission, PermissionActions, PermissionStatusGetters;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:lanis/utils/safe_launch.dart';

import '../../error_log.dart';
import '../../l10n/l10n.dart';
import '../../school_apps.dart';
import '../../web_data.dart';
import '../../web_owner.dart';
import '../mensa/meal_order.dart' show MealOrderRunner;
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
    this.debugWebView,
  });

  final SchoolApp app;
  final LanisSession session;

  /// Fremde Seiten im Hauptrahmen an den Browser geben und die Seite
  /// schließen (Verhalten bis 9548). Nur für „Raum betreten“ der
  /// Videokonferenz (video_conference_page.dart): Kamera und Mikrofon laufen
  /// im Browser zuverlässig (Entwurf abgenommen 07.12.26), die eingebettete
  /// Ansicht fragt sie nicht ab.
  final bool foreignInBrowser;

  /// Nur für Tests und Entwürfe: statt der eingebetteten Ansicht (die es in
  /// Widget-Tests nicht gibt) dieses Widget zeigen.
  @visibleForTesting
  final Widget? debugWebView;

  @override
  ConsumerState<PortalAppPage> createState() => _PortalAppPageState();
}

/// Größte Datei, die die App aus einem Angebot lädt (Speicher, Datenvolumen).
const portalDownloadMaxBytes = 100 * 1024 * 1024;

/// Größte Datei aus blob:/data: – sie kommt als Base64-Text über den
/// Plattformkanal (ein Drittel größer, ganz im Speicher; Nachprüfung
/// 09.12.26).
const portalInlineMaxBytes = 25 * 1024 * 1024;

/// Dateiname eines Downloads: aus Content-Disposition (filename* vor
/// filename), sonst Vorschlag der Ansicht, sonst letzter Pfadteil.
/// Content-Disposition zuerst (Nachprüfung 09.12.26): Android liefert als
/// Vorschlag immer URLUtil.guessFileName, das filename* nicht kennt –
/// Umlaut-Namen wurden zu „download.pdf“.
String downloadFileName({
  String? suggested,
  String? contentDisposition,
  required Uri url,
}) {
  String? name;
  final cd = contentDisposition;
  if (cd != null) {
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
  if (name == null || name.isEmpty) name = suggested;
  if ((name == null || name.isEmpty) &&
      (url.scheme == 'http' || url.scheme == 'https')) {
    name = url.pathSegments.where((p) => p.isNotEmpty).lastOrNull;
  }
  return safeFileName(name ?? '', fallback: 'download');
}

/// Cookies für einen Download-Schritt nach [hop]: Host gleich der Domain
/// des Cookies oder deren Unterdomain (mit Punktgrenze), Secure nur über
/// https, Pfad als Präfix. Ursache (Nachprüfung 09.12.26): iOS liefert bei
/// getCookies alles, dessen Domain ein Suffix des Hosts ist
/// (MyCookieManager.swift: hasSuffix ohne Punktgrenze, ohne Secure und
/// Pfad) – evilbettermarks.example bekäme die Cookies von
/// bettermarks.example. Android filtert schon selbst (CookieManager) und
/// liefert keine Domain; ohne Domain bleibt ein Cookie daher stehen.
List<Cookie> downloadCookies(Uri hop, List<Cookie> all) {
  final host = hop.host.toLowerCase();
  final path = hop.path.isEmpty ? '/' : hop.path;
  return [
    for (final c in all)
      if (_cookieDomainOk(host, c.domain) &&
          (c.isSecure != true || hop.scheme == 'https') &&
          _cookiePathOk(path, c.path))
        c,
  ];
}

// Mit führendem Punkt ein Domain-Cookie (auch Unterdomains), ohne ein
// Host-Cookie (nur genau dieser Host) – so liefert iOS HTTPCookie.domain
// (Nachprüfung 9555).
bool _cookieDomainOk(String host, String? domain) {
  if (domain == null || domain.isEmpty) return true;
  final d = domain.toLowerCase();
  if (!d.startsWith('.')) return host == d;
  final base = d.substring(1);
  return host == base || host.endsWith(d);
}

bool _cookiePathOk(String path, String? cookiePath) {
  if (cookiePath == null || cookiePath.isEmpty || cookiePath == '/') {
    return true;
  }
  if (path == cookiePath) return true;
  final p = cookiePath.endsWith('/') ? cookiePath : '$cookiePath/';
  return path.startsWith(p);
}

/// Downloads, die die App nie lädt: Android-Installationsdateien (eine
/// Seite könnte ohne Antippen eine App unterschieben; Nachprüfung
/// 09.12.26).
bool isBlockedDownload(String name, String? mimeType) {
  final n = name.toLowerCase();
  return n.endsWith('.apk') ||
      n.endsWith('.apks') ||
      n.endsWith('.xapk') ||
      (mimeType?.toLowerCase().trim() ==
          'application/vnd.android.package-archive');
}

/// Frühere Downloads aus Angeboten im Zwischenspeicher löschen, die älter
/// als eine Stunde sind (je Download ein Unterordner mit Zeitstempel).
/// Ursache (Nachprüfung 09.12.26): Sonst blieben sie, bis das System
/// aufräumt. Eine Stunde, damit eine App, die die Datei gerade anzeigt,
/// sie noch lesen kann. Fehler stillschweigend – Aufräumen ist Beiwerk.
Future<void> pruneDownloads(Directory root, DateTime now) async {
  try {
    if (!await root.exists()) return;
    await for (final e in root.list()) {
      final ms = int.tryParse(
        e.uri.pathSegments.where((p) => p.isNotEmpty).last,
      );
      if (ms == null) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(ms);
      if (now.difference(at) > const Duration(hours: 1)) {
        await e.delete(recursive: true);
      }
    }
  } catch (_) {}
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

  /// Beginn des letzten Downloads: iOS meldet danach „Frame load
  /// interrupted“ (WebKit 102) als Fehler der Hauptseite – kein Fehler.
  DateTime? _downloadAt;

  /// Laufender Download; beim Verlassen abgebrochen (Nachprüfung 09.12.26:
  /// bis 100 MB liefen sonst nach Kindwechsel weiter).
  CancelToken? _downloadCancel;

  @override
  void dispose() {
    _downloadCancel?.cancel();
    _popupTimeout?.cancel();
    super.dispose();
  }

  /// Zuletzt gestartete Hauptadresse (onLoadStart) – nur deren HTTP-Fehler
  /// zählen.
  String? _main;

  /// Leiste über der Seite: zurück/vor innerhalb des Angebots und der Host
  /// der angezeigten Seite (_updateNav).
  bool _canBack = false;
  bool _canForward = false;
  String? _host;
  bool _secure = true;

  /// Verlaufsstelle der ersten Seite des Angebots: „‹“ führt nicht davor
  /// (Anmeldung, Weiterleitungen). Gesetzt bei jedem fertigen Laden bis
  /// [_settle] nach dem Start des Angebots.
  int? _base;

  /// Seit wann die Seite des Angebots lädt. Bis [_settle] danach legt
  /// jedes fertige Laden die Grenze für „‹“ neu fest ([_base]): Zurück soll
  /// nicht in Anmeldung und Weiterleitungen führen (Rückmeldung 09.12.26:
  /// „ruft Seiten auf, die ich zuvor gar nicht geöffnet hatte“). Ein
  /// Zeitfenster statt einmal, weil manche Anbieter per Skript weiterleiten
  /// und jede Station sonst einen Eintrag hinterließe. Eine Grenze statt
  /// Verlauf leeren: clearHistory gibt es nur unter Android (Nachprüfung
  /// 09.12.26). Grenze: Was man in diesen Sekunden selbst antippt, ist
  /// danach mit „‹“ nicht erreichbar.
  DateTime? _targetAt;
  static const _settle = Duration(seconds: 10);

  Future<void> _updateNav() async {
    final c = _c;
    if (c == null || !mounted) return;
    try {
      final h = await c.getCopyBackForwardList();
      final fwd = await c.canGoForward();
      final u = await c.getUrl();
      if (!mounted) return;
      final i = h?.currentIndex ?? 0;
      setState(() {
        _canBack = i > (_base ?? 0);
        _canForward = fwd;
        _host = (u != null && u.host.isNotEmpty) ? u.host : null;
        _secure = u?.scheme == 'https';
      });
    } catch (_) {
      // Seite schon geschlossen (Controller entsorgt): nichts anzeigen.
    }
  }

  Future<void> _markBase() async {
    try {
      final h = await _c?.getCopyBackForwardList();
      if (!mounted) return;
      _base = h?.currentIndex;
    } catch (_) {}
    await _updateNav();
  }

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

  @override
  void initState() {
    super.initState();
    // Vor dem ersten Laden: wohin es geht (Leiste über der Seite).
    final u = widget.app.uri;
    _host = (u != null && u.host.isNotEmpty) ? u.host : null;
    _secure = u?.scheme == 'https';
  }

  // Auch beim Schließen von außen (Kindwechsel: popUntil umgeht PopScope)
  // nichts mehr nachladen oder im Browser öffnen (Prüfbefund 14.11.26).
  @override
  void deactivate() {
    _leaving = true;
    super.deactivate();
  }

  // Umgehängt statt entfernt (deactivate, dann activate im selben Bild):
  // wieder lebendig, sonst bliebe die Seite tot (Nachprüfung 09.12.26).
  // Bei popUntil folgt kein activate.
  @override
  void activate() {
    super.activate();
    _leaving = false;
  }

  Future<void> _start() async {
    final c = _c;
    if (c == null) return;
    setState(() {
      _failed = false;
      _sent = false;
      _inPortal = false;
      _targetAt = null;
      _base = null;
    });
    try {
      final cookies = CookieManager.instance();
      // Vor dem ersten await lesen (Prüfbefund 12.12.26: nach dem Löschen
      // des Cookies unten stand ref.read ohne mounted-Prüfung).
      final config = ref.read(lanisConfigProvider);
      await claimPortalWeb(
        ref.read(sharedOverAccountSettingsProvider),
        '${widget.session.account.localId}',
        clearAll: clearEmbeddedWebData,
        busy: () => MealOrderRunner.running > 0,
      );
      // claimPortalWeb wartet bis zu 60 s auf eine Essensbestellung; danach
      // ist die Seite womöglich verlassen, und ref.read unten würfe – ein
      // falscher Eintrag „PortalAppLogin“ im Fehlerprotokoll (Nachprüfung
      // 09.12.26).
      if (!mounted || _leaving) return;
      // Portal-Sitzung immer frisch: Ob die Anmeldeadresse eine bestehende
      // Sitzung ersetzt, ist nicht belegt (Prüfbefund 14.11.26).
      await cookies.deleteCookie(
        url: WebUri('https://start.schulportal.hessen.de'),
        name: 'sid',
      );
      if (!mounted || _leaving) return;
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
      // Unverschlüsseltes Ziel lädt die Ansicht nicht (Android ab
      // targetSdk 28, iOS ATS) – dann wie bisher der Browser
      // (Nachprüfung 09.12.26). preview_shell gibt solche Links schon
      // vorher ab (schoolAppInApp); das hier ist die zweite Sicherung.
      if (target.scheme != 'https') {
        if (mounted) {
          safeLaunchUrl(
            target,
            context: context,
            mode: LaunchMode.externalApplication,
          );
          _leaving = true;
          Navigator.of(context).pop();
        }
        return;
      }
      _targetAt = DateTime.now();
      _c?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(target)));
      return;
    }
    final at = _targetAt;
    if (at != null && DateTime.now().difference(at) < _settle) {
      _markBase();
    } else {
      _updateNav();
    }
  }

  DateTime? _unpromptedAt;
  static const _unpromptedGap = Duration(seconds: 10);

  /// iOS: Ein neues Fenster kommt nur nach Antippen
  /// (javaScriptCanOpenWindowsAutomatically false); die folgende
  /// Navigation meldet das Plugin aber als OTHER ohne Geste. Kurz danach
  /// gilt sie daher als angetippt (Nachprüfung 9555: sonst schluckte die
  /// Drossel den zweiten Tipp auf einen target=_blank-Link nach außen).
  DateTime? _gestureUntil;

  /// Android: angenommenes neues Fenster ([_popupView]); take = seine
  /// erste Adresse an die Hauptansicht geben (window.open ohne Adresse am
  /// Element), sonst nur verwerfen. null = keins offen.
  ({int id, bool take})? _popup;
  Timer? _popupTimeout;

  bool _prompted(NavigationAction a) =>
      a.hasGesture == true ||
      a.isRedirect == true ||
      a.navigationType == NavigationType.LINK_ACTIVATED ||
      (_gestureUntil?.isAfter(DateTime.now()) ?? false);

  /// Jede Entscheidung abgesichert: Ein Fehler hieße im Android-Plugin
  /// „erlauben“ (defaultBehaviour lädt die Adresse) – hier sperren
  /// (Nachprüfung 9555).
  Future<NavigationActionPolicy> _navigate(NavigationAction a) async {
    try {
      return await _decide(a);
    } catch (_) {
      return NavigationActionPolicy.CANCEL;
    }
  }

  Future<NavigationActionPolicy> _decide(NavigationAction a) async {
    final u = a.request.url;
    if (u == null || _leaving) return NavigationActionPolicy.CANCEL;
    final nav = portalNavigation(
      u,
      mainFrame: a.isForMainFrame,
      foreignInBrowser: widget.foreignInBrowser,
    );
    // Ohne Antippen keine fremde App starten (Nachprüfung 09.12.26): Seit
    // fremde Seiten im Hauptrahmen bleiben, könnte jede per Skript tel:,
    // mailto: oder http:// auslösen, auch in Schleife. Ein Antippen
    // (hasGesture, LINK_ACTIVATED) oder eine Weiterleitung des Servers
    // (isRedirect – etwa videokonferenz.php → Konferenzserver im Browser)
    // geht immer; alles andere höchstens einmal je [_unpromptedGap].
    // Grenze: iOS meldet Weiterleitung und Skript gleich (OTHER) – dort
    // greift nur die Drossel.
    final prompted = _prompted(a);
    // Ein angetipptes Fenster gilt nur für die erste Navigation nach außen
    // (Nachprüfung 9555: sonst 2 s lang beliebig viele Starts). Grenze: Bei
    // „bleibt“ wird es nicht verbraucht – sonst bräche unter iOS die
    // Weiterleitungskette zur Videokonferenz; die neue Seite kann so binnen
    // 2 s einmal nach außen starten, danach greift die Drossel.
    if (nav != PortalNav.stay && nav != PortalNav.block) _gestureUntil = null;
    if (nav != PortalNav.stay && nav != PortalNav.block && !prompted) {
      final last = _unpromptedAt;
      final now = DateTime.now();
      if (last != null && now.difference(last) < _unpromptedGap) {
        return NavigationActionPolicy.CANCEL;
      }
      _unpromptedAt = now;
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
      case PortalNav.leave:
        if (mounted) {
          safeLaunchUrl(
            u,
            context: context,
            mode: LaunchMode.externalApplication,
          );
          _leaving = true;
          Navigator.of(context).pop();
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
  /// (höchstens fünf), je Schritt nur mit den Cookies dieser Adresse, als
  /// Referer nur den Ursprung. Geöffnet wird erst auf „Öffnen“;
  /// Installationsdateien lädt die App nie (isBlockedDownload); ältere
  /// Downloads räumt pruneDownloads ab. Grenzen: höchstens
  /// [portalDownloadMaxBytes], blob:/data: höchstens [portalInlineMaxBytes];
  /// blob: liest die Hauptseite – eine blob:-Datei aus einem fremden
  /// eingebetteten Rahmen scheitert („ließ sich nicht laden“).
  Future<void> _download(DownloadStartRequest r) async {
    if (_leaving) return;
    final t = context.t;
    // Ein Download zur Zeit; der zweite nicht stumm verwerfen (Nachprüfung
    // 09.12.26).
    if (_downloading) {
      _snack(t.portalDownloadBusy);
      return;
    }
    _downloadAt = DateTime.now();
    final url = r.url;
    final name = downloadFileName(
      suggested: r.suggestedFilename,
      contentDisposition: r.contentDisposition,
      url: url,
    );
    // Installationsdateien nie (Nachprüfung 09.12.26): Eine Seite könnte
    // ohne Antippen eine App unterschieben.
    if (isBlockedDownload(name, r.mimeType)) {
      _snack(t.portalDownloadBlocked);
      return;
    }
    setState(() => _downloading = true);
    try {
      final root = Directory(
        '${(await getTemporaryDirectory()).path}/angebote',
      );
      await pruneDownloads(root, DateTime.now());
      final dir = Directory(
        '${root.path}/${DateTime.now().millisecondsSinceEpoch}',
      );
      await dir.create(recursive: true);
      final f = File('${dir.path}/$name');
      if (url.scheme == 'data') {
        final bytes = UriData.fromUri(url).contentAsBytes();
        if (bytes.length > portalInlineMaxBytes) throw StateError('size');
        await f.writeAsBytes(bytes, flush: true);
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
          arguments: {'u': url.toString(), 'max': portalInlineMaxBytes},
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
        final cancel = _downloadCancel = CancelToken();
        try {
          var hop = url;
          for (var i = 0; ; i++) {
            // Weiterleitungen nur auf https (Nachprüfung 09.12.26): sonst
            // ginge etwa die Portal-Sitzung unverschlüsselt hinaus.
            if (i > 5 ||
                (hop.scheme != 'https' && (i > 0 || hop.scheme != 'http'))) {
              throw StateError('redirect');
            }
            // Je Schritt nur die Cookies dieser Adresse (downloadCookies).
            final cookies = downloadCookies(
              hop,
              await CookieManager.instance().getCookies(
                url: hop,
                webViewController: _c,
              ),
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
                  // Nur der Ursprung, nicht die ganze Adresse der Seite;
                  // about:blank hat keinen (origin würfe; Nachprüfung
                  // 09.12.26).
                  if (current != null &&
                      (current.scheme == 'https' || current.scheme == 'http'))
                    'Referer': '${current.origin}/',
                },
              ),
            );
            final code = res.statusCode ?? 0;
            final loc = res.headers.value('location');
            if (code >= 300 && code < 400 && loc != null) {
              hop = WebUri.uri(hop.resolve(loc));
              continue;
            }
            // Nur 2xx ist eine Datei; ein 3xx ohne Ziel wäre sonst der
            // Rumpf der Weiterleitung als „Datei bereit“ (Nachprüfung
            // 09.12.26).
            if (code < 200 || code >= 300) throw StateError('status');
            break;
          }
        } finally {
          dio.close();
          if (identical(_downloadCancel, cancel)) _downloadCancel = null;
        }
      } else {
        throw StateError('scheme');
      }
      if (_leaving || !mounted) return;
      // Nicht von selbst öffnen (Nachprüfung 09.12.26): Eine Seite kann
      // einen Download ohne Antippen auslösen; geöffnet wird erst auf
      // „Öffnen“.
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(t.portalDownloadReady(name)),
          action: SnackBarAction(
            label: t.portalDownloadOpen,
            onPressed: () async {
              final ok = await openOrShareFile(f, mimeType: r.mimeType);
              if (!ok) _snack(t.portalDownloadFailed);
            },
          ),
        ),
      );
    } catch (e) {
      // Abgebrochen, weil die Seite geht (dispose): still.
      if (!mounted || _leaving) return;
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
    // Zurück (Pfeil oben, Geste) führt immer zurück in die App; innerhalb
    // des Angebots blättert die Leiste über der Seite (_navBar). Ursache
    // (Rückmeldung 09.12.26): Der Pfeil blätterte vorher erst durch den
    // Verlauf der Seite, samt Anmeldung und Weiterleitungen – man musste
    // mehrfach tippen und sah Seiten, die man nie geöffnet hatte.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _leaving = true;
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
              _navBar(k, t),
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
              // Die Ansicht bleibt im Baum, der Fehler liegt darüber
              // (Nachprüfung 09.12.26): Sonst verwarf der Fehlerschirm die
              // Ansicht, und „Neu laden“ lief über einen entsorgten
              // Controller.
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: widget.debugWebView ?? _view),
                    if (_popup case final p?) _popupView(p.id, take: p.take),
                    if (_failed)
                      Positioned.fill(
                        child: ColoredBox(
                          color: k.p.bg,
                          child: Center(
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
                                    child: Text(
                                      t.portalInBrowser,
                                      style: k.link,
                                    ),
                                  ),
                                ],
                              ),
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

  /// Leiste über der Seite (Rückmeldung 09.12.26): zurück und vor
  /// innerhalb des Angebots, daneben der Host der angezeigten Seite – man
  /// sieht, wo man ist (auch gegen nachgebaute Anmeldeseiten) – und neu
  /// laden. Zurück/vor grau, wenn es nichts gibt.
  Widget _navBar(Kit k, ForkL10n t) {
    final c = _c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.page - Sp.m),
      child: Row(
        children: [
          IconButton(
            tooltip: t.portalPageBack,
            onPressed: _canBack && c != null && !_failed
                ? () => c.goBack()
                : null,
            icon: const Icon(Icons.chevron_left),
            color: k.p.ink,
            disabledColor: k.p.faint,
          ),
          IconButton(
            tooltip: t.portalPageForward,
            onPressed: _canForward && c != null && !_failed
                ? () => c.goForward()
                : null,
            icon: const Icon(Icons.chevron_right),
            color: k.p.ink,
            disabledColor: k.p.faint,
          ),
          const SizedBox(width: Sp.xs),
          Expanded(
            child: Row(
              children: [
                if (_host != null && _secure) ...[
                  Icon(
                    Icons.lock_outline,
                    size: Sz.iconSmall,
                    color: k.p.muted,
                  ),
                  const SizedBox(width: Sp.xs),
                ],
                Flexible(
                  child: Text(
                    _host ?? '',
                    style: k.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: t.portalReload,
            // Beim Fehler neu anmelden statt die letzte Seite neu laden.
            onPressed: c == null ? null : (_failed ? _start : () => c.reload()),
            icon: const Icon(Icons.refresh),
            color: k.p.ink,
            disabledColor: k.p.faint,
          ),
        ],
      ),
    );
  }

  /// Neues Fenster annehmen (Android). Immer, auch wenn es nichts öffnen
  /// soll: Chromium hält nur EIN wartendes Fenster und verwirft jedes
  /// weitere, bis es übergeben ist (AwContents::SetPendingWebContentsForPopup).
  /// Ursache (Nachprüfung 09.12.26): Gab onCreateWindow false zurück,
  /// blieb z. B. ein _blank-Link wartend; ein späterer Knopf mit
  /// window.open hätte dann die ALTE Adresse geöffnet.
  void _openPopup(int id, {required bool take}) {
    if (!mounted) return;
    _popupTimeout?.cancel();
    // Rückfall, falls die zweite Ansicht nie entsteht; die eigentliche Frist
    // beginnt erst in onWebViewCreated ([_popupCreated]).
    _popupTimeout = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _popup = null);
    });
    setState(() => _popup = (id: id, take: take));
  }

  /// Zweite Ansicht steht: Erst jetzt hat Chromium das Fenster übergeben.
  /// Lädt es nie eine Adresse (document.write), räumen; ein nur zu
  /// verwerfendes gleich. Ursache (Prüfung 10.12.26): Lief die Frist schon
  /// ab [_openPopup], konnte ein langsames Gerät die Ansicht entfernen,
  /// bevor sie entstand – das Fenster blieb in Chromium wartend.
  void _popupCreated(int id, bool take) {
    if (!mounted || _popup?.id != id) return;
    _popupTimeout?.cancel();
    _popupTimeout = Timer(Duration(seconds: take ? 8 : 1), () {
      if (mounted && _popup?.id == id) setState(() => _popup = null);
    });
  }

  /// Unsichtbare Ansicht für ein neues Fenster. Sie lädt selbst nie etwas
  /// aus dem Netz (blockNetworkLoads): So geht keine Anfrage doppelt raus
  /// und kein Einmal-Ticket verloren, auch wenn Android die erste
  /// Navigation des Fensters nicht über shouldOverrideUrlLoading meldet.
  /// Bei [take] gibt sie die erste Adresse an die Hauptansicht – mit
  /// derselben Entscheidung wie jeder Link ([_navigate], als angetippt).
  /// Grenzen: Fenster, die per POST-Formular oder window.opener arbeiten,
  /// gehen so nicht. Liegt die Seite im HTTP-Zwischenspeicher, zeigt die
  /// unsichtbare Ansicht sie kurz von dort (ohne Netz, harmlos). Zwei
  /// Fenster binnen Millisekunden (Doppeltipp) können vertauscht ankommen.
  Widget _popupView(int id, {required bool take}) => Offstage(
    child: SizedBox(
      width: 1,
      height: 1,
      child: InAppWebView(
        key: ValueKey('popup$id'),
        windowId: id,
        initialSettings: InAppWebViewSettings(
          useShouldOverrideUrlLoading: true,
          javaScriptCanOpenWindowsAutomatically: false,
          allowFileAccess: false,
          javaScriptBridgeForMainFrameOnly: true,
          blockNetworkLoads: true,
        ),
        onWebViewCreated: (_) => _popupCreated(id, take),
        shouldOverrideUrlLoading: (_, a) async {
          if (take) _takePopup(id, a.request.url);
          return NavigationActionPolicy.CANCEL;
        },
        // Bei take nur nach Übernahme stoppen (Nachprüfung 09.12.26): Ein
        // spätes onLoadStart(about:blank) bräche sonst die echte
        // Navigation (w.location = …) ab.
        onLoadStart: (c, url) {
          if (!take || _takePopup(id, url)) c.stopLoading();
        },
      ),
    ),
  );

  /// true = Adresse übernommen und Fenster geschlossen.
  /// Nur für das offene Fenster [id] – ein später Rückruf einer schon
  /// ersetzten Ansicht schließt das neue nicht.
  bool _takePopup(int id, WebUri? url) {
    if (url == null || _leaving) return false;
    if (_popup?.id != id || _popup?.take != true) return false;
    final scheme = url.scheme.toLowerCase();
    if (scheme == 'about' || scheme.isEmpty) return false;
    _popupTimeout?.cancel();
    if (mounted) setState(() => _popup = null);
    final nav = portalNavigation(
      url,
      mainFrame: true,
      foreignInBrowser: widget.foreignInBrowser,
    );
    if (nav == PortalNav.stay) {
      _c?.loadUrl(urlRequest: URLRequest(url: url));
    } else {
      _navigate(
        NavigationAction(
          request: URLRequest(url: url),
          isForMainFrame: true,
          hasGesture: true,
        ),
      );
    }
    return true;
  }

  late final Widget _view = InAppWebView(
    initialSettings: InAppWebViewSettings(
      useShouldOverrideUrlLoading: true,
      useOnDownloadStart: true,
      // Android: vor der Dateiauswahl die Kamera-Erlaubnis (unten).
      useOnShowFileChooser: Platform.isAndroid,
      // Android: Portal-Seiten ohne Umweg über Dart laden ([portalSyncUrl]).
      regexToAllowSyncUrlLoading: portalSyncUrl,
      // Unterrahmen lädt das Android-Plugin ohne Rückfrage an Dart
      // (InAppWebViewClient: return !isForMainFrame) – die Logout-Sperre
      // aus [portalNavigation] griff dort nie (Nachprüfung 09.12.26).
      // Grenzen: POST-Formulare und kodiertes „logou%74“ laufen nicht über
      // diese Prüfung; ein fremder Rahmen mit „logout“ irgendwo in der
      // Adresse bleibt leer.
      regexToCancelSubFramesLoading: r'(?i).*logout.*',
      // target="_blank" und window.open beim Antippen kommen als
      // onCreateWindow. Nicht ohne Antippen (Nachprüfung 09.12.26): Sonst
      // könnte ein eingebetteter fremder Rahmen die Ansicht durch eine
      // beliebige Seite ersetzen, etwa eine nachgebaute Anmeldung.
      supportMultipleWindows: true,
      javaScriptCanOpenWindowsAutomatically: false,
      // Anmeldung beim Anbieter läuft teils in eingebetteten Rahmen.
      thirdPartyCookiesEnabled: true,
      // Härtung (Nachprüfung 09.12.26): keine file://-Adressen, und die
      // interne Brücke des Plugins nur im Hauptrahmen – sonst könnte jeder
      // fremde Rahmen sie ansprechen. callAsyncJavaScript (blob:-Download)
      // läuft im Hauptrahmen.
      allowFileAccess: false,
      javaScriptBridgeForMainFrameOnly: true,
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
    // Auch Seitenwechsel ohne Neuladen (Verlauf per Skript).
    onUpdateVisitedHistory: (_, _, _) => _updateNav(),
    onReceivedError: (_, req, e) {
      if (req.isForMainFrame == false) return;
      // Abgebrochen (eigenes CANCEL, Download statt Seite): kein Fehler.
      if (e.type == WebResourceErrorType.CANCELLED) return;
      // iOS: Nach einem Download meldet WebKit „Frame load interrupted“
      // (102) als Fehler der Hauptseite (Nachprüfung 09.12.26).
      final at = _downloadAt;
      if (at != null &&
          DateTime.now().difference(at) < const Duration(seconds: 5)) {
        return;
      }
      if (e.description.contains('WebKitErrorDomain') &&
          e.description.contains('102')) {
        return;
      }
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
    // Kamera in der Dateiauswahl (Android). Ursache (Prüfung 09.12.26):
    // Die App meldet CAMERA an (mobile_scanner, Gerätewechsel per QR);
    // ohne erteilte Erlaubnis lässt das Plugin die Kamera dann still weg
    // (InAppWebViewChromeClient.needsCameraPermission) – Fotos für ein
    // Hochladen gingen nur aus der Galerie. Deshalb hier einmal fragen,
    // wenn das Feld Bilder oder Videos annimmt, danach die Auswahl des
    // Plugins (handledByClient: false). Grenze: Wer „Nicht mehr fragen“
    // wählte, bekommt keine Rückfrage mehr – dann nur Galerie.
    onShowFileChooser: (_, r) async {
      if (cameraMayHelp(r.acceptTypes)) {
        try {
          final st = await Permission.camera.status;
          if (!st.isGranted && !st.isPermanentlyDenied) {
            await Permission.camera.request();
          }
        } catch (_) {}
      }
      return ShowFileChooserResponse(handledByClient: false);
    },
    // Neues Fenster in derselben Ansicht, mit Zurück. Ursache: Ohne
    // zweite Ansicht verwürfe die Seite den Link stumm.
    // Android: Jedes Fenster wird angenommen ([_openPopup], Grund dort).
    // Mit Adresse (aus dem angetippten Element, getHitTestResult) lädt die
    // Hauptansicht sie gleich, die zweite Ansicht verwirft. Ohne Adresse
    // (Knopf mit onclick=window.open(…)) gibt die zweite Ansicht ihre
    // erste Adresse weiter (Prüfung 09.12.26, vorher öffnete sich nichts).
    // Ohne Antippen: nur verwerfen.
    // Grenze: Ein Fenster, das per window.opener/postMessage zurückmeldet
    // (manche Anmelde-Popups), funktioniert so nicht – am Gerät je
    // Anbieter prüfen.
    // iOS lädt bei false selbst in dieselbe Ansicht (defaultBehaviour des
    // Plugins, über shouldOverrideUrlLoading); ein eigenes loadUrl lüde
    // doppelt und verbrauchte Einmal-Tickets – dort nichts tun.
    onCreateWindow: (c, a) async {
      if (Platform.isIOS) {
        _gestureUntil = DateTime.now().add(const Duration(seconds: 2));
        return false;
      }
      var u = a.request.url;
      final tapped = a.hasGesture != false && !_leaving;
      // <a href="#" onclick="window.open(X)">: Android meldet das href
      // (dieselbe Seite mit #) statt X. Wie ohne Adresse behandeln, damit
      // die zweite Ansicht X übernimmt (Prüfung 10.12.26). Grenze: Eine
      // echte Ersatzadresse (href="/seite" … return false) lädt weiter
      // diese statt X.
      // Ebenso href="javascript:void(0)" (Nachprüfung 9562).
      if (tapped && u != null) {
        final cur = await c.getUrl();
        if (u.scheme.toLowerCase() == 'javascript' ||
            (cur != null && sameExceptFragment(u, cur))) {
          u = null;
        }
      }
      _openPopup(a.windowId, take: tapped && u == null);
      if (tapped && u != null) {
        // foreignInBrowser wie bei jeder Navigation (Nachprüfung 09.12.26):
        // Sonst lud ein target=_blank-Link direkt auf den Konferenzserver
        // eingebettet, ohne Kamera und Mikrofon.
        final nav = portalNavigation(
          u,
          mainFrame: true,
          foreignInBrowser: widget.foreignInBrowser,
        );
        if (nav == PortalNav.stay) {
          await c.loadUrl(urlRequest: URLRequest(url: u));
        } else {
          await _navigate(a);
        }
      }
      return true;
    },
  );
}

/// Nimmt das Dateifeld Fotos oder Videos an (leer oder */* = alles)?
bool cameraMayHelp(List<String> acceptTypes) {
  final types = [
    for (final a in acceptTypes)
      for (final t in a.split(','))
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
  ];
  if (types.isEmpty) return true;
  return types.any(
    (t) =>
        t == '*/*' ||
        t.startsWith('image/') ||
        t.startsWith('video/') ||
        const {
          '.jpg',
          '.jpeg',
          '.png',
          '.gif',
          '.webp',
          '.heic',
          '.heif',
          '.mp4',
          '.mov',
          '.m4v',
          '.3gp',
        }.contains(t),
  );
}

/// Medientyp einer data:-Adresse, kleingeschrieben und getrimmt (auch
/// Tabulatoren); ohne Typ text/plain wie im Browser; null = nicht lesbar
/// (dann sperren).
String? dataMimeType(Uri u) {
  try {
    final raw = u.toString();
    final comma = raw.indexOf(',');
    if (!raw.startsWith('data:') || comma < 0) return null;
    final head = Uri.decodeComponent(raw.substring(5, comma));
    final type = head.split(';').first.trim().toLowerCase();
    return type.isEmpty ? 'text/plain' : type;
  } catch (_) {
    return null;
  }
}

/// data:-Typen, die im Hauptrahmen als Download durchgehen.
const _dataDownloadTypes = {
  'text/plain',
  'text/csv',
  'application/octet-stream',
  'application/pdf',
  'application/zip',
  'application/json',
  'text/calendar',
};

/// Portal-Adressen, die Android ohne Rückfrage an Dart lädt
/// (regexToAllowSyncUrlLoading, Java-Syntax).
///
/// Ursache (Prüfung 09.12.26): Mit useShouldOverrideUrlLoading bricht das
/// Android-Plugin jede Navigation ab und lädt sie nach der Antwort aus
/// Dart neu (InAppWebViewClient.allowShouldOverrideUrlLoading → loadUrl).
/// Weiterleitungen landen so als eigene Einträge im Verlauf; „‹“ führte
/// dann auf die weiterleitende Seite und gleich wieder vor – man kam
/// nicht zurück. Was [portalNavigation] ohnehin „bleibt“ nennt, lädt jetzt
/// direkt.
/// Bewusst enger als die Regel: keine Adresse mit „logout“ irgendwo vor
/// dem #, kein %-Zeichen in Pfad oder Abfrage (eine kodierte „logout“-
/// Abfrage erkennt erst Dart), nur https und Portal-Hosts. Alles andere
/// geht weiter über [portalNavigation]. Grenze: Fremde Seiten (Moodle-
/// Anbieter, Bibliotheken) behalten den Umweg.
const portalSyncUrl =
    r'(?i)^(?![^#]*logout)https://([a-z0-9-]+\.)*schulportal\.hessen\.de'
    r'(:443)?(/[^?#%\s]*)?(\?[^#%\s]*)?(#.*)?$';

bool _isPortal(Uri u) =>
    u.host == 'schulportal.hessen.de' ||
    u.host.endsWith('.schulportal.hessen.de');

/// Öffnet sich ein Angebot der Schule in der App ([PortalAppPage])? Alles
/// außer absoluten Links, die nicht https sind – die lädt die eingebettete
/// Ansicht nicht (Android ab targetSdk 28, iOS ATS) und gehen wie bisher
/// an den Browser (Nachprüfung 09.12.26).
bool schoolAppInApp(SchoolApp a) =>
    !a.absolute || (a.uri?.scheme.toLowerCase() == 'https');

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

  /// Im Browser öffnen und die Seite schließen (foreignInBrowser,
  /// Videokonferenz).
  leave,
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
/// Telefon-App ohne Antippen öffnen (Prüfbefund 14.11.26). about: und
/// blob: bleiben (leere Rahmen, von der Seite erzeugte Inhalte; Dateien
/// fängt der Download ab), data: nur in eingebetteten Rahmen. Grenze: sms:, intent:// und andere
/// Schemata bleiben gesperrt – safeLaunchUrl öffnet nur Web, E-Mail und
/// Telefon (lib/utils/safe_launch.dart), intent:// könnte beliebige Apps
/// starten.
///
/// Mit [foreignInBrowser] (Videokonferenz) geht eine fremde https-Seite im
/// Hauptrahmen wie bis 9548 an den Browser, und die Seite schließt sich
/// ([PortalNav.leave]).
PortalNav portalNavigation(
  Uri u, {
  required bool mainFrame,
  bool foreignInBrowser = false,
}) {
  final portal = u.scheme == 'https' && _isPortal(u);
  if (portal) {
    // Ungültige Prozent-Kodierung lässt queryParameters werfen – dann roh
    // prüfen statt die Sperre zu verlieren; logout.php auch mit
    // angehängtem Pfad (Nachprüfung 09.12.26).
    bool logoutParam;
    try {
      logoutParam = u.queryParameters.containsKey('logout');
    } on FormatException {
      logoutParam = u.query.toLowerCase().contains('logout');
    }
    final logout =
        logoutParam ||
        u.path == '/login/logout.php' ||
        u.path.startsWith('/login/logout.php/');
    return logout ? PortalNav.block : PortalNav.stay;
  }
  if (u.scheme == 'https') {
    if (u.host == 'accounts.google.com') {
      return mainFrame ? PortalNav.google : PortalNav.block;
    }
    if (foreignInBrowser && mainFrame) return PortalNav.leave;
    return PortalNav.stay;
  }
  if (u.scheme == 'about' || u.scheme == 'blob') return PortalNav.stay;
  // data: nur in eingebetteten Rahmen (Nachprüfung 09.12.26): Android lädt
  // eine erlaubte Navigation neu (Plugin), Chromiums Sperre für
  // seitengesteuerte data:-Seiten im Hauptrahmen griff so nicht – eine
  // nachgebaute Anmeldeseite stünde ohne Host und Schloss unter dem
  // Namen des Angebots. Dateien kommen über onDownloadStarting.
  // data: im Hauptrahmen nur für Typen, die keine Seite mit Skript werden
  // (Erlaubnisliste, Nachprüfung 9555: Blink stellt auch text/xsl als
  // Seite dar). Erlaubte Typen lädt die Ansicht als Download
  // (onDownloadStarting) oder zeigt sie selbst an (Text, Bilder, Audio,
  // Video – harmlos). Der Typ wird selbst gelesen und getrimmt: Uri.data
  // wirft bei kaputten Parametern („text/html;a“), und ein Leerzeichen am
  // Ende („image/svg+xml “) entfernt Chromium (Nachprüfung 9555). Zweites
  // Tor: html, svg, xsl und XML-Typen bleiben gesperrt.
  if (u.scheme == 'data') {
    if (!mainFrame) return PortalNav.stay;
    final mime = dataMimeType(u);
    // XML gezielt (Nachprüfung 9555): „openxmlformats“ (.xlsx, .docx)
    // enthält „xml“, ist aber ein Download; jedes …/xml und …+xml stellt
    // Blink als Dokument dar.
    if (mime == null ||
        mime.contains('html') ||
        mime.contains('svg') ||
        mime.contains('xsl') ||
        mime.endsWith('/xml') ||
        mime.endsWith('+xml')) {
      return PortalNav.block;
    }
    final ok =
        _dataDownloadTypes.contains(mime) ||
        mime.startsWith('image/') ||
        mime.startsWith('audio/') ||
        mime.startsWith('video/') ||
        mime.startsWith('application/vnd.openxmlformats') ||
        mime.startsWith('application/vnd.ms-') ||
        mime.startsWith('application/vnd.oasis.opendocument');
    return ok ? PortalNav.stay : PortalNav.block;
  }
  if (!mainFrame) return PortalNav.block;
  if (u.scheme == 'mailto' || u.scheme == 'tel') return PortalNav.device;
  if (u.scheme == 'http') return PortalNav.browser;
  return PortalNav.block;
}

/// Gleiche Adresse bis auf das #-Fragment (onCreateWindow, href="#").
bool sameExceptFragment(Uri a, Uri b) =>
    a.removeFragment().toString() == b.removeFragment().toString();
