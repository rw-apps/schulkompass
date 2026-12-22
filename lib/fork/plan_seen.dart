/// Ist der Stundenplan des Portals nach den Sommerferien schon der neue?
///
/// Ursache (Wunsch 22.12.26): Vor und in den Ferien zeigt „Heute“ den
/// ersten Schultag danach, im Sommer wochenlang – mit dem Plan des alten
/// Schuljahres, der dann praktisch nie mehr stimmt. Ein neuer Plan wird an
/// zwei Zeichen erkannt ([planUnknownFrom]); solange keines zutrifft, steht
/// statt Stunden und Uhrzeiten „Stundenplan folgt“ (Karte „Heute“,
/// Widget).
/// Grenzen:
/// - Schuljahr ab 1. August (Hessen; die Sommerferien liegen dort immer
///   darüber). Für das Halbjahr (1. Februar) gilt nichts: Viele Schulen
///   führen den Plan weiter, und ohne Ferien dazwischen geht es höchstens um
///   den nächsten Tag (Entscheidung 22.12.26).
/// - Am ersten Schultag des neuen Schuljahres gilt wieder, was das Portal
///   zeigt ([planSeenAfter] merkt an jedem Schultag neu) – auch wenn es noch
///   der alte Plan ist. Sonst bliebe „Stundenplan folgt“ bei einer Schule,
///   die Plan und Datum unverändert weiterführt, für immer stehen.
/// - Wie das Portal sich im Sommer verhält (alter Plan, leer, neuer Plan
///   vorab), ist nicht belegt – erst ein Export in der letzten Ferienwoche
///   2027 zeigt es.
library;

import 'dart:convert';

import 'package:liblanis/liblanis.dart' show TimeTable;

/// Schlüssel (je Konto): [PlanSeen] des letzten Schultags.
const planSeenSetting = 'fork/plan-seen';

/// Plan, wie er am letzten Schultag im Portal stand.
class PlanSeen {
  const PlanSeen(this.day, this.mark);

  /// Letzter Schultag, an dem App oder Hintergrund den Plan gelesen haben.
  final DateTime day;

  /// Prüfzahl des Plans an diesem Tag ([planMark]).
  final String mark;

  String encode() => jsonEncode({'day': _iso(day), 'mark': mark});

  /// Fehlender oder kaputter Eintrag: null (nie gemerkt).
  static PlanSeen? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final day = DateTime.tryParse('${m['day']}');
      final mark = m['mark'];
      if (day == null || mark is! String) return null;
      return PlanSeen(_day(day), mark);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PlanSeen && other.day == day && other.mark == mark;

  @override
  int get hashCode => Object.hash(day, mark);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Kein einziger Eintrag (Seite ohne Plantabelle, „kein Stundenplan
/// hinterlegt“).
bool planEmpty(TimeTable tt) =>
    !(tt.planForAll ?? const []).any((d) => d.isNotEmpty) &&
    !(tt.planForOwn ?? const []).any((d) => d.isNotEmpty);

/// Prüfzahl über Stunden, Fächer, Räume und Lehrkräfte beider Pläne – ohne
/// A/B-Woche (wechselt wöchentlich) und ohne „gültig ab“. Eigene Rechnung
/// (FNV-1a, 32 Bit): String.hashCode ist zwischen App und Hintergrund-Isolat
/// nicht zugesichert gleich. Grenze: Gleiche Zahl bei verschiedenem Plan ist
/// möglich (1 : 4 Milliarden); dann gälte ein neuer Plan als alter.
String planMark(TimeTable tt) {
  final text = jsonEncode(
    tt.toJson()
      ..remove('weekBadge')
      ..remove('validFrom'),
  );
  var h = 0x811c9dc5;
  for (final c in utf8.encode(text)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

/// [seen] nach einem Abruf von [tt] am Tag [now]. Gemerkt wird nur an
/// Schultagen ([schoolDay]: Mo–Fr und laut Kalender nicht frei) und nur ein
/// Plan mit Einträgen – in den Ferien bleibt der Stand des letzten Schultags
/// stehen, das ist der Vergleich für [planUnknownFrom]. Grenze: Kennt die
/// App die Ferien nicht (Schule trägt sie nicht in den Kalender ein), merkt
/// sie auch an Ferientagen; die Erkennung fällt dann weg, wie die ganze
/// Ferienanzeige.
PlanSeen? planSeenAfter(
  PlanSeen? seen,
  TimeTable tt,
  DateTime now, {
  required bool schoolDay,
}) {
  if (!schoolDay || now.weekday > DateTime.friday || planEmpty(tt)) {
    return seen;
  }
  final next = PlanSeen(_day(now), planMark(tt));
  return next == seen ? seen : next;
}

/// Ab diesem Tag gilt der Plan des Portals als unbekannt; null = er gilt.
///
/// Der Tag ist der nächste 1. August nach dem letzten Schultag
/// ([PlanSeen.day]; ohne Eintrag heute). Der Plan gilt trotzdem weiter,
/// sobald eines der Zeichen für einen neuen Plan zutrifft:
/// - Portal: „gültig ab“ liegt nach dem letzten Schultag
///   ([TimeTable.validFrom]),
/// - Inhalt: Der Plan weicht von dem des letzten Schultags ab ([planMark]).
/// Ursache für beide: Ändert die Schule den Plan noch in der letzten
/// Schulwoche, sähe der Inhalt allein wie ein neuer Plan aus – deshalb wird
/// an jedem Schultag neu gemerkt; und ob jede Schule das Datum setzt, ist
/// nicht belegt. Ein leerer Plan ist kein neuer. Im Zweifel unbekannt: lieber
/// nur das Datum des ersten Schultags als eine falsche erste Stunde.
/// Grenze: Ohne gemerkten Stand (App im August in den Ferien neu
/// eingerichtet) gilt der Plan – der letzte Schultag ist dann nicht bekannt.
DateTime? planUnknownFrom(TimeTable? tt, PlanSeen? seen, DateTime now) {
  final last = seen?.day ?? _day(now);
  if (tt != null && !planEmpty(tt)) {
    final from = tt.validFrom;
    if (from != null && from.isAfter(last)) return null;
    if (seen != null && planMark(tt) != seen.mark) return null;
  }
  return DateTime(last.month >= 8 ? last.year + 1 : last.year, 8, 1);
}

/// Gilt der Plan für den Schultag [day]? ([unknownFrom] aus
/// [planUnknownFrom].)
bool planKnownOn(DateTime day, DateTime? unknownFrom) =>
    unknownFrom == null || day.isBefore(unknownFrom);
