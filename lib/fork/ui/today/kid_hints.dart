/// Hinweise an der Kinderkarte: alles, was vom regulären Plan abweicht, als
/// eigener Abschnitt über dem Stundenplan (Abnahme 21.10.26).
///
/// Ursache (Rückmeldung 21.10.26): Ausfall und Vertretung standen als
/// kleine Zeile unter der Tagesleiste, obwohl sie wichtiger sind als der
/// reguläre Plan. Der Kasten für morgen oben auf der Seite (bis 9389
/// `ImportantBox`) ist hier aufgegangen, damit alles zu einem Kind in seiner
/// Karte steht.
library;

import '../../absence/absence_today.dart' show absenceKindIsLate;
import '../../data/portal_rules.dart';
import '../../l10n/l10n.dart';
import '../../widget/home_widget_data.dart' show widgetSlotShort;
import 'today_from_lanis.dart' show freeDaysFrom;
import '../../mail/payment_request.dart'
    show PaymentItem, formatCents, paymentTitle;
import 'today_model.dart';
import 'today_page.dart' show dayDiff, relativeDay;
import '../../l10n/slot_text.dart';

enum HintKind {
  cancelled,
  substitution,
  roomChange,
  unclear,
  meal,
  exam,
  balance,
  submission,
  payment,

  /// Nachricht der Schule aus dem Vertretungsplan (ChildToday.schoolInfos).
  schoolInfo,
}

class KidHint {
  const KidHint({
    required this.kind,
    required this.title,
    required this.subject,
    required this.what,
    this.detail,
    this.when,
    this.slot,
    this.day,
    this.toMeal = false,
    this.cancelMeal = false,
    this.payment,
    this.courseId,
  });

  /// Arbeit aus der Kursmappe: Kurs-ID (WeekItem.courseId) für das Antippen
  /// (KidCard.courseFor); sonst null.
  final String? courseId;

  /// Früheste Zahlung der Zeile (Antippen öffnet die Übersicht,
  /// KidCard.onOpenPayments).
  final OpenPayment? payment;

  /// Bestelltes Essen an einem Krankheitstag: Antippen öffnet gleich die
  /// Rückfrage zum Abbestellen dieses Tages (KidCard.onCancelMeal).
  final bool cancelMeal;

  final HintKind kind;

  // ---- Zeile der Karte (Abnahme 30.10.26, Entwurf B „Zeilen nach Tag“) ----
  //
  // Ursache: Sieben Hinweise als je eigene zweizeilige Fläche schoben den
  // Stundenplan unter den ersten Bildschirm. Die Karte zeigt jetzt EINE
  // Zeile aus [subject], [what] und [slot] und gruppiert nach [day]
  // ([groupHints]). Grenze: Lehrkraft, „Schluss 11:20“ und „Beginn erst …“
  // stehen nur noch in [detail] – die Zeile nennt sie nicht, sie bleiben für
  // den Bildschirmleser (Semantics in _HintLine) und im Kalender, den das
  // Antippen öffnet.

  /// Fett vorn: „Mathematik“, „Essen“, „Guthaben 12,50 €“.
  final String subject;

  /// Art in der Signalfarbe: „Vertretung“, „fällt aus“, „Raum R020“,
  /// „nicht bestellt“, „Test“, „bitte aufladen“; leer = nur [subject].
  final String what;

  /// Kleine Marke rechts: nur die Stunde als Zahl („3.–4.“, „6.“) oder die
  /// Uhrzeit einer Arbeit („09:50“); null = keine Marke.
  final String? slot;

  /// Tag des Hinweises (ohne Uhrzeit); null = an keinen Tag gebunden
  /// (Guthaben, Zahlungen) – [groupHints] stellt ihn in eine eigene Gruppe
  /// („ESSEN“ bzw. „ZAHLUNG“).
  final DateTime? day;

  /// Antippen öffnet die Essensbestellung statt des Tages im Kalender
  /// (Guthaben, nichts bestellt) – dort lässt sich etwas tun.
  final bool toMeal;

  /// „Ev. Religion fällt aus“, „Deutsch: Vertretung“, „Heute: kein Essen“.
  final String title;

  /// „1.–2. Stunde · Beginn erst 09:45“; null = nur der Titel.
  final String? detail;

  /// „Morgen“ bzw. „Mo 26.10.“ bei Hinweisen für den nächsten Schultag;
  /// null = heute.
  final String? when;

  bool get cancelled => kind == HintKind.cancelled;
}

HintKind _kind(ChangeKind k) => switch (k) {
  ChangeKind.cancelled => HintKind.cancelled,
  ChangeKind.substitution => HintKind.substitution,
  ChangeKind.roomChange => HintKind.roomChange,
  ChangeKind.unclear => HintKind.unclear,
};

/// Art-Wort der Zeile, dieselben Wörter wie die Widget-Kacheln
/// (widgetItems in home_widget_data.dart): Raumwechsel nennt den neuen Raum
/// („Raum R020“), ohne Raumangabe das Wort. „Bitte prüfen“ klein, weil es
/// hinter dem Fach steht.
String _what(ForkL10n t, ChangeKind k, String? room) => switch (k) {
  ChangeKind.cancelled => t.lessonCancelled,
  ChangeKind.substitution => t.changeSubstitution,
  ChangeKind.roomChange => room == null ? t.changeRoom : t.widgetRoom(room),
  ChangeKind.unclear => lowerFor(t, t.changeUnclear),
};

/// Marke einer Arbeit aus ihrer Angabe (UpcomingExam.detail): Uhrzeit
/// („11:40“) bzw. die Stunden als Zahlen („3., 4. Std. (90 Min.)“ →
/// „3.–4.“). Grenze: null, wenn die Angabe mit keinem von beiden beginnt
/// (freier Text der Schule) – dann keine Marke.
String? examSlot(String? detail) {
  final d = detail?.trim();
  if (d == null || d.isEmpty) return null;
  final time = RegExp(r'^\d{1,2}:\d{2}').firstMatch(d);
  if (time != null) return time[0]!.padLeft(5, '0');
  final head = d.split('(').first;
  if (!RegExp(r'^\d').hasMatch(head)) return null;
  final n = [for (final m in RegExp(r'(\d+)\.').allMatches(head)) m[1]!];
  if (n.isEmpty) return null;
  return n.length == 1 ? '${n.first}.' : '${n.first}.–${n.last}.';
}

/// Fach einer Arbeit für die Kursseite (today_page.dart courseFor): wie
/// [examParts], aber ohne Kindvorsatz. Ursache (Prüfbefund 9564): Im
/// Elternkonto mit mehreren Kindern heißen Kursmappen-Arbeiten „Lena:
/// Mathematik: Arbeit“ (courseItemsFrom ohne kids, notify_task.dart);
/// examParts lieferte dann „Lena“ als Fach. Grenze: Nur der Vorsatz mit dem
/// Namen [kidName] fällt weg – der eines anderen Kindes bleibt, und es
/// findet sich kein Kurs.
String examSubjectOf(ForkL10n t, String title, String kidName) {
  final name = kidName.trim();
  final rest = name.isNotEmpty && title.startsWith('$name: ')
      ? title.substring(name.length + 2)
      : title;
  return examParts(t, rest).$1;
}

/// Fach und Art einer Arbeit aus ihrem Titel: „Mathematik: Arbeit“
/// (UpcomingExam.title, withCourseExams) wird geteilt; sonst das Art-Wort
/// aus dem Titel gelöst („Klassenarbeit Englisch“, PortalRules.examKind).
/// Grenze: Ohne erkennbares Art-Wort steht „Arbeit“ (kindExam) dahinter.
(String, String) examParts(ForkL10n t, String title) {
  final i = title.indexOf(': ');
  if (i > 0) return (title.substring(0, i), title.substring(i + 2).trim());
  final m = PortalRules.examKind.firstMatch(title);
  if (m == null) return (title, t.kindExam);
  final w = m[0]!;
  final rest = title
      .replaceRange(m.start, m.end, ' ')
      .replaceAll(RegExp(r'^[\s:–-]+|[\s:–-]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  final word = w[0].toUpperCase() + w.substring(1).toLowerCase();
  return rest.isEmpty ? (word, '') : (rest, word);
}

/// Text des Essenshinweises ohne „Heute: “ bzw. „Morgen: “
/// (mealToday/mealTomorrow, mealHintFor): Die Gruppe nennt den Tag schon.
/// Über die Vorlagen der Sprache gelöst, damit es auch gilt, wo der
/// Platzhalter nicht am Ende steht. Grenze: passt keine Vorlage, bleibt der
/// Text ganz.
String _mealNotes(ForkL10n t, String meal) {
  const mark = '\u0000';
  for (final f in [t.mealToday, t.mealTomorrow]) {
    final parts = f(mark).split(mark);
    if (parts.length != 2) continue;
    final (pre, post) = (parts[0], parts[1]);
    if (meal.length > pre.length + post.length &&
        meal.startsWith(pre) &&
        meal.endsWith(post)) {
      return meal.substring(pre.length, meal.length - post.length);
    }
  }
  return meal;
}

String _title(ForkL10n t, ChangeKind k, String subject) => switch (k) {
  ChangeKind.cancelled => t.hintCancelled(subject),
  ChangeKind.substitution => t.hintSubstitution(subject),
  ChangeKind.roomChange => t.hintRoom(subject),
  ChangeKind.unclear => t.hintUnclear(subject),
};

/// Geschützte Leerzeichen innerhalb einer Angabe: umbrochen wird nur
/// zwischen Stunde, Uhrzeit und Lehrkraft. Ursache (Mockup 21.10.26):
/// „Tim / Sommer“ stand auf zwei Zeilen.
String _keep(String v) => v.replaceAll(' ', ' ');

/// Nächster Schultag nach [now]: morgen, ab Freitag der Montag.
/// Grenze: Feiertage und Ferien kennt die Rechnung nicht; für solche Tage
/// gibt es aber keinen Vertretungsplan und damit keine Hinweise.
DateTime nextSchoolDay(DateTime now) {
  var d = DateTime(now.year, now.month, now.day + 1);
  while (d.weekday >= DateTime.saturday) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return d;
}

/// Nächster Schultag nach [now] ohne die schulfreien Tage [free]
/// (freeDaysFrom). Für Vorschläge zum Melden (Wunsch 05.11.26: vor Ferien
/// schlug „Krank melden“ nachmittags sonst einen Ferientag vor). Grenze:
/// frei ist nur, was [free] kennt – absenceFreeDays liefert 60
/// Kalendertage; die Schleife bricht nach 60 Sprüngen ab. Auch der nächste
/// Tag der Karte je Kind (FamilyToday.nextDateOf) kommt von hier (Wunsch
/// 06.11.26). Ohne Kalender kennt [free] nur die gesetzlichen Feiertage
/// (holidays_hessen.dart); Ferientage zählen dann als Schultage.
DateTime nextSchoolDayFree(DateTime now, Map<DateTime, String> free) {
  var d = nextSchoolDay(now);
  for (var i = 0; i < 60 && free.containsKey(d); i++) {
    d = nextSchoolDay(d);
  }
  return d;
}

/// Nächster Schultag nach [now] ohne Wochenende und gesetzliche Feiertage
/// (holidays_hessen.dart), aber ohne Ferien. Für die Sammel-Benachrichtigung
/// in App (live_today_page.dart) und Hintergrund (notify_task.dart `next:`).
/// Ursache (Prüfung 06.11.26): Vor Himmelfahrt nannte sie den Feiertag,
/// während die Karte schon Freitag zeigte. Feiertage braucht kein Abruf,
/// beide Pfade rechnen also denselben Tag (sonst meldeten sie im Wechsel,
/// mit Ton). Grenze: Ferien und Studientage kennt nur der Kalender, den der
/// Hintergrund nicht immer lädt – vor ihnen bleibt es beim freien Tag.
DateTime nextSchoolDayLegal(DateTime now) =>
    nextSchoolDayFree(now, freeDaysFrom(const [], now, days: 14));

/// Folge des Ausfalls von Abschnitt [i] in [lessons] (Tag, zeitlich
/// sortiert): [start] = Beginn der ersten stattfindenden Stunde, wenn vor
/// [i] nichts mehr stattfindet („Beginn erst 09:45“); sonst [end] = Ende der
/// letzten stattfindenden Stunde, wenn nach [i] nichts mehr kommt („Schluss
/// schon 13:00“).
///
/// Als eigene Funktion aus [kidHints] gelöst, solange das
/// Startbildschirm-Widget (Entwurf 4) dieselbe Folge nannte; seit Entwurf 5
/// (Abnahme 28.10.26, drei kurze Zeilen je Kachel) nutzt sie nur noch die
/// Kinderkarte. Grenze: beides null, wenn
/// [i] stattfindet, der ganze Tag ausfällt, der Ausfall mitten im Tag liegt
/// oder die Schule keine Uhrzeiten zeigt (hasTime).
({String? start, String? end}) cancelEffect(List<DayLesson> lessons, int i) {
  const none = (start: null, end: null);
  if (i < 0 || i >= lessons.length || !lessons[i].cancelled) return none;
  final held = [
    for (var j = 0; j < lessons.length; j++)
      if (!lessons[j].cancelled) j,
  ];
  if (held.isEmpty) return none;
  final first = lessons[held.first];
  final last = lessons[held.last];
  if (held.first > i && hasTime(first)) return (start: first.start, end: null);
  if (held.last < i && hasTime(last)) return (start: null, end: last.end);
  return none;
}

/// Hinweise in dieser Reihenfolge:
/// 1. heutige Änderungen an Stunden, die noch kommen oder laufen
///    (vorbei = weg); ein Ausfall am Anfang bzw. Ende nennt die Folge
///    („Beginn erst 09:45“, „Schluss schon 13:00“);
/// 2. heutige Änderungen ohne Stunde im Plan (Zusatzstunde in einer
///    Freistunde, applySubstitutions in today_from_lanis.dart);
/// 3. Essenshinweis aus dem Schulkalender ([ChildToday.mealHint]);
/// 4. Änderungen am nächsten Schultag ([next], sonst [nextSchoolDay]), mit
///    „Morgen“ bzw. dem Datum.
///
/// Eine heutige Änderung aus [ChildToday.changes] gilt als schon gezeigt,
/// wenn eine Stunde mit gleichem Fach und gleicher Art geändert ist. Nicht
/// über die Stunde verglichen, weil die Bezeichnung abweichen kann
/// („5.“ an der Stunde, „5. Std.“ im Beispiel demo_family.dart).
///
/// [next]: nächster Schultag der Karte (FamilyToday.nextDateOf, ohne Ferien
/// und Feiertage – Wunsch 06.11.26); null = [nextSchoolDay].
List<KidHint> kidHints(
  ChildToday kid,
  DateTime now,
  ForkL10n t, {
  List<WeekItem> exams = const [],
  DateTime? next,
}) {
  final l = kid.lessons;
  String? effect(int i) => switch (cancelEffect(l, i)) {
    (start: final s?, end: _) => t.hintLaterStart(s),
    (start: _, end: final e?) => t.hintEarlyEnd(e),
    _ => null,
  };

  final today = DateTime(now.year, now.month, now.day);
  // Krank gemeldet (Wunsch 05.11.26): An diesen Tagen betreffen Änderungen
  // und „Essen bestellen“ das Kind nicht. Heute zählt auch das Band
  // (reportedAbsence), falls die Tage fehlen – produktiv kommen beide aus
  // derselben Liste (live_today_page.dart _kidOf), greift also nur, wenn
  // ein Aufrufer sickDays nicht setzt (Tests).
  final reportedToday =
      kid.reportedAbsence != null &&
      !absenceKindIsLate(kid.reportedAbsence!.kind);
  bool sick(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    return kid.sickDays.contains(day) || (reportedToday && day == today);
  }

  final out = <KidHint>[];
  final shown = <String>{};
  for (var i = 0; i < l.length; i++) {
    final x = l[i];
    final c = x.change;
    if (c == null) continue;
    shown.add('${x.subject}|$c');
    if (lessonDone(x, now) || sick(today)) continue;
    final e = effect(i);
    out.add(
      KidHint(
        kind: _kind(c),
        title: _title(t, c, x.subject),
        subject: x.subject,
        what: _what(t, c, x.room),
        slot: widgetSlotShort(x.slot),
        day: today,
        detail: [
          _keep(slotText(t, x.slot)),
          if (e != null)
            _keep(e)
          else if (hasTime(x))
            _keep('${x.start}–${x.end}'),
          if (!x.cancelled && x.changeDetail != null) _keep(x.changeDetail!),
        ].join(' · '),
      ),
    );
  }

  KidHint fromItem(ChangeItem c, {String? when}) => KidHint(
    kind: _kind(c.kind),
    title: _title(t, c.kind, c.subject),
    subject: c.subject,
    what: _what(t, c.kind, c.room),
    slot: widgetSlotShort(c.slot),
    day: DateTime(c.day.year, c.day.month, c.day.day),
    detail: [
      _keep(slotText(t, c.slot)),
      if (c.kind != ChangeKind.cancelled && c.detail != null) _keep(c.detail!),
    ].join(' · '),
    when: when,
  );

  for (final c in kid.changes) {
    if (dayDiff(now, c.day) != 0 || sick(c.day)) continue;
    if (shown.contains('${c.subject}|${c.kind}')) continue;
    out.add(fromItem(c));
  }
  // Abbestellen statt bestellen (Vorschlag 1): bestelltes Essen an einem
  // Krankheitstag, solange die Frist läuft – heute hier, der nächste
  // Schultag weiter unten bei seinen Hinweisen.
  KidHint cancel(({DateTime day, String until}) m, {String? when}) => KidHint(
    kind: HintKind.meal,
    title: '${t.kindMeal} ${_cancelWhat(t, m.until)}',
    subject: t.kindMeal,
    // Frist im Art-Wort statt als Marke: Die Marken-Spalte heißt „Stunde“.
    what: _cancelWhat(t, m.until),
    toMeal: true,
    cancelMeal: true,
    day: DateTime(m.day.year, m.day.month, m.day.day),
    detail: t.hintMealCancelDetail(m.until),
    when: when,
  );
  for (final m in kid.mealCancel) {
    if (dayDiff(now, m.day) == 0) out.add(cancel(m));
  }
  if (kid.mealHint case final meal? when !sick(mealHintDay(now))) {
    out.add(
      KidHint(
        kind: HintKind.meal,
        title: meal,
        subject: t.kindMeal,
        what: _mealNotes(t, meal),
        day: mealHintDay(now),
      ),
    );
  }
  final unordered = kid.mealUnordered != null && sick(kid.mealUnordered!)
      ? null
      : kid.mealUnordered;
  if (unordered != null && dayDiff(now, unordered) == 0) {
    out.add(
      KidHint(
        kind: HintKind.meal,
        title: t.mealUnordered,
        subject: t.kindMeal,
        what: t.hintMealUnordered,
        toMeal: true,
        day: today,
        detail: t.mealStillOpen,
      ),
    );
  }
  if (kid.lowBalance case final b?) {
    out.add(
      KidHint(
        kind: HintKind.balance,
        title: t.mealBalance(b),
        subject: t.mealBalance(b),
        what: t.mealTransferShort,
        toMeal: true,
        detail: t.mealTransfer,
      ),
    );
  }
  // Zahlungen (Wunsch 04.12.26, Abnahme 09.12.26): eine neutrale Zeile je
  // Kind ab dem Eingang der Aufforderung bis zur Eingangsbestätigung der
  // Schule oder zur eigenen Marke (payments_route.dart todayPayments), auch
  // nach der Frist. Antippen öffnet die Übersicht „Zahlungen“. Ohne Tag;
  // groupHints stellt sie als eigene Gruppe „ZAHLUNG“ über „HEUTE“.
  // Grau: keine Planänderung (Farbregel _HintLine). Kein „offen“, nach der
  // Frist sachlich „Frist war …“: Die App sieht das Konto nicht, wer schon
  // überwiesen hat, soll nicht als säumig dastehen.
  if (kid.payments.isNotEmpty) {
    // Früheste Frist zuerst (überfällige also vorn), ohne Frist zuletzt
    // nach Eingang der Mail.
    final far = DateTime(9999);
    final list = [...kid.payments]
      ..sort((a, b) {
        final c = (a.due ?? far).compareTo(b.due ?? far);
        return c != 0 ? c : (a.received ?? far).compareTo(b.received ?? far);
      });
    final sum = list.fold(0, (a, p) => a + p.cents);
    final one = list.first;
    final subject = list.length == 1
        ? '${paymentTitle(t, [for (final l in one.labels) PaymentItem(l, 0)])} · ${formatCents(sum)} €'
        : t.payHintMany(list.length, formatCents(sum));
    final String what;
    if (one.due case final due?) {
      final date = formatDate(t, t.dateShort, due);
      final past = due.isBefore(DateTime(now.year, now.month, now.day));
      what = list.length == 1
          ? (past ? t.payDueWas(date) : t.payDueUntil(date))
          : (past ? t.payHintFirstWas(date) : t.payHintNext(date));
    } else {
      what = t.payNoDue;
    }
    out.add(
      KidHint(
        kind: HintKind.payment,
        title: '$subject $what',
        subject: subject,
        what: what,
        payment: one,
      ),
    );
  }
  final nextDay = next ?? nextSchoolDay(now);
  // Nachrichten der Schule (Wunsch 12.12.26): heute und am nächsten
  // Schultag, wie Planänderungen. Grau (keine Planänderung).
  KidHint info(({DateTime day, String text}) i) => KidHint(
    kind: HintKind.schoolInfo,
    title: i.text,
    subject: t.hintSchoolInfo,
    what: i.text,
    day: i.day,
    when: dayDiff(now, i.day) == 0 ? null : relativeDay(t, i.day, now),
  );
  for (final i in kid.schoolInfos) {
    if (dayDiff(now, i.day) == 0) out.add(info(i));
  }
  for (final i in kid.schoolInfos) {
    if (dayDiff(nextDay, i.day) == 0 && dayDiff(now, i.day) != 0) {
      out.add(info(i));
    }
  }
  for (final c in kid.changes) {
    if (dayDiff(nextDay, c.day) != 0 || sick(c.day)) continue;
    out.add(fromItem(c, when: relativeDay(t, c.day, now)));
  }
  for (final m in kid.mealCancel) {
    if (dayDiff(nextDay, m.day) == 0) {
      out.add(cancel(m, when: relativeDay(t, m.day, now)));
    }
  }
  // Nichts bestellt für den nächsten Schultag (mensa_store.dart).
  if (unordered != null && dayDiff(nextDay, unordered) == 0) {
    out.add(
      KidHint(
        kind: HintKind.meal,
        title: t.mealUnordered,
        subject: t.kindMeal,
        what: t.hintMealUnordered,
        toMeal: true,
        day: DateTime(unordered.year, unordered.month, unordered.day),
        detail: t.mealStillOpen,
        when: relativeDay(t, unordered, now),
      ),
    );
  }
  // Arbeiten heute und am nächsten Schultag, nach den Planänderungen
  // (Vorschlag 5, Entwurf 26.10.26). Ursache: Sie standen nur unter
  // „Demnächst“ zwischen Elternabend und Ferien; am Vorabend gehören sie
  // zu den Hinweisen.
  for (final e in exams) {
    if (!examIsHint(e, now, next: nextDay)) continue;
    final isToday = dayDiff(now, e.day) == 0;
    final (subject, what) = examParts(t, e.title);
    // Arbeit an einem Krankheitstag (Vorschlag 2, 05.11.26): „verpasst“
    // statt der Art, Hinweis aufs Attest im Detail.
    final missed = sick(e.day);
    out.add(
      KidHint(
        kind: HintKind.exam,
        title: e.title,
        subject: subject,
        courseId: e.courseId,
        what: missed ? t.hintExamMissed : what,
        slot: examSlot(e.time),
        day: DateTime(e.day.year, e.day.month, e.day.day),
        detail: missed
            ? t.hintExamMissedDetail
            : e.time == null
            ? null
            : _keep(e.time!),
        when: isToday ? null : relativeDay(t, e.day, now),
      ),
    );
  }
  // Abgaben am Tag ihrer Frist (Wunsch 15.11.26): heute, solange sie läuft,
  // und am nächsten Schultag – wie Arbeiten. Grenze: Endet eine Abgabe an
  // einem Tag dazwischen (Wochenende), steht sie nur unter „Aufgaben“.
  for (final s in kid.submissions) {
    final until = s.until;
    if (until == null) continue;
    final isToday = dayDiff(now, until) == 0 && until.isAfter(now);
    if (!isToday && dayDiff(nextDay, until) != 0) continue;
    out.add(
      KidHint(
        kind: HintKind.submission,
        title: '${s.subject} ${t.subTitle(s.name)}',
        subject: s.subject,
        what: t.hintSubmissionUntil(formatTime(until)),
        day: DateTime(until.year, until.month, until.day),
        detail: t.subTitle(s.name),
        when: isToday ? null : relativeDay(t, until, now),
      ),
    );
  }
  return out;
}

/// Hinweise eines Tages auf der Karte ([groupHints]).
class HintGroup {
  const HintGroup(
    this.day,
    this.hints, {
    this.payments = false,
    this.undated = false,
  });

  /// Hinweise ohne Tag (Guthaben): eigene Gruppe mit Kopf „ESSEN“ statt
  /// eines Tages (KidCard). Ursache (Rückmeldung 10.12.26): Unter „HEUTE“
  /// las sich „Guthaben 0,00 € bitte aufladen“, als gälte es nur heute.
  /// Grenze: Der Kopf passt, solange nur das Guthaben ohne Tag ist
  /// ([KidHint.day] null außer Zahlungen); ein anderer Hinweis ohne Tag
  /// bräuchte einen eigenen Kopf.
  final bool undated;

  /// Zahlungen: eigene Gruppe ganz oben, Kopf „ZAHLUNG“ statt eines Tages
  /// (KidCard). Ursache (Rückmeldung 09.12.26): Unter „HEUTE“ las sich
  /// „Skifahrt · 280,00 €“, als müsse heute überwiesen werden oder sei
  /// heute eingegangen. [day] ist dann der Tag der Karte (ohne Bedeutung).
  final bool payments;

  /// Tag ohne Uhrzeit.
  final DateTime day;
  final List<KidHint> hints;
}

/// Hinweise je Tag, Tage aufsteigend, innerhalb eines Tages in der
/// Reihenfolge von [kidHints]. Davor: Zahlungen ([HintGroup.payments]) und
/// übrige Hinweise ohne Tag ([HintGroup.undated], Guthaben) je in einer
/// eigenen Gruppe. Bis 4.1.0+9561 stand das Guthaben beim Tag [home] (dem
/// der Karte) und damit unter „HEUTE“ (Rückmeldung 10.12.26).
///
/// Ursache (Abnahme 30.10.26): Statt „Morgen ·“ an jedem Hinweis ein Kopf
/// je Tag; nach Schulschluss bleibt so eine einzige Gruppe mit dem Tag aus
/// dem Kopf der Karte (_NextDayHead), kein „HEUTE“ darüber.
List<HintGroup> groupHints(List<KidHint> hints, DateTime home) {
  DateTime key(DateTime d) => DateTime(d.year, d.month, d.day);
  final byDay = <DateTime, List<KidHint>>{};
  final pay = <KidHint>[];
  final undated = <KidHint>[];
  for (final h in hints) {
    if (h.day == null) {
      (h.kind == HintKind.payment ? pay : undated).add(h);
      continue;
    }
    byDay.putIfAbsent(key(h.day!), () => []).add(h);
  }
  final days = byDay.keys.toList()..sort();
  return [
    if (pay.isNotEmpty) HintGroup(key(home), pay, payments: true),
    if (undated.isNotEmpty) HintGroup(key(home), undated, undated: true),
    for (final d in days) HintGroup(d, byDay[d]!),
  ];
}

/// Kopf einer Gruppe: „HEUTE“, sonst „MONTAG, 2. NOV.“ (hintsDayCaption der
/// Sprache).
String hintDayCaption(ForkL10n t, DateTime day, DateTime now) => upperFor(
  t,
  dayDiff(now, day) == 0 ? t.dayToday : formatDate(t, t.hintsDayCaption, day),
);

/// Arbeit, die als Hinweis auf der Kinderkarte steht (heute oder am
/// nächsten Schultag) – UpcomingList lässt sie dann weg (Abnahme 26.10.26:
/// nicht doppelt). Grenze: Ohne Kindzuordnung (childIndex null) nur bei
/// einem einzigen Kind, sonst wüsste die Karte nicht, wem sie gehört.
bool examIsHint(WeekItem w, DateTime now, {DateTime? next}) =>
    w.kind == WeekKind.exam &&
    (dayDiff(now, w.day) == 0 ||
        dayDiff(next ?? nextSchoolDay(now), w.day) == 0);

/// Arbeiten der Karte [index] aus [week] (Familie mit [kidCount] Kindern).
List<WeekItem> examsFor(List<WeekItem> week, int index, int kidCount) => [
  for (final w in week)
    if (w.kind == WeekKind.exam &&
        (w.childIndex == index || (w.childIndex == null && kidCount == 1)))
      w,
];

/// Termine für „Demnächst“ ohne die Arbeiten, die schon als Hinweis auf
/// einer Karte stehen.
///
/// [nextOf]: nächster Schultag des Kindes einer Arbeit (childIndex), siehe
/// FamilyToday.nextDateOf; null = [nextSchoolDay].
List<WeekItem> upcomingWithoutHints(
  List<WeekItem> week,
  DateTime now,
  int kidCount, {
  DateTime? Function(int? childIndex)? nextOf,
}) => [
  for (final w in week)
    if (!examIsHint(w, now, next: nextOf?.call(w.childIndex)) ||
        (w.childIndex == null && kidCount != 1) ||
        (w.childIndex != null && w.childIndex! >= kidCount))
      w,
];

/// „abbestellen bis 08:30“; ohne lesbare Frist (mealCancelLabel „–“) nur
/// „abbestellen“ (Prüfung 06.11.26: sonst „abbestellen bis –“).
String _cancelWhat(ForkL10n t, String until) =>
    until == '–' ? t.hintMealCancelOpen : t.hintMealCancel(until);
