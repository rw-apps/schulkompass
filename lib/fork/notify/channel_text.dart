import 'dart:ui' show PlatformDispatcher;

import '../l10n/l10n.dart';

/// Beschreibung des Benachrichtigungskanals (Android-Einstellungen → App →
/// Benachrichtigungen). Ursache (Nachprüfung 9573): Sie stand fest auf
/// Englisch („Applet notifications“). Grenze: Android übernimmt sie nur beim
/// Anlegen des Kanals; ein bestehender Kanal behält die alte Beschreibung,
/// bis die App neu installiert wird. Ohne [t] in der Gerätesprache.
String notifyChannelDescription([ForkL10n? t]) =>
    (t ??
            forkL10nFor(
              resolveLanguage(
                null,
                PlatformDispatcher.instance.locale.languageCode,
              ),
            ))
        .notifyChannelDescription;
