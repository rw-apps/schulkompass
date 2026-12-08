/// Ziele eines Tipps im Startbildschirm-Widget bzw. auf eine
/// Benachrichtigung – eigene Datei, damit notify_launch.dart (auch im
/// Hintergrundlauf) sie ohne widget_launch.dart (home_widget, Familie)
/// kennt (Prüfung 06.11.26: sonst Kreisimport).
library;

/// Schema der Adresse (SchoolWidget.kt, notify_launch.dart).
const widgetLaunchScheme = 'schulportal-widget';

/// Wohin ein Tipp im Widget bzw. auf eine Benachrichtigung führt.
/// [calendar]: Kalender „Termine“ (Vorabend-Meldung, notices.dart);
/// [storage]: Dateispeicher (neue Datei der Schule); [messages]: Reiter
/// „Nachrichten“ (Sammelmeldung nur mit neuen Nachrichten, summary.dart
/// summaryTarget); [payments]: dort die Liste „Zahlungen“ (nur neue
/// Zahlungsfristen); [election]: Wahltool des Kindes („Wahl offen“,
/// notify_task.dart _electionNews). Nur Benachrichtigungen nutzen diese;
/// das Widget kennt sie nicht. [meal] nutzen beide (Sammelmeldung mit nur
/// nicht bestelltem Essen eines Kindes).
enum WidgetTarget {
  today,
  exams,
  homework,
  meal,
  calendar,
  storage,
  messages,
  payments,
  election,
}
