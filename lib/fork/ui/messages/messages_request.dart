import 'package:flutter/foundation.dart';

/// Auftrag an den Reiter „Nachrichten“: die Liste ohne Suche zeigen; false =
/// kein Auftrag. Gesetzt beim Tipp auf die Sammelmeldung mit neuen
/// Nachrichten (preview_shell.dart _onWidgetTarget). Ursache (Nachprüfung
/// 08.12.26): Der Reiter behält Liste und Suchbegriff; ein Tipp landete
/// sonst dort statt beim Neuen. Zahlungen öffnen seit 09.12.26 direkt die
/// Übersicht unter „Mehr“ (der Reiter „Zahlungen“ in „Post“ entfiel).
final messagesRequest = ValueNotifier<bool>(false);
