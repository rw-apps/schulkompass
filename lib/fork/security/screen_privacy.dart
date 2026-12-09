import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Gemeinsame Einstellung „Im App-Wechsler verbergen“ (Entwurf haertung,
/// Abnahme 09.12.26). Vorgabe aus.
const hideInSwitcherKey = 'fork/hide-in-switcher';

/// Austauschbar für Tests.
Future<void> Function(bool secure) screenSecureImpl = (secure) =>
    const MethodChannel(
      'schulportal/window',
    ).invokeMethod<void>('secure', {'on': secure});

bool hideInSwitcher(TypedSettings shared) =>
    shared.getBool(hideInSwitcherKey) ?? false;

/// Fenster der App als geschützt markieren (Android FLAG_SECURE,
/// MainActivity, Kanal `schulportal/window`): Die Vorschau im App-Wechsler
/// bleibt leer, Bildschirmfotos und -aufnahmen sind gesperrt.
///
/// Ursache (Sicherheitsprüfung 09.12.26): Ohne zeigte der App-Wechsler
/// Stundenplan, Mails und Kontodaten jedem, der das entsperrte Handy kurz
/// in der Hand hat. Als Schalter statt immer an: Bildschirmfotos (etwa für
/// Rückfragen an den Entwickler) gingen sonst gar nicht mehr. Grenze: nur
/// Android; auf iOS tut der Schalter nichts. Fehlt der Kanal (Tests), still.
Future<void> applyHideInSwitcher(TypedSettings shared) async {
  if (!Platform.isAndroid) return;
  try {
    await screenSecureImpl(hideInSwitcher(shared));
  } on MissingPluginException {
    // Tests, andere Einbettung.
  } on PlatformException {
    // Fenster gerade nicht da – beim nächsten Start erneut.
  }
}
