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
///
/// Dazu der Hinweis „Neuer Stundenplan“ ([planNewSince], Wunsch 23.12.26):
/// Weicht der Plan an einem Schultag von dem des letzten Schultags ab,
/// merkt [planSeenAfter] den Tag ([PlanSeen.changed]); die Karte „Heute“
/// nennt ihn [planNewDays] Tage lang. Das gilt das ganze Jahr, also auch
/// zum Halbjahr.
library;

import 'dart:convert';

import 'package:liblanis/liblanis.dart' show TimeTable;

/// Schlüssel (je Konto): [PlanSeen] des letzten Schultags.
const planSeenSetting = 'fork/plan-seen';

/// Plan, wie er am letzten Schultag im Portal stand.
class PlanSeen {
  const PlanSeen(this.day, this.mark, {this.changed});

  /// Letzter Schultag, an dem App oder Hintergrund den Plan gelesen haben.
  final DateTime day;

  /// Prüfzahl des Plans an diesem Tag ([planMark]).
  final String mark;

  /// Schultag, an dem [mark] zum ersten Mal von der Prüfzahl des Schultags
  /// davor abwich; null = seit dem ersten Merken unverändert. Einträge vor
  /// 5.8 haben das Feld nicht (dann null).
  final DateTime? changed;

  String encode() => jsonEncode({
    'day': _iso(day),
    'mark': mark,
    if (changed case final c?) 'changed': _iso(c),
  });

  /// Fehlender oder kaputter Eintrag: null (nie gemerkt).
  static PlanSeen? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final day = DateTime.tryParse('${m['day']}');
      final mark = m['mark'];
      if (day == null || mark is! String) return null;
      final changed = DateTime.tryParse('${m['changed']}');
      return PlanSeen(
        _day(day),
        mark,
        changed: changed == null ? null : _day(changed),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PlanSeen &&
      other.day == day &&
      other.mark == mark &&
      other.changed == changed;

  @override
  int get hashCode => Object.hash(day, mark, changed);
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
///
/// Weicht der Plan vom gemerkten ab, wird heute zu [PlanSeen.changed] (für
/// [planNewSince]). Beim ersten Merken (kein [seen]) nicht: Ohne Vergleich
/// ist kein Plan „neu“ – nach der Einrichtung der App stünde der Hinweis
/// sonst bei jedem Kind.
PlanSeen? planSeenAfter(
  PlanSeen? seen,
  TimeTable tt,
  DateTime now, {
  required bool schoolDay,
}) {
  if (!schoolDay || now.weekday > DateTime.friday || planEmpty(tt)) {
    return seen;
  }
  final mark = planMark(tt);
  final next = PlanSeen(
    _day(now),
    mark,
    changed: seen == null || seen.mark == mark ? seen?.changed : _day(now),
  );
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

/// So viele Tage steht „Neuer Stundenplan“ auf der Karte „Heute“ – eine
/// Schulwoche und das Wochenende danach, dann kennt ihn jeder.
const planNewDays = 7;

/// So weit darf „gültig ab“ vor dem bemerkten Wechsel liegen, um noch als
/// Datum dieses Plans zu gelten ([planNewSince]).
const _validFromSlack = 14;

/// Tag, seit dem (oder ab dem) der neue Stundenplan gilt; null = kein
/// Hinweis.
///
/// Grundlage ist [PlanSeen.changed]: der Schultag, an dem App oder
/// Hintergrund den geänderten Plan zum ersten Mal gelesen haben. Nennt das
/// Portal ein „gültig ab“ ([TimeTable.validFrom]) in der Nähe dieses Tages
/// (höchstens [_validFromSlack] Tage davor, beliebig danach), gilt dieses
/// Datum – es kann in der Zukunft liegen („ab Mo 1.2.“). Der Hinweis
/// steht bis [planNewDays] Tage nach dem späteren der beiden Tage.
///
/// Ursache (Wunsch 23.12.26): Zum Halbjahr gibt es keine Datumsregel wie im
/// Sommer (viele Schulen führen den Plan weiter); ein Wechsel soll aber
/// auffallen.
/// Grenzen:
/// - Jede Änderung am Plan zählt, auch ein einzelner Raum oder eine neue
///   Lehrkraft – was sich geändert hat, nennt der Hinweis nicht.
/// - In Ferien und am Wochenende wird nicht gemerkt; ein dort eingestellter
///   Plan fällt am ersten Schultag danach auf.
/// - Liefert das Portal einmal einen unvollständigen Plan, sieht das wie
///   ein Wechsel aus (und der Rückweg wie ein zweiter). Ein leerer Plan
///   zählt nicht ([planEmpty]).
/// - Ändert eine App-Fassung, was [planMark] liest (TimeTable.toJson),
///   erscheint der Hinweis einmal bei allen – dagegen der Wächter
///   test/fork/plan_seen_test.dart („Prüfzahl bleibt“).
DateTime? planNewSince(TimeTable? tt, PlanSeen? seen, DateTime now) {
  final changed = seen?.changed;
  if (changed == null) return null;
  var since = changed;
  final from = tt?.validFrom;
  if (from != null &&
      !_day(from).isBefore(
        DateTime(changed.year, changed.month, changed.day - _validFromSlack),
      )) {
    since = _day(from);
  }
  final last = since.isAfter(changed) ? since : changed;
  final end = DateTime(last.year, last.month, last.day + planNewDays);
  return _day(now).isBefore(end) ? since : null;
}
