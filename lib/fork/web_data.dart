import 'dart:io' show Platform;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Alles leeren, was eingebettete Seiten auf dem Gerät ablegen: Cookies,
/// Web-Speicher (localStorage, IndexedDB) und den Seiten-Cache – für
/// claimPortalWeb (web_owner.dart), wenn ein anderes Kind die eingebetteten
/// Seiten öffnet.
///
/// Ursache (Nachprüfung 09.12.26): Vorher wurden nur Cookies geleert. Viele
/// Web-Apps (Lernplattformen als Single-Page-App) halten ihre Anmeldung als
/// Token im localStorage; Kind B landete dann trotz leerer Cookies im Konto
/// von Kind A. Der Speicher ist je Plattform einer für alle eingebetteten
/// Ansichten der App (webview_flutter für Moodle und Essen,
/// flutter_inappwebview für die Angebote): Android globaler CookieManager
/// und WebStorage des App-Prozesses, iOS der Standard-Datenspeicher von
/// WKWebView.
///
/// Grenzen: Android leert mit WebStorage.deleteAllData localStorage,
/// IndexedDB und Web SQL, aber keine Service-Worker-Registrierungen; eine
/// Seite, die ihre Anmeldung nur im Service Worker hält, bliebe angemeldet
/// (bisher kein solcher Anbieter bekannt). iOS leert alle Datenarten
/// (WebsiteDataType.ALL). Scheitert das Leeren der Cookies, wirft es
/// weiter (claimPortalWeb vermerkt dann kein neues Konto, die Seite zeigt
/// ihren Fehler); die übrigen Teile sind einzeln abgesichert, damit eine
/// fehlende Umsetzung nicht das Öffnen verhindert.
Future<void> clearEmbeddedWebData() async {
  Future<void> safe(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }

  await CookieManager.instance().deleteAllCookies();
  if (Platform.isAndroid) {
    await safe(() => WebStorageManager.instance().deleteAllData());
    await safe(() => InAppWebViewController.clearAllCache());
  } else if (Platform.isIOS) {
    await safe(
      () => WebStorageManager.instance().removeDataModifiedSince(
        dataTypes: WebsiteDataType.ALL,
        date: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  }
}
