// Links in einem Angebot der Schule (PortalAppPage, Nachprüfung 14.11.26;
// fremde Seiten in der App seit 09.12.26).
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/ui/more/portal_app_page.dart';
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
}
