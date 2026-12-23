/// Datenform der Seite „Heute“ (Familienübersicht).
///
/// Bewusst unabhängig von liblanis: Der Entwurf füllt sie mit Beispieldaten
/// (fork/ui/preview/demo_family.dart), später je Kind aus der jeweiligen
/// Schul-Sitzung (Stundenplan, Vertretungsplan, Unterricht, Nachrichten,
/// Kalender). „Jetzt“, „Danach“, Restzeit und Tagesleiste werden aus
/// [ChildToday.lessons] und der Uhrzeit BERECHNET ([dayStatus]), nicht
/// geliefert — so stimmen sie auch, wenn die Daten eine Stunde alt sind.
library;

import 'dart:typed_data';

/// [unclear]: Die Vertretungszeile passt in die Stunde, nennt aber keinen
/// oder einen unbekannten Kurs, während die Klasse in dieser Stunde
/// Parallelkurse hat (KidPlan.classCodes) – gelb mit „bitte prüfen“, zählt
/// nie als Ausfall. Ursache (Rückmeldung 21.10.26): Ein unsicherer Ausfall
/// sollte nicht wie ein sicherer aussehen.
enum ChangeKind { substitution, roomChange, cancelled, unclear }

/// Ein Abschnitt des heutigen Plans. Doppelstunden desselben Fachs sind
/// EIN Abschnitt („3.–4.“). Ursache: Ein Tag mit 8 Stunden bliebe sonst als
/// 8 schmale Stücke in der Tagesleiste unlesbar (Frage 16.10.26).
class DayLesson {
  const DayLesson({
    required this.slot,
    required this.subject,
    required this.start,
    required this.end,
    this.room,
    this.teacher,
    this.change,
    this.changeDetail,
  });

  /// „3.–4.“, „5.“ oder „2. Block“ – so, wie die Schule zählt.
  final String slot;

  /// Ausgeschrieben („Mathematik“).
  final String subject;

  /// „09:50“
  final String start;
  final String end;
  final String? room;
  final String? teacher;
  final ChangeKind? change;

  /// „Tim Sommer, R 112“ bzw. „R101 statt R106“. Lehrkräfte immer
  /// ausgeschrieben (Vorname Nachname), nie als Kürzel.
  final String? changeDetail;

  bool get cancelled => change == ChangeKind.cancelled;
}

/// Eine Abweichung, für den Kasten „Wichtig heute und morgen“.
class ChangeItem {
  const ChangeItem({
    required this.day,
    required this.slot,
    required this.subject,
    required this.kind,
    this.detail,
    this.room,
  });

  final DateTime day;
  final String slot;
  final String subject;
  final ChangeKind kind;
  final String? detail;

  /// Raum, in dem die Stunde nach der Änderung stattfindet (Vertretungszeile,
  /// sonst Raum laut Plan; PlanLesson.changeRoom). Für das
  /// Startbildschirm-Widget – genutzt nur beim Raumwechsel („Raum R310“,
  /// widgetItems; bei einer Vertretung zeigt Entwurf 5 nur „Vertretung“).
  /// Grenze: null, wenn weder Zeile noch Plan einen Raum nennen.
  final String? room;
}

/// Eine Zahlungsaufforderung für die Zeile an der Kinderkarte (Antippen
/// öffnet die Übersicht „Zahlungen“, payments_route.dart openPayments).
class OpenPayment {
  const OpenPayment({
    required this.title,
    required this.cents,
    required this.due,
    required this.address,
    required this.id,
    this.received,
    this.count = 1,
  });

  /// Erster Posten ('' = keiner erkannt).
  final String title;

  /// Anzahl der Posten (Titel „erster + n weitere“, payment_request.dart
  /// paymentTitle).
  final int count;
  final int cents;

  /// Frist; null = die Mail nennt keine (dann „ohne Frist“ auf „Heute“).
  final DateTime? due;

  /// Eingang der Mail – Reihenfolge ohne Frist.
  final DateTime? received;
  final String address;
  final String id;

  /// Posten für den Titel (payment_request.dart paymentTitle): der erste
  /// mit Namen, die übrigen nur gezählt.
  List<String> get labels => [
    if (title.isNotEmpty) ...[title, for (var i = 1; i < count; i++) ''],
  ];
}

class ChildToday {
  const ChildToday({
    required this.firstName,
    required this.school,
    required this.className,
    required this.colorIndex,
    this.lessons = const [],
    this.periodsLabel,
    this.changes = const [],
    this.openHomework = 0,
    this.submissions = const [],
    this.unreadMessages = 0,
    this.canReportAbsence = false,
    this.mealHint,
    this.mensaUrl,
    this.photo,
    this.freeLabel,
    this.lunch,
    this.mealUnordered,
    this.lowBalance,
    this.reportedAbsence,
    this.sickDays = const {},
    this.mealCancel = const [],
    this.payments = const [],
    this.schoolInfos = const [],
  });

  /// Nachrichten der Schule aus dem Vertretungsplan je Tag („Unterrichts-
  /// schluss nach der 4. Stunde“, Tabelle `.infos`, liblanis
  /// parseInformationTables) – Wunsch 12.12.26. Ursache: Das Portal lieferte
  /// sie mit, die App zeigte sie nirgends (Prüfbefund 12.12.26).
  final List<({DateTime day, String text})> schoolInfos;

  /// Zahlungsaufforderungen der Elternadresse ohne Eingangsbestätigung und
  /// ohne eigene Marke (payments_route.dart todayPayments) – eigene Gruppe
  /// „ZAHLUNG“ ganz oben in den Hinweisen, führt zur Übersicht „Zahlungen“.
  final List<OpenPayment> payments;

  /// Guthaben beim Caterer unter 15 € („12,50“), sonst null
  /// (mensa_store.lowMealBalance) – gelber Hinweis „bitte überweisen“.
  final String? lowBalance;

  /// Tag (heute oder nächster Schultag), für den nichts bestellt ist,
  /// obwohl es noch ginge – gelber Hinweis „Kein Essen bestellt“. Nur wenn
  /// das Kind überhaupt bestellt (MealEntry.ordersAtAll, Abnahme 26.10.26).
  final DateTime? mealUnordered;

  /// Bestelltes Mittagessen dieses Tages beim Caterer (mensa_week.dart);
  /// null = unbekannt oder nichts bestellt. Steht als Zeile unter dem Plan
  /// (Entwurf 26.10.26, Kantine Schritt 2).
  final String? lunch;

  /// Profilfoto aus dem Portal (nur Schülerkonten, portal_extras.dart).
  final Uint8List? photo;

  /// Heute schulfrei laut Kalender: Titel des Eintrags („Herbstferien“),
  /// sonst null (freeDaysFrom in today_from_lanis.dart).
  final String? freeLabel;

  final String firstName;
  final String school;
  final String className;

  /// Platz in KitPalette.kids; bleibt je Kind fest.
  final int colorIndex;

  /// Heutiger Plan, zeitlich sortiert, Doppelstunden zusammengefasst.
  final List<DayLesson> lessons;

  /// „8 Stunden heute“ (Zählung der Schule, vor dem Zusammenfassen).
  final String? periodsLabel;
  final List<ChangeItem> changes;
  final int openHomework;

  /// Offene Abgaben (submissions.dart, Wunsch 15.11.26): Hinweis am Tag der
  /// Frist (heute bzw. nächster Schultag) und mitgezählt bei „Aufgaben“.
  final List<({String subject, String name, DateTime? until})> submissions;

  /// Hausaufgaben und offene Abgaben zusammen (Knopf „n Aufgaben“).
  int get openTasks => openHomework + submissions.length;
  final int unreadMessages;

  /// Schule bietet die Krankmeldung im Portal an (Modul in der App-Liste).
  final bool canReportAbsence;

  /// Für heute gemeldete Abwesenheit aus „Aktuelle und zukünftige
  /// Meldungen“ (abwesenheitsmeldung.php, Wunsch 05.11.26): [kind] wie im
  /// Portal („krank“, „verspätet“), [detail] Zeitraum bzw. Eintragszeit.
  /// null = nichts gemeldet oder (Schülerkonto) nicht lesbar.
  final ({String kind, String detail})? reportedAbsence;

  /// Krank gemeldete Tage (ohne Uhrzeit, nicht Verspätung) ab heute
  /// (absence_days.dart absenceSickDays; Wunsch 05.11.26). kidHints nimmt
  /// an diesen Tagen Änderungen und „Essen bestellen“ heraus und nennt
  /// Arbeiten als verpasst. Leer = keine bzw. nicht lesbar.
  final Set<DateTime> sickDays;

  /// Bestelltes, noch abbestellbares Essen an [sickDays] (heute und
  /// nächster Schultag; cancellableMeal in meal_cancel.dart): [until] wie
  /// angezeigt („08:30“ am selben Tag, sonst „Do 08:30“). Vorschlag 1,
  /// 05.11.26.
  final List<({DateTime day, String until})> mealCancel;

  /// „Heute: Kein Essen für alle Jg.!“ aus dem Schulkalender.
  final String? mealHint;

  /// Bestellseite des Caterers der Schule (fork/school_links.dart).
  final String? mensaUrl;
}

/// [meal]: Hinweis zum Mittagessen; nur in der Terminliste des Kalenders,
/// in „Heute“ als Zeile an der Kinderkarte (ChildToday.mealHint).
enum WeekKind { exam, event, deadline, free, meal }

class WeekItem {
  const WeekItem({
    required this.day,
    required this.title,
    required this.kind,
    this.childIndex,
    this.time,
    this.until,
    this.place,
    this.subject,
    this.courseId,
  });

  final DateTime day;
  final String title;
  final WeekKind kind;

  /// Nur Arbeiten (withCourseExams): Fach ohne Art („Mathematik“) und, aus
  /// der Kursmappe, die Kurs-ID. Antippen öffnet damit die Kursseite
  /// (CourseOpener). Ursache (Rückmeldung 11.12.26): „Demnächst“ riet das
  /// Fach aus dem Titel; bei Kursen mit gleichem Namen oder Titeln wie
  /// „Q2 Deutsch LK“ fand es keinen Kurs. null = aus dem Titel ermitteln.
  final String? subject;
  final String? courseId;

  /// Letzter Tag bei mehrtägigen Terminen (Ferien), sonst null.
  final DateTime? until;
  final String? place;

  /// Index in [FamilyToday.kids]; null = betrifft alle.
  final int? childIndex;
  final String? time;
}

class FamilyToday {
  const FamilyToday({
    required this.now,
    required this.kids,
    required this.week,
    this.isDemo = false,
    this.updatedAt,
    this.next = const [],
    this.nextDate,
    this.nextDates = const [],
    this.nextNotes = const [],
    this.breaks = const [],
    this.nextPlanKnown = const [],
    this.planNew = const [],
  });

  /// Plan des nächsten Schultags je Kind (gleiche Reihenfolge wie [kids],
  /// null = unbekannt; Datum in [nextDates]). Nach Schulschluss zeigt die Karte
  /// ihn statt „Unterricht vorbei“ (Vorschlag 4, Abnahme 26.10.26).
  final List<ChildToday?> next;

  /// Nächster Werktag (nextSchoolDay, ohne Ferien und Feiertage) – Rückfall,
  /// wenn [nextDates] fehlt (Demo, Tests). Die Live-Seite füllt [nextDates]
  /// immer.
  final DateTime? nextDate;

  /// Nächster Schultag je Kind (gleiche Reihenfolge wie [kids]), ohne die
  /// freien Tage seiner Schule (Wunsch 06.11.26: ein beweglicher Ferientag
  /// nur einer Schule ließ dieses Kind sonst bei „Unterricht vorbei“).
  final List<DateTime?> nextDates;

  /// Was zwischen heute und [nextDates] frei ist, je Kind („Herbstferien
  /// bis Fr 23.10.“); null = nichts übersprungen. Steht unter dem Datum des
  /// nächsten Schultags (Wunsch 06.11.26).
  final List<String?> nextNotes;

  /// Letzter freier Schultag der Ferien, die morgen beginnen oder laufen,
  /// je Kind (schoolBreakEnd in live_today_page.dart); null = keine.
  final List<DateTime?> breaks;

  /// Gilt der Plan des Portals für den nächsten Schultag, je Kind
  /// (plan_seen.dart planKnownOn)? false: nach den Sommerferien, solange
  /// der neue Plan fehlt – die Karte zeigt dann „Stundenplan folgt“ statt
  /// der Stunden. Fehlt der Eintrag (Demo, Tests), gilt er.
  final List<bool> nextPlanKnown;

  /// Je Kind (Reihenfolge wie [kids]): Tag, seit/ab dem ein neuer
  /// Stundenplan gilt (plan_seen.dart planNewSince); null bzw. fehlender
  /// Eintrag = kein Hinweis.
  final List<DateTime?> planNew;

  /// Nächster Schultag von Kind [i] ([nextDates], sonst [nextDate]). Ohne
  /// Index bei nur einem Kind dessen Tag (Prüfung 06.11.26: ein Termin ohne
  /// childIndex wurde sonst gegen einen anderen Tag geprüft als die Karte,
  /// stand doppelt oder fehlte).
  DateTime? nextDateOf(int? i) {
    if (i == null && nextDates.length == 1) return nextDates.first ?? nextDate;
    return (i != null && i >= 0 && i < nextDates.length
            ? nextDates[i]
            : null) ??
        nextDate;
  }

  final DateTime now;
  final List<ChildToday> kids;
  final List<WeekItem> week;
  final bool isDemo;

  /// Ältester Ladezeitpunkt der angezeigten Daten („Stand 10:48“); null =
  /// unbekannt (Beispieldaten).
  final DateTime? updatedAt;
}

// ---- Berechnung „Jetzt“ ---------------------------------------------------

/// [untimed]: Die Schule zeigt keine Uhrzeiten (KidPlan.timed) – dann gibt
/// es kein „läuft“/„danach“, nur die erste Stunde des Tages.
enum DayPhase { noLessons, before, running, gap, over, untimed }

/// Zustand des Schultags eines Kindes zu einem Zeitpunkt.
class DayStatus {
  const DayStatus({
    required this.phase,
    this.current,
    this.next,
    this.minutesLeft,
    this.progress = 0,
  });

  final DayPhase phase;

  /// Index in lessons (läuft gerade).
  final int? current;

  /// Index der nächsten stattfindenden Stunde.
  final int? next;

  /// Minuten bis Ende der laufenden Stunde (aufgerundet).
  final int? minutesLeft;

  /// Anteil der laufenden Stunde, der vorbei ist (0..1).
  final double progress;
}

/// Uhrzeit „HH:mm“ als Minuten seit Mitternacht.
class Hm {
  const Hm(this.minutes);
  final int minutes;
}

/// Leere Zeit (Stunde ohne Uhrzeit, KidPlan.timed) bzw. Unlesbares → -1.
/// Ursache: Schule B zeigt keine Uhrzeiten (Export 17.10.26); vorher warf
/// int.parse hier. Aufrufer prüfen [hasTime], wo -1 falsch rechnen würde.
Hm minutesOf(String hm) {
  final parts = hm.split(':');
  if (parts.length != 2) return const Hm(-1);
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  return h == null || m == null ? const Hm(-1) : Hm(h * 60 + m);
}

/// Stunde, ab der ein Tag ohne Uhrzeiten als vorbei gilt ([dayStatus]).
const untimedOverHour = 17;

/// Hat die Stunde eine Uhrzeit?
bool hasTime(DayLesson l) => l.start.isNotEmpty && l.end.isNotEmpty;

int _nowMin(DateTime now) => now.hour * 60 + now.minute;

/// Berechnet Phase, laufende und nächste Stunde. Ausfälle zählen nie als
/// „läuft“ oder „Danach“ – sie stehen nur in der Liste und im Kasten.
DayStatus dayStatus(List<DayLesson> lessons, DateTime now) {
  final held = [
    for (var i = 0; i < lessons.length; i++)
      if (!lessons[i].cancelled) i,
  ];
  if (held.isEmpty) return const DayStatus(phase: DayPhase.noLessons);
  if (!lessons.every(hasTime)) {
    // Ohne Uhrzeiten gilt der Tag ab [untimedOverHour] als vorbei.
    // Ursache (Bildschirmfoto Tablet 30.10.26): Schulen ohne Zeiten im
    // Stundenplan (KidPlan.timed) blieben bis Mitternacht bei „ab 1.–2.
    // Stunde“, die Karte sprang nie auf den nächsten Schultag. Grenze:
    // geschätzt – Unterricht nach 17 Uhr (Wunsch 30.10.26: erst dann
    // umstellen) gilt dann schon als vorbei; genau wird es mit
    // eingetragenen Stundenzeiten.
    if (now.hour >= untimedOverHour) {
      return const DayStatus(phase: DayPhase.over);
    }
    return DayStatus(phase: DayPhase.untimed, next: held.first);
  }
  final t = _nowMin(now);
  for (final i in held) {
    final s = minutesOf(lessons[i].start).minutes;
    final e = minutesOf(lessons[i].end).minutes;
    if (t >= s && t < e) {
      final next = held.where((j) => j > i).firstOrNull;
      return DayStatus(
        phase: DayPhase.running,
        current: i,
        next: next,
        minutesLeft: e - t,
        progress: (t - s) / (e - s),
      );
    }
  }
  final upcoming = held
      .where((i) => minutesOf(lessons[i].start).minutes > t)
      .firstOrNull;
  if (upcoming == null) return const DayStatus(phase: DayPhase.over);
  final first = held.first == upcoming;
  return DayStatus(
    phase: first ? DayPhase.before : DayPhase.gap,
    next: upcoming,
  );
}

/// Ist der Abschnitt vorbei?
bool lessonDone(DayLesson l, DateTime now) =>
    hasTime(l) && minutesOf(l.end).minutes <= _nowMin(now);

/// Tag, dem der Essenshinweis aus dem Schulkalender gilt
/// ([ChildToday.mealHint]): heute, ab 14 Uhr der folgende Kalendertag.
///
/// Ursache (Abnahme 30.10.26, Hinweise nach Tag gruppiert): Die Karte
/// ordnet jeden Hinweis einem Tag zu, der Essenshinweis kam aber nur als
/// fertiger Text („Morgen: …“). Eine Regel für beide Stellen
/// (mealHintFor in today_from_lanis.dart und kidHints), damit Text und
/// Gruppe nicht auseinanderlaufen. Grenze: Kalendertag, nicht Schultag –
/// Freitagnachmittag ist es der Samstag (dann stehen im Kalender praktisch
/// nie Essenshinweise).
DateTime mealHintDay(DateTime now) =>
    DateTime(now.year, now.month, now.day + (now.hour >= 14 ? 1 : 0));

/// Dauer in Minuten (für die Breite in der Tagesleiste).
int lessonMinutes(DayLesson l) =>
    hasTime(l) ? minutesOf(l.end).minutes - minutesOf(l.start).minutes : 45;

/// Pause vor Abschnitt [i] in Minuten (0 beim ersten).
int gapBefore(List<DayLesson> l, int i) =>
    i == 0 || !hasTime(l[i]) || !hasTime(l[i - 1])
    ? 0
    : minutesOf(l[i].start).minutes - minutesOf(l[i - 1].end).minutes;
