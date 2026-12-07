import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Elternadresse je Schule (Entwurf und Konzept 06.12.26, abgenommen):
/// Eltern prüfen nichts selbst und schreiben keine Schul-IT an. Eine
/// zentrale Statusliste je Schulnummer ([schoolStatusBase], kleiner Server)
/// sagt der App, was sie anbietet; die Geräte füllen sie mit ihren
/// Beobachtungen ([SchoolStatusService.report]).
///
/// Zustände:
/// - [SchoolMail.released]: an dieser Schule hat eine Anmeldung geklappt –
///   „Verbinden“ wie bisher.
/// - [SchoolMail.pending]: Microsoft-Schule, Freigabe fehlt – „in
///   Vorbereitung“, nichts zu tun.
/// - [SchoolMail.unknown]: noch nichts bekannt – freiwillig „Prüfen“.
/// - [SchoolMail.none]: von Hand festgelegt, die Schule hat kein
///   Microsoft-Postfach für Eltern – keine Zeile.
enum SchoolMail { unknown, pending, released, none }

/// Adresse des Statusdienstes. Leer: noch keiner – dann zählt nur, was
/// dieses Gerät selbst gesehen hat ([SchoolStatusStore]). Grenze: Ohne
/// Dienst erfährt ein Gerät nicht, dass eine andere Familie die Freigabe
/// schon festgestellt hat.
const schoolStatusBase =
    'https://schulkompass-schulstatus.rideguide-family-2026.workers.dev';

/// Meldung eines Geräts an den Statusdienst – nur Schulnummer,
/// Microsoft-Kennung der Schule und Ergebnis, nie Namen oder Adressen
/// (Konzept 06.12.26, Abschnitt Datenschutz).
enum SchoolReport {
  /// Anmeldung gescheitert, weil die Schule die App nicht freigegeben hat
  /// (AADSTS90094/90095/65001, mail_access.dart isMailConsentMissing).
  consentMissing('freigabe-fehlt'),

  /// Anmeldung geklappt.
  signedIn('angemeldet');

  const SchoolReport(this.wire);
  final String wire;
}

const schoolStatusKey = 'fork-mail/school-status';

SchoolMail? _parse(Object? v) => switch (v) {
  'pending' => SchoolMail.pending,
  'released' => SchoolMail.released,
  'none' => SchoolMail.none,
  'unknown' => SchoolMail.unknown,
  _ => null,
};

/// Zustand je Schulnummer auf dem Gerät. Zwei Quellen: die letzte Antwort
/// des Dienstes ('s', mit dem Zeitpunkt, seit dem der Dienst diesen Zustand
/// führt, 'z') und die eigene Beobachtung ('o', mit Zeit 'u').
///
/// Vorrang: „unbekannt“ vom Dienst überschreibt nie eine eigene Beobachtung
/// – sonst verlöre ein Gerät, dessen Meldung nicht ankam (offline,
/// Zeitlimit), sein selbst gesehenes Ergebnis (Prüfbefund 06.12.26).
/// Sonst gilt die jüngere Aussage, verglichen am Änderungszeitpunkt des
/// Dienstes, nicht an der Abrufzeit (jeder Abruf wäre sonst jünger als
/// jede Beobachtung). Ohne Änderungszeitpunkt gewinnt der Dienst: Er führt
/// die Meldungen aller Geräte zusammen.
///
/// Zusätzlich: Wann die Schule auf diesem Gerät zuerst „freigegeben“ wurde
/// ('r') – für die einmalige Zeile in der Sammelmeldung
/// ([schoolReadyDays]).
class SchoolStatusStore {
  const SchoolStatusStore(this.settings);
  final TypedSettings settings;

  Map<String, Map<String, dynamic>> _all() {
    try {
      final raw = settings.getString(schoolStatusKey);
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

  void _save(Map<String, Map<String, dynamic>> m) =>
      settings.setString(schoolStatusKey, m.isEmpty ? null : jsonEncode(m));

  static DateTime? _time(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  /// Gültiger Zustand der Schule [school] (Schulnummer).
  SchoolMail of(String school) {
    final e = _all()[school];
    if (e == null) return SchoolMail.unknown;
    final server = _parse(e['s']);
    final own = _parse(e['o']);
    if (server == null || server == SchoolMail.unknown) {
      return own ?? SchoolMail.unknown;
    }
    if (own == null) return server;
    final since = _time(e['z']);
    final tu = _time(e['u']);
    if (since == null || tu == null) return server;
    return tu.isAfter(since) ? own : server;
  }

  /// Seit wann die Schule auf diesem Gerät als freigegeben gilt; null =
  /// nicht freigegeben.
  DateTime? releasedSince(String school) =>
      of(school) == SchoolMail.released ? _time(_all()[school]?['r']) : null;

  /// Eigene Beobachtung (Prüfen, Anmelden). [now] für Tests.
  void observe(String school, SchoolMail status, {DateTime? now}) {
    if (school.isEmpty) return;
    final at = now ?? DateTime.now();
    final m = _all();
    final before = of(school);
    final e = m.putIfAbsent(school, () => {});
    e['o'] = status.name;
    e['u'] = at.toIso8601String();
    _save(m);
    _fixReleased(school, before, at);
  }

  /// Antwort des Dienstes; [since]: seit wann er diesen Zustand führt.
  void fromServer(
    String school,
    SchoolMail status, {
    DateTime? since,
    DateTime? now,
  }) {
    if (school.isEmpty) return;
    final at = now ?? DateTime.now();
    final m = _all();
    final before = of(school);
    final e = m.putIfAbsent(school, () => {});
    e['s'] = status.name;
    if (since != null) {
      e['z'] = since.toIso8601String();
    } else {
      e.remove('z');
    }
    _save(m);
    _fixReleased(school, before, at);
  }

  void _fixReleased(String school, SchoolMail before, DateTime now) {
    final m = _all();
    final e = m[school];
    if (e == null) return;
    final after = of(school);
    if (after == SchoolMail.released && before != SchoolMail.released) {
      e['r'] = now.toIso8601String();
    } else if (after != SchoolMail.released) {
      e.remove('r');
    }
    _save(m);
  }
}

/// Wie lange die Zeile „E-Mails der Schule jetzt verfügbar“ in der
/// Sammelmeldung steht, nachdem eine Schule freigegeben wurde – danach
/// bleibt der Hinweis nur im Kindblatt („Verbinden“).
const schoolReadyDays = 7;

/// Abruf und Meldungen beim Statusdienst. Fehler bleiben still: Der
/// Dienst ist Komfort, nie Voraussetzung (ohne ihn gilt die eigene
/// Beobachtung, [SchoolStatusStore]).
class SchoolStatusService {
  SchoolStatusService(this.store, {Dio? dio, this.base = schoolStatusBase})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          );

  final SchoolStatusStore store;
  final String base;
  final Dio _dio;

  /// Zustand der Schule [school] beim Dienst abfragen und merken; liefert
  /// den danach gültigen Zustand ([SchoolStatusStore.of]).
  Future<SchoolMail> refresh(String school) async {
    if (base.isEmpty || school.isEmpty) return store.of(school);
    try {
      final r = await _dio.get<Object>(
        '$base/status',
        queryParameters: {'schule': school},
      );
      final d = r.data;
      final s = d is Map ? _parse(d['zustand']) : null;
      final since = d is Map && d['seit'] is String
          ? DateTime.tryParse(d['seit'] as String)
          : null;
      if (s != null) store.fromServer(school, s, since: since);
    } catch (e) {
      debugPrint('Schulstatus nicht abrufbar: ${e.runtimeType}');
    }
    return store.of(school);
  }

  /// Beobachtung merken und melden. [tenant]: Microsoft-Kennung der
  /// Schule (aus [microsoftTenantOf]); ohne sie nur lokal.
  Future<void> report(
    String school,
    SchoolReport result, {
    String? tenant,
  }) async {
    store.observe(
      school,
      result == SchoolReport.signedIn
          ? SchoolMail.released
          : SchoolMail.pending,
    );
    if (base.isEmpty || school.isEmpty) return;
    try {
      await _dio.post<Object>(
        '$base/meldung',
        data: {'schule': school, 'tenant': ?tenant, 'ergebnis': result.wire},
      );
    } catch (e) {
      debugPrint('Schulstatus-Meldung fehlgeschlagen: ${e.runtimeType}');
    }
  }
}

/// Teil hinter dem @, klein; null bei offensichtlich ungültiger Adresse.
String? mailDomain(String address) {
  final a = address.trim().toLowerCase();
  final at = a.lastIndexOf('@');
  if (at <= 0 || at == a.length - 1) return null;
  final raw = a.substring(at + 1);
  // Umlaut-Domains (schule-müller.de) in die ASCII-Form „xn--…“
  // (Punycode, RFC 3492), wie DNS und Microsoft sie kennen – prozentkodiert
  // antwortete Microsoft womöglich mit 400, und das Blatt sagte fälschlich
  // „kann nicht abrufen“ (Prüfbefund 06.12.26). Grenze: keine volle
  // IDNA-Abbildung (nur Kleinschreibung); exotische Zeichen ergeben eine
  // Domain, die Microsoft nicht kennt – dann „kein Microsoft“.
  if (!RegExp(
    r'^[\p{L}\p{N}-]+(\.[\p{L}\p{N}-]+)+$',
    unicode: true,
  ).hasMatch(raw)) {
    return null;
  }
  final d = raw
      .split('.')
      .map(
        (l) => RegExp(r'^[a-z0-9-]+$').hasMatch(l) ? l : 'xn--${punycode(l)}',
      )
      .join('.');
  if (!RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$').hasMatch(d)) return null;
  return d;
}

/// Punycode-Kodierung eines Domain-Teils (RFC 3492, Abschnitt 6.3), ohne
/// das Präfix „xn--“.
String punycode(String input) {
  const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
  final cps = input.runes.toList();
  final out = StringBuffer();
  for (final c in cps) {
    if (c < 0x80) out.writeCharCode(c);
  }
  final basic = out.length;
  var h = basic;
  if (basic > 0) out.write('-');
  String digit(int d) => String.fromCharCode(d < 26 ? 0x61 + d : 0x30 + d - 26);
  int adapt(int delta, int numPoints, bool first) {
    var dd = first ? delta ~/ damp : delta ~/ 2;
    dd += dd ~/ numPoints;
    var k = 0;
    while (dd > ((base - tMin) * tMax) ~/ 2) {
      dd ~/= base - tMin;
      k += base;
    }
    return k + (base - tMin + 1) * dd ~/ (dd + skew);
  }

  var n = 128, delta = 0, bias = 72;
  while (h < cps.length) {
    final m = cps.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (m - n) * (h + 1);
    n = m;
    for (final c in cps) {
      if (c < n) delta++;
      if (c == n) {
        var q = delta;
        for (var k = base; ; k += base) {
          final t = k <= bias
              ? tMin
              : k >= bias + tMax
              ? tMax
              : k - bias;
          if (q < t) break;
          out.write(digit(t + (q - t) % (base - t)));
          q = (q - t) ~/ (base - t);
        }
        out.write(digit(q));
        bias = adapt(delta, h + 1, h == basic);
        delta = 0;
        h++;
      }
    }
    delta++;
    n++;
  }
  return out.toString();
}

/// Gehört die Domain [domain] zu einem Microsoft-Schulkonto (Entra)?
/// Liefert dessen Kennung (Tenant-ID), sonst null.
///
/// Über die öffentliche Anmelde-Beschreibung von Microsoft
/// (`/<domain>/v2.0/.well-known/openid-configuration`): Für eine Domain mit
/// Entra-Verzeichnis antwortet sie mit dem Aussteller, der die Kennung
/// enthält; sonst mit Fehler 400 („Tenant not found“). Übermittelt wird
/// nur die Domain, keine Adresse, keine Anmeldung (Konzept 06.12.26,
/// Hinweis im Prüfen-Blatt). Grenze: Netzfehler werfen weiter – der
/// Aufrufer zeigt dann „nicht erreichbar“, nicht „kein Microsoft“.
Future<String?> microsoftTenantOf(String domain, {Dio? dio}) async {
  final d =
      dio ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
  final Response<Object> r;
  try {
    r = await d.get<Object>(
      'https://login.microsoftonline.com/'
      '${Uri.encodeComponent(domain)}/v2.0/.well-known/openid-configuration',
    );
  } on DioException catch (e) {
    final code = e.response?.statusCode;
    if (code == 400 || code == 404) return null;
    rethrow;
  }
  final j = r.data is String ? jsonDecode(r.data! as String) : r.data;
  final issuer = j is Map ? j['issuer'] : null;
  if (issuer is! String) return null;
  final m = RegExp(
    r'login\.microsoftonline\.com/([0-9a-f-]{36})/',
  ).firstMatch(issuer);
  final tenant = m?[1];
  // Private Microsoft-Konten (outlook.com, hotmail.de …) antworten mit dem
  // gemeinsamen Verzeichnis für Privatkonten – das ist keine Schule, und
  // die App liest nur Schulkonten (ms_mail.dart, „organizations“).
  if (tenant == microsoftConsumerTenant) return null;
  return tenant;
}

/// Kennung des Microsoft-Verzeichnisses für private Konten (fest, von
/// Microsoft dokumentiert).
const microsoftConsumerTenant = '9188040d-6c67-4c5b-b112-36a304b66dad';
