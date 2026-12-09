import 'package:liblanis/liblanis.dart' show TypedSettings;

import 'mensa_store.dart' show forgetMensaOwners;

/// Konto, für das die eingebetteten Seiten zuletzt Cookies gesammelt haben.
const portalWebOwnerKey = 'fork-portal/web-owner';

/// Vor dem Laden für [owner] (Konto): Waren die eingebetteten Seiten zuletzt
/// für ein anderes Konto angemeldet, alle Cookies leeren. Ursache
/// (09.12.26): Alle eingebetteten Ansichten der App teilen einen Cookie-
/// Speicher (Android: globaler CookieManager; iOS: Standard-Datenspeicher –
/// für webview_flutter und flutter_inappwebview gleich); ohne Leeren bliebe
/// die Anmeldung beim Anbieter (bettermarks u. Ä.) des einen Kindes hängen,
/// und das Geschwister landete in dessen Konto. Fürs selbe Kind bleibt man
/// angemeldet. Aufgerufen von den Angeboten der Schule
/// (ui/more/portal_app_page.dart) und von Moodle (lib/view/moodle.dart),
/// dort laufen eingebundene Anbieter ebenso.
///
/// Die Essensseite vergisst dabei, wer beim Caterer angemeldet war
/// (forgetMensaOwners), und meldet sich bei hinterlegtem Zugang selbst neu
/// an (meal_fetcher.dart). Läuft gerade eine Essensbestellung ([busy],
/// MealOrderRunner.running), wartet das Leeren bis zu [maxWait] – mitten in
/// der Bestellung abzumelden, vermeidet auch MealFetcher ausdrücklich
/// (Nachprüfung 09.12.26). Grenze: Dauert die Bestellung länger, wird
/// trotzdem geleert; die Bestellung meldet dann ihren Fehler selbst.
/// Beim ersten Öffnen nach dem Update ist kein Konto vermerkt – dann wird
/// einmal geleert, auch die Anmeldung beim Caterer.
Future<void> claimPortalWeb(
  TypedSettings settings,
  String owner, {
  required Future<void> Function() clearAll,
  bool Function()? busy,
  Duration maxWait = const Duration(seconds: 60),
  Duration poll = const Duration(milliseconds: 500),
}) async {
  if (settings.getString(portalWebOwnerKey) == owner) return;
  final until = DateTime.now().add(maxWait);
  while ((busy?.call() ?? false) && DateTime.now().isBefore(until)) {
    await Future<void>.delayed(poll);
  }
  await clearAll();
  forgetMensaOwners(settings, by: owner);
  settings.setString(portalWebOwnerKey, owner);
}

/// Cookies wurden außerhalb von [claimPortalWeb] geleert (Essensseite,
/// meal_fetcher.dart, mensa_page.dart): Vermerk löschen. Ursache
/// (Nachprüfung 09.12.26): Ist der Caterer zugleich ein Angebot der Schule,
/// meldet sich dort danach Kind B an – öffnete Kind A anschließend die
/// Angebote, galt der alte Vermerk „A“, es wurde nicht geleert, und A sah
/// die Sitzung von B. Ohne Vermerk leert das nächste Öffnen einmal.
void forgetPortalWebOwner(TypedSettings settings) =>
    settings.setString(portalWebOwnerKey, null);
