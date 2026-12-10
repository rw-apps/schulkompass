// Links in einem Angebot der Schule (PortalAppPage, Nachprüfung 14.11.26;
// fremde Seiten in der App seit 09.12.26).
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:lanis/fork/school_apps.dart';
import 'package:lanis/fork/ui/file_open.dart';
import 'package:lanis/fork/ui/more/portal_app_page.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:lanis/fork/web_owner.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

import 'mail_data_test.dart' show memSettings;

void main() {
  test('href="#": gleiche Seite bis auf das Fragment', () {
    final cur = Uri.parse('https://example.org/app/start?x=1');
    expect(
      sameExceptFragment(Uri.parse('https://example.org/app/start?x=1#'), cur),
      isTrue,
    );
    expect(
      sameExceptFragment(Uri.parse('https://example.org/app/start?x=1#a'), cur),
      isTrue,
    );
    expect(
      sameExceptFragment(Uri.parse('https://example.org/app/x'), cur),
      isFalse,
    );
  });

  PortalNav nav(String url, {bool main = true}) =>
      portalNavigation(Uri.parse(url), mainFrame: main);

  test('Portal bleibt, Abmelden gesperrt', () {
    expect(nav('https://start.schulportal.hessen.de/wahl.php'), PortalNav.stay);
    expect(nav('https://login.schulportal.hessen.de/?x=1'), PortalNav.stay);
    expect(
      nav('https://start.schulportal.hessen.de/index.php?logout=all'),
      PortalNav.block,
    );
    expect(
      nav('https://mo1.schulportal.hessen.de/login/logout.php'),
      PortalNav.block,
    );
    // Kaputte Kodierung und angehängter Pfad umgehen die Sperre nicht
    // (Nachprüfung 09.12.26).
    expect(
      nav('https://start.schulportal.hessen.de/x?y=%E0%A4%A&logout=all'),
      PortalNav.block,
    );
    expect(
      nav('https://mo1.schulportal.hessen.de/login/logout.php/x'),
      PortalNav.block,
    );
    // Nur https; unverschlüsselt an den Browser.
    expect(nav('http://start.schulportal.hessen.de/'), PortalNav.browser);
  });

  test('E-Mail und Telefon ans Gerät, sonst gesperrt', () {
    expect(nav('mailto:info@schule.example'), PortalNav.device);
    expect(nav('tel:+49123'), PortalNav.device);
    expect(nav('sms:+49123'), PortalNav.block);
    expect(nav('intent://scan/#Intent;scheme=x;end'), PortalNav.block);
    expect(nav('javascript:alert(1)'), PortalNav.block);
  });

  test('Fremde https-Seiten bleiben in der App, auch in Rahmen', () {
    expect(nav('https://lern.example/'), PortalNav.stay);
    expect(nav('https://lern.example/', main: false), PortalNav.stay);
    expect(nav('https://schulportal.hessen.de.example/'), PortalNav.stay);
    expect(nav('about:blank', main: false), PortalNav.stay);
    expect(nav('blob:https://lern.example/1'), PortalNav.stay);
    // data: nur in Rahmen – im Hauptrahmen eine Seite ohne Host.
    expect(nav('data:text/html,<p>x', main: false), PortalNav.stay);
    expect(nav('data:text/html,<p>x'), PortalNav.block);
    expect(nav('data:image/svg+xml,<svg/>'), PortalNav.block);
    // Andere Typen gehen an den Download.
    expect(nav('data:text/csv,a;b'), PortalNav.stay);
    expect(nav('data:application/pdf;base64,JVBE'), PortalNav.stay);
    // Erlaubnisliste: text/xsl stellt Blink als Seite dar.
    expect(nav('data:text/xsl,<x/>'), PortalNav.block);
    // Leerzeichen am Typ und kaputte Parameter sperren statt durchlassen
    // (Nachprüfung 9555).
    expect(nav('data:image/svg+xml ,<svg/>'), PortalNav.block);
    expect(nav('data:image/svg+xml%20,<svg/>'), PortalNav.block);
    // Uri.parse lehnt diese ab; in der App kommen sie als ungültige WebUri
    // ohne Schema an und fallen auf das abschließende „sperren“. Hier über
    // den Konstruktor: dataMimeType sperrt sie ebenso.
    for (final path in [
      'text/html;a,<p>x',
      'text/html;base64;x=y,PHA+',
      'image/svg+xml;,<svg/>',
    ]) {
      expect(
        portalNavigation(Uri(scheme: 'data', path: path), mainFrame: true),
        PortalNav.block,
        reason: path,
      );
    }
    expect(nav('data:image/png;base64,iVBO'), PortalNav.stay);
    // Office-Exporte (openxmlformats enthält „xml“) gehen durch.
    expect(
      nav(
        'data:application/vnd.openxmlformats-officedocument.spreadsheetml'
        '.sheet;base64,UEsD',
      ),
      PortalNav.stay,
    );
    expect(nav('data:application/xml,<x/>'), PortalNav.block);
    expect(nav('data:application/atom+xml,<x/>'), PortalNav.block);
    // Fremde Seite aus einem neuen Fenster: Videokonferenz an den Browser.
    expect(
      portalNavigation(
        Uri.parse('https://konferenz.example/raum'),
        mainFrame: true,
        foreignInBrowser: true,
      ),
      PortalNav.leave,
    );
    // Unverschlüsselt und Telefon nur aus dem Hauptrahmen.
    expect(nav('http://lern.example/'), PortalNav.browser);
    expect(nav('http://lern.example/', main: false), PortalNav.block);
    expect(nav('tel:+49123', main: false), PortalNav.block);
    expect(
      nav('https://start.schulportal.hessen.de/img.php', main: false),
      PortalNav.stay,
    );
  });

  test('Google-Anmeldung an den Browser', () {
    expect(
      nav('https://accounts.google.com/o/oauth2/auth?x=1'),
      PortalNav.google,
    );
    expect(nav('https://accounts.google.com/', main: false), PortalNav.block);
  });

  test('Download-Name: Vorschlag, Content-Disposition, Pfad', () {
    final u = Uri.parse('https://lern.example/files/blatt%201.pdf?x=1');
    expect(downloadFileName(suggested: 'a.pdf', url: u), 'a.pdf');
    expect(
      downloadFileName(
        contentDisposition: "attachment; filename*=UTF-8''%C3%9Cbung.pdf",
        url: u,
      ),
      'Übung.pdf',
    );
    expect(
      downloadFileName(
        contentDisposition: 'attachment; filename="Liste.xlsx"',
        url: u,
      ),
      'Liste.xlsx',
    );
    expect(downloadFileName(url: u), 'blatt 1.pdf');
    expect(downloadFileName(suggested: '../x/y.pdf', url: u), '.._x_y.pdf');
    expect(
      downloadFileName(url: Uri.parse('blob:https://lern.example/1')),
      'download',
    );
  });

  test('Kinder getrennt: anderes Konto leert alle Cookies', () async {
    final TypedSettings s = memSettings();
    var cleared = 0;
    Future<void> clear() async => cleared++;
    s.setString('fork-mensa/last', '{"x":{"owner":"1:a","name":""}}');
    await claimPortalWeb(s, '1', clearAll: clear);
    // Erstes Öffnen nach dem Update: einmal leeren.
    expect(cleared, 1);
    expect(s.getString('fork-mensa/last'), isNull);
    await claimPortalWeb(s, '1', clearAll: clear);
    expect(cleared, 1);
    await claimPortalWeb(s, '2', clearAll: clear);
    expect(cleared, 2);
    expect(s.getString(portalWebOwnerKey), '2');
  });

  test('Videokonferenz: fremde Seite an den Browser, Seite schließt', () {
    PortalNav v(String url, {bool main = true}) => portalNavigation(
      Uri.parse(url),
      mainFrame: main,
      foreignInBrowser: true,
    );
    expect(v('https://konferenz.example/raum'), PortalNav.leave);
    expect(v('https://konferenz.example/x', main: false), PortalNav.stay);
    expect(v('https://start.schulportal.hessen.de/x'), PortalNav.stay);
  });

  test('Absolute http-Links der Schule gehen an den Browser', () {
    SchoolApp a(String link) => SchoolApp(name: 'x', link: link, folder: 'f');
    expect(schoolAppInApp(a('https://lern.example/')), isTrue);
    expect(schoolAppInApp(a('HTTPS://lern.example/')), isTrue);
    expect(schoolAppInApp(a('http://schule.example/')), isFalse);
    expect(schoolAppInApp(a('index.php?a=f&e=l1')), isTrue);
    expect(schoolAppInApp(a('wahl.php')), isTrue);
  });

  test('Installationsdateien nie laden', () {
    expect(isBlockedDownload('app.APK', null), isTrue);
    expect(
      isBlockedDownload('x', 'application/vnd.android.package-archive'),
      isTrue,
    );
    expect(isBlockedDownload('blatt.pdf', 'application/pdf'), isFalse);
  });

  test('safeFileName: Grenzen', () {
    expect(safeFileName('..'), 'datei');
    expect(safeFileName('.'), 'datei');
    expect(safeFileName('   '), 'datei');
    expect(safeFileName('a/b\\c.pdf'), 'a_b_c.pdf');
    final long = '${'😀' * 70}.pdf';
    final s = safeFileName(long);
    expect(s.endsWith('.pdf'), isTrue);
    expect(s.runes.length, lessThanOrEqualTo(60));
  });

  test('Alte Downloads nach einer Stunde weg', () async {
    final root = await Directory.systemTemp.createTemp('angebote');
    final now = DateTime(2026, 12, 9, 12);
    final old = Directory(
      '${root.path}/${now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch}',
    )..createSync();
    final fresh = Directory(
      '${root.path}/${now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch}',
    )..createSync();
    final other = Directory('${root.path}/fremd')..createSync();
    await pruneDownloads(root, now);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
    await root.delete(recursive: true);
  });

  test('Kinder getrennt: wartet auf laufende Essensbestellung', () async {
    final s = memSettings();
    s.setString(portalWebOwnerKey, '1');
    var busy = true;
    var cleared = false;
    final f = claimPortalWeb(
      s,
      '2',
      clearAll: () async => cleared = true,
      busy: () => busy,
      poll: const Duration(milliseconds: 5),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(cleared, isFalse);
    busy = false;
    await f;
    expect(cleared, isTrue);
    // Höchstens maxWait warten, dann trotzdem leeren.
    s.setString(portalWebOwnerKey, '1');
    cleared = false;
    await claimPortalWeb(
      s,
      '2',
      clearAll: () async => cleared = true,
      busy: () => true,
      maxWait: const Duration(milliseconds: 20),
      poll: const Duration(milliseconds: 5),
    );
    expect(cleared, isTrue);
  });

  test('Content-Disposition vor dem Vorschlag der Ansicht (Android rät mit '
      'guessFileName; Nachprüfung 09.12.26)', () {
    expect(
      downloadFileName(
        suggested: 'download.pdf',
        contentDisposition: "attachment; filename*=UTF-8''%C3%9Cbung.pdf",
        url: Uri.parse('https://lern.example/f?id=1'),
      ),
      'Übung.pdf',
    );
  });

  test('Download-Cookies nur für passende Domain, Secure und Pfad', () {
    Cookie c(String name, {String? domain, bool? secure, String? path}) =>
        Cookie(
          name: name,
          value: 'v',
          domain: domain,
          isSecure: secure,
          path: path,
        );
    final all = [
      c('a', domain: '.lern.example'),
      c('b', domain: 'lern.example', secure: true),
      c('c', domain: 'evillern.example'),
      c('d', domain: 'lern.example', path: '/kurs'),
      c('e'), // Android: ohne Domain, schon gefiltert
    ];
    List<String> names(String url) => [
      for (final x in downloadCookies(Uri.parse(url), all)) x.name,
    ];
    // b und d sind Host-Cookies (ohne Punkt): nur genau lern.example.
    expect(names('https://www.lern.example/kurs/1'), ['a', 'e']);
    expect(names('https://lern.example/kurs/1'), ['a', 'b', 'd', 'e']);
    expect(names('https://lern.example/andere'), ['a', 'b', 'e']);
    expect(names('http://lern.example/kurs'), ['a', 'd', 'e']);
    expect(names('https://evillern.example/'), ['c', 'e']);
  });

  test('Direkt geladen wird nur, was die Regel ohnehin „bleibt“ nennt '
      '(portalSyncUrl, Prüfung 09.12.26)', () {
    // Dart kennt kein (?i) – gleichwertig ohne Präfix, ohne Groß/klein.
    final re = RegExp(portalSyncUrl.substring(4), caseSensitive: false);
    for (final u in [
      'https://start.schulportal.hessen.de/index.php',
      'https://schulportal.hessen.de',
      'https://mo1234.schulportal.hessen.de/course/view.php?id=7#s2',
      'https://login.schulportal.hessen.de/?url=aHR0cHM6Ly9',
    ]) {
      expect(re.hasMatch(u), isTrue, reason: u);
      expect(
        portalNavigation(Uri.parse(u), mainFrame: true),
        PortalNav.stay,
        reason: u,
      );
    }
    for (final u in [
      'https://start.schulportal.hessen.de/index.php?logout=1',
      'https://login.schulportal.hessen.de/login/logout.php',
      'https://start.schulportal.hessen.de/x.php?logou%74=1',
      'https://start.schulportal.hessen.de/a%2Fb',
      'http://start.schulportal.hessen.de/',
      'https://schulportal.hessen.de.example.org/',
      'https://evil.example/https://start.schulportal.hessen.de/',
      'https://start.schulportal.hessen.de@evil.example/',
    ]) {
      expect(re.hasMatch(u), isFalse, reason: u);
    }
  });

  test('Kamera-Erlaubnis nur, wenn das Feld Fotos oder Videos nimmt', () {
    expect(cameraMayHelp(const []), isTrue);
    expect(cameraMayHelp(const ['']), isTrue);
    expect(cameraMayHelp(const ['image/*']), isTrue);
    expect(cameraMayHelp(const ['.pdf,.jpg']), isTrue);
    expect(cameraMayHelp(const ['application/pdf']), isFalse);
    expect(cameraMayHelp(const ['.docx', 'text/plain']), isFalse);
  });
}
