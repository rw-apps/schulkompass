import 'package:flutter/material.dart';

import 'live/family.dart';

/// Lese-Seite im Navigator des Reiters öffnen (Leiste bleibt sichtbar), im
/// Rahmen des öffnenden Kontos.
///
/// Ursache: siehe FamilyMember.around – neue Routen erben den Rahmen des
/// Navigators, nicht den der öffnenden Seite. Grenze: Einstellungen öffnen
/// bewusst OHNE diesen Rahmen (sie gehören zum aktiven Konto, samt Abmelden).
///
/// [kidChips]: Kind-Pillen oben (SubpageKidChips) – für Lese-Seiten eines
/// Kindes. [member]: Konto der Seite, wenn der Aufrufer nicht in dessen
/// Rahmen liegt (Ansichten „Alle“).
Future<T?> pushInTab<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool kidChips = false,
  FamilyMember? member,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<T>(
      builder: _once(context, builder, kidChips: kidChips, member: member),
    ),
  );
}

/// Seite zum Eingeben über der ganzen App öffnen – ohne Leiste unten, im
/// Rahmen des öffnenden Kontos.
///
/// Ursache (Entscheidung 17.10.26): Lese-Seiten (Kursseite, Unterhaltung,
/// Einstellungen) öffnen im Navigator ihres Reiters, die Leiste bleibt
/// sichtbar (preview_shell.dart, _TabNavigator). Bei Eingabe-Seiten (Neue
/// Nachricht, Krankmeldung, Abgabe, Mensa-Bestellseite) kostete die Leiste
/// Platz neben der Tastatur, und ein versehentlicher Reiterwechsel ließe den
/// angefangenen Text im Hintergrund liegen. Grenze: Auch hier gilt
/// Android-Zurück bzw. „Schließen“ oben – ein Reiterwechsel ist von dort
/// bewusst nicht möglich.
///
/// [member]: Rahmen eines bestimmten Kindes, wenn der öffnende Bereich
/// keinem gehört („Alle“ – Abgabe aus der gemeinsamen Liste, 15.11.26).
Future<T?> pushFullScreen<T>(
  BuildContext context,
  WidgetBuilder builder, {
  FamilyMember? member,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<T>(builder: _once(context, builder, member: member)),
  );
}

/// Baut die Seite genau einmal und im Rahmen des öffnenden Kontos.
///
/// Ursache (Absturz 17.10.26, 9349, „Using ref when a widget … has been
/// unmounted“, symbolisiert: LiveCoursesPage._detail → ref.read): Eine
/// Route ruft ihren builder bei jedem Neuaufbau erneut auf (z. B. wenn sich
/// FamilyData ändert). Die Aufrufer lesen darin `ref` der öffnenden Seite –
/// die ist nach einem Kindwechsel schon entsorgt. Jetzt entsteht die Seite
/// beim ersten Aufbau direkt nach dem Öffnen und bleibt dieselbe. Grenze:
/// Was die Seite von außen bekam, aktualisiert sie nur über ihre eigenen
/// Daten (Kursseite, Unterhaltung laden selbst).
///
/// Die Kind-Pillen liegen INNERHALB des Rahmens, damit sie das Kind der
/// Seite kennen; ob „Alle“ angeboten wird, gilt wie im öffnenden Bereich
/// (FamilyArea, beim Öffnen gelesen).
WidgetBuilder _once(
  BuildContext context,
  WidgetBuilder builder, {
  bool kidChips = false,
  FamilyMember? member,
}) {
  final scoped = member ?? FamilyMember.around(context);
  final withAll = FamilyArea.withAllOf(context);
  Widget page(BuildContext c) => kidChips
      ? SubpageKidChips(withAll: withAll, child: builder(c))
      : builder(c);
  Widget? built;
  return (c) => built ??= scoped?.scope(page(c)) ?? page(c);
}

/// Seiten über der App (Wurzel-Navigator), die ein Tipp im Widget oder auf
/// eine Benachrichtigung nicht schließen darf, samt Prüfung zum Zeitpunkt
/// des Tipps ([KeepOnLaunch]).
final _keptOnLaunch = <Route<dynamic>, bool Function()>{};

/// Für Seiten mit Eingaben oder laufendem Senden: Solange [keepOnLaunch]
/// gilt, schließt ein Tipp im Widget die Seite nicht ([closeForLaunch]).
///
/// Ursache (Prüfung 06.12.26): Ein Tipp wählte nur den Reiter unter der
/// Seite – war die Seite des Caterers oder „Essen“ offen, blieb sie darüber
/// stehen, und die App sprang scheinbar nirgendwohin. Jetzt schließen
/// solche Seiten; was Eingaben verlöre oder einen Vorgang abbräche
/// (Bestellung, Senden, Hochladen), bleibt stehen.
mixin KeepOnLaunch<T extends StatefulWidget> on State<T> {
  /// Zum Zeitpunkt des Tipps gefragt, nicht beim Aufbau – getippter Text
  /// löst nicht immer einen Neuaufbau aus.
  bool get keepOnLaunch;

  Route<dynamic>? _launchRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = ModalRoute.of(context);
    if (r == _launchRoute) return;
    if (_launchRoute case final old?) _keptOnLaunch.remove(old);
    _launchRoute = r;
    if (r != null) _keptOnLaunch[r] = () => mounted && keepOnLaunch;
  }

  @override
  void dispose() {
    if (_launchRoute case final r?) _keptOnLaunch.remove(r);
    super.dispose();
  }
}

/// Vor einem Sprung aus Widget oder Benachrichtigung: alles über der Seite
/// von [context] im Wurzel-Navigator schließen (Seite des Caterers,
/// „Essen“, Blätter, Rückfragen, Moodle). Bleibt eine Seite mit
/// [KeepOnLaunch] stehen, liefert es false – dann nicht springen, die
/// Eingabe bleibt sichtbar.
///
/// Absichtlich `pop` statt `maybePop`: Lese-Seiten mit eigenem Zurück
/// (Webseiten im Verlauf, PopScope canPop: false) würden sonst nie
/// schließen. Grenze: Eine offene Rückfrage über einer bleibenden Seite
/// schließt (wie „Abbrechen“).
bool closeForLaunch(BuildContext context) {
  final home = ModalRoute.of(context);
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (home == null || nav == null) return true;
  var reached = true;
  nav.popUntil((r) {
    if (r == home || r.isFirst) return true;
    if (_keptOnLaunch[r]?.call() ?? false) {
      reached = false;
      return true;
    }
    return false;
  });
  return reached;
}
