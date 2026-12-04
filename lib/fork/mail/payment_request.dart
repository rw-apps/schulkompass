import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

import '../l10n/l10n.dart';

/// Zahlungsaufforderung aus einer Mail der Elternadresse (Entwurf zahlung,
/// Abnahme 03.12.26): Schulen schicken sie über ihre Schulverwaltung mit
/// Posten, Summe, Frist, Kontoinhaber, IBAN, BIC, Bank und Verwendungszweck
/// im Text, den GiroCode als eingebettetes Bild.
///
/// Erkannt am Wort „Zahlungsaufforderung“ (Betreff oder Text) und an einer
/// gültigen IBAN (Prüfziffer), einem Betrag und einem Verwendungszweck –
/// ohne Schuladresse im Code. Grenze: Nur der deutsche Text der bekannten
/// Vorlage; eine andere Vorlage ergibt null, die Mail steht dann wie jede
/// andere da. Die App überweist nie selbst, sie zeigt und kopiert nur.
class PaymentRequest {
  const PaymentRequest({
    required this.items,
    required this.totalCents,
    required this.due,
    required this.holder,
    required this.iban,
    required this.bic,
    required this.bank,
    required this.purpose,
  });

  final List<PaymentItem> items;
  final int totalCents;
  final DateTime? due;
  final String? holder;

  /// Ohne Leerzeichen, Prüfziffer geprüft.
  final String iban;
  final String? bic;
  final String? bank;
  final String purpose;

  /// „DE02 1203 …“ in Vierergruppen zum Lesen.
  String get ibanGrouped => [
    for (var i = 0; i < iban.length; i += 4)
      iban.substring(i, i + 4 > iban.length ? iban.length : i + 4),
  ].join(' ');
}

class PaymentItem {
  const PaymentItem(this.label, this.cents);
  final String label;
  final int cents;
}

/// Was die Liste aus der Vorschau (bodyPreview, höchstens 255 Zeichen)
/// lesen kann: Posten, Summe, Frist. Grenze: Bei langen Namen oder vielen
/// Posten ist die Vorschau vorher zu Ende – dann fehlt die Frist oder die
/// Zeile bleibt eine normale Mail.
class PaymentPreview {
  const PaymentPreview(this.items, this.totalCents, this.due);
  final List<PaymentItem> items;
  final int totalCents;
  final DateTime? due;
}

/// „1.234,50 €“ ohne Währungszeichen: „1.234,50“; [group] false ohne
/// Tausenderpunkt („1234,50“) zum Kopieren – manche Banking-Felder lesen
/// den Punkt als Dezimaltrenner (Nachprüfung 04.12.26).
String formatCents(int cents, {bool group = true}) {
  final euros = (cents ~/ 100).toString();
  final grouped = StringBuffer();
  for (var i = 0; i < euros.length; i++) {
    if (group && i > 0 && (euros.length - i) % 3 == 0) grouped.write('.');
    grouped.write(euros[i]);
  }
  return '$grouped,${(cents % 100).toString().padLeft(2, '0')}';
}

const _amount = r'(\d{1,3}(?:\.\d{3})*,\d{2}|\d+,\d{2})\s*(?:€|EUR)';

int _cents(String s) => int.parse(s.replaceAll('.', '').replaceAll(',', ''));

/// Alle Leerräume (auch geschützte, Zeilenumbrüche, Tabulatoren) zu einem
/// Leerzeichen: Ob Microsoft die Tabelle der Posten in Zeilen, Tabulatoren
/// oder Leerzeichen umsetzt, ist so gleich (am echten Konto unbelegt).
String _flat(String s) =>
    s.replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

bool _mentions(String subject, String body) =>
    '$subject $body'.toLowerCase().contains('zahlungsaufforderung');

const _months = {
  'januar': 1,
  'februar': 2,
  'märz': 3,
  'maerz': 3,
  'april': 4,
  'mai': 5,
  'juni': 6,
  'juli': 7,
  'august': 8,
  'september': 9,
  'oktober': 10,
  'november': 11,
  'dezember': 12,
};

/// Frist nur im Überweisungssatz („… überweisen … bis zum … auf unser
/// Konto“), nicht im ganzen Text: Ein Posten „Skifahrt vom 10. bis 15.
/// März“ oder „Rückfragen bis 1. Februar“ ergäbe sonst eine falsche,
/// womöglich zu späte Frist (Nachprüfung 04.12.26). Der Satz endet an
/// „Konto“, sonst nach 160 Zeichen. Ohne diesen Satz keine Frist.
DateTime? _due(String flat) {
  final anchor = RegExp(r'überweisen|in Höhe von').firstMatch(flat);
  if (anchor == null) return null;
  var tail = flat.substring(anchor.start);
  final end = tail.indexOf('Konto');
  tail = tail.substring(
    0,
    end >= 0 ? end : (tail.length < 160 ? tail.length : 160),
  );
  final named = RegExp(
    r'\bbis(?: zum| spätestens| spätestens zum)? (\d{1,2})\. ?([A-Za-zÄäÖöÜü]+) (\d{4})',
  ).firstMatch(tail);
  if (named != null) {
    final m = _months[named[2]!.toLowerCase()];
    if (m != null) {
      return _date(int.parse(named[3]!), m, int.parse(named[1]!));
    }
  }
  // Jahr muss von einem Nicht-Ziffer-Zeichen gefolgt sein (nicht \b): Endet
  // die Vorschau (bodyPreview, 255 Zeichen) mitten in „15.01.2026“ als
  // „15.01.20“, galt sonst 2020 – die Zahlung fiel als „uralt“ aus Liste
  // und Heute (Gesamtprüfung 04.12.26).
  final num = RegExp(
    r'\bbis(?: zum| spätestens| spätestens zum)? (\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})(?=\D)',
  ).firstMatch(tail);
  if (num != null) {
    var y = int.parse(num[3]!);
    if (y < 100) y += 2000;
    return _date(y, int.parse(num[2]!), int.parse(num[1]!));
  }
  return null;
}

/// Nur echte Kalendertage (31.02. ergäbe sonst still den 3. März).
DateTime? _date(int y, int m, int d) {
  final r = DateTime(y, m, d);
  return r.year == y && r.month == m && r.day == d ? r : null;
}

/// Posten zwischen „… für Ihr Kind an:“ und „Summe“ (bzw. „Bitte
/// überweisen“); Summe aus „Summe“, sonst „Betrag in Höhe von“.
///
/// Abgleich statt erstem Treffer (Nachprüfung 04.12.26: Summe 250 bei
/// Posten 280 ergab 250 zum Kopieren): Widersprechen sich Summe, „in Höhe
/// von“ und Summe der Posten, gilt die Mail nicht als Zahlung – lieber
/// keine Karte als ein falscher Betrag. Ein negativer Posten (Gutschrift)
/// ebenso. Nur mit [single] zählt ein einzelner Posten ohne Summe (nicht
/// in der Vorschau: Dort kann nach dem ersten Posten abgeschnitten sein).
({List<PaymentItem> items, int? total}) _amounts(
  String flat, {
  required bool single,
}) {
  const none = (items: <PaymentItem>[], total: null);
  final start = RegExp(r'(?:Kind|Kinder) an:').firstMatch(flat);
  final sum = RegExp('Summe:? ?$_amount').firstMatch(flat);
  final hoehe = RegExp('Betrag in Höhe von ?$_amount').firstMatch(flat);
  final items = <PaymentItem>[];
  var closed = false;
  if (start != null) {
    final ends = [
      ?sum?.start,
      ?RegExp(r'Bitte überweisen|Betrag in Höhe von').firstMatch(flat)?.start,
    ].where((e) => e > start.end).toList()..sort();
    closed = ends.isNotEmpty;
    final section = flat.substring(
      start.end,
      closed ? ends.first : flat.length,
    );
    if (RegExp('[-−] ?$_amount').hasMatch(section)) return none;
    for (final m in RegExp('(.+?) ?$_amount').allMatches(section)) {
      final label = m[1]!.trim();
      if (label.isNotEmpty) items.add(PaymentItem(label, _cents(m[2]!)));
    }
  }
  final s = sum == null ? null : _cents(sum[1]!);
  final h = hoehe == null ? null : _cents(hoehe[1]!);
  if (s != null && h != null && s != h) return none;
  var total = s ?? h;
  final itemSum = items.fold(0, (a, i) => a + i.cents);
  if (total != null && items.isNotEmpty && closed && itemSum != total) {
    return none;
  }
  if (total == null && single && closed && items.length == 1) {
    total = items.single.cents;
  }
  return (items: items, total: total);
}

/// IBAN-Prüfziffer nach ISO 13616 (mod 97).
bool validIban(String iban) {
  if (!RegExp(r'^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$').hasMatch(iban)) return false;
  final moved = iban.substring(4) + iban.substring(0, 4);
  var rest = 0;
  for (final c in moved.codeUnits) {
    final v = c >= 65 ? '${c - 55}' : String.fromCharCode(c);
    for (final d in v.codeUnits) {
      rest = (rest * 10 + d - 48) % 97;
    }
  }
  return rest == 1;
}

/// Länge der IBAN je Land (ISO 13616) für die Nachbarländer; sonst gilt
/// der längste Anfang mit gültiger Prüfziffer.
const _ibanLength = {
  'DE': 22,
  'AT': 20,
  'CH': 21,
  'LI': 21,
  'LU': 20,
  'NL': 18,
  'BE': 16,
  'FR': 27,
  'IT': 27,
  'ES': 24,
  'DK': 18,
  'PL': 28,
  'CZ': 24,
};

/// Eine IBAN hinter „IBAN:“. Im flachen Text folgt direkt „BIC: …“; die
/// Gruppen-Regel schluckte dabei Buchstaben von „BIC“ mit. Deshalb an der
/// nächsten Angabe abschneiden und die Länge des Landes nehmen. Belegt:
/// „…2051BI“ hat zufällig ebenfalls eine gültige Prüfziffer (Test
/// payment_test.dart), die Prüfziffer allein reicht also nicht.
String? _ibanAt(String raw) {
  final stop = RegExp(r' ?(?:BIC|Bank|Kontoinhaber|SWIFT)').firstMatch(raw);
  if (stop != null) raw = raw.substring(0, stop.start);
  final compact = raw.replaceAll(' ', '');
  if (compact.length < 15) return null;
  final want = _ibanLength[compact.substring(0, 2)];
  if (want != null) {
    if (compact.length < want) return null;
    final c = compact.substring(0, want);
    return validIban(c) ? c : null;
  }
  for (var n = compact.length > 34 ? 34 : compact.length; n >= 15; n--) {
    final c = compact.substring(0, n);
    if (validIban(c)) return c;
  }
  return null;
}

/// Genau eine Fundstelle hinter „IBAN“ und diese gültig, sonst null:
/// Stehen zwei Konten da (z. B. Förderverein und Schule), wüsste die App
/// nicht, welches gemeint ist – auch wenn eins davon einen Tippfehler hat
/// und nur das andere gültig wäre (Nachprüfung 04.12.26).
String? _iban(String flat) {
  final raw = <String>{
    for (final m in RegExp(
      r'IBAN:? ?([A-Z]{2}\d{2}(?: ?[A-Z0-9]){11,34})',
    ).allMatches(flat))
      m[1]!,
  };
  final found = {for (final r in raw) _ibanAt(r) ?? r};
  if (found.length != 1) return null;
  return _ibanAt(raw.first);
}

String? _after(String flat, String label, String stop) {
  final m = RegExp('$label ?(.+?) ?(?=$stop|\$)').firstMatch(flat);
  final v = m?[1]?.trim();
  return v == null || v.isEmpty ? null : v;
}

const _closing =
    r'Wenn Sie|Mit freundlichen|Vielen Dank|Bei Fragen|Bitte|Hinweis|'
    r'Herzliche|Viele Grüße|Liebe Grüße|Grüße|Gruß';

/// Verwendungszweck: Text nach „Verwendungszweck …:“ in derselben Zeile,
/// sonst die nächste Zeile mit Text; besteht sie nur aus Ziffern, gehört
/// die folgende Zeile (Name, Klasse) dazu – falls Microsoft beides trennt.
///
/// Lieber null als falsch (Nachprüfung 04.12.26): kein Zweck, eine
/// Schlussformel als Zweck, mehr als 140 Zeichen (SEPA) oder ein ganzer
/// Satz (Satzzeichen mitten im Text) ergeben null statt eines gekürzten
/// oder zu langen Werts. Grenze: Verlangt mindestens vier Ziffern (Vorlage:
/// Ziffernblock, dann Name); ein Zweck ohne Ziffern gilt nicht.
String? _purpose(String body) {
  final lines = body.replaceAll(' ', ' ').split(RegExp(r'\r?\n'));
  final closing = RegExp('^(?:$_closing)');
  for (var i = 0; i < lines.length; i++) {
    final at = lines[i].indexOf('Verwendungszweck');
    if (at < 0) continue;
    final colon = lines[i].indexOf(':', at);
    var v = colon < 0 ? '' : _endText(_flat(lines[i].substring(colon + 1)));
    if (v.isEmpty) {
      final next = [
        for (var j = i + 1; j < lines.length; j++)
          if (_flat(lines[j]) case final l when l.isNotEmpty) l,
      ];
      if (next.isEmpty || closing.hasMatch(next.first)) return null;
      v = next.first;
      // Nur Ziffern: Die nächste Zeile gehört nur dazu, wenn sie wie
      // „Name, Vorname Klasse“ aussieht (Komma, kein Satz); sonst null
      // statt eines Zwecks mit angehängtem Hinweissatz.
      if (RegExp(r'^[\d ]+$').hasMatch(v)) {
        if (next.length < 2) return null;
        final name = next[1];
        if (closing.hasMatch(name) ||
            !name.contains(',') ||
            RegExp(r'[.!?:]$|\bSie\b').hasMatch(name)) {
          return null;
        }
        v = '$v $name';
      }
    }
    if (closing.hasMatch(v) || v.length > 140) return null;
    if (RegExp(r'[!?]|\.\s+[A-ZÄÖÜ]').hasMatch(v)) return null;
    if (RegExp(r'\d').allMatches(v).length < 4) return null;
    return v;
  }
  return null;
}

/// Schlussformeln abschneiden – steht alles in einer Zeile, folgen sie
/// direkt auf den Zweck.
String _endText(String s) {
  final m = RegExp(' ?(?:$_closing)').firstMatch(s);
  return (m == null ? s : s.substring(0, m.start)).trim();
}

PaymentRequest? parsePaymentRequest(String subject, String body) {
  if (!_mentions(subject, body)) return null;
  final flat = _flat(body);
  final iban = _iban(flat);
  final purpose = _purpose(body);
  final a = _amounts(flat, single: true);
  if (iban == null || purpose == null || a.total == null) return null;
  final bic = RegExp(
    r'BIC:? ?([A-Z]{6}[A-Z0-9]{2}(?:[A-Z0-9]{3})?)\b',
  ).firstMatch(flat)?[1];
  return PaymentRequest(
    items: a.items,
    totalCents: a.total!,
    due: _due(flat),
    holder: _after(flat, 'Kontoinhaber:', r'IBAN|BIC|Bank:'),
    iban: iban,
    bic: bic,
    // Mit Doppelpunkt: „Banking-App“ im Text davor ist sonst auch „Bank“.
    bank: _after(flat, r'\bBank:', r'Bitte|Verwendungszweck'),
    purpose: purpose,
  );
}

/// Liste (bodyPreview) und Rückfall der geöffneten Mail, wenn die
/// Kontoangaben nicht sicher lesbar sind: nur Posten, Summe, Frist –
/// Summe aus „Summe“ oder „in Höhe von“, nie aus einem einzelnen Posten.
PaymentPreview? parsePaymentPreview(String subject, String preview) {
  if (!_mentions(subject, preview)) return null;
  final flat = _flat(preview);
  final a = _amounts(flat, single: false);
  if (a.total == null) return null;
  return PaymentPreview(a.items, a.total!, _due(flat));
}

/// Überschrift einer Zahlung: der einzige Posten, sonst „erster + n
/// weitere“, ohne erkannte Posten „Zahlungsaufforderung“.
String paymentTitle(ForkL10n t, List<PaymentItem> items) => switch (items) {
  [] => t.payTitleFallback,
  [final one] => one.label,
  [final first, ...] => t.payTitleMore(first.label, items.length - 1),
};

// ---- „Als bezahlt markiert“ ---------------------------------------------

const paymentMarksKey = 'fork-mail/paid';

/// Ändert sich bei jedem Markieren; die Liste baut damit neu auf.
final paymentRevision = ValueNotifier<int>(0);

/// Als bezahlt markierte Zahlungsaufforderungen: Adresse|Mail-Kennung →
/// Tag. Nur auf dem Gerät; ob wirklich überwiesen wurde, weiß die App
/// nicht. Ursache für die Kennung statt des Verwendungszwecks: Zwei
/// Aufforderungen können denselben Zweck tragen (Nachforderung).
class PaymentMarks {
  const PaymentMarks(this.settings);
  final TypedSettings settings;

  static String key(String address, String id) => '$address|$id';

  Map<String, String> _all() {
    try {
      final raw = settings.getString(paymentMarksKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is! Map) return {};
      return {
        for (final e in v.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  void _save(Map<String, String> m) {
    settings.setString(paymentMarksKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }

  DateTime? paidOn(String address, String id) =>
      DateTime.tryParse(_all()[key(address, id)] ?? '');

  /// Alle Marken auf einmal (Schlüssel [key]) – für viele Abfragen je Bild
  /// (PaymentSimilarity, payments_route.dart).
  Map<String, DateTime> all() => {
    for (final e in _all().entries)
      if (DateTime.tryParse(e.value) case final d?) e.key: d,
  };

  void mark(String address, String id, DateTime? day) {
    final m = _all();
    if (day == null) {
      if (m.remove(key(address, id)) == null) return;
      // Ohne Marke braucht es den ausgeblendeten Eintrag nicht mehr
      // (PaymentRegister.remove).
      PaymentRegister(settings).dropRemoved(address, id);
    } else {
      m[key(address, id)] =
          '${day.year.toString().padLeft(4, '0')}-'
          '${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
    }
    _save(m);
  }

  /// Adresse getrennt (MailStore.unlink): ihre Marken mit entfernen.
  void dropAddress(String address) {
    final m = _all();
    final before = m.length;
    m.removeWhere((k, _) => k.startsWith('$address|'));
    if (m.length != before) _save(m);
  }
}

// ---- Liste der erkannten Zahlungen ---------------------------------------

const paymentRegisterKey = 'fork-mail/payments';

/// Wie lange erkannte Zahlungen aufbewahrt werden (Archiv der Übersicht).
const paymentKeepDays = 400;

/// Eine erkannte Zahlungsaufforderung, wie sie die Übersicht „Zahlungen“
/// und die Zeile auf „Heute“ brauchen.
class RegisteredPayment {
  const RegisteredPayment({
    required this.address,
    required this.id,
    required this.firstLabel,
    required this.count,
    required this.cents,
    required this.due,
    required this.received,
  });
  final String address;
  final String id;

  /// Erster Posten ('' = keiner erkannt) und Anzahl der Posten – der Titel
  /// entsteht in der Sprache der Oberfläche (payment_card.dart).
  final String firstLabel;
  final int count;
  final int cents;
  final DateTime? due;
  final DateTime? received;

  List<PaymentItem> get items => [
    if (firstLabel.isNotEmpty) PaymentItem(firstLabel, 0),
    for (var i = 1; i < count; i++) const PaymentItem('', 0),
  ];
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Erkannte Zahlungsaufforderungen je Adresse|Mail-Kennung (Wunsch
/// 04.12.26: Übersicht „Zahlungen“, Zeile auf „Heute“). Gefüllt aus der
/// Liste in „Nachrichten“, der geöffneten Mail und der Suche im Hintergrund.
/// Nur auf dem Gerät: erster Posten, Anzahl, Betrag, Frist, Eingang – kein
/// Konto, kein Verwendungszweck.
class PaymentRegister {
  const PaymentRegister(this.settings);
  final TypedSettings settings;

  Map<String, Map<String, dynamic>> _all() {
    try {
      final raw = settings.getString(paymentRegisterKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is! Map) return {};
      return {
        for (final e in v.entries)
          if (e.key is String && e.value is Map)
            e.key as String: Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  /// Robust gelesen: Felder mit falschem Typ lassen nur diesen Eintrag
  /// aus, statt „Heute“ oder die Liste zu stören (Nachprüfung 04.12.26).
  /// Älter als [paymentKeepDays] (Frist, sonst Eingang) wird nicht mehr
  /// geliefert, auch wenn put() lange nicht lief (ruhiges Postfach) – die
  /// Frist aus PRIVACY.md gilt so immer (Datenschutzprüfung 04.12.26);
  /// gelöscht wird beim nächsten Schreiben.
  ///
  /// [withRemoved]: auch ausgeblendete Einträge (Mail weg, aber als bezahlt
  /// markiert; [remove]) – nur für den Erinnerungs-Hinweis.
  List<RegisteredPayment> entries({DateTime? now, bool withRemoved = false}) =>
      [
        for (final e in _all().entries)
          if (withRemoved || e.value['x'] != true)
            if (!_tooOld(e.value, now ?? DateTime.now()))
              if (e.key.indexOf('|') case final i when i > 0)
                if (e.value['c'] case final int cents)
                  RegisteredPayment(
                    address: e.key.substring(0, i),
                    id: e.key.substring(i + 1),
                    firstLabel: switch (e.value['l']) {
                      final String l => l,
                      _ => '',
                    },
                    count: switch (e.value['n']) {
                      final int n => n,
                      _ => 0,
                    },
                    cents: cents,
                    due: _parseDay(e.value['d']),
                    received: _parseDay(e.value['r']),
                  ),
      ];

  static DateTime? _parseDay(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  static bool _tooOld(Map<String, dynamic> e, DateTime now) =>
      _parseDay(
        e['d'] ?? e['r'],
      )?.isBefore(DateTime(now.year, now.month, now.day - paymentKeepDays)) ??
      false;

  /// Neu oder geändert eintragen. Nur für verbundene Adressen ([linked],
  /// MailStore.isLinked): Ein Lauf, der während des Trennens noch eine
  /// Seite liefert, schriebe sonst Posten und Betrag der getrennten Adresse
  /// zurück (Nachprüfung 04.12.26).
  ///
  /// [full] = aus dem Volltext der geöffneten Mail: Dann überschreibt die
  /// Vorschau (Liste, Hintergrund) Posten und Anzahl nicht mehr, und eine
  /// bekannte Frist bleibt auch bei abgeschnittener Vorschau. Älter als
  /// [paymentKeepDays] (Frist, sonst Eingang): gar nicht erst eintragen –
  /// sonst schrieb jede Seite mit einer uralten Zahlungsmail neu.
  /// Meldet nur bei echter Änderung (paymentRevision).
  void put(
    String address,
    String id, {
    required bool linked,
    required List<PaymentItem> items,
    required int cents,
    required DateTime? due,
    required DateTime? received,
    bool full = false,
    DateTime? now,
  }) {
    if (!linked) return;
    final n = now ?? DateTime.now();
    final limit = DateTime(n.year, n.month, n.day - paymentKeepDays);
    bool stale(Map<String, dynamic> e) =>
        _parseDay(e['d'] ?? e['r'])?.isBefore(limit) ?? false;
    final m = _all();
    final key = PaymentMarks.key(address, id);
    final old = m[key];
    final oldFull = old?['f'] == true;
    final v = <String, dynamic>{
      'l': items.isEmpty ? '' : items.first.label,
      'n': items.length,
      'c': cents,
      'd': ?(due == null ? null : _day(due)),
      'r': ?(received == null ? null : _day(received.toLocal())),
      'f': ?(full || oldFull ? true : null),
    };
    if (old != null && !full && oldFull) {
      v['l'] = old['l'];
      v['n'] = old['n'];
      v['c'] = old['c'];
      if (old['d'] != null) v['d'] = old['d'];
    }
    if (old != null && v['d'] == null && old['d'] != null) v['d'] = old['d'];
    final before = m.length;
    m.removeWhere((k, e) => k != key && stale(e));
    if (stale(v)) {
      m.remove(key);
    } else {
      if (jsonEncode(old) == jsonEncode(v) && m.length == before) return;
      m[key] = v;
    }
    if (m.length == before && old == null && stale(v)) return;
    settings.setString(paymentRegisterKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }

  /// Mail nicht mehr da (gelöscht, im Papierkorb): aus der Liste nehmen.
  /// War sie als bezahlt markiert, bleibt der Eintrag ausgeblendet stehen
  /// ('x', nicht in [entries]): Sonst fehlte der Erinnerungs-Hinweis
  /// (similarPaidOn) genau im häufigen Fall „überwiesen, markiert, Mail
  /// gelöscht, Erinnerung kommt“ (Nachprüfung 04.12.26). Er fällt mit der
  /// 400-Tage-Frist, beim Zurücknehmen der Marke ([dropRemoved]) oder beim
  /// Trennen weg; kommt die Mail zurück, macht [put] ihn wieder sichtbar.
  void remove(String address, String id) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    final e = m[k];
    if (e == null || e['x'] == true) return;
    if (PaymentMarks(settings).paidOn(address, id) != null) {
      m[k] = {...e, 'x': true};
    } else {
      m.remove(k);
    }
    settings.setString(paymentRegisterKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }

  /// Ausgeblendeten Eintrag ganz löschen (Marke zurückgenommen).
  void dropRemoved(String address, String id) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    if (m[k]?['x'] != true) return;
    m.remove(k);
    settings.setString(paymentRegisterKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }

  void dropAddress(String address) {
    final m = _all();
    final before = m.length;
    m.removeWhere((k, _) => k.startsWith('$address|'));
    if (m.length == before) return;
    settings.setString(paymentRegisterKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }
}
