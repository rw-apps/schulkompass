import 'package:flutter/foundation.dart';

/// Auftrag an den Reiter „Nachrichten“: Liste [value] zeigen (0 =
/// „Nachrichten“, 1 = „Zahlungen“), ohne Suche; null = kein Auftrag. Gesetzt
/// beim Tipp auf die Sammelmeldung (preview_shell.dart _onWidgetTarget).
/// Ursache (Nachprüfung 08.12.26): Der Reiter behält Liste und Suchbegriff;
/// ein Tipp landete sonst dort statt beim Neuen.
final messagesRequest = ValueNotifier<int?>(null);
