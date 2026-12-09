// Links in einem Angebot der Schule (PortalAppPage, Nachprüfung 14.11.26;
// fremde Seiten in der App seit 09.12.26).
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:lanis/fork/school_apps.dart';
import 'package:lanis/fork/ui/file_open.dart';
import 'package:lanis/fork/ui/more/portal_app_page.dart';
import 'package:lanis/fork/web_owner.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

import 'mail_data_test.dart' show memSettings;

void main() {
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
}
