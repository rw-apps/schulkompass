import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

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

/// „1.234,50 €“ ohne Währungszeichen: „1.234,50“.
String formatCents(int cents) {
  final euros = (cents ~/ 100).toString();
  final grouped = StringBuffer();
  for (var i = 0; i < euros.length; i++) {
    if (i > 0 && (euros.length - i) % 3 == 0) grouped.write('.');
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

DateTime? _due(String flat) {
  final named = RegExp(
    r'bis(?: zum)? (\d{1,2})\. ?([A-Za-zÄäÖöÜü]+) (\d{4})',
  ).firstMatch(flat);
  if (named != null) {
    final m = _months[named[2]!.toLowerCase()];
    if (m != null) {
      return _date(int.parse(named[3]!), m, int.parse(named[1]!));
    }
  }
  final num = RegExp(
    r'bis(?: zum)? (\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})\b',
  ).firstMatch(flat);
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

/// Posten zwischen „… für Ihr Kind an:“ und „Summe“; Summe aus „Summe“,
/// sonst „in Höhe von“, sonst der einzige Posten.
({List<PaymentItem> items, int? total}) _amounts(String flat) {
  final start = RegExp(r'(?:Kind|Kinder) an:').firstMatch(flat);
  final sum = RegExp('Summe:? ?$_amount').firstMatch(flat);
  final items = <PaymentItem>[];
  if (start != null) {
    final end = sum?.start ?? flat.length;
    if (end > start.end) {
      final section = flat.substring(start.end, end);
      for (final m in RegExp('(.+?) ?$_amount').allMatches(section)) {
        final label = m[1]!.trim();
        if (label.isNotEmpty) items.add(PaymentItem(label, _cents(m[2]!)));
      }
    }
  }
  int? total;
  if (sum != null) {
    total = _cents(sum[1]!);
  } else if (RegExp('in Höhe von ?$_amount').firstMatch(flat) case final h?) {
    total = _cents(h[1]!);
  } else if (items.length == 1) {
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

/// IBAN hinter „IBAN:“. Im flachen Text folgt direkt „BIC: …“; die
/// Gruppen-Regel schluckte dabei Buchstaben von „BIC“ mit. Deshalb an der
/// nächsten Angabe abschneiden und die Länge des Landes nehmen. Belegt:
/// „…2051BI“ hat zufällig ebenfalls eine gültige Prüfziffer (Test
/// payment_test.dart), die Prüfziffer allein reicht also nicht.
String? _iban(String flat) {
  final m = RegExp(
    r'IBAN:? ?([A-Z]{2}\d{2}(?: ?[A-Z0-9]){11,34})',
  ).firstMatch(flat);
  if (m == null) return null;
  var raw = m[1]!;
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

String? _after(String flat, String label, String stop) {
  final m = RegExp('$label ?(.+?) ?(?=$stop|\$)').firstMatch(flat);
  final v = m?[1]?.trim();
  return v == null || v.isEmpty ? null : v;
}

/// Verwendungszweck: erste Zeile mit Text nach „Verwendungszweck …:“ –
/// zeilenweise, weil der Zweck selbst Leerzeichen und Kommas trägt; ohne
/// Zeilen der flache Text bis „Wenn Sie …“/„Mit freundlichen“. Höchstens
/// 140 Zeichen (SEPA).
String? _purpose(String body) {
  final lines = body.replaceAll(' ', ' ').split(RegExp(r'\r?\n'));
  for (var i = 0; i < lines.length; i++) {
    final at = lines[i].indexOf('Verwendungszweck');
    if (at < 0) continue;
    final colon = lines[i].indexOf(':', at);
    final same = colon < 0
        ? ''
        : _endText(_flat(lines[i].substring(colon + 1)));
    if (same.isNotEmpty) return _cap(same);
    for (var j = i + 1; j < lines.length; j++) {
      final v = _flat(lines[j]);
      if (v.isEmpty) continue;
      if (v.startsWith('Wenn Sie') || v.startsWith('Mit freundlichen')) {
        break;
      }
      return _cap(v);
    }
    break;
  }
  final m = RegExp(
    r'Verwendungszweck[^:]*: ?(.+?) ?(?=Wenn Sie|Mit freundlichen|$)',
  ).firstMatch(_flat(body));
  final v = m?[1]?.trim();
  return v == null || v.isEmpty ? null : _cap(v);
}

/// Schlussformeln abschneiden – steht alles in einer Zeile, folgen sie
/// direkt auf den Zweck.
String _endText(String s) {
  final m = RegExp(r' ?(?:Wenn Sie|Mit freundlichen)').firstMatch(s);
  return (m == null ? s : s.substring(0, m.start)).trim();
}

String _cap(String s) => s.length > 140 ? s.substring(0, 140) : s;

PaymentRequest? parsePaymentRequest(String subject, String body) {
  if (!_mentions(subject, body)) return null;
  final flat = _flat(body);
  final iban = _iban(flat);
  final purpose = _purpose(body);
  final a = _amounts(flat);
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

PaymentPreview? parsePaymentPreview(String subject, String preview) {
  if (!_mentions(subject, preview)) return null;
  final flat = _flat(preview);
  final a = _amounts(flat);
  if (a.total == null) return null;
  return PaymentPreview(a.items, a.total!, _due(flat));
}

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

  void mark(String address, String id, DateTime? day) {
    final m = _all();
    if (day == null) {
      if (m.remove(key(address, id)) == null) return;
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
