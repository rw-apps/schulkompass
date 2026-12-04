import 'dart:math' as math;

import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Schalter der Benachrichtigungen, gemeinsam für „Was und wann“
/// (notify_settings_page.dart) und den Hintergrund (background_service.dart,
/// notify_task.dart).

/// Je Konto: große Termine am Vorabend (notices.dart, isBigEvent).
///
/// Ursache (Abnahme 27.10.26): Bisher hingen sie am Schalter für den
/// Vertretungsplan („Ausfall, Vertretung, große Termine“) – kurzfristig
/// Dringendes und Planbares ließen sich nicht getrennt abschalten. Ohne
/// eigenen Eintrag gilt der bisherige Schalter weiter, damit nach dem Update
/// nichts von selbst an- oder ausgeht.
const notifyEventsKey = 'notification-events';

bool notifyEventsOn(TypedSettings account) =>
    account.getBool(notifyEventsKey) ??
    (account.getBool('notification-vertretungsplan.php') ?? true);

/// Für alle Konten: neue Nachrichten auch außerhalb des Zeitfensters,
/// dann ohne Ton (Abnahme 27.10.26, „Nachrichten auch nachts“). Standard
/// aus: Das Zeitfenster schützt die Nachtruhe.
const notifyNightMessagesKey = 'fork-notify/night-messages';

bool notifyNightMessages(TypedSettings shared) =>
    shared.getBool(notifyNightMessagesKey) ?? false;

/// Für alle Konten: Beginn des letzten vollständigen Hintergrundlaufs im
/// Zeitfenster mit mindestens einer Anmeldung (ISO-8601), geschrieben von
/// callbackDispatcher (background_service.dart); Grundlage des Turnus
/// (fullRunInterval).
const notifyLastFullRunKey = 'fork-notify/last-full-run';

DateTime? lastFullRun(TypedSettings shared) =>
    DateTime.tryParse(shared.getString(notifyLastFullRunKey) ?? '');

void noteFullRun(TypedSettings shared, DateTime at) =>
    shared.setString(notifyLastFullRunKey, at.toIso8601String());

/// Braucht es den Einmal-Lauf kurz nach dem Start (setupBackgroundService)?
///
/// Ursache (Prüfung 27.10.26, Befund 9): Er wurde bei JEDEM App-Start
/// geplant und meldete 10 s später jedes Konto noch einmal an – zusätzlich
/// zur Anmeldung der App selbst (AuthController, FamilyScope). Gedacht ist
/// er für die erste Meldung bald nach dem Einrichten. Jetzt nur, wenn noch
/// nie ein vollständiger Lauf war oder der letzte mindestens einen Abstand
/// [interval] (der regelmäßigen Abfrage) zurückliegt.
///
/// Grenze: Liegt [lastRun] in der Zukunft (Uhr zurückgestellt), gilt der
/// Lauf als fällig – sonst bliebe er womöglich tagelang aus. Abgebrochene
/// Läufe (außerhalb der Uhrzeiten, nur nachts die Nachrichten, kein Netz)
/// zählen nicht als vollständig.
bool startRunDue(DateTime? lastRun, DateTime now, Duration interval) {
  if (lastRun == null || lastRun.isAfter(now)) return true;
  return now.difference(lastRun) >= interval;
}

/// Abstand zwischen zwei vollständigen Läufen (Entscheidung 04.12.26):
/// morgens 6–8 Uhr stündlich (dann ändern sich Vertretungen am häufigsten),
/// sonst alle 2 Stunden. Die regelmäßige Abfrage bleibt bei 60 Minuten
/// (BackgroundFetch, minimumFetchInterval); callbackDispatcher überspringt
/// Läufe, die nach diesem Abstand noch nicht fällig sind. Je 5 Minuten
/// Spielraum: Android löst ungenau aus – ein Lauf nach 58 Minuten soll
/// morgens nicht ausfallen. Ursache: Bei einer ganzen Schule (über 1000
/// Geräte) halbiert das die Anmeldungen am Portal. Grenze: Android hält
/// die Zeiten nicht genau ein; „stündlich“ heißt höchstens stündlich.
Duration fullRunInterval(DateTime now) => now.hour >= 6 && now.hour < 8
    ? const Duration(minutes: 55)
    : const Duration(minutes: 115);

/// Letzter nächtlicher Lauf (nur Nachrichten, notifyNightMessages) –
/// nachts gilt derselbe 2-Stunden-Abstand wie tagsüber.
const notifyLastNightRunKey = 'fork-notify/last-night-run';

/// Zufällige Verzögerung des Einmal-Laufs nach dem Öffnen der App
/// (10 s bis 3 min). Ursache (Entscheidung 04.12.26): Öffnen viele die App
/// zur selben Zeit (morgens, nach einer Rundmail), meldeten sich ihre
/// Geräte sonst alle genau 10 s später am Portal an.
Duration startRunDelay(math.Random random) =>
    Duration(seconds: 10 + random.nextInt(171));

/// „Inhalte auf dem Sperrbildschirm ausblenden“ (Wunsch 04.12.26, nach
/// Gesamtprüfung Bereich 3). Ursache: Hinweise nennen Lehrkräfte,
/// Betreffzeilen und Fächer; mit der Android-Einstellung „Alle Inhalte
/// anzeigen“ stand das bisher auf dem gesperrten Handy. An: Die Meldungen
/// erscheinen auf dem Sperrbildschirm gar nicht (NotificationVisibility
/// .secret), Ton und Vibration bleiben; nach dem Entsperren stehen sie
/// vollständig in der Leiste. Grenze: Eine neutrale Zeile wie „3 Hinweise“
/// auf dem Sperrbildschirm (Android publicVersion) bietet
/// flutter_local_notifications 21 nicht an. Standard an – Datenschutz
/// zuerst; wer es anders will, schaltet es aus.
const notifyHideLockScreenKey = 'fork-notify/hide-lock-screen';

bool notifyHideLockScreen(TypedSettings shared) =>
    shared.getBool(notifyHideLockScreenKey) ?? true;
