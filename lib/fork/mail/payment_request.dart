import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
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

// ---- Absenderprüfung ------------------------------------------------------

/// Domains, von denen Zahlungsaufforderungen und Eingangsbestätigungen
/// kommen dürfen (Entscheidung 09.12.26): der Versand des Schulmanagers.
/// Genaue Liste, kein Muster – eine ähnlich klingende Domain kann jeder
/// anmelden. Ursache (Sicherheitsprüfung 09.12.26): Vorher wurde jede Mail
/// im Stil der Vorlage zur Zahlungskarte mit Kopierknöpfen und GiroCode;
/// eine fremde Mail mit eigener IBAN hätte Eltern zur Überweisung an
/// Fremde verleiten können. Grenze: Wechselt der Schulmanager die Domain,
/// erscheint jede Zahlungsmail mit Warnung, bis sie hier steht.
const paymentSenderDomains = {'schulmanager-mail1.de'};

/// Domain der Absenderadresse, kleingeschrieben; null ohne @.
String? senderDomain(String? address) {
  final a = address?.trim().toLowerCase() ?? '';
  final at = a.lastIndexOf('@');
  if (at < 0 || at == a.length - 1) return null;
  return a.substring(at + 1);
}

/// Absenderadresse aus einer zugelassenen Domain ([paymentSenderDomains]) –
/// die erste, billige Prüfung (ohne Abfrage). Die Adresse allein lässt sich
/// fälschen; echt ist sie erst mit [paymentSenderAuthentic].
bool paymentSenderAllowed(String? address) =>
    paymentSenderDomains.contains(senderDomain(address));

/// Die Mail kam nachweislich von der zugelassenen Domain ihres Absenders:
/// Microsoft hat beim Empfang DMARC bestanden vermerkt
/// (Kopfzeile Authentication-Results, „dmarc=pass … header.from=Domain“).
/// Nur die OBERSTE Kopfzeile zählt: Sie setzt der empfangende Server
/// (Exchange Online) als letzter; tiefere kann der Absender selbst
/// mitschicken. [headers]: Graph internetMessageHeaders (Name, Wert) in
/// der Reihenfolge der Mail. Grenzen: Läuft die Post der Schule über einen
/// vorgeschalteten Filter, der eine eigene Kopfzeile oben setzt, zählt
/// dessen Urteil. Dass Graph die Kopfzeilen in der Reihenfolge der Mail
/// liefert, sichert Microsoft nicht schriftlich zu (beobachtet, nicht
/// belegt). DMARC besteht auch über SPF allein: Die Domain erlaubt den
/// Versand über einen gemeinsam genutzten Hoster (SPF-Eintrag, Stand
/// 09.12.26); erlaubt der Hoster einem anderen Kunden diese Absenderdomain,
/// käme dessen Mail durch – deshalb zusätzlich dkim=pass mit header.d =
/// Domain (an einer echten Mail bestätigt, 09.12.26).
bool paymentSenderAuthentic(
  String? address,
  List<({String name, String value})> headers,
) {
  final domain = senderDomain(address);
  if (domain == null || !paymentSenderDomains.contains(domain)) return false;
  final top = headers
      .where((h) => h.name.toLowerCase() == 'authentication-results')
      .firstOrNull;
  if (top == null) return false;
  // Kommentare in Klammern entfernen, an „;“ teilen: Nur Angaben, die
  // selbst mit „dmarc=pass“ bzw. „dkim=pass“ beginnen, zählen, und die
  // Domain muss als ganzes Wort folgen (Nachprüfung 9556: sonst passte
  // Text aus einem Kommentar oder „…de_x“). Mehrere DKIM-Unterschriften:
  // eine passende genügt.
  final clauses = top.value
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .split(';')
      .map((c) => c.trim());
  bool has(String method, String key) => clauses.any(
    (c) =>
        RegExp('^$method=pass\\b').hasMatch(c) &&
        RegExp('(?:^|\\s)$key=${RegExp.escape(domain)}(?=\\s|\$)').hasMatch(c),
  );
  // Dazu die Unterschrift genau dieser Domain (DKIM). Ursache: DMARC
  // besteht auch über SPF allein, und die Domain versendet über einen
  // gemeinsam genutzten Hoster (Nachprüfung 9556). Beleg: Die echten
  // Zahlungsmails tragen „dkim=pass … header.d=Domain“ (Kopfzeilen einer
  // echten Mail, 09.12.26, nicht im Repo). Grenze: Bricht eine
  // Weiterleitung die Unterschrift, erscheint die Warnung.
  return has('dmarc', 'header\\.from') && has('dkim', 'header\\.d');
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
    for (final e in _all().entries) e.key: ?DateTime.tryParse(e.value),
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

// ---- Altfälle beim ersten Verbinden ---------------------------------------

const paymentSinceKey = 'fork-mail/payment-since';

/// Wie lange eine Frist (ohne Frist: der Eingang) vor dem Verbinden
/// zurückliegen darf und trotzdem noch als möglicherweise offen gilt
/// (Abnahme 09.12.26: 4 Wochen – in dieser Zeit erinnern Schulen meist).
const paymentLegacyDays = 28;

/// Seit wann eine Adresse verbunden ist – je Adresse ein Tag. Grundlage für
/// Altfälle ([paymentIsLegacy]). Ursache (Abnahme 09.12.26): Beim ersten
/// Verbinden holt die Suche bis zu 25 frühere Aufforderungen
/// (MailGraph.paymentCandidates); längst bezahlte ohne erkannte
/// Bestätigung (etwa aus der Zeit vor dem Schulmanager) stünden sonst auf
/// „Heute“ mit „Frist war …“, bis man jede einzeln markiert.
///
/// Gesetzt beim Verbinden einer neuen Adresse (MailStore.link), entfernt
/// beim Trennen. Für Adressen, die schon vor 9548 verbunden waren, setzt
/// der erste Abruf ([ensure]) den Tag: Für sie gilt der erste Start mit der
/// neuen Version als Verbinden. Grenze: Wer dort schon länger als 4 Wochen
/// eine Zahlung schuldig ist, findet sie im Archiv statt auf „Heute“, bis
/// die Schule erinnert.
class PaymentSince {
  const PaymentSince(this.settings);
  final TypedSettings settings;

  Map<String, String> _all() {
    try {
      final raw = settings.getString(paymentSinceKey);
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

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  DateTime? of(String address) => DateTime.tryParse(_all()[address] ?? '');

  /// Tag des Verbindens neu setzen (neue Adresse).
  void set(String address, DateTime now) {
    final m = _all()..[address] = _day(now);
    settings.setString(paymentSinceKey, jsonEncode(m));
  }

  /// Tage aller [addresses]; fehlende werden auf [now] gesetzt (Umstieg).
  Map<String, DateTime> ensure(Iterable<String> addresses, DateTime now) {
    final m = _all();
    var changed = false;
    for (final a in addresses) {
      if (DateTime.tryParse(m[a] ?? '') == null) {
        m[a] = _day(now);
        changed = true;
      }
    }
    if (changed) settings.setString(paymentSinceKey, jsonEncode(m));
    return {for (final e in m.entries) e.key: ?DateTime.tryParse(e.value)};
  }

  /// Tag von [from] an [to] weitergeben, wo er früher liegt (Trennen einer
  /// Adresse, MailStore.unlink). Ursache (Nachprüfung 09.12.26, Sonde S5):
  /// Je Kind gilt der früheste Tag (paymentSinceByAddress); trennte man die
  /// zuerst verbundene Adresse, rückte der Tag vor, und eine offene Zahlung
  /// an der zweiten Adresse wurde zum Altfall und fiel von „Heute“.
  void inherit(String from, Iterable<String> to) {
    final m = _all();
    final d = DateTime.tryParse(m[from] ?? '');
    if (d == null) return;
    var changed = false;
    for (final a in to) {
      final own = DateTime.tryParse(m[a] ?? '');
      if (own == null || d.isBefore(own)) {
        m[a] = _day(d);
        changed = true;
      }
    }
    if (changed) settings.setString(paymentSinceKey, jsonEncode(m));
  }

  void dropAddress(String address) {
    final m = _all();
    if (m.remove(address) == null) return;
    settings.setString(paymentSinceKey, m.isEmpty ? null : jsonEncode(m));
  }
}

/// Tag des Verbindens je Elternadresse für Altfälle – je Kind (gleiche
/// Konten, [ownerKeys]) der früheste Tag unter seinen Adressen. Fehlende
/// Tage setzt [PaymentSince.ensure]. Gemeinsam für die Oberfläche
/// (payments_route.dart paymentSinceByAddress) und die Benachrichtigung
/// (mail_notify.dart), damit beide dieselben Altfälle sehen (Nachprüfung
/// 9555: die Fristzeile der Meldung kannte die Altfall-Regel nicht).
///
/// [write] false (Benachrichtigung, mail_notify.dart): nur lesen, fehlende
/// Tage nicht setzen (Nachprüfung 9555). Eine Adresse ohne Tag hat dort
/// dann keine Altfälle, bis die Oberfläche oder die Suche (syncPayments)
/// ihn setzt. Grenze: syncPayments setzt ihn auch im Hintergrund-Isolate
/// (PaymentSince.ensure); schreiben App und Hintergrund gleichzeitig,
/// kann ein frisch gesetzter Tag verloren gehen und wird beim nächsten
/// Lauf mit dem dann aktuellen Tag neu gesetzt; Mails bis dahin gelten
/// dann als „vor dem Verbinden“, es können also einzelne Zahlungen mehr als
/// Altfall ins Archiv rutschen. Sehr selten (beide müssten im selben
/// Augenblick den ersten Tag einer Adresse setzen).
Map<String, DateTime> paymentSinceFor(
  TypedSettings settings,
  List<String> parents,
  Map<String, String> ownerKeys,
  DateTime now, {
  bool write = true,
}) {
  final days = write
      ? PaymentSince(settings).ensure(parents, now)
      : {for (final a in parents) a: ?PaymentSince(settings).of(a)};
  final earliest = <String, DateTime>{};
  for (final a in parents) {
    final d = days[a];
    if (d == null) continue;
    final k = ownerKeys[a] ?? a;
    if (earliest[k] == null || d.isBefore(earliest[k]!)) earliest[k] = d;
  }
  return {for (final a in parents) a: ?earliest[ownerKeys[a] ?? a]};
}

/// Altfälle je nicht eindeutiger Gruppe (PaymentGroupState.key): Zahlungen
/// ([PaymentMatch.paymentOf]), deren Mails alle Altfälle sind ([legacy]),
/// gleich ob markiert oder über eine Kopie bestätigt. Sie gelten als
/// erledigt (Abnahme 09.12.26): Eine Bestätigung der Gruppe fällt auf die
/// übrigen Zahlungen. Eine Quelle für „Heute“ ([possiblyOpenPayments]) und
/// die Übersicht (payments_route.dart livePaymentEntries verkleinert die
/// Gruppe um sie). Ursache (Nachprüfung 9555):
/// Vorher zählte „Heute“ Zahlungen und die Übersicht Zeilen nach dem
/// Zusammenlegen gleicher Kopien – bei Geschwistern an einer Adresse oder
/// erneut geschickter Forderung zählten beide verschieden; und ein
/// markierter Altfall fiel aus dem Abzug, die neue Zahlung erschien wieder.
Map<String, int> paymentGroupLegacy(
  Iterable<RegisteredPayment> entries,
  PaymentMatch match,
  bool Function(RegisteredPayment) legacy,
) {
  final byPayment = <String, List<RegisteredPayment>>{};
  for (final r in entries) {
    final k = PaymentMarks.key(r.address, r.id);
    byPayment.putIfAbsent(match.paymentOf[k] ?? k, () => []).add(r);
  }
  final out = <String, int>{};
  for (final members in byPayment.values) {
    if (!members.every(legacy)) continue;
    final g = members
        .map((m) => match.groups[PaymentMarks.key(m.address, m.id)])
        .whereType<PaymentGroupState>()
        .firstOrNull;
    if (g != null) out[g.key] = (out[g.key] ?? 0) + 1;
  }
  return out;
}

/// Gruppe ohne ihre Altfälle ([legacyIn], paymentGroupLegacy): kleiner;
/// bleibt höchstens eine Zahlung, ist es keine Gruppe mehr (null). Für die
/// Übersicht (livePaymentEntries) und die Mailansicht (paymentConfirmation)
/// gleich (Nachprüfung 9555: die Mailansicht bot sonst „Als bezahlt
/// markieren“ mit Gruppentext an, wo die Übersicht „bestätigt“ zeigte).
PaymentGroupState? trimmedPaymentGroup(
  PaymentGroupState? g,
  Map<String, int> legacyIn,
) {
  if (g == null) return null;
  final size = g.size - (legacyIn[g.key] ?? 0);
  if (size <= 1) return null;
  return PaymentGroupState(
    g.key,
    size,
    g.confirmed.clamp(0, size).toInt(),
    g.last,
  );
}

/// Bleibt nach Abzug der Altfälle genau eine Zahlung und hat die Gruppe
/// eine Bestätigung, gilt diese Zahlung als bestätigt (Tag der letzten
/// Bestätigung). Nur für Mails, die selbst kein Altfall sind.
DateTime? paymentDoneByGroup(PaymentGroupState? g, Map<String, int> legacyIn) {
  if (g == null) return null;
  final size = g.size - (legacyIn[g.key] ?? 0);
  return size == 1 && g.confirmed >= 1 ? g.last : null;
}

/// Altfall (Abnahme 09.12.26): Die Mail lag schon beim Verbinden ([since])
/// im Postfach (Eingang am Tag des Verbindens oder früher; ohne Eingang
/// ebenso) und ihre Frist liegt mehr als [paymentLegacyDays] Tage davor –
/// ohne Frist ihr Eingang. Mit [confirmedOn] bis zum Tag des Verbindens
/// auch jede schon bestätigte Mail von vorher (Wunsch 09.12.26: bestätigte
/// gleich ins Archiv).
///
/// Ein Altfall steht weder auf „Heute“ noch unter „Ohne Bestätigung“,
/// sondern im Archiv mit „vor dem Verbinden“. Die Zahlung selbst bleibt
/// erreichbar: Kommt nach dem Verbinden eine Erinnerung oder dieselbe
/// Forderung erneut, ist diese Mail kein Altfall und steht wieder da.
/// Grenze: Der Eingang ist nur als Tag gespeichert; eine Mail, die am Tag
/// des Verbindens nach dem Verbinden kam, gilt als „vorher“. Eine
/// Erinnerung mit neuer Frist ist trotzdem kein Altfall; schickt die
/// Schule genau an diesem Tag eine Forderung mit der alten, über 4 Wochen
/// zurückliegenden Frist erneut, bleibt sie im Archiv.
bool paymentIsLegacy(
  DateTime? due,
  DateTime? received,
  DateTime? since, {
  DateTime? confirmedOn,
}) {
  if (since == null) return false;
  final start = DateTime(since.year, since.month, since.day);
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  if (received != null && day(received).isAfter(start)) return false;
  // Nur eine Bestätigung bis zum Tag des Verbindens: Eine spätere gehört zu
  // einer Zahlung, die zu Recht auf „Heute“ stand – sie kommt unter
  // „Bestätigt oder markiert“, nicht gleich ins Archiv (Nachprüfung
  // 09.12.26).
  if (confirmedOn != null && !day(confirmedOn).isAfter(start)) return true;
  final limit = DateTime(
    since.year,
    since.month,
    since.day - paymentLegacyDays,
  );
  final ref = due ?? received;
  return ref != null && ref.isBefore(limit);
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
    this.reminder = false,
    this.copyOf,
  });
  final String address;
  final String id;

  /// Kürzel der Internet-Kennung der Mail (Message-ID,
  /// PaymentReceipts.digest); null = unbekannt (Eintrag von vor 9550). Zwei
  /// Einträge an derselben Adresse mit demselben Kürzel sind dieselbe Mail
  /// in zwei Ordnern ([matchPaymentReceipts]).
  final String? copyOf;

  /// Betreff nannte eine Erinnerung ([isPaymentReminder]).
  final bool reminder;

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
  ///
  /// Nur Mails mit geprüftem Absender ('s' true, [setTrusted],
  /// paymentSenderAuthentic) – ungeprüfte und abgelehnte zählen nirgends
  /// (Heute, Übersicht, Zuordnung, Meldung). [unverified]: auch ungeprüfte
  /// (für die Prüfung selbst, [unverifiedIds]).
  List<RegisteredPayment> entries({
    DateTime? now,
    bool withRemoved = false,
    bool unverified = false,
  }) => _borrowDue([
    for (final e in _all().entries)
      if (withRemoved || e.value['x'] != true)
        if (_counts(e.value['s']) || (unverified && e.value['s'] == null))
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
                  reminder: e.value['e'] == true,
                  copyOf: switch (e.value['m']) {
                    final String m when m.isNotEmpty => m,
                    _ => null,
                  },
                ),
  ]);

  /// Einträge ohne Frist übernehmen die Frist einer Kopie derselben Mail:
  /// gleiches Kürzel der Message-ID ([RegisteredPayment.copyOf]), sonst –
  /// an einer ANDEREN Adresse – gleicher Betrag, gleicher erster Posten,
  /// gleicher Eingangstag und genau eine bekannte Frist unter diesen.
  /// Ursache (Nachprüfung 09.12.26, Sonde S4): Dieselbe Mail an a@ (geöffnet,
  /// Frist bekannt) und b@ (nur gelistet, Vorschau endet vor der Frist)
  /// hatte zwei Kennungen (paymentIdentity: Frist gegen Eingangstag) – „Heute“
  /// zeigte zwei Zahlungen, und nach der Bestätigung an a@ blieb b@ stehen.
  /// Nur beim Lesen, gespeichert bleibt, was die Mail selbst hergab. Grenze:
  /// Zwei verschiedene, gleich hohe Forderungen mit gleichem Posten am
  /// selben Tag an zwei Adressen, eine davon wirklich ohne Frist, bekämen
  /// dieselbe Frist – dann steht bei der zweiten „Frist war …“ statt „ohne
  /// Frist“, gezählt würde sie je Kind ohnehin getrennt (owner).
  static List<RegisteredPayment> _borrowDue(List<RegisteredPayment> all) {
    if (!all.any((r) => r.due == null)) return all;
    final byCopy = <String, DateTime>{};
    final bySame = <String, Set<DateTime>>{};
    final addrOf = <String, Set<String>>{};
    String same(RegisteredPayment r) =>
        '${r.cents}|${r.firstLabel}|${r.received}';
    for (final r in all) {
      final d = r.due;
      if (d == null) continue;
      if (r.copyOf case final m?) byCopy[m] = d;
      if (r.received != null) {
        bySame.putIfAbsent(same(r), () => {}).add(d);
        addrOf.putIfAbsent(same(r), () => {}).add(r.address);
      }
    }
    DateTime? borrowed(RegisteredPayment r) {
      if (byCopy[r.copyOf] case final d?) return d;
      if (r.received == null) return null;
      final ds = bySame[same(r)];
      final other = addrOf[same(r)]?.any((a) => a != r.address) ?? false;
      return ds != null && ds.length == 1 && other ? ds.single : null;
    }

    return [
      for (final r in all)
        if (r.due == null && borrowed(r) != null)
          RegisteredPayment(
            address: r.address,
            id: r.id,
            firstLabel: r.firstLabel,
            count: r.count,
            cents: r.cents,
            due: borrowed(r),
            received: r.received,
            reminder: r.reminder,
            copyOf: r.copyOf,
          )
        else
          r,
    ];
  }

  /// Ergebnis der Absenderprüfung eintragen (verifyPaymentSenders,
  /// Mailansicht). Meldet nur bei Änderung; [notify] false für viele auf
  /// einmal (der Aufrufer meldet einmal am Ende).
  void setTrusted(
    String address,
    String id,
    bool trusted, {
    bool notify = true,
  }) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    final e = m[k];
    if (e == null || e['s'] == trusted) return;
    m[k] = {...e, 's': trusted};
    settings.setString(paymentRegisterKey, jsonEncode(m));
    if (notify) paymentRevision.value++;
  }

  /// Die Mail ist endgültig gelöscht (404 bei der Prüfung). Als bezahlt
  /// markiert und ausgeblendet ('x'): bleibt und zählt weiter ('gone') –
  /// die Marke ist die eigene des Nutzers (Erinnerungs-Hinweis, Altfälle).
  /// Sonst weg wie beim Öffnen einer gelöschten Mail. Ursache
  /// (Nachprüfung 9556): Vorher galt sie als gefälscht, „Gleiche Zahlung
  /// markiert“ fiel weg.
  void markGone(String address, String id, {bool notify = true}) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    final e = m[k];
    if (e == null) return;
    // Auch ohne 'x', wenn markiert (Mail direkt endgültig gelöscht, ohne
    // Papierkorb; Nachprüfung 9556): wie remove() die Marke prüfen.
    if (e['x'] == true || PaymentMarks(settings).paidOn(address, id) != null) {
      if (e['s'] == 'gone' && e['x'] == true) return;
      m[k] = {...e, 'x': true, 's': 'gone'};
    } else {
      m.remove(k);
    }
    settings.setString(paymentRegisterKey, m.isEmpty ? null : jsonEncode(m));
    if (notify) paymentRevision.value++;
  }

  /// Ergebnis der Absenderprüfung; null = ungeprüft oder unbekannt.
  bool? trustOf(String address, String id) =>
      _trust(_all()[PaymentMarks.key(address, id)]?['s']);

  /// Mails dieser Adresse, deren Absender noch nicht geprüft ist – neueste
  /// zuerst (Nachprüfung 9556: bei Begrenzung zählen die aktuellen).
  List<String> unverifiedIds(String address) => _newestFirst(_all(), address);

  static DateTime? _parseDay(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  /// Zählt ein Eintrag mit diesem Prüfergebnis? true = Absender geprüft,
  /// 'gone' = Mail endgültig gelöscht, Eintrag von vorher (markGone).
  static bool _counts(Object? s) => s == true || s == 'gone';

  static bool? _trust(Object? s) => switch (s) {
    final bool b => b,
    'gone' => true,
    _ => null,
  };

  static List<String> _newestFirst(
    Map<String, Map<String, dynamic>> all,
    String address,
  ) {
    final l = [
      for (final e in all.entries)
        if (e.key.startsWith('$address|') && e.value['s'] == null) e,
    ]..sort((a, b) => '${b.value['r']}'.compareTo('${a.value['r']}'));
    return [for (final e in l) e.key.substring(address.length + 1)];
  }

  static bool _tooOld(Map<String, dynamic> e, DateTime now) =>
      _parseDay(
        e['d'] ?? e['r'],
      )?.isBefore(DateTime(now.year, now.month, now.day - paymentKeepDays)) ??
      false;

  /// Neu oder geändert eintragen. Nur für verbundene Adressen ([linked],
  /// MailStore.takesPayments): Ein Lauf, der während des Trennens noch eine
  /// Seite liefert, schriebe sonst Posten und Betrag der getrennten Adresse
  /// zurück (Nachprüfung 04.12.26).
  ///
  /// [full] = aus dem Volltext der geöffneten Mail: Dann überschreibt die
  /// Vorschau (Liste, Hintergrund) Posten und Anzahl nicht mehr, und eine
  /// bekannte Frist bleibt auch bei abgeschnittener Vorschau. Älter als
  /// [paymentKeepDays] (Frist, sonst Eingang): gar nicht erst eintragen –
  /// sonst schrieb jede Seite mit einer uralten Zahlungsmail neu.
  /// Meldet nur bei echter Änderung (paymentRevision).
  ///
  /// [subject]: Nennt er eine Erinnerung ([isPaymentReminder]), bleibt das
  /// vermerkt ('e') – für die Zuordnung der Eingangsbestätigungen
  /// ([matchPaymentReceipts]) und die Zeile „Zahlungserinnerung“.
  /// [messageId]: Internet-Kennung der Mail, als Kürzel gespeichert ('m',
  /// nicht umkehrbar wie bei den Bestätigungen) – erkennt dieselbe Mail in
  /// einem zweiten Ordner (RegisteredPayment.copyOf).
  void put(
    String address,
    String id, {
    required bool linked,
    required List<PaymentItem> items,
    required int cents,
    required DateTime? due,
    required DateTime? received,
    String? subject,
    String messageId = '',
    bool full = false,
    DateTime? now,
    required bool? trusted,
  }) {
    if (!linked) return;
    final n = now ?? DateTime.now();
    final limit = DateTime(n.year, n.month, n.day - paymentKeepDays);
    final digest = PaymentReceipts.digest(messageId);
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
      'e':
          ?((subject != null && isPaymentReminder(subject)) || old?['e'] == true
          ? true
          : null),
      // Kürzel der Message-ID; ein Aufruf ohne (Mailansicht) behält das alte.
      'm': ?(digest ?? old?['m']),
      // Absender geprüft (paymentSenderAuthentic); null = noch offen, dann
      // bleibt ein früheres Ergebnis.
      's': ?(trusted ?? old?['s']),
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

// ---- Erinnerungen und Eingangsbestätigungen -------------------------------

/// Betreff einer Zahlungserinnerung der Schule („Zahlungserinnerung“,
/// „Erinnerung: Zahlungsaufforderung …“). Grenze: Nur am Wort im Betreff;
/// eine Erinnerung mit unverändertem Betreff gilt als neue Aufforderung –
/// die Zeile „Zahlungserinnerung“ nimmt dann die Ähnlichkeit zu einer
/// früheren Mail dazu (mail_notify.dart).
bool isPaymentReminder(String subject) =>
    subject.toLowerCase().contains('erinnerung');

/// Eingangsbestätigung der Schule (Wunsch 05.12.26, Vorlage „Überweisung
/// eingegangen“): „Ihre Überweisung in Höhe von 48,00 € haben wir
/// erhalten.“ → Betrag in Cent, sonst null.
///
/// Die Mail nennt nur den Betrag – keinen Posten, keinen Verwendungszweck.
/// Zugeordnet wird deshalb über Adresse, Betrag und Reihenfolge
/// ([matchPaymentReceipts]). Erkannt nur am ganzen Satz; eine Mail, die
/// zugleich „Zahlungsaufforderung“ sagt, gilt nicht (sie wäre beides).
/// Grenze: Nur die deutsche Vorlage; eine andere ergibt null, die Mail
/// steht dann wie jede andere da.
int? parsePaymentReceipt(String subject, String body) {
  final flat = _flat('$subject $body');
  if (flat.toLowerCase().contains('zahlungsaufforderung')) return null;
  final m = RegExp(
    'Überweisung in Höhe von ?$_amount haben wir erhalten',
  ).firstMatch(flat);
  if (m == null) return null;
  final c = _cents(m[1]!);
  return c > 0 ? c : null;
}

const paymentReceiptsKey = 'fork-mail/receipts';

class PaymentReceipt {
  const PaymentReceipt({
    required this.address,
    required this.id,
    required this.cents,
    required this.received,
  });
  final String address;
  final String id;
  final int cents;

  /// Kalendertag des Eingangs der Bestätigung.
  final DateTime received;

  String get key => PaymentMarks.key(address, id);
}

/// Erkannte Eingangsbestätigungen je Adresse|Mail-Kennung: nur Betrag, Tag
/// und ein Kürzel der Message-ID, nur auf dem Gerät, [paymentKeepDays] Tage.
/// Bleiben auch, wenn die Mail gelöscht wird – die Bestätigung gilt weiter
/// (wie eine Marke). Gefüllt wie [PaymentRegister] aus Liste, geöffneter
/// Mail und Hintergrund.
///
/// Kopien: Kopiert man eine Bestätigung in einen anderen Ordner, vergibt
/// Graph eine neue [PaymentReceipt.id], die Message-ID (MailSummary.messageId)
/// bleibt. Ohne Abgleich zählte die Kopie als zweite Überweisung und
/// schlösse eine Gruppe „1 von 2“ dauerhaft (Nachprüfung 05.12.26, Wunsch
/// 05.12.26 „bereinigen“). Gespeichert wird nur ein Kürzel ('m', SHA-256,
/// 16 Zeichen) – die Message-ID selbst enthält oft den Rechnernamen der
/// Schule. Grenze: Liefert Graph keine Message-ID (leer), gibt es keinen
/// Abgleich; schickt die Schule dieselbe Bestätigung zweimal als neue Mail
/// (neue Message-ID), zählt sie zweimal – das ist von einer zweiten
/// Überweisung gleicher Höhe nicht zu unterscheiden.
class PaymentReceipts {
  const PaymentReceipts(this.settings);
  final TypedSettings settings;

  Map<String, Map<String, dynamic>> _all() {
    try {
      final raw = settings.getString(paymentReceiptsKey);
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

  static DateTime _limit(DateTime now) =>
      DateTime(now.year, now.month, now.day - paymentKeepDays);

  /// Kürzel der Message-ID; null ohne Message-ID.
  static String? digest(String messageId) {
    final t = messageId.trim();
    if (t.isEmpty) return null;
    return sha256.convert(utf8.encode(t)).toString().substring(0, 16);
  }

  /// Schlüssel, unter dem die Bestätigung gespeichert ist: bei einer Kopie
  /// der des Originals (gleiches Kürzel, gleiche Adresse), sonst der eigene.
  /// Für die Anzeige der Kopie in Post und die Zeile der Sammelmeldung.
  String keyFor(String address, String id, String messageId, int cents) {
    final own = PaymentMarks.key(address, id);
    final d = digest(messageId);
    if (d == null) return own;
    final all = _all();
    if (all.containsKey(own)) return own;
    for (final e in all.entries) {
      if (e.key.startsWith('$address|') &&
          e.value['m'] == d &&
          e.value['c'] == cents) {
        return e.key;
      }
    }
    return own;
  }

  /// Nur Bestätigungen mit geprüftem Absender ('s' true, wie
  /// [PaymentRegister.entries]): Eine gefälschte Bestätigung ließe sonst
  /// eine echte offene Zahlung als bezahlt erscheinen.
  List<PaymentReceipt> entries({DateTime? now}) {
    final limit = _limit(now ?? DateTime.now());
    // Je Adresse, Kürzel und Betrag nur die erste – Sicherung, falls
    // Vorder- und Hintergrund gleichzeitig speichern. Alte Kopien ohne 'm' räumt put
    // ab, sobald Original oder Kopie wieder gesehen wird; ist das Original
    // schon vor dem Update gelöscht worden, gibt es nichts zum Abgleichen.
    final seen = <String>{};
    return [
      for (final e in _all().entries)
        if (e.key.indexOf('|') case final i when i > 0)
          if (PaymentRegister._counts(e.value['s']))
            if (e.value['c'] case final int cents)
              if (PaymentRegister._parseDay(e.value['r']) case final r?)
                if (!r.isBefore(limit))
                  if (e.value['m'] is! String ||
                      seen.add(
                        '${e.key.substring(0, i)}|${e.value['m']}|$cents',
                      ))
                    PaymentReceipt(
                      address: e.key.substring(0, i),
                      id: e.key.substring(i + 1),
                      cents: cents,
                      received: r,
                    ),
    ];
  }

  /// Nur für verbundene Adressen ([linked], wie [PaymentRegister.put]);
  /// ohne Eingangstag nichts (die Reihenfolge entscheidet die Zuordnung).
  /// Eine Kopie einer schon gespeicherten Bestätigung ([messageId], siehe
  /// Klasse) wird nicht gespeichert. Meldet nur bei echter Änderung
  /// (paymentRevision).
  void put(
    String address,
    String id, {
    required bool linked,
    required int cents,
    required DateTime? received,
    String messageId = '',
    DateTime? now,
    required bool? trusted,
  }) {
    if (!linked || received == null) return;
    final limit = _limit(now ?? DateTime.now());
    final m = _all();
    final key = PaymentMarks.key(address, id);
    final d = digest(messageId);
    final v = {
      'c': cents,
      'r': _day(received.toLocal()),
      'm': ?d,
      's': ?(trusted ?? m[key]?['s']),
      // Eingetragen mit Absenderprüfung (seit 9556), siehe [markGone].
      'g': ?(m[key] == null || m[key]?['g'] == true ? true : null),
    };
    final before = jsonEncode(m);
    m.removeWhere(
      (_, e) => PaymentRegister._parseDay(e['r'])?.isBefore(limit) ?? true,
    );
    // Gleicher Betrag dazu: Manche Versandsysteme vergeben dieselbe
    // Message-ID an mehrere Mails – eine echte zweite Bestätigung anderer
    // Höhe darf nicht verschluckt werden (Nachprüfung 05.12.26). Grenze:
    // Gleiche Message-ID UND gleicher Betrag gilt als Kopie.
    final copy =
        d != null &&
        m.entries.any(
          (e) =>
              e.key != key &&
              e.key.startsWith('$address|') &&
              e.value['m'] == d &&
              e.value['c'] == cents &&
              // Ein als gefälscht erkanntes „Original“ verdrängt keine
              // echte Kopie (Nachprüfung 9556).
              e.value['s'] != false,
        );
    if (copy) {
      // Ein eigener Eintrag aus der Zeit vor dem Abgleich (ohne 'm') fällt
      // weg – sonst zählte eine schon gespeicherte Kopie bis zu 400 Tage
      // weiter doppelt (Nachprüfung 05.12.26).
      m.remove(key);
    } else if (!DateTime.parse(v['r']! as String).isBefore(limit)) {
      m[key] = v;
    }
    if (jsonEncode(m) == before) return;
    settings.setString(paymentReceiptsKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }

  void setTrusted(
    String address,
    String id,
    bool trusted, {
    bool notify = true,
  }) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    final e = m[k];
    if (e == null || e['s'] == trusted) return;
    m[k] = {...e, 's': trusted};
    settings.setString(paymentReceiptsKey, jsonEncode(m));
    if (notify) paymentRevision.value++;
  }

  /// Bestätigungsmail endgültig gelöscht (404): Die Bestätigung bleibt und
  /// zählt ('gone') – wie zugesagt „auch wenn die Mail gelöscht wird“
  /// (PRIVACY.md). Ursache (Nachprüfung 9556): Vorher galt sie als
  /// gefälscht, und die bezahlte Zahlung stand wieder offen da
  /// (Doppelzahl-Gefahr). Nur für Einträge von vor 9556 (ohne 'g'): Eine
  /// seither eingetragene, noch ungeprüfte Bestätigung, deren Mail gelöscht
  /// wird, bevor die Prüfung lief, zählt NICHT ('s' false) – sonst ließe
  /// sich eine gefälschte Bestätigung durch Löschen „echt“ machen (zweite
  /// Nachprüfung 9556). Grenze: Eine vor 9556 gespeicherte Bestätigung,
  /// deren Mail schon gelöscht ist, lässt sich nicht mehr prüfen und zählt
  /// ungeprüft weiter (damals gab es nur die Vorlage als Prüfung).
  void markGone(String address, String id, {bool notify = true}) {
    final m = _all();
    final k = PaymentMarks.key(address, id);
    final e = m[k];
    if (e == null || e['s'] != null) return;
    m[k] = {...e, 's': e['g'] == true ? false : 'gone'};
    settings.setString(paymentReceiptsKey, jsonEncode(m));
    if (notify) paymentRevision.value++;
  }

  List<String> unverifiedIds(String address) =>
      PaymentRegister._newestFirst(_all(), address);

  bool? trustOf(String address, String id) =>
      PaymentRegister._trust(_all()[PaymentMarks.key(address, id)]?['s']);

  /// Wie [trustOf], für einen Schlüssel aus [keyFor].
  bool? trustOfKey(String key) => PaymentRegister._trust(_all()[key]?['s']);

  void dropAddress(String address) {
    final m = _all();
    final before = m.length;
    m.removeWhere((k, _) => k.startsWith('$address|'));
    if (m.length == before) return;
    settings.setString(paymentReceiptsKey, m.isEmpty ? null : jsonEncode(m));
    paymentRevision.value++;
  }
}

/// Stand einer Gruppe gleich hoher Zahlungen, zu denen Bestätigungen nicht
/// eindeutig passen: [size] Zahlungen, [confirmed] Bestätigungen, die
/// jüngste am [last].
class PaymentGroupState {
  const PaymentGroupState(this.key, this.size, this.confirmed, this.last);
  final String key;
  final int size;
  final int confirmed;
  final DateTime last;
}

/// Ergebnis der Zuordnung; alle Schlüssel sind Adresse|Mail-Kennung.
class PaymentMatch {
  const PaymentMatch({
    required this.confirmed,
    required this.groups,
    required this.paymentOf,
    required this.receiptTargets,
  });

  static const empty = PaymentMatch(
    confirmed: {},
    groups: {},
    paymentOf: {},
    receiptTargets: {},
  );

  /// Eindeutig bestätigte Zahlungsmails → Tag der (letzten) Bestätigung.
  final Map<String, DateTime> confirmed;

  /// Zahlungsmails in einer nicht eindeutigen Gruppe.
  final Map<String, PaymentGroupState> groups;

  /// Zahlungsmail → Kennung der Zahlung (Erinnerung und Doppel zählen als
  /// dieselbe Zahlung).
  final Map<String, String> paymentOf;

  /// Bestätigung → die Zahlungen, auf die sie fiel (je eine vertretende
  /// Mail). Fehlt eine Bestätigung hier, passt sie zu keiner Zahlung.
  final Map<String, List<RegisteredPayment>> receiptTargets;
}

class _Payment {
  _Payment(this.first) : members = [first];
  final RegisteredPayment first;
  final List<RegisteredPayment> members;
  String get key => PaymentMarks.key(first.address, first.id);

  /// Frühester bekannter Eingang; null = keiner bekannt – dann nimmt die
  /// Zahlung keine Bestätigung auf (sonst passte jede, auch eine ältere;
  /// Nachprüfung 05.12.26).
  DateTime? get since => members
      .map((m) => m.received)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
}

class _Cluster {
  _Cluster(this.members);
  final List<_Payment> members;
  int credits = 0;
  DateTime? last;
}

int _absDays(DateTime a, DateTime b) => DateTime.utc(
  a.year,
  a.month,
  a.day,
).difference(DateTime.utc(b.year, b.month, b.day)).inDays.abs();

/// Eingangsbestätigungen den Zahlungsaufforderungen zuordnen (Wunsch und
/// Entwurf 05.12.26). Die Bestätigung nennt nur den Betrag; passend ist eine
/// Aufforderung an DIESELBE Adresse mit DEMSELBEN Betrag, die spätestens am
/// Tag der Bestätigung kam.
///
/// Vorher werden Erinnerungen mit ihrer Aufforderung zusammengefasst
/// ([isPaymentReminder] im Betreff; gleicher erster Posten, Fristen
/// höchstens [reminderDays] Tage auseinander, ohne Fristen Eingang höchstens
/// so weit, oder binnen [reminderDays] Tagen nach der alten Frist ohne
/// Bestätigung dazwischen, [_chasesDue]) – sonst ergäbe „Aufforderung + Erinnerung + eine Überweisung“
/// „eine fehlt“. Ebenso Kopien derselben Mail (gleiche Message-ID,
/// RegisteredPayment.copyOf). Ganz gleiche Mails OHNE dieses Wort bleiben getrennt
/// (Nachprüfung 05.12.26): Geschwister mit gemeinsamer Elternadresse
/// bekommen gleiche Aufforderungen (die Vorlage rechnet mit mehreren
/// Kindern), und eine Überweisung machte sonst beide „bestätigt“. Lieber
/// einmal „1 von 2“ zu viel als eine falsche Bestätigung; Grenze: Schickt
/// die Schule dieselbe Mail ohne „Erinnerung“ erneut, steht die Gruppe da.
///
/// Ablauf je Adresse und Betrag in zeitlicher Folge: Jede Bestätigung fällt
/// auf alle bis dahin eingegangenen, noch nicht vollständig bestätigten
/// Zahlungen. Ist es genau eine, gilt sie als bestätigt. Sind es mehrere,
/// rät die App NICHT, welche gemeint ist: Sie bilden eine Gruppe, die
/// Bestätigungen zählen für die Gruppe; erst wenn so viele Bestätigungen
/// wie Zahlungen da sind, gelten alle als bestätigt. Eine Bestätigung ohne
/// passende Zahlung bleibt ohne Zuordnung.
///
/// [requests] mit ausgeblendeten Einträgen (PaymentRegister.entries
/// withRemoved): Eine markierte, schon gelöschte Mail nimmt ihre
/// Bestätigung weiter auf. Grenzen: Ein zweiter, ganz gleicher Posten mit
/// Frist binnen [reminderDays] Tagen und „Erinnerung“ im Betreff gälte als
/// Erinnerung. Eine Zahlung, die nie per Überweisung bezahlt wurde (bar),
/// hält eine Gruppe offen, bis sie aus der 400-Tage-Frist fällt.
PaymentMatch matchPaymentReceipts(
  Iterable<RegisteredPayment> requests,
  Iterable<PaymentReceipt> receipts, {
  int reminderDays = 21,
}) {
  final confirmed = <String, DateTime>{};
  final groups = <String, PaymentGroupState>{};
  final paymentOf = <String, String>{};
  final targets = <String, List<RegisteredPayment>>{};

  final reqBuckets = <String, List<RegisteredPayment>>{};
  for (final r in requests) {
    reqBuckets.putIfAbsent('${r.address}\u0000${r.cents}', () => []).add(r);
  }
  final recBuckets = <String, List<PaymentReceipt>>{};
  for (final r in receipts) {
    recBuckets.putIfAbsent('${r.address}\u0000${r.cents}', () => []).add(r);
  }

  for (final e in reqBuckets.entries) {
    final reqs = [...e.value]
      ..sort((a, b) {
        final c = (a.received ?? DateTime(0)).compareTo(
          b.received ?? DateTime(0),
        );
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final bucketRecs = recBuckets[e.key] ?? const <PaymentReceipt>[];
    // Zahlungen: Erinnerungen zur Aufforderung legen.
    final payments = <_Payment>[];
    for (final r in reqs) {
      _Payment? base;
      // Dieselbe Mail in einem zweiten Ordner (gleiche Message-ID, etwa
      // Posteingang und Archiv) ist dieselbe Zahlung. Ursache (Rückmeldung
      // 09.12.26): Sonst bildeten Mail und Kopie eine Gruppe „1 von 2
      // Eingängen bestätigt“, obwohl es nur eine Aufforderung gab – die
      // Übersicht zeigte eine Zeile, „Heute“ eine offene Zahlung. Grenze:
      // Schickt die Schule dieselbe Aufforderung zweimal (neue Message-ID),
      // bleiben es zwei; ein fehlerhafter Mailer, der Message-IDs wieder
      // verwendet, verschmölze zwei gleich hohe Zahlungen (RFC 5322
      // verbietet das).
      if (r.copyOf case final m?) {
        for (final p in payments) {
          if (p.members.any((x) => x.copyOf == m)) {
            base = p;
            break;
          }
        }
      }
      if (base == null && r.reminder) {
        for (final p in payments.reversed) {
          final f = p.first;
          if (f.firstLabel != r.firstLabel) continue;
          // Nachlaufende Erinnerung nur, wenn die Schule dazwischen keinen
          // Eingang dieses Betrags bestätigt hat. Ursache (Nachprüfung
          // 9555, Sonde P1): 1. Rate bestätigt, dann „Erinnerung: 2. Rate“
          // mit gleichem Betrag und Posten – sie hing an Rate 1, galt als
          // bestätigt und fehlte still auf „Heute“. Nach einer eigenen
          // Bestätigung mahnt die Schule dieselbe Forderung nicht an.
          final near =
              _remindsNear(f, r, reminderDays) ||
              (_chasesDue(f, r, reminderDays) &&
                  !_receiptBetween(bucketRecs, f.received, r.received));
          if (near) {
            base = p;
            break;
          }
        }
      }
      if (base != null) {
        base.members.add(r);
      } else {
        payments.add(_Payment(r));
      }
    }
    for (final p in payments) {
      for (final m in p.members) {
        paymentOf[PaymentMarks.key(m.address, m.id)] = p.key;
      }
    }

    final recs = [...?recBuckets.remove(e.key)]
      ..sort((a, b) {
        final c = a.received.compareTo(b.received);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final waiting = [
      for (final p in payments)
        if (p.since != null) p,
    ]..sort((a, b) => a.since!.compareTo(b.since!));
    var next = 0;
    final open = <_Cluster>[];
    final closed = <_Cluster>[];
    for (final rc in recs) {
      final day = DateTime(
        rc.received.year,
        rc.received.month,
        rc.received.day,
      );
      while (next < waiting.length && !waiting[next].since!.isAfter(day)) {
        open.add(_Cluster([waiting[next++]]));
      }
      if (open.isEmpty) continue;
      final c = open.length == 1
          ? open.single
          : (_Cluster([for (final o in open) ...o.members])
              ..credits = open.fold(0, (a, o) => a + o.credits)
              ..last = open
                  .map((o) => o.last)
                  .whereType<DateTime>()
                  .fold<DateTime?>(
                    null,
                    (a, b) => a == null || b.isAfter(a) ? b : a,
                  ));
      open
        ..clear()
        ..add(c);
      c.credits++;
      c.last = rc.received;
      targets[rc.key] = [for (final p in c.members) p.first];
      if (c.credits >= c.members.length) {
        open.clear();
        closed.add(c);
      }
    }
    for (final c in closed) {
      for (final p in c.members) {
        for (final m in p.members) {
          confirmed[PaymentMarks.key(m.address, m.id)] = c.last!;
        }
      }
    }
    for (final c in open) {
      if (c.credits == 0 || c.members.length < 2) continue;
      final g = PaymentGroupState(
        'g|${c.members.first.key}',
        c.members.length,
        c.credits,
        c.last!,
      );
      for (final p in c.members) {
        for (final m in p.members) {
          groups[PaymentMarks.key(m.address, m.id)] = g;
        }
      }
    }
  }
  return PaymentMatch(
    confirmed: confirmed,
    groups: groups,
    paymentOf: paymentOf,
    receiptTargets: targets,
  );
}

/// Zuordnung aus dem Gerätespeicher (Register mit ausgeblendeten Einträgen,
/// Bestätigungen).
PaymentMatch storedPaymentMatch(TypedSettings settings, {DateTime? now}) =>
    matchPaymentReceipts(
      PaymentRegister(settings).entries(now: now, withRemoved: true),
      PaymentReceipts(settings).entries(now: now),
    );

/// Liegt eine andere, früher eingegangene Aufforderung an dieselbe Adresse
/// mit gleichem Betrag und gleichem ersten Posten vor, deren Frist höchstens
/// [days] Tage abweicht (ohne Fristen: Eingang höchstens so weit davor)?
/// Dann ist [r] wohl eine Erinnerung, auch ohne das Wort im Betreff.
bool remindsOf(
  RegisteredPayment r,
  Iterable<RegisteredPayment> all, {
  int days = 21,
}) {
  final rec = r.received;
  if (rec == null) return false;
  for (final o in all) {
    if (o.address != r.address || o.id == r.id) continue;
    if (o.cents != r.cents || o.firstLabel != r.firstLabel) continue;
    final orec = o.received;
    if (orec == null || !orec.isBefore(rec)) continue;
    // Ohne das Wort im Betreff nicht [_chasesDue]: Der nächste Monatsbetrag
    // kommt oft gut zwei Wochen nach der letzten Frist und hieße sonst
    // „Zahlungserinnerung“.
    if (_remindsNear(o, r, days)) return true;
  }
  return false;
}

/// Fristen höchstens [days] Tage auseinander; ohne Fristen auf beiden
/// Seiten Eingänge höchstens so weit auseinander.
bool _remindsNear(RegisteredPayment f, RegisteredPayment r, int days) =>
    f.due != null && r.due != null
    ? _absDays(f.due!, r.due!) <= days
    : f.due == null &&
          r.due == null &&
          f.received != null &&
          r.received != null &&
          _absDays(f.received!, r.received!) <= days;

/// Eine Bestätigung kam nach [from] und spätestens am Tag [to] (beides
/// Kalendertage; null = unbekannt → keine). Grenze: geprüft wird nur der
/// Betrag, nicht, welcher Zahlung die Bestätigung galt – kreuzt eine
/// Erinnerung die Bestätigung derselben Zahlung (bezahlt am Vortag), steht
/// sie als eigene Zahlung da; fällt dazwischen die Bestätigung einer
/// anderen gleich hohen Zahlung, bleibt die Erinnerung ebenso eigenständig
/// (dann „1 von 2“ wie vor 9555).
bool _receiptBetween(List<PaymentReceipt> recs, DateTime? from, DateTime? to) {
  if (from == null || to == null) return false;
  return recs.any((c) => c.received.isAfter(from) && !c.received.isAfter(to));
}

/// [r] kam nach [f] und höchstens [days] Tage nach dessen Frist – eine
/// Erinnerung, die der abgelaufenen Frist nachläuft, auch wenn sie eine
/// ganz neue Frist setzt. Ursache (Nachprüfung 09.12.26, Sonde S7): Frist
/// 23.11., Erinnerung am 07.12. mit Frist 21.12. – 28 Tage Fristabstand,
/// die Erinnerung zählte als zweite Zahlung; nach der Überweisung blieb
/// „1 von 2“ und die Erinnerung auf „Heute“ (Gefahr des Doppelzahlens).
/// Nur für Mails mit dem Wort im Betreff und ohne Bestätigung dazwischen
/// ([matchPaymentReceipts], [_receiptBetween]). Grenze: Trägt die nächste
/// Aufforderung eines Monatsbetrags „Erinnerung“ im Betreff und kommt
/// binnen [days] Tagen nach der letzten Frist, gälte sie ebenso als
/// Erinnerung.
bool _chasesDue(RegisteredPayment f, RegisteredPayment r, int days) {
  final due = f.due, fr = f.received, rr = r.received;
  if (due == null || fr == null || rr == null || rr.isBefore(fr)) {
    return false;
  }
  return !rr.isBefore(due) && _absDays(due, rr) <= days;
}

/// Kennung „gleiche Aufforderung“ wie distinctPayments: Konten der Adresse
/// ([owner]), Betrag, Frist (ohne Frist der Eingangstag), erster Posten.
String paymentIdentity(RegisteredPayment r, String owner) =>
    '$owner|${r.cents}|'
    '${r.due == null ? 'r${r.received}' : 'd${r.due}'}|${r.firstLabel}';

/// Mails, die über eine Kopie an einer ANDEREN Adresse desselben Kindes als
/// bestätigt gelten → Tag der Bestätigung. Nur, wenn an jener Adresse ALLE
/// gleichen Mails bestätigt sind und es dort mindestens so viele gibt wie
/// hier. Ursache (zweite Nachprüfung 05.12.26): Geschwister an zwei
/// gemeinsamen Adressen mit gleicher Forderung an verschiedenen Tagen – die
/// Bestätigung der ersten Forderung an x@ machte sonst die zweite an y@
/// „bestätigt“.
Map<String, DateTime> confirmedByCopy(
  Iterable<RegisteredPayment> entries,
  PaymentMatch match,
  String Function(String address) owner,
) {
  // Identität → Adresse → (Anzahl, bestätigt, letzter Tag).
  final counts = <String, Map<String, (int, int, DateTime?)>>{};
  for (final r in entries) {
    final id = paymentIdentity(r, owner(r.address));
    final d = match.confirmed[PaymentMarks.key(r.address, r.id)];
    final byAddr = counts.putIfAbsent(id, () => {});
    final (n, c, last) = byAddr[r.address] ?? (0, 0, null);
    byAddr[r.address] = (
      n + 1,
      c + (d == null ? 0 : 1),
      d == null || (last != null && last.isAfter(d)) ? last : d,
    );
  }
  final out = <String, DateTime>{};
  for (final r in entries) {
    final key = PaymentMarks.key(r.address, r.id);
    if (match.confirmed.containsKey(key)) continue;
    final byAddr = counts[paymentIdentity(r, owner(r.address))]!;
    final here = byAddr[r.address]!.$1;
    for (final MapEntry(key: a, value: (n, c, last)) in byAddr.entries) {
      if (a != r.address && n == c && n >= here && last != null) {
        out[key] = last;
        break;
      }
    }
  }
  return out;
}

/// Zahlungen, für die weder eine Bestätigung der Schule noch eine eigene
/// Marke vorliegt – je Zahlung die neueste Mail ([PaymentMatch.paymentOf]
/// fasst Erinnerung und Aufforderung zusammen). Für „Heute“ und die Zeile
/// „Frist für Zahlung“ (Wunsch 05.12.26: nur ohne Bestätigung und Marke).
///
/// Aus einer nicht eindeutigen Gruppe höchstens so viele, wie Bestätigungen
/// fehlen: zuerst kommende Fristen (früheste zuerst), dann abgelaufene,
/// ohne Frist zuletzt. Ursache für „kommend zuerst“ (Nachprüfung 05.12.26):
/// Sonst verdrängte eine schon abgelaufene Frist die kommende – seit
/// 09.12.26 steht zwar auch eine abgelaufene auf „Heute“, aber „Heute“
/// nennte die falsche Frist, und die Fristzeile der Benachrichtigung
/// (nur kommende) fiele aus.
///
/// [owner] (Konten der Adresse, wie distinctPayments): Dieselbe
/// Aufforderung an ZWEI Adressen desselben Kindes – ist eine Kopie markiert
/// oder bestätigt, gilt das für die andere mit, und von zwei offenen Kopien
/// bleibt eine (sonst doppelte Fristzeile; Nachprüfung 05.12.26).
///
/// Eigene Marke und Bestätigung wirken verschieden weit: Die Marke gilt für
/// jede ganz gleiche Mail, auch an derselben Adresse (wie bisher
/// distinctPayments: „Aufforderung markiert, gleiche Mail kommt erneut“
/// soll nicht wieder auf „Heute“ stehen). Die Bestätigung der Schule gilt
/// innerhalb einer Adresse nur über matchPaymentReceipts – dort bleiben
/// gleiche Mails getrennt (Geschwister). Grenze wie distinctPayments:
/// Geschwister mit EINER Adresse und gleicher Forderung – markiert man
/// eine, verschwindet auch die andere von „Heute“.
List<RegisteredPayment> possiblyOpenPayments(
  Iterable<RegisteredPayment> entries,
  PaymentMatch match,
  Map<String, DateTime> marks, {
  DateTime? now,
  String Function(String address)? owner,
  bool Function(String address)? active,
  bool Function(RegisteredPayment)? legacy,
  Iterable<RegisteredPayment>? legacyEntries,
}) {
  final n = now ?? DateTime.now();
  bool old(RegisteredPayment r) => legacy?.call(r) ?? false;
  final today = DateTime(n.year, n.month, n.day);
  String ownerOf(String a) => owner?.call(a) ?? a;
  String identity(RegisteredPayment r) =>
      paymentIdentity(r, ownerOf(r.address));
  final copies = confirmedByCopy(entries, match, ownerOf);
  final byPayment = <String, List<RegisteredPayment>>{};
  for (final r in entries) {
    final k = PaymentMarks.key(r.address, r.id);
    byPayment.putIfAbsent(match.paymentOf[k] ?? k, () => []).add(r);
  }
  bool marked(RegisteredPayment m) =>
      marks.containsKey(PaymentMarks.key(m.address, m.id));
  bool done(RegisteredPayment m) {
    final k = PaymentMarks.key(m.address, m.id);
    return marked(m) || match.confirmed.containsKey(k) || copies.containsKey(k);
  }

  // Markierte Identitäten (überall, auch dieselbe Adresse).
  final markedIds = <String>{
    for (final members in byPayment.values)
      if (members.any(marked))
        for (final m in members) identity(m),
  };
  final out = <RegisteredPayment>[];
  final limited = <String>{};
  final fromGroups = <RegisteredPayment>{};
  final grouped = <String, (PaymentGroupState, List<RegisteredPayment>)>{};
  // Altfälle einer Gruppe gelten als erledigt (paymentGroupLegacy).
  final legacyIn = legacy == null
      ? const <String, int>{}
      // Mit ausgeblendeten ([legacyEntries], PaymentRegister withRemoved):
      // Die Gruppengröße aus storedPaymentMatch zählt sie mit; ein
      // markierter, dann gelöschter Altfall fiele sonst aus dem Abzug
      // (Nachprüfung 9555, Sonde R1).
      : paymentGroupLegacy(legacyEntries ?? entries, match, legacy);
  for (final members in byPayment.values) {
    if (members.any(done)) continue;
    if (members.any((m) => markedIds.contains(identity(m)))) continue;
    // Altfälle ([legacy], paymentIsLegacy) vertreten keine Zahlung: Besteht
    // sie nur aus solchen, fällt sie weg; sonst vertritt die neueste Mail
    // von nach dem Verbinden (Erinnerung). Hier statt danach, damit weder
    // eine Gruppe noch die Auswahl der Kopie (firstAddress) einen Altfall
    // zulässt und dafür eine offene Mail verdrängt (Nachprüfung 09.12.26).
    // Für Bestätigungen, Kopien und Marken zählen Altfälle weiter mit.
    final fresh = members.where((m) => !old(m)).toList();
    if (fresh.isEmpty) continue;
    final rep = fresh.reduce(
      (a, b) =>
          (b.received?.isAfter(a.received ?? DateTime(0)) ?? false) ? b : a,
    );
    final g = members
        .map((m) => match.groups[PaymentMarks.key(m.address, m.id)])
        .whereType<PaymentGroupState>();
    if (g.isEmpty) {
      out.add(rep);
    } else {
      grouped.putIfAbsent(g.first.key, () => (g.first, [])).$2.add(rep);
    }
  }
  int rank(RegisteredPayment r) => switch (r.due) {
    null => 2,
    final d when d.isBefore(today) => 1,
    _ => 0,
  };
  for (final (g, reps) in grouped.values) {
    reps.sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      if (c != 0 || a.due == null || b.due == null) return c;
      // Kommende: früheste zuerst; abgelaufene: jüngste zuerst.
      return rank(a) == 0 ? a.due!.compareTo(b.due!) : b.due!.compareTo(a.due!);
    });
    final allowed = (g.size - g.confirmed - (legacyIn[g.key] ?? 0)).clamp(
      0,
      reps.length,
    );
    out.addAll(reps.take(allowed));
    fromGroups.addAll(reps.take(allowed));
    for (final r in reps.skip(allowed)) {
      limited.add(identity(r));
    }
  }
  // Was die Begrenzung einer Gruppe an einer Adresse ausschloss, gilt auch
  // für die gleiche Kopie an einer anderen Adresse desselben Kindes, die
  // dort zu keiner Gruppe gehört (Nachprüfung 09.12.26: zwei Adressen, die
  // Bestätigung nur an der ersten – „Heute“ zeigte „2 Zahlungen“, die
  // Übersicht „1 von 2 bestätigt“). Grenzen: Ist dieselbe Kennung in einer
  // Gruppe auch erlaubt (zwei ganz gleiche Mails), schließt sie nichts aus.
  // Bilden beide Adressen je eine eigene Gruppe und lassen verschiedene
  // Mails zu (Bestätigungen zu verschiedenen Zeiten), bleiben beide stehen
  // – sehr selten, dann zeigt „Heute“ eine Zahlung mehr.
  limited.removeAll(fromGroups.map(identity));
  out.removeWhere(
    (r) => !fromGroups.contains(r) && limited.contains(identity(r)),
  );
  // Offene Kopien an mehreren Adressen desselben Kindes: nur die der
  // ersten Adresse (stabil), bevorzugt einer aktiven ([active]: nicht
  // abgemeldet) – sonst fiele die Fristzeile ganz aus, wenn gerade die
  // erste Adresse neu angemeldet werden muss (Nachprüfung 05.12.26).
  bool on(String a) => active?.call(a) ?? true;
  final firstAddress = <String, String>{};
  for (final r in out) {
    final id = identity(r);
    final f = firstAddress[id];
    final better =
        f == null ||
        (on(r.address) && !on(f)) ||
        (on(r.address) == on(f) && r.address.compareTo(f) < 0);
    if (better) firstAddress[id] = r.address;
  }
  return [
    for (final r in out)
      if (firstAddress[identity(r)] == r.address) r,
  ];
}
