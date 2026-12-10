/// Persönliches aus einem Absturzbericht entfernen, bevor er kopiert oder
/// per Mail verschickt wird (startup_error_view.dart generateErrorReport).
///
/// Ursache (Prüfung 09.12.26): Der Bericht enthält Fehlertext, Stapel und
/// den Protokollverlauf (logger.getHistory). Dort können Adressen mit
/// Sitzungs- oder Anmeldedaten in der Abfrage stehen (safe_launch.dart
/// protokolliert nicht öffnbare Adressen, Dio-Fehler nennen die Anfrage),
/// dazu Mailadressen und Schlüssel. Kopiert landet das schnell in einem
/// Chat. Ohne Abhängigkeiten, weil der Notfallschirm möglichst wenig laden
/// soll.
///
/// Grenzen: Namen im Fließtext eines Fehlers (z. B. ein Dateiname mit dem
/// Namen des Kindes) erkennt das nicht; die Schulnummer bleibt, in Cookie
/// und Adresse (i=…; nicht geheim, hilft bei der Suche).
String redactCrashReport(String text) {
  var s = text;
  // Abfragewerte jeder Adresse: Schlüssel bleiben, Werte nicht – außer der
  // Schulnummer (i), wie im Cookie.
  s = s.replaceAllMapped(
    RegExp(r'([?&#])([\w.\-\[\]]+)=([^&#\s"\x27<>]*)'),
    (m) => m[3]!.isEmpty || m[2] == 'i' ? m[0]! : '${m[1]}${m[2]}=…',
  );
  // Zugangsdaten in Adressen (https://name:pass@host).
  s = s.replaceAllMapped(
    RegExp(r'(\w+://)[^/\s:@]+:[^/\s@]+@'),
    (m) => '${m[1]}…@',
  );
  // Mailadressen, auch prozentkodiert (%40).
  s = s.replaceAll(
    RegExp(r'[\w.+\-]+(@|%40)[\w\-]+(\.[\w\-]+)+', caseSensitive: false),
    '…@…',
  );
  // Geheimnisse als Schlüssel/Wert, auch als JSON („"password":"x"“) und
  // mit Wert in Anführungszeichen. Nicht „code“: Das schwärzte Fehlercodes
  // („status code: 500“, Nachprüfung 09.12.26); ein code in einer Adresse
  // fällt unter die Abfrage-Regel.
  s = s.replaceAllMapped(
    RegExp(
      '(["\']?)\\b(sid|SPH-Session|PHPSESSID|session|MoodleSession\\w*|'
      'token|access_token|refresh_token|id_token|client_secret|'
      'password|passwort)\\1\\s*[:=]\\s*'
      '("[^"]*"|\'[^\']*\'|[^;\\s,&"\']+)',
      caseSensitive: false,
    ),
    (m) => '${m[1]}${m[2]}${m[1]}=…',
  );
  s = s.replaceAllMapped(
    RegExp(r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=\-]+'),
    (m) => '${m[1]} …',
  );
  // Lange Zufallsfolgen (Schlüssel, Kennungen): nur mit Ziffern UND
  // Buchstaben – sonst fielen lange Klassen- und Paketnamen aus dem Stapel
  // weg (Nachprüfung 09.12.26). Grenze: Die Build-Signatur (Hex) wird mit
  // geschwärzt.
  s = s.replaceAll(
    RegExp(
      r'\b(?=[A-Za-z0-9_\-]*\d)(?=[A-Za-z0-9_\-]*[A-Za-z])[A-Za-z0-9_\-]{32,}\b',
    ),
    '…',
  );
  return s;
}
