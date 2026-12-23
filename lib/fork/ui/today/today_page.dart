import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../kid_chips.dart' show compactHeader;
import '../kit.dart';
import '../pinned_page.dart';
import '../../class_choice.dart' show classLabel;
import '../../absence/absence_today.dart' show absenceKindIsLate;
import 'kid_hints.dart';
import 'kind_icons.dart';
import 'today_from_lanis.dart' show freeDayName;
import 'today_model.dart';
import '../../l10n/slot_text.dart';

/// Abstand in Kalendertagen. Über UTC gerechnet, weil `difference` in
/// Ortszeit über die Zeitumstellung (z. B. 25.10.26) 23 Stunden ergibt und
/// `inDays` dann einen Tag zu wenig liefert.
int dayDiff(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// „DIENSTAG, 20. OKTOBER“ (Muster [ForkL10n.dateLong] der Sprache).
String dateCaps(ForkL10n t, DateTime d) =>
    upperFor(t, formatDate(t, t.dateLong, d));

/// Begrüßung nach Tageszeit.
String greetingFor(ForkL10n t, DateTime now) => now.hour < 11
    ? t.greetingMorning
    : (now.hour < 18 ? t.greetingDay : t.greetingEvening);

/// „Heute“, „Morgen“ oder „Do 22.10.“ relativ zu [now].
String relativeDay(ForkL10n t, DateTime day, DateTime now) {
  final diff = dayDiff(now, day);
  if (diff == 0) return t.dayToday;
  if (diff == 1) return t.dayTomorrow;
  return formatDate(t, t.dateShort, day);
}

/// Zeitpunkt eines Datenstands: heute „09:27“, gestern „gestern 21:40“,
/// sonst „Di 20.10. 21:40“. Ursache (21.10.26): Seit bei einem Ausfall der
/// gespeicherte Stand erscheint, kann „Stand“ vom Vortag sein – die bloße
/// Uhrzeit hätte ihn wie heute aussehen lassen.
String standLabel(ForkL10n t, DateTime at, DateTime now) {
  final hm =
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final diff = dayDiff(at, now);
  if (diff == 0) return hm;
  if (diff == 1) return '${lowerFor(t, t.dayYesterday)} $hm';
  return '${formatDate(t, t.dateShort, at)} $hm';
}

/// Kurzer Wochentag („Mo“) – Standalone-Form „ccc“, ohne Punkt.
String weekdayShort(ForkL10n t, DateTime d) => formatDate(t, 'ccc', d);

/// Kurzform der Stunde für die schmale Spalte der Tagesliste: „2. Block“ →
/// „2.“, „1.–2. Block“ → „1.–2.“. Ursache: Mit echten Daten von Schule A brach
/// „Block“ in der Spalte (Sz.slotColumn) in eine zweite Zeile um
/// (Bildschirmfoto 16.10.26). Überschrift und Kasten behalten das Wort.
String listSlot(String slot) =>
    slot.replaceAll(RegExp(r'\s+(Block|Stunde|Std\.?)$'), '');

/// Montag bis Freitag der laufenden Woche; am Wochenende die nächste.
/// Mit dem DateTime-Konstruktor statt Duration gerechnet: Duration zählt
/// 24 Stunden und landete über die Zeitumstellung bei 23:00 am Vortag
/// (Test: Samstag 24.10.26 → Montag 26.10.26).
List<DateTime> schoolWeek(DateTime now) {
  final shift = now.weekday >= DateTime.saturday ? 7 : 0;
  final mondayDay = now.day - (now.weekday - 1) + shift;
  return [
    for (var i = 0; i < 5; i++) DateTime(now.year, now.month, mondayDay + i),
  ];
}

/// Seite „Heute“ (Entwurf A + C, abgenommen 16.10.26; kompakt nach
/// Entwurf 18.10.26: „möglichst wenig scrollen, maximale Übersicht“).
///
/// Kopf in einer Zeile (Datum, Stand) statt Datum plus Begrüßung; Karten je
/// Kind mit Hinweisen für heute und den nächsten Schultag (KidCard, seit
/// 21.10.26 statt eines eigenen Kastens für morgen); „Demnächst“ als Liste.
/// Tablet (Entwurf A, abgenommen 30.10.26): ab [Sz.wideLayout] Breite
/// stehen ab zwei Kindern je zwei Karten nebeneinander, „Demnächst“
/// darunter in voller Breite; ab [Sz.wideLandscape] (quer) rechts daneben,
/// bei zwei Kindern also drei Spalten. Ein Kind: Karte links, Termine
/// rechts. Ursache (Bildschirmfoto Tablet 30.10.26): Kinder untereinander in
/// einer schmalen Spalte – das zweite Kind war abgeschnitten, „Demnächst“
/// brach Titel mitten im Wort um und ließ darunter viel Fläche frei.
class TodayPage extends StatelessWidget {
  const TodayPage({
    super.key,
    required this.data,
    this.onReportAbsence,
    this.onOpenHomework,
    this.onOpenPayments,
    this.onOpenExams,
    this.courseFor,
    this.onOpenMessages,
    this.onOpenCalendar,
    this.onOpenDay,
    this.onOrderMeal,
    this.onCancelMeal,
    this.onEnterTimes,
    this.onRefresh,
    this.notices = const [],
    this.title,
  });

  /// Seitentitel statt des Datums (Entwurf 26.10.26, Variante B).
  final String? title;

  /// Hinweise oben (z. B. Konto nicht angemeldet, login_failure_card.dart).
  final List<Widget> notices;

  final FamilyToday data;
  final void Function(ChildToday child)? onReportAbsence;
  final void Function(ChildToday child)? onOpenHomework;

  /// Zahlungshinweis antippen: Übersicht „Zahlungen“.
  final void Function(ChildToday child)? onOpenPayments;

  /// „Arbeiten & Noten“ des Kindes (Arbeits-Hinweis, Rückmeldung 30.10.26).
  final void Function(ChildToday child)? onOpenExams;

  /// Kursseite des Fachs ([KidCard.courseFor]); auch für Arbeiten unter
  /// „Demnächst“.
  final CourseFor? courseFor;
  final void Function(ChildToday child)? onOpenMessages;
  final VoidCallback? onOpenCalendar;

  /// Tagesleiste angetippt: den Tag des Kindes im Kalender öffnen (ersetzt
  /// „Ganzen Tag zeigen“ an der Karte).
  /// Tag eines Kindes im Kalender öffnen: heute bzw. – nach Schulschluss –
  /// den nächsten Schultag, den die Karte gerade zeigt.
  final void Function(ChildToday child, DateTime day)? onOpenDay;
  final void Function(ChildToday child)? onOrderMeal;

  /// Wie [KidCard.onCancelMeal].
  final void Function(ChildToday child, DateTime day)? onCancelMeal;

  /// Wie [KidCard.onEnterTimes].
  final void Function(ChildToday child)? onEnterTimes;

  /// Ziehen zum Aktualisieren; null = ohne (Beispieldaten).
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final wide = MediaQuery.sizeOf(context).width >= Sz.wideLayout;
    final updated = data.updatedAt;

    final stand = updated == null
        ? null
        : Text(t.asOf(standLabel(t, updated, data.now)), style: k.meta);
    // Quer (Handy und Tablet) teilt sich die Zeile mit den Kind-Pillen (PinnedPage):
    // „Stand“ klein unter das Datum statt daneben. Ursache (Rückmeldung
    // 14.11.26, Bildschirmfoto Pixel 9a quer): neben Datum und Pillen war es
    // gequetscht.
    final head = compactHeader(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title ?? formatDate(t, t.dateLong, data.now),
                  style: k.pageTitle,
                  maxLines: 1,
                ),
              ),
              ?stand,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              // Verkleinern statt umbrechen (wie der Titel im Kalender).
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title ?? formatDate(t, t.dateLong, data.now),
                    style: k.pageTitle,
                    maxLines: 1,
                  ),
                ),
              ),
              if (stand != null) ...[const SizedBox(width: Sp.s), stand],
            ],
          );

    final width = MediaQuery.sizeOf(context).width;
    final cards = <Widget>[
      for (final (i, kid) in data.kids.indexed)
        KidCard(
          kid: kid,
          now: data.now,
          onReportAbsence: onReportAbsence,
          onOpenHomework: onOpenHomework,
          onOpenPayments: onOpenPayments,
          onOpenExams: onOpenExams,
          courseFor: courseFor,
          onOpenMessages: onOpenMessages,
          onOrderMeal: onOrderMeal,
          onCancelMeal: onCancelMeal,
          onOpenDay: onOpenDay,
          nextDay: i < data.next.length ? data.next[i] : null,
          nextDate: data.nextDateOf(i),
          nextNote: i < data.nextNotes.length ? data.nextNotes[i] : null,
          breakEnd: i < data.breaks.length ? data.breaks[i] : null,
          nextPlanKnown:
              i >= data.nextPlanKnown.length || data.nextPlanKnown[i],
          planNew: i < data.planNew.length ? data.planNew[i] : null,
          exams: examsFor(data.week, i, data.kids.length),
          onEnterTimes: onEnterTimes,
        ),
    ];
    final kids = <Widget>[
      for (final (i, c) in cards.indexed) ...[
        if (i > 0) const SizedBox(height: Sp.m),
        c,
      ],
    ];
    // Je zwei Karten nebeneinander (Tablet, ab zwei Kindern); eine dritte
    // steht links in der nächsten Reihe. Oben bündig statt gleich hoch:
    // IntrinsicHeight verträgt die LayoutBuilder in den Karten nicht.
    final pairs = <Widget>[
      for (var i = 0; i < cards.length; i += 2) ...[
        if (i > 0) const SizedBox(height: Sp.l),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: Sp.l),
            Expanded(
              child: i + 1 < cards.length
                  ? cards[i + 1]
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ],
    ];
    final paired = wide && cards.length > 1;
    final side = !paired || width >= Sz.wideLandscape;
    final upcoming =
        upcomingWithoutHints(
          data.week,
          data.now,
          data.kids.length,
          nextOf: data.nextDateOf,
        ).isEmpty
        ? null
        : UpcomingList(
            data: data,
            max: wide ? 10 : 5,
            onOpenAll: onOpenCalendar,
            courseFor: courseFor,
            onOpenExams: onOpenExams,
          );

    // Kopf (Datum, Stand) fest, Inhalt scrollt darunter (PinnedPage).
    return PinnedPage(
      headerPadding: const EdgeInsets.fromLTRB(
        Sp.page + Sp.xs,
        Sp.l,
        Sp.page + Sp.xs,
        Sp.s,
      ),
      onRefresh: onRefresh,
      header: [head],
      children: [
        for (final (i, n) in notices.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? Sp.s : Sp.m),
            child: n,
          ),
        if (data.isDemo)
          Padding(
            padding: const EdgeInsets.only(top: Sp.m),
            child: Text(t.demoNote, style: k.meta, textAlign: TextAlign.center),
          ),
        const SizedBox(height: Sp.s),
        if (wide && side)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Zwei Kinder nebeneinander + Termine: drei gleiche Spalten.
                flex: paired ? 20 : 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: paired ? pairs : kids,
                ),
              ),
              const SizedBox(width: Sp.l),
              Expanded(flex: 10, child: upcoming ?? const SizedBox.shrink()),
            ],
          )
        else if (wide) ...[
          ...pairs,
          if (upcoming != null) ...[const SizedBox(height: Sp.l), upcoming],
        ] else ...[
          ...kids,
          if (upcoming != null) ...[const SizedBox(height: Sp.l), upcoming],
        ],
      ],
    );
  }
}

/// Farbpunkt (Kind) in „Demnächst“.
class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: Sz.dot,
    height: Sz.dot,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

// ---- Karte je Kind ----------------------------------------------------------

/// Karte je Kind: Kopf, „Hinweise“, „Stundenplan“, Aktionen.
///
/// Aufbau nach Abnahme 21.10.26: Was vom Plan abweicht, steht farbig
/// gefüllt unter „Hinweise“ (kid_hints.dart); der reguläre Plan steht
/// schlicht (ohne Kinderfarbe) in einem Rahmen unter „Stundenplan“. Ursache
/// (Rückmeldung 21.10.26): Ausfall und Vertretung waren zu klein, und mit
/// dem bunten Plan fielen Signalfarben nicht auf. Die Kinderfarbe bleibt
/// nur am Bild bzw. Anfangsbuchstaben. Seit 30.10.26 (Entwurf B) stehen
/// die Hinweise als einzeilige Zeilen je Tag gruppiert (_HintGroup); die
/// Signalfarbe trägt das Feld ums Symbol und das Art-Wort.
class KidCard extends StatelessWidget {
  const KidCard({
    super.key,
    required this.kid,
    required this.now,
    this.onReportAbsence,
    this.onOpenHomework,
    this.onOpenPayments,
    this.onOpenExams,
    this.courseFor,
    this.onOpenMessages,
    this.onOrderMeal,
    this.onCancelMeal,
    this.onOpenDay,
    this.nextDay,
    this.nextDate,
    this.nextNote,
    this.breakEnd,
    this.nextPlanKnown = true,
    this.planNew,
    this.exams = const [],
    this.onEnterTimes,
  });

  /// Arbeiten dieses Kindes (FamilyToday.week); heute und am nächsten
  /// Schultag erscheinen sie als Hinweis (Vorschlag 5, Entwurf 26.10.26).
  final List<WeekItem> exams;

  final ChildToday kid;
  final DateTime now;

  /// Plan des nächsten Schultags; nach Schulschluss steht er im Abschnitt
  /// „Stundenplan“ statt „Unterricht vorbei“ (Vorschlag 4, Entwurf
  /// 26.10.26) – mit blauem Band „Morgen“ bzw. „Nächster Schultag“ und
  /// Datum (_NextDayBand).
  final ChildToday? nextDay;
  final DateTime? nextDate;

  /// Was bis [nextDate] frei ist (FamilyToday.nextNotes).
  final String? nextNote;

  /// Ferien bis zum nächsten Schultag (FamilyToday.breaks): Kopf „Ferien bis
  /// …“ und eine Zeile zum ersten Schultag statt dessen ganzem Plan.
  final DateTime? breakEnd;

  /// Gilt der Plan des Portals für [nextDate] (FamilyToday.nextPlanKnown)?
  /// false: statt der Stunden „Stundenplan folgt“ – der Plan des alten
  /// Schuljahres wird nicht für das neue gezeigt (plan_seen.dart).
  final bool nextPlanKnown;

  /// Neuer Stundenplan seit/ab diesem Tag (FamilyToday.planNew): Hinweis
  /// „Neuer Stundenplan“ in einer eigenen Gruppe; null = keiner.
  final DateTime? planNew;
  final void Function(ChildToday child)? onReportAbsence;
  final void Function(ChildToday child)? onOpenHomework;

  /// Zahlungshinweis antippen: Übersicht „Zahlungen“.
  final void Function(ChildToday child)? onOpenPayments;

  /// „Arbeiten & Noten“ des Kindes (Arbeits-Hinweis, Rückmeldung 30.10.26).
  final void Function(ChildToday child)? onOpenExams;

  /// Öffnen der Kursseite des Fachs (Wunsch 11.12.26: von einem
  /// Fach-Hinweis „direkt zum Fach“), siehe [CourseFor]. Beim Aufbau
  /// aufgelöst, damit nur antippbar ist, was auch etwas öffnet.
  final CourseFor? courseFor;
  final void Function(ChildToday child)? onOpenMessages;
  final void Function(ChildToday child)? onOrderMeal;

  /// „Essen abbestellen“ an einem Krankheitstag (KidHint.cancelMeal):
  /// Essensseite mit der Rückfrage für genau diesen Tag (Wunsch 05.11.26).
  /// null = wie „Essen“ ([onOrderMeal]).
  final void Function(ChildToday child, DateTime day)? onCancelMeal;

  /// Tag eines Kindes im Kalender öffnen: heute bzw. – nach Schulschluss –
  /// den nächsten Schultag, den die Karte gerade zeigt.
  final void Function(ChildToday child, DateTime day)? onOpenDay;

  /// „Stundenzeiten eintragen ›“ unter dem Plan, wenn die Schule keine
  /// Uhrzeiten zeigt (Abnahme 30.10.26). Ursache: Der Dialog lag nur im
  /// Kalender; ohne Zeiten weiß die Karte nicht, wann Schluss ist.
  final void Function(ChildToday child)? onEnterTimes;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final tone = k.kid(kid.colorIndex);
    final status = dayStatus(kid.lessons, now);
    final meta = [
      kid.school,
      classLabel(kid.className),
    ].where((s) => s.isNotEmpty).join(' · ');
    final hints = kidHints(kid, now, t, exams: exams, next: nextDate);
    // Nach Schulschluss bzw. an freien Tagen: nächster Schultag.
    final next = nextDay;
    final dayDone =
        status.phase == DayPhase.over || status.phase == DayPhase.noLessons;
    final showNext =
        nextPlanKnown &&
        next != null &&
        nextDate != null &&
        next.lessons.any((x) => !x.cancelled) &&
        dayDone;
    // Plan des nächsten Schultags unbekannt (neues Schuljahr): Kopf mit
    // Datum, darunter „Stundenplan folgt“ statt der Stunden.
    final nextUnknown = !nextPlanKnown && nextDate != null && dayDone;
    // Ferien: auch ohne Plan des ersten Schultags (nach den Sommerferien
    // gibt es ihn oft noch nicht), daher nicht an [showNext] gebunden.
    final onBreak = nextDate != null && dayDone ? breakEnd : null;
    final ahead = showNext || onBreak != null || nextUnknown;
    final planKid = showNext ? next : kid;
    // Uhrzeit vor Schulbeginn: Leiste ohne „erledigt“, oben die erste Stunde.
    final planNow = showNext ? DateTime(now.year, now.month, now.day) : now;
    final planStatus = showNext ? dayStatus(next.lessons, planNow) : status;
    final doneAt = status.phase == DayPhase.over
        ? kid.lessons.lastWhere((x) => !x.cancelled).end
        : null;
    // Nach Schulschluss steht der nächste Schultag als Kopf über Hinweisen
    // und Plan (_NextDayHead). Heutige Hinweise (Essen, Arbeit heute) sind
    // dann erledigt und entfallen; es bleiben die Gruppe mit diesem Tag
    // und davor ggf. „ZAHLUNG“ und „ESSEN“ (groupHints, ohne Tag) – keiner
    // der Köpfe widerspricht dem Kartenkopf.
    final shownDay = ahead ? nextDate! : now;
    final openDay = onOpenDay == null ? null : () => onOpenDay!(kid, shownDay);
    // Meldung des Tages, den die Karte zeigt: heute bzw. nach Schulschluss
    // der nächste Schultag (Vorschlag 4, 05.11.26: vorher galt das Band nur
    // heute, ein für morgen gemeldetes Kind stand am Nachmittag mit vollem
    // Plan da). Krank (nicht nur verspätet): Plan gedämpft – das Kind ist
    // zu Hause. Die Hinweise dieser Tage filtert kidHints selbst
    // (ChildToday.sickDays): Änderungen und „Essen bestellen“ entfallen,
    // Abbestellen und verpasste Arbeit kommen hinzu.
    final report = ahead ? next?.reportedAbsence : kid.reportedAbsence;
    final absentShown = report != null && !absenceKindIsLate(report.kind);
    // Band „Neuer Stundenplan“ direkt am Plan (bzw. am Kasten „Schule
    // wieder ab“). Nicht, solange der Plan des nächsten Schultags als
    // unbekannt gilt (Sommer, „Stundenplan folgt“): Beides zusammen
    // widerspräche sich.
    final planBand = planNew == null || nextUnknown || !nextPlanKnown
        ? null
        : _PlanNewStrip(since: planNew!, now: now, onTap: openDay);
    final shown = !ahead
        ? hints
        : [
            for (final h in hints)
              // Guthaben und Zahlungen (ohne Tag) gelten unabhängig vom Tag
              // und bleiben.
              if (h.day == null || dayDiff(now, h.day!) > 0) h,
          ];
    // Antippen einer Zeile: der Tag im Kalender (wie „Ganzer Tag“), dort
    // stehen Lehrkraft und Zeiten, die die Zeile weglässt; Guthaben und
    // „nicht bestellt“ öffnen die Essensbestellung.
    // Arbeit: „Arbeiten & Noten“ des Kindes statt des Tages (Rückmeldung
    // 30.10.26); ohne diesen Weg wie bisher der Tag.
    VoidCallback? oldTap(KidHint h, DateTime day) =>
        h.cancelMeal && onCancelMeal != null
        ? () => onCancelMeal!(kid, day)
        : h.toMeal
        ? (onOrderMeal == null ? null : () => onOrderMeal!(kid))
        : h.kind == HintKind.exam && onOpenExams != null
        ? () => onOpenExams!(kid)
        // Abgabe: zur Liste „Offene Hausaufgaben“, dort steht „Abgeben“.
        : h.kind == HintKind.submission
        ? (onOpenHomework == null ? null : () => onOpenHomework!(kid))
        : h.kind == HintKind.payment
        ? (onOpenPayments == null ? null : () => onOpenPayments!(kid))
        : (onOpenDay == null ? null : () => onOpenDay!(kid, day));
    // Fach-Hinweise (Arbeit, Ausfall, Vertretung, Raum) öffnen die
    // Kursseite des Fachs (Wunsch 11.12.26). Ohne passenden Kurs (kein
    // „Mein Unterricht“, Fach nicht zuzuordnen) wie bisher. Bei einer
    // Arbeit das Fach aus dem Titel ohne Kindvorsatz („Lena: Mathematik:
    // Arbeit“ im Elternkonto, examSubjectOf).
    VoidCallback? tapHint(KidHint h, DateTime day) {
      final find = courseFor;
      final course = find == null || !_subjectKinds.contains(h.kind)
          ? null
          : find(
              kid,
              h.kind == HintKind.exam
                  ? examSubjectOf(t, h.title, kid.firstName)
                  : h.subject,
              courseId: h.courseId,
            );
      return course ?? oldTap(h, day);
    }

    return Container(
      padding: const EdgeInsets.all(Sp.l),
      decoration: BoxDecoration(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.box),
        boxShadow: k.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Kopf: kleines Bild bzw. Anfangsbuchstabe, daneben Name und
          // Schule · Klasse in EINER Zeile, solange sie passen; sonst bricht
          // Schule · Klasse ganz in die zweite Zeile um (Wrap), statt
          // abgeschnitten zu werden. Ursache (Rückmeldung 15.11.26): Bild
          // 44 dp und zwei feste Zeilen nahmen viel Höhe. Grenze aus dem
          // Bildschirmfoto 20.10.26: Bei großer Schrift wurde die Schule in
          // einer festen Zeile abgeschnitten – deshalb Wrap, und nur ein
          // einzelner überlanger Teil wird noch gekürzt (maxLines 1).
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: Sz.avatarSmall,
                height: Sz.avatarSmall,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: tone.accent,
                  shape: BoxShape.circle,
                ),
                // Foto aus dem Portal statt Buchstabe (Wunsch 20.10.26).
                child: kid.photo != null
                    ? Image.memory(
                        kid.photo!,
                        width: Sz.avatarSmall,
                        height: Sz.avatarSmall,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    : Text(
                        // Leerer Name (offline, unbekannt) darf nicht abstürzen.
                        kid.firstName.isEmpty
                            ? '?'
                            : kid.firstName.characters.first,
                        style: k.avatarLetterSmall.copyWith(color: k.p.card),
                      ),
              ),
              const SizedBox(width: Sp.m),
              Expanded(
                child: Wrap(
                  spacing: Sp.s,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      kid.firstName,
                      style: k.cardName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (meta.isNotEmpty)
                      Padding(
                        // Grundlinie ungefähr auf die des Namens (19 vs. 13).
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          meta,
                          style: k.cardMeta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          // Nach Schulschluss: Kopf des nächsten Schultags, das Band seiner
          // Meldung darunter (es gehört zu diesem Tag).
          if (onBreak != null) ...[
            const SizedBox(height: Sp.m),
            _BreakHead(
              until: onBreak,
              doneAt: doneAt,
              todayFree: kid.freeLabel != null || now.weekday > DateTime.friday,
            ),
          ] else if (showNext || nextUnknown) ...[
            const SizedBox(height: Sp.m),
            _NextDayHead(
              day: nextDate!,
              now: now,
              doneAt: doneAt,
              freeLabel: switch (kid.freeLabel) {
                final f? => freeDayName(t, f),
                null => null,
              },
              // Den Grund von heute nimmt freeNote heraus (skip), er steht
              // schon oben bei „Heute“ (freeLabel).
              note: nextNote,
            ),
          ],
          // Krankmeldung (Wunsch 05.11.26): gleich unter dem Kopf, damit man
          // ohne Öffnen sieht, dass sie erledigt ist.
          if (report case final a?) ...[
            const SizedBox(height: Sp.m),
            _ReportedStrip(
              kind: a.kind,
              detail: a.detail,
              tone: tone,
              day: ahead ? relativeDay(t, nextDate!, now) : null,
              // Antippen öffnet die Krankmeldung dieses Kindes wie
              // „Gemeldet“ unten und die Zeile unter „Nachrichten“
              // (Wunsch 05.11.26).
              onTap: onReportAbsence == null
                  ? null
                  : () => onReportAbsence!(kid),
            ),
          ],
          if (shown.isNotEmpty) ...[
            const SizedBox(height: Sp.l),
            _SectionHead(text: t.hintsTitle),
            for (final (i, g) in groupHints(shown, shownDay).indexed) ...[
              if (i > 0) const SizedBox(height: Sp.s),
              _HintGroup(
                caption: g.payments
                    ? upperFor(t, t.payOpenCaption(kid.payments.length))
                    : g.undated
                    ? upperFor(t, t.kindMeal)
                    : hintDayCaption(t, g.day, now),
                block: kid.lessons.any((l) => l.slot.contains('Block')),
                hints: g.hints,
                onTap: (h) => tapHint(h, g.day),
              ),
            ],
          ],
          if (onBreak != null || nextUnknown) ...[
            const SizedBox(height: Sp.m),
            if (planBand != null) ...[planBand, const SizedBox(height: Sp.s)],
            _FirstDayRow(
              // Ohne Ferienkopf nennt _NextDayHead den Tag schon.
              day: onBreak != null ? nextDate! : null,
              lessons: next?.lessons ?? const [],
              planKnown: nextPlanKnown,
              onTap: openDay,
            ),
          ] else ...[
            const SizedBox(height: Sp.l),
            // „Ganzer Tag ›“ macht sichtbar, dass Antippen den Tag im Kalender
            // öffnet (die Leiste allein verriet das nicht, Mockup 21.10.26).
            _SectionHead(
              text: t.timetableTitle,
              link: t.wholeDay,
              onTap: openDay,
              // Farben und Antippen der Tagesleiste (Wunsch 12.12.26). Nur
              // mit Leiste – Bedingung wie unten beim _DayBar (Nachprüfung:
              // sonst erklärte das (i) an schulfreien Tagen eine Leiste, die
              // fehlt).
              onInfo: planKid.lessons.any((x) => !x.cancelled)
                  ? () => showDayBarLegend(context)
                  : null,
            ),
            if (planBand != null) ...[planBand, const SizedBox(height: Sp.s)],
            // Rahmen statt Fläche: gefüllt = Hinweis, umrandet = Plan. Die
            // ganze umrandete Fläche öffnet den Tag (alle Stunden, Pausen).
            Opacity(
              opacity: absentShown ? 0.45 : 1,
              child: Material(
                color: k.p.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Rad.row),
                  side: BorderSide(color: k.p.faint, width: Sz.frame),
                ),
                child: InkWell(
                  customBorder: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Rad.row),
                  ),
                  onTap: openDay,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Sp.m,
                      Sp.s + Sp.xxs,
                      Sp.m,
                      Sp.m,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _NowPanel(
                          kid: planKid,
                          status: planStatus,
                          nextDay: showNext,
                        ),
                        // Ohne stattfindende Stunde (alle fallen aus, schulfrei)
                        // keine Leiste: Sie hätte nur rote bzw. keine Abschnitte.
                        if (planKid.lessons.any((x) => !x.cancelled)) ...[
                          const SizedBox(height: Sp.m),
                          _DayBar(
                            kid: planKid,
                            status: planStatus,
                            now: planNow,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (onEnterTimes != null &&
                planKid.lessons.isNotEmpty &&
                !planKid.lessons.every(hasTime)) ...[
              const SizedBox(height: Sp.s),
              InkWell(
                onTap: () => onEnterTimes!(kid),
                borderRadius: BorderRadius.circular(Rad.bar),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.xs),
                  child: Row(
                    children: [
                      Icon(Icons.schedule, size: Sz.icon, color: k.p.muted),
                      const SizedBox(width: Sp.s),
                      Expanded(child: Text(t.enterLessonTimes, style: k.link)),
                      Icon(
                        Icons.chevron_right,
                        size: Sz.icon,
                        color: k.link.color,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (planKid.lunch case final dish?) ...[
              const SizedBox(height: Sp.s),
              InkWell(
                onTap: onOrderMeal == null ? null : () => onOrderMeal!(kid),
                borderRadius: BorderRadius.circular(Rad.bar),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.xs),
                  child: Row(
                    children: [
                      Icon(Icons.restaurant, size: Sz.icon, color: k.p.muted),
                      const SizedBox(width: Sp.s),
                      Expanded(child: Text(t.mealLunch(dish), style: k.meta)),
                    ],
                  ),
                ),
              ),
            ],
          ],
          ..._actions(t, report),
        ],
      ),
    );
  }

  /// [report]: Meldung des gezeigten Tages (heute bzw. nach Schulschluss
  /// der nächste Schultag) – „Gemeldet“ statt „Krank melden“.
  List<Widget> _actions(ForkL10n t, ({String kind, String detail})? report) {
    final items = <Widget>[
      // Abgaben zählen mit (Wunsch 15.11.26); der Knopf führt zur Liste,
      // in der sie oben stehen.
      if (kid.openTasks > 0)
        _ActionButton(
          icon: Icons.menu_book_outlined,
          label: t.homeworkShort(kid.openTasks),
          onTap: onOpenHomework == null ? null : () => onOpenHomework!(kid),
        ),
      if (kid.unreadMessages > 0)
        _ActionButton(
          icon: Icons.mail_outline,
          label: t.unreadCount(kid.unreadMessages),
          onTap: onOpenMessages == null ? null : () => onOpenMessages!(kid),
        ),
      if (kid.mensaUrl != null)
        _ActionButton(
          icon: Icons.restaurant_menu,
          label: t.orderMealShort,
          onTap: onOrderMeal == null ? null : () => onOrderMeal!(kid),
        ),
      if (kid.canReportAbsence)
        _ActionButton(
          icon: report != null ? Icons.check_circle_outline : Icons.thermostat,
          label: report != null ? t.absenceReported : t.reportSick,
          onTap: onReportAbsence == null ? null : () => onReportAbsence!(kid),
        ),
    ];
    if (items.isEmpty) return const [];
    // Eine ruhige Leiste: alle Knöpfe gleich breit in EINER Zeile, Symbol
    // oben, Beschriftung darunter (höchstens zwei Zeilen). Ursache
    // (Rückmeldung 20.10.26: „ruhiger, weniger Umbruch“): Als umbrechende
    // Pillen stand bei großer Schrift fast jeder Knopf in einer eigenen
    // Zeile; nebeneinander mit schrumpfender Schrift wurden lange
    // Beschriftungen ungleich klein. Grenze: höchstens vier Aktionen.
    //
    // Vier Aktionen (Entwurf 27.10.26): In einer Zeile brachen „3 Aufgaben“
    // und „1 Nachricht“ mitten im Wort um („Aufga|ben“). Ab vier deshalb
    // zwei Zeilen zu je zwei Knöpfen; bis drei bleibt es eine Zeile.
    Widget row(List<Widget> bs) => IntrinsicHeight(
      // Gleich hoch, auch wenn eine Beschriftung zweizeilig ist.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (j, b) in bs.indexed) ...[
            if (j > 0) const SizedBox(width: Sp.s),
            Expanded(child: b),
          ],
        ],
      ),
    );
    if (items.length <= 3) return [const SizedBox(height: Sp.m), row(items)];
    return [
      const SizedBox(height: Sp.m),
      row(items.sublist(0, 2)),
      const SizedBox(height: Sp.s),
      row(items.sublist(2)),
    ];
  }
}

/// Band „Heute krank gemeldet“ in der Kinderkarte (KidCard).
class _ReportedStrip extends StatelessWidget {
  const _ReportedStrip({
    required this.kind,
    required this.detail,
    required this.tone,
    this.day,
    this.onTap,
  });

  final String kind;
  final String detail;
  final KidTone tone;

  /// Tag der Meldung, wenn nicht heute („Morgen“, „Mo 9.11.“; relativeDay)
  /// – dann „Morgen krank gemeldet“ statt „Heute krank gemeldet“.
  final String? day;

  /// Öffnet die Krankmeldung (Anzeige der gesendeten Meldung,
  /// absence_view.dart AbsenceOverview); null = nicht antippbar (kein Kind
  /// mit Krankmeldung, live_today_page.dart onReportAbsence – mit Band
  /// praktisch nur in Tests).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    // absenceKindIsLate (absence_today.dart), damit Band und Auswahl in
    // reportedAbsenceFor dieselbe Art erkennen (Prüfung 05.11.26).
    final late = absenceKindIsLate(kind);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.m, vertical: Sp.s),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: Sz.icon, color: tone.accent),
          const SizedBox(width: Sp.s),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(switch ((late, day)) {
                  (true, null) => t.absenceReportedLateToday,
                  (false, null) => t.absenceReportedToday,
                  (true, final d?) => t.absenceReportedLateOn(d),
                  (false, final d?) => t.absenceReportedOn(d),
                }, style: k.planSubject(tone.onTint)),
                if (detail.isNotEmpty)
                  Text(detail, style: k.planMeta(tone.meta)),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right, size: Sz.icon, color: tone.meta),
        ],
      ),
    );
    final radius = BorderRadius.circular(Rad.signal);
    return Material(
      color: tone.tint,
      borderRadius: radius,
      child: onTap == null
          ? content
          : Semantics(
              button: true,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: content,
              ),
            ),
    );
  }
}

/// Band „Neuer Stundenplan seit Mo 1.2.“ über dem Plan der Kinderkarte
/// (Wunsch 23.12.26; Regel in plan_seen.dart planNewSince). Gefüllt wie
/// jeder Hinweis, grau wie Hinweise ohne Ausfall oder Änderung des Tages
/// (KitPalette.todo). Liegt [since] in der Zukunft (Portal nennt „gültig
/// ab“), steht „ab …“. Antippen öffnet den Tag wie „Ganzer Tag“.
/// Grenze: Was sich geändert hat, steht nicht da – die App kennt nur, dass
/// der Plan vom letzten Schultag abweicht.
class _PlanNewStrip extends StatelessWidget {
  const _PlanNewStrip({required this.since, required this.now, this.onTap});

  final DateTime since;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final tone = k.p.todo;
    final diff = dayDiff(now, since);
    final date = formatDate(t, t.dateShort, since);
    final when = diff == 0
        ? t.planNewToday
        : diff > 0
        ? t.planNewFrom(date)
        : t.planNewSince(date);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.m, vertical: Sp.s),
      child: Row(
        children: [
          Icon(Icons.event_repeat_outlined, size: Sz.icon, color: tone.strong),
          const SizedBox(width: Sp.s),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: t.planNewTitle, style: k.boxStrong(tone)),
                  TextSpan(text: '  $when', style: k.boxText(tone)),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right, size: Sz.icon, color: tone.strong),
        ],
      ),
    );
    final radius = BorderRadius.circular(Rad.signal);
    return Material(
      color: tone.bg,
      borderRadius: radius,
      child: onTap == null
          ? content
          : Semantics(
              button: true,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: content,
              ),
            ),
    );
  }
}

/// Kopf der Karte nach Schulschluss: kurz „HEUTE · Unterricht vorbei“,
/// Trennlinie, dann als Überschrift „MORGEN · Dienstag, 27. Oktober“ bzw.
/// „NÄCHSTER SCHULTAG · Montag, 2. November“. Hinweise und Plan darunter
/// gelten diesem Tag (eine Hinweisgruppe mit seinem Datum, KidCard.shown).
///
/// Ursache (Abnahme 26.10.26, drei Runden): „Stundenplan · Morgen“ war zu
/// leise, ein Band im Planrahmen galt nicht für die Hinweise, ein blaues
/// Band über beiden wirkte wie ein Hinweis und verschwieg, dass heute schon
/// Schluss ist. Jetzt trennen Linie und gleich gebaute Marken
/// („HEUTE“/„MORGEN“, dateCaps) die beiden Tage; der nächste Tag steht in
/// Abschnittsgröße (k.section) über „Hinweise“ und „Stundenplan“.
class _NextDayHead extends StatelessWidget {
  const _NextDayHead({
    required this.day,
    required this.now,
    this.doneAt,
    this.freeLabel,
    this.note,
  });

  final DateTime day;
  final DateTime now;

  /// Was bis [day] frei ist („Herbstferien bis Fr 23.10.“), unter dem
  /// Datum; null = nichts übersprungen.
  final String? note;

  /// Ende der letzten Stunde heute; null = heute kein Unterricht.
  final String? doneAt;
  final String? freeLabel;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final done = doneAt;
    final tomorrow = dayDiff(now, day) == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TodayDone(
          done == null
              ? (freeLabel ?? t.noLessons)
              // Ohne Uhrzeiten (untimedOverHour) kein „seit …“.
              : done.isEmpty
              ? t.schoolOverTitle
              : t.schoolOverSince(done),
        ),
        Text(
          upperFor(t, tomorrow ? t.dayTomorrow : t.nextSchoolDayLabel),
          style: k.dateCaps,
        ),
        const SizedBox(height: Sp.xxs),
        Text(formatDate(t, t.dateLong, day), style: k.section),
        if (note case final n?) ...[
          const SizedBox(height: Sp.xxs),
          Text(n, style: k.meta),
        ],
      ],
    );
  }
}

/// „HEUTE · Unterricht vorbei seit …“ mit Trennlinie, über dem Kopf des
/// nächsten Schultags bzw. der Ferien.
class _TodayDone extends StatelessWidget {
  const _TodayDone(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(upperFor(t, t.dayToday), style: k.dateCaps),
        const SizedBox(height: Sp.xs),
        Row(
          children: [
            Icon(Icons.check_circle_outline, color: k.p.muted, size: Sz.icon),
            const SizedBox(width: Sp.s),
            Expanded(child: Text(text, style: k.meta)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.l),
          child: Container(height: Sz.frame, color: k.p.line),
        ),
      ],
    );
  }
}

/// Kopf der Karte vor und in den Ferien: „AB MORGEN · Ferien bis Dienstag,
/// 12. Januar“, an den Ferientagen „HEUTE · …“ (ohne die erledigte Zeile von
/// heute, sie hieße nur noch einmal „Ferien“). Ursache und Grenze:
/// schoolBreakEnd (live_today_page.dart).
class _BreakHead extends StatelessWidget {
  const _BreakHead({required this.until, required this.todayFree, this.doneAt});

  /// Letzter freier Tag vor dem nächsten Schultag (schoolBreakEnd).
  final DateTime until;

  /// Ende der letzten Stunde heute; null = heute fand kein Unterricht statt.
  final String? doneAt;

  /// Heute ist frei (Ferien, Feiertag, Wochenende) – nur dann „HEUTE“.
  /// Ursache (Nachprüfung 22.12.26): Ohne stattfindende Stunde an einem
  /// Schultag (Plan nicht geladen, alles fällt aus) hieß es am letzten
  /// Schultag schon „HEUTE · Ferien bis …“. Dann steht wie nach
  /// Schulschluss „AB MORGEN“, darüber „Kein Unterricht“.
  final bool todayFree;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final done = doneAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!todayFree)
          _TodayDone(
            done == null
                ? t.noLessons
                : done.isEmpty
                ? t.schoolOverTitle
                : t.schoolOverSince(done),
          ),
        Text(
          upperFor(t, todayFree ? t.dayToday : t.breakFromTomorrow),
          style: k.dateCaps,
        ),
        const SizedBox(height: Sp.xxs),
        Text(
          t.widgetFreeUntil(
            t.schoolBreakName,
            formatDate(t, t.dateLong, until),
          ),
          style: k.section,
        ),
      ],
    );
  }
}

/// Erster Schultag nach den Ferien in einer Zeile statt mit ganzem Plan:
/// Datum, Beginn und erstes Fach; Antippen öffnet den Tag im Kalender.
/// Gilt der Plan noch nicht für diesen Tag ([planKnown] false, neues
/// Schuljahr), steht statt Beginn und Fach „Stundenplan folgt“.
class _FirstDayRow extends StatelessWidget {
  const _FirstDayRow({
    required this.day,
    required this.lessons,
    this.planKnown = true,
    this.onTap,
  });

  /// null: Der Kopf darüber nennt den Tag schon (_NextDayHead).
  final DateTime? day;
  final List<DayLesson> lessons;
  final bool planKnown;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final first = planKnown
        ? lessons.where((x) => !x.cancelled).firstOrNull
        : null;
    final day = this.day;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Rad.row),
      side: BorderSide(color: k.p.faint, width: Sz.frame),
    );
    return Material(
      color: k.p.card,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Sp.m),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (day != null) ...[
                      Text(
                        upperFor(t, t.schoolAgainFrom),
                        style: k.planNowLabel,
                      ),
                      const SizedBox(height: Sp.xxs),
                      Text(
                        formatDate(t, t.dateLong, day),
                        style: k.cardSection,
                      ),
                    ],
                    if (!planKnown) Text(t.planFollows, style: k.meta),
                    if (first != null)
                      Text(
                        [
                          if (hasTime(first)) t.schoolStartsAt(first.start),
                          first.subject,
                        ].join(' · '),
                        style: k.meta,
                      ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right, size: Sz.icon, color: k.link.color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Überschrift „Hinweise“ bzw. „Stundenplan“ in der Karte; rechts optional
/// ein Verweis („Ganzer Tag ›“).
class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.text, this.link, this.onTap, this.onInfo});

  final String text;
  final String? link;
  final VoidCallback? onTap;

  /// „i“ hinter dem Titel (wie SettingsRow.onInfo).
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final link = this.link;
    final onInfo = this.onInfo;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Titel und (i) teilen sich den ganzen Platz vor dem Link.
          // Ursache (Nachprüfung 9573): Mit Flexible + Spacer bekam der
          // Titel nur die Hälfte und brach bei großer Schrift früh um.
          Expanded(
            child: Row(
              children: [
                Flexible(child: Text(text, style: k.cardSection)),
                if (onInfo != null)
                  IconButton(
                    onPressed: onInfo,
                    tooltip: context.t.dayBarInfo,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: Sz.buttonTiny,
                      minHeight: Sz.buttonTiny,
                    ),
                    icon: Icon(
                      Icons.info_outline,
                      size: Sz.icon,
                      color: k.p.onNavSelected,
                    ),
                  ),
              ],
            ),
          ),
          if (link != null && onTap != null)
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(Rad.bar),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(link, style: k.link),
                  Icon(Icons.chevron_right, size: Sz.icon, color: k.link.color),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Erklärung der Tagesleiste ([_DayBar]) als Blatt: Farben der Abschnitte,
/// Punkt und Antippen. Ursache (Durchsicht 12.12.26): Die Farben und dass
/// man Abschnitte antippen kann, standen nirgends; alle übrigen Anzeigen
/// auf Heute tragen ihr Wort („Vertretung“, „fällt aus“). Die Farben kommen
/// aus denselben Kit-Werten wie die Leiste (colorFor in [_DayBarState]).
/// Grenze: Die Zuordnung ist nachgebaut, nicht geteilt – wer colorFor
/// ändert, muss diese Liste mit ändern. Nicht erklärt (bewusst knapp): der
/// Rahmen um einen angetippten Abschnitt.
Future<void> showDayBarLegend(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: Kit.of(context).p.bg,
      builder: (c) {
        final k = Kit.of(c);
        final t = c.t;
        Widget swatch(Color color, {double fill = 0}) => SizedBox(
          width: Sz.legendSwatch,
          height: Sz.dayBar,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Rad.bar),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: color),
                if (fill > 0)
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fill,
                    child: ColoredBox(color: k.p.muted),
                  ),
              ],
            ),
          ),
        );
        Widget row(Widget lead, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.xs),
          child: Row(
            children: [
              SizedBox(
                width: Sz.legendSwatch,
                child: Center(child: lead),
              ),
              const SizedBox(width: Sp.m),
              Expanded(child: Text(text, style: k.body)),
            ],
          ),
        );
        // Scrollbar: Das Blatt ist höchstens 9/16 des Bildschirms hoch –
        // mit großer Schrift passten sieben Zeilen und Knopf sonst nicht.
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.l),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t.dayBarTitle, style: k.sheetTitle),
                const SizedBox(height: Sp.s),
                row(swatch(k.p.faint), t.dayBarDone),
                row(swatch(k.p.barNeutral, fill: 0.5), t.dayBarNow),
                row(swatch(k.p.barNeutral), t.dayBarLater),
                row(swatch(k.p.change.bar), t.dayBarChange),
                row(swatch(k.p.cancel.bar), t.dayBarCancelled),
                row(
                  Container(
                    width: Sz.barDot,
                    height: Sz.barDot,
                    decoration: BoxDecoration(
                      color: k.p.ink,
                      shape: BoxShape.circle,
                    ),
                  ),
                  t.dayBarDot,
                ),
                const SizedBox(height: Sp.s),
                Text(t.dayBarTap, style: k.meta),
                const SizedBox(height: Sp.l),
                FilledButton(
                  onPressed: () => Navigator.of(c).pop(),
                  child: Text(t.understood),
                ),
              ],
            ),
          ),
        );
      },
    );

/// Hinweise eines Tages (Abnahme 30.10.26, Entwurf B „Zeilen nach Tag“):
/// graue Fläche mit Kopf („HEUTE“, „MONTAG, 2. NOV.“) und Anzahl, darin
/// eine weiße Liste mit je einer Zeile ([_HintLine]) und feinen Linien.
///
/// Ursache (Rückmeldung 30.10.26): Je Hinweis eine eigene, zweizeilige
/// Signalfläche – bei sieben Hinweisen rutschte der Stundenplan unter den
/// ersten Bildschirm. Grenze: Die Signalfarbe trägt jetzt nur noch das Feld
/// um das Symbol und das Art-Wort; die Zeile selbst ist weiß.
///
/// Rechts im Kopf „STUNDE“ (bzw. „BLOCK“) über den Marken, sobald eine
/// Zeile eine Stundennummer trägt; die frühere Anzahl entfällt. Ursache
/// (Rückmeldung 30.10.26): Eine Marke „3.“ las sich wie eine Note, die
/// Anzahl „1“ neben „HEUTE“ war unverständlich. Im Kopf statt in jeder
/// Marke („3. Std.“), damit die Marken schmal bleiben und lange Fächer
/// nicht umbrechen. Grenze: Marken mit Uhrzeit (Arbeit „09:50“) erklären
/// sich selbst; ohne Stundennummer bleibt der Kopf rechts leer.
class _HintGroup extends StatelessWidget {
  const _HintGroup({
    required this.caption,
    required this.hints,
    required this.onTap,
    this.block = false,
  });

  /// Schule zählt in Blöcken (Stundenplan „3. Block“).
  final bool block;

  final String caption;
  final List<KidHint> hints;
  final VoidCallback? Function(KidHint h) onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final numbered = hints.any((h) => RegExp(r'^\d+\.').hasMatch(h.slot ?? ''));
    final right = numbered
        ? upperFor(t, block ? t.hintUnitBlock : t.hintUnitLesson)
        : null;
    return Container(
      padding: const EdgeInsets.all(Sp.s),
      decoration: BoxDecoration(
        color: k.p.inset,
        borderRadius: BorderRadius.circular(Rad.panel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.xxs, Sp.xs, Sp.s),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    caption,
                    style: k.dateCaps,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (right != null) ...[
                  const SizedBox(width: Sp.s),
                  Text(right, style: k.dateCaps),
                ],
              ],
            ),
          ),
          Material(
            color: k.p.card,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(Rad.hintList),
            child: Column(
              children: [
                for (final (i, h) in hints.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: Sz.frame,
                      thickness: Sz.frame,
                      // Linie erst ab dem Text, nicht unter dem Symbol.
                      indent: Sp.s + Sz.hintBadge + Sp.m,
                      color: k.p.line,
                    ),
                  _HintLine(hint: h, onTap: onTap(h)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ein Hinweis als EINE Zeile: Lagebild im Feld der Signalfläche (Rot =
/// Ausfall, Gelb = Vertretung/Raum/Essen/Guthaben, Grau = Arbeit), Fach fett,
/// Art in der kräftigen Signalfarbe, rechts die Stunde als Marke.
///
/// Was nicht mehr in die Zeile passt (Lehrkraft, „Schluss 11:20“, „Beginn
/// erst …“), steht in [KidHint.detail]: für den Bildschirmleser im
/// Semantics-Text und nach dem Antippen im Kalendertag. Grenze: Ohne
/// [onTap] (Beispielseite ohne Rückruf) sieht man es nur im Kalender.
class _HintLine extends StatelessWidget {
  const _HintLine({required this.hint, this.onTap});

  final KidHint hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final h = hint;
    // Arbeit: grau wie die übrigen Hinweise ohne Planänderung (Farbregel:
    // Rot = Ausfall, Gelb = Vertretung/Raum/Essen).
    final tone = h.cancelled
        ? k.p.cancel
        : h.kind == HintKind.exam ||
              h.kind == HintKind.payment ||
              h.kind == HintKind.schoolInfo
        ? k.p.todo
        : k.p.change;
    final icon = switch (h.kind) {
      HintKind.cancelled => changeIcon(ChangeKind.cancelled),
      HintKind.substitution => changeIcon(ChangeKind.substitution),
      HintKind.roomChange => changeIcon(ChangeKind.roomChange),
      HintKind.unclear => changeIcon(ChangeKind.unclear),
      HintKind.meal => Icons.restaurant,
      HintKind.exam => weekIcon(WeekKind.exam),
      HintKind.balance => Icons.account_balance_wallet_outlined,
      HintKind.submission => Icons.upload_file_outlined,
      HintKind.payment => Icons.euro_symbol,
      HintKind.schoolInfo => Icons.campaign_outlined,
    };
    final slot = h.slot;
    final detail = h.detail;
    return Semantics(
      button: onTap != null,
      // excludeSemantics verwirft die Tipp-Aktion der InkWell darunter;
      // onTap hier hält den Knopf für Schalterbedienung und Voice Access
      // antippbar (Nachprüfung 09.12.26, wie combined_messages.dart).
      onTap: onTap,
      excludeSemantics: true,
      label: [
        ?h.when,
        h.title,
        if (detail != null && detail.isNotEmpty)
          detail.replaceAll('\u00A0', ' '),
      ].join(', '),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Sp.s),
          child: Row(
            children: [
              Container(
                width: Sz.hintBadge,
                height: Sz.hintBadge,
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: BorderRadius.circular(Rad.badge),
                ),
                child: Icon(icon, size: Sz.hintBadgeIcon, color: tone.strong),
              ),
              const SizedBox(width: Sp.m),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: h.what.isEmpty ? h.subject : '${h.subject}  ',
                        style: k.hintSubject,
                      ),
                      if (h.what.isNotEmpty)
                        TextSpan(text: h.what, style: k.hintKind(tone)),
                    ],
                  ),
                  // Zwei Zeilen statt „Naturwissenschaften Lernkon…“
                  // (Bildschirmfoto 30.10.26); die Art muss lesbar bleiben.
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (slot != null && slot.isNotEmpty) ...[
                const SizedBox(width: Sp.s),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.s,
                    vertical: Sp.xxs + 1,
                  ),
                  decoration: BoxDecoration(
                    color: k.p.inset,
                    borderRadius: BorderRadius.circular(Rad.pill),
                  ),
                  child: Text(slot, style: k.hintSlot, maxLines: 1),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// „JETZT · 3./4. STD. · NOCH 30 MIN.“, Fach und Raum in einem Absatz
/// (bricht nur um, wenn es nicht passt). Schlicht ohne eigene Fläche; der
/// Rahmen um den Stundenplan (KidCard) grenzt ab.
class _NowPanel extends StatelessWidget {
  const _NowPanel({
    required this.kid,
    required this.status,
    this.nextDay = false,
  });

  final ChildToday kid;
  final DayStatus status;

  /// Zeigt den nächsten Schultag (_NextDayHead darüber): ohne Uhrzeiten
  /// „Erste Stunde · 1.–2.“ statt „Heute · ab 1.–2.“ (Entwurf 30.10.26).
  final bool nextDay;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final l = kid.lessons;
    String label;
    String title;
    String? meta;

    // Innerhalb einer Angabe geschützte Leerzeichen: umbrochen wird nur
    // zwischen Uhrzeit, Raum und Lehrkraft, nie mitten im Namen. Ursache
    // (Rückmeldung 20.10.26): „Jan / Wolf“ stand auf zwei Zeilen. Grenze:
    // Ist ein Name allein breiter als die Fläche, bricht Flutter ihn doch.
    String keep(String v) => v.replaceAll(' ', ' ');
    String details(DayLesson x) => [
      keep(hasTime(x) ? '${x.start}–${x.end}' : slotText(t, x.slot)),
      if (x.room != null) keep(x.room!),
      if (x.teacher != null) keep(x.teacher!),
    ].join(' · ');

    switch (status.phase) {
      case DayPhase.running:
        final x = l[status.current!];
        label = upperFor(
          t,
          t.nowRunning(slotText(t, x.slot), status.minutesLeft!),
        );
        title = x.subject;
        meta = details(x);
      case DayPhase.before:
      case DayPhase.gap:
        final x = l[status.next!];
        label = upperFor(
          t,
          status.phase == DayPhase.before
              ? t.nowFirst(slotText(t, x.slot), x.start)
              : t.nowNext(slotText(t, x.slot), x.start),
        );
        title = x.subject;
        meta = details(x);
      case DayPhase.over:
        final last = l.lastWhere((x) => !x.cancelled);
        label = upperFor(t, t.schoolOverLabel);
        title = t.schoolOverTitle;
        meta = t.lastLessonEnded(last.end);
      case DayPhase.noLessons:
        // Schulfrei laut Kalender (ChildToday.freeLabel): „Schulfrei ·
        // Herbstferien“ statt nur „Kein Unterricht“.
        label = upperFor(t, t.dayToday);
        title = kid.freeLabel == null ? t.noLessons : t.kindFree;
        meta = switch (kid.freeLabel) {
          final f? => freeDayName(t, f),
          null => null,
        };
      case DayPhase.untimed:
        final x = l[status.next!];
        label = upperFor(
          t,
          nextDay
              ? t.firstFromSlot(slotText(t, x.slot))
              : t.todayFromSlot(slotText(t, x.slot)),
        );
        title = x.subject;
        meta = details(x);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: k.planNowLabel),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: title, style: k.planNowSubject),
              if (meta != null && meta.isNotEmpty)
                TextSpan(text: '   $meta', style: k.planNowMeta),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tagesleiste: ein Abschnitt je (Doppel-)Stunde, Breite nach Dauer;
/// schlicht grau, farbig nur Ausfall (rot) und Vertretung (gelb).
///
/// Die Leiste beginnt bei der ersten und endet bei der letzten Stunde, die
/// stattfindet. Ursache (Bildschirmfoto 21.10.26): Fielen die 1.–2. Stunde
/// aus, stand links „08:00“, obwohl der Tag erst um 09:45 begann. Ausfälle
/// am Rand nennt der Hinweis mit Folge („Beginn erst 09:45“, kid_hints.dart);
/// Ausfälle mitten am Tag bleiben als roter Abschnitt sichtbar.
///
/// Antippen eines Abschnitts (Wunsch 10.12.26): Die Zeile darunter nennt
/// diese Stunde statt „Danach …“, ein Punkt unter dem Abschnitt zeigt, zu
/// welcher Stunde die Zeile gehört – auch im Grundzustand unter der
/// nächsten Stunde, damit sichtbar ist, dass die Abschnitte Stunden sind.
/// Nach [_pickHold] oder erneutem Tippen wieder „Danach …“. Die Leiste
/// fängt das Antippen ab; der übrige Rahmen öffnet weiter den ganzen Tag.
class _DayBar extends StatefulWidget {
  const _DayBar({required this.kid, required this.status, required this.now});

  final ChildToday kid;
  final DayStatus status;
  final DateTime now;

  @override
  State<_DayBar> createState() => _DayBarState();
}

const _pickHold = Duration(seconds: 5);

class _DayBarState extends State<_DayBar> {
  int? _picked;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  // Andere Stunden (Kind gewechselt, Karte zeigt nach Schulschluss den
  // nächsten Schultag): Wahl aufheben, sonst nennte die Zeile bis zu 5 s
  // eine fremde Stunde (Nachprüfung 9562).
  @override
  void didUpdateWidget(_DayBar old) {
    super.didUpdateWidget(old);
    if (!identical(old.kid.lessons, widget.kid.lessons) && _picked != null) {
      _reset?.cancel();
      _picked = null;
    }
  }

  void _pick(int i) {
    _reset?.cancel();
    setState(() => _picked = _picked == i ? null : i);
    if (_picked != null) {
      _reset = Timer(_pickHold, () {
        if (mounted) setState(() => _picked = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final kid = widget.kid;
    final status = widget.status;
    final now = widget.now;
    final l = kid.lessons;
    // Aufrufer (KidCard) zeigt die Leiste nur mit stattfindender Stunde.
    final first = l.indexWhere((x) => !x.cancelled);
    final last = l.lastIndexWhere((x) => !x.cancelled);
    // Gewählt, aber außerhalb (Plan neu geladen): wie nicht gewählt.
    final picked = _picked != null && _picked! >= first && _picked! <= last
        ? _picked
        : null;

    Color colorFor(int i) {
      final x = l[i];
      if (x.cancelled) return k.p.cancel.bar;
      if (x.change != null && !lessonDone(x, now)) return k.p.change.bar;
      if (lessonDone(x, now)) return k.p.faint;
      return k.p.barNeutral;
    }

    // „Danach“ an der Leiste: die Stunde nach der, die oben steht. Ursache
    // (Bildschirmfoto 20.10.26): Vor Schulbeginn und in Pausen zeigt die
    // Fläche oben schon die nächste Stunde („Gleich … Englisch 11:30“);
    // die Leiste wiederholte sie („Danach 11:30 Englisch“).
    int? afterShown() {
      final n = status.next;
      if (n == null) return null;
      if (status.phase != DayPhase.before && status.phase != DayPhase.gap) {
        return n;
      }
      for (var i = n + 1; i < l.length; i++) {
        if (!l[i].cancelled) return i;
      }
      return null;
    }

    final after = afterShown();
    final next = after == null ? null : l[after];
    final t = context.t;
    // Ohne Uhrzeiten (DayPhase.untimed): Leiste ohne Zeitbeschriftung.
    final timed = status.phase != DayPhase.untimed;
    String lessonLine(DayLesson x) {
      final when = hasTime(x) ? '${x.start}–${x.end}' : slotText(t, x.slot);
      return x.cancelled
          ? '$when ${t.hintCancelled(x.subject)}'
          : '$when ${x.subject}';
    }

    final center = picked != null
        ? lessonLine(l[picked])
        : next == null || !timed
        ? ''
        : t.barThen(next.start, next.subject);
    final marked = picked ?? (timed ? after : null);

    // Abschnitt unter der Tippstelle: gleiche Aufteilung wie die Leiste
    // (flex = Minuten, Lücken Sp.xs).
    int segmentAt(double dx, double width) {
      final gaps = Sp.xs * (last - first);
      final total = [
        for (var i = first; i <= last; i++) lessonMinutes(l[i]),
      ].fold<int>(0, (a, b) => a + b);
      final unit = total == 0 ? 0 : (width - gaps) / total;
      var x = 0.0;
      for (var i = first; i <= last; i++) {
        x += lessonMinutes(l[i]) * unit;
        if (dx <= x + Sp.xs / 2) return i;
        x += Sp.xs;
      }
      return last;
    }

    Widget row(Widget Function(int i) cell) => Row(
      children: [
        for (var i = first; i <= last; i++) ...[
          if (i > first) const SizedBox(width: Sp.xs),
          Expanded(flex: lessonMinutes(l[i]), child: cell(i)),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Für den Bildschirmleser bleibt die Leiste Teil der Karte
        // (Doppeltippen öffnet den Tag, dort alle Stunden); Antippen mit
        // Koordinate hätte dort keinen Sinn (Prüfung 10.12.26).
        excludeFromSemantics: true,
        onTapUp: (d) => _pick(segmentAt(d.localPosition.dx, box.maxWidth)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: Sz.dayBar,
              child: row(
                (i) => ClipRRect(
                  borderRadius: BorderRadius.circular(Rad.bar),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: colorFor(i)),
                      if (status.current == i)
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: status.progress.clamp(0, 1),
                          child: ColoredBox(color: k.p.muted),
                        ),
                      // Gewählt: Rahmen in Schriftfarbe.
                      if (picked == i)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: k.p.ink, width: 2),
                            borderRadius: BorderRadius.circular(Rad.bar),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Punkt unter dem Abschnitt, den die Zeile nennt.
            SizedBox(
              height: Sp.xs + Sz.barDot,
              child: row(
                (i) => i == marked
                    ? Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: Sz.barDot,
                          height: Sz.barDot,
                          decoration: BoxDecoration(
                            color: k.p.ink,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: Sp.xxs),
            // Anfang und Ende in natürlicher Breite, höchstens je 30 %, dann
            // verkleinert (FittedBox). Ursache (Test shell_nav_test,
            // Querformat, Schrift ×1,82): In der schmalen Spalte neben dem
            // zweiten Kind passten beide Uhrzeiten allein nicht mehr – 2 px
            // Überlauf (Prüfbefund 14.11.26).
            Builder(
              builder: (context) {
                Widget side(String text) => ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(text, style: k.barLabel),
                  ),
                );
                return Row(
                  children: [
                    side(timed ? l[first].start : ''),
                    Expanded(
                      child: Text(
                        center,
                        style: picked != null
                            ? k.barLabel.copyWith(color: k.p.ink)
                            : k.barLabel,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    side(timed ? t.barUntil(l[last].end) : ''),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Aktion als Pille (Höhe wie die Kinderwahl, Sz.buttonSmall).
class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final fg = k.p.ink;
    // Hell mit feinem Rahmen (Rückmeldung 20.10.26: „Felder umrahmen“,
    // „ruhiger“) – Grau auf Weiß hob sich bei Sonnenlicht kaum ab; alle
    // Knöpfe gleich, keiner sticht hervor.
    return Material(
      color: k.p.inset,
      // Rahmen kräftiger (Rückmeldung 20.10.26): die Farbe der Nebenschrift
      // und 1,5 px statt der feinen Trennlinie.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Rad.buttonSmall),
        side: BorderSide(color: k.p.faint, width: 1.5),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Rad.buttonSmall),
        ),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.xs,
            vertical: Sp.s,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: Sz.navIcon, color: fg),
              const SizedBox(height: Sp.xs),
              Text(
                label,
                style: k.chipLabel(false, fg),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Demnächst --------------------------------------------------------------

/// „Demnächst“ als Liste über die volle Breite: Tag, Titel mit Uhrzeit bzw.
/// Art, Kind. Ursache (Rückmeldung 18.10.26): Die seitlich scrollenden
/// Kacheln nutzten den Platz nicht und schnitten Termine ab.
class UpcomingList extends StatelessWidget {
  const UpcomingList({
    super.key,
    required this.data,
    this.max = 5,
    this.onOpenAll,
    this.courseFor,
    this.onOpenExams,
  });

  final FamilyToday data;
  final int max;
  final VoidCallback? onOpenAll;

  /// Arbeit ohne passenden Kurs: „Arbeiten & Noten“ des Kindes.
  final void Function(ChildToday child)? onOpenExams;

  /// Arbeit antippen: Kursseite des Fachs ([KidCard.courseFor]).
  final CourseFor? courseFor;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final items = upcomingWithoutHints(
      data.week,
      data.now,
      data.kids.length,
      nextOf: data.nextDateOf,
    )..sort((a, b) => a.day.compareTo(b.day));
    final shown = items.take(max).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: Sp.xs),
          // „Alle Termine“ in natürlicher Breite, höchstens 55 %, dann
          // verkleinert. Ursache (shell_nav_test, 14.11.26): In der schmalen
          // Terminspalte (Tablet quer neben der Leiste, Schrift ×1,82) lief
          // es knapp 2 px über.
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text(t.upcoming, style: k.section)),
                if (onOpenAll != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.55),
                    child: TextButton(
                      onPressed: onOpenAll,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(t.allEvents, style: k.link),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.l,
            vertical: Sp.xs,
          ),
          decoration: BoxDecoration(
            color: k.p.card,
            borderRadius: BorderRadius.circular(Rad.box),
            boxShadow: k.cardShadow,
          ),
          child: Column(
            children: [
              for (final (i, w) in shown.indexed) ...[
                if (i > 0) Divider(height: 1, color: k.p.line),
                _UpcomingRow(
                  item: w,
                  data: data,
                  courseFor: courseFor,
                  onOpenExams: onOpenExams,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({
    required this.item,
    required this.data,
    this.courseFor,
    this.onOpenExams,
  });

  final WeekItem item;
  final FamilyToday data;
  final CourseFor? courseFor;
  final void Function(ChildToday child)? onOpenExams;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final ci = item.childIndex;
    final kid = ci == null || ci >= data.kids.length ? null : data.kids[ci];
    final color = kid == null ? k.p.muted : k.kid(kid.colorIndex).accent;
    // Arbeit: zur Kursseite des Fachs (Wunsch 11.12.26), ohne passenden
    // Kurs zu „Arbeiten & Noten“ des Kindes. Ohne Kindzuordnung nur bei
    // einem einzigen Kind – sonst wüsste die Zeile nicht, wessen Kurs.
    final owner = kid ?? (data.kids.length == 1 ? data.kids.first : null);
    final exams = onOpenExams;
    final VoidCallback? onTap = item.kind != WeekKind.exam || owner == null
        ? null
        : courseFor?.call(
                owner,
                item.subject ?? examSubjectOf(t, item.title, owner.firstName),
                courseId: item.courseId,
              ) ??
              (exams == null ? null : () => exams(owner));
    final kind = switch (item.kind) {
      WeekKind.exam => t.kindExam,
      WeekKind.free => t.kindFree,
      WeekKind.deadline => t.kindDeadline,
      WeekKind.meal => t.kindMeal,
      WeekKind.event => null,
    };
    final meta = [
      ?item.time,
      if (item.until != null)
        t.barUntil(formatDate(t, t.dateShort, item.until!)),
      ?kind,
    ].join(' · ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.s + Sp.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: Sz.slotColumn + Sp.l,
            child: Text(
              relativeDay(t, item.day, data.now),
              style: k.tileCaption,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Sp.xxs, right: Sp.s),
            child: Icon(
              weekIcon(item.kind),
              size: Sz.icon,
              color: item.kind == WeekKind.exam ? k.p.cancel.ink : k.p.muted,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: k.tileTitle),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    style: k.planMeta(
                      item.kind == WeekKind.exam ? k.p.cancel.ink : k.p.muted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Sp.s),
          Padding(
            padding: const EdgeInsets.only(top: Sp.xs),
            child: _Dot(color: color),
          ),
          const SizedBox(width: Sp.xs + Sp.xxs),
          Text(kid?.firstName ?? t.forEveryone, style: k.tileKid(color)),
          if (onTap != null) ...[
            const SizedBox(width: Sp.xs),
            Icon(Icons.chevron_right, size: Sz.icon, color: k.p.muted),
          ],
        ],
      ),
    );
    // Material durchsichtig: Die Karte darunter (UpcomingList, Container mit
    // Farbe) verdeckte sonst die Tipp-Rückmeldung (Prüfbefund 9564).
    return onTap == null
        ? row
        : Semantics(
            button: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, child: row),
            ),
          );
  }
}

/// Öffnen der Kursseite eines Fachs des Kindes [child]; null = kein
/// passender Kurs – dann gilt der bisherige Weg (Tag, „Arbeiten & Noten“).
/// [courseId]: Kurs einer Arbeit aus der Kursmappe (WeekItem.courseId,
/// KidHint.courseId) – legt den Kurs fest, [subject] ist dann nur Ersatz.
typedef CourseFor =
    VoidCallback? Function(
      ChildToday child,
      String subject, {
      String? courseId,
    });

/// Hinweise, die zu einem Fach gehören und zur Kursseite führen
/// (KidCard.courseFor).
const _subjectKinds = {
  HintKind.exam,
  HintKind.cancelled,
  HintKind.substitution,
  HintKind.roomChange,
};
