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
/// Namen des Kindes) erkennt das nicht; die Schulnummer bleibt (nicht
/// geheim, hilft bei der Suche).
String redactCrashReport(String text) {
  var s = text;
  // Abfragewerte jeder Adresse: Schlüssel bleiben, Werte nicht.
  s = s.replaceAllMapped(
    RegExp(r'([?&#][\w.\-\[\]]+)=([^&#\s"\x27<>]*)'),
    (m) => m[2]!.isEmpty ? m[0]! : '${m[1]}=…',
  );
  // Zugangsdaten in Adressen (https://name:pass@host).
  s = s.replaceAllMapped(
    RegExp(r'(\w+://)[^/\s:@]+:[^/\s@]+@'),
    (m) => '${m[1]}…@',
  );
  // Mailadressen.
  s = s.replaceAll(RegExp(r'[\w.+\-]+@[\w\-]+(\.[\w\-]+)+'), '…@…');
  // Cookies und Kopfzeilen mit Geheimnissen.
  s = s.replaceAllMapped(
    RegExp(
      r'\b(sid|SPH-Session|MoodleSession\w*|token|access_token|refresh_token|'
      r'password|passwort|code)\s*[:=]\s*[^;\s,&"\x27]+',
      caseSensitive: false,
    ),
    (m) => '${m[1]}=…',
  );
  s = s.replaceAllMapped(
    RegExp(r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=\-]+'),
    (m) => '${m[1]} …',
  );
  // Lange Zufallsfolgen (Schlüssel, Kennungen).
  s = s.replaceAll(RegExp(r'\b[A-Za-z0-9_\-]{32,}\b'), '…');
  return s;
}
