import 'package:flutter/foundation.dart';

/// Auftrag an den Reiter „Nachrichten“: Liste „Nachrichten“ ohne Suche
/// zeigen (Tipp auf die Sammelmeldung, preview_shell.dart _onWidgetTarget).
/// Ursache (Nachprüfung 08.12.26): Der Reiter behält „Zahlungen“ und einen
/// Suchbegriff; ein Tipp landete sonst dort statt bei der neuen Nachricht.
final messagesRequest = ValueNotifier<bool>(false);
