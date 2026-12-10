import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

import 'mensa.dart' show mensaSameSite, mensaSiteKey;
import 'mensa_week.dart';

/// Zuletzt gelesene Essenswochen je Kind (`konto:kind`, MensaPage.owner),
/// geräteweit gespeichert.
///
/// Ursache (Wunsch 26.10.26): Die Heute-Karte soll das bestellte Essen
/// nennen und warnen, wenn für morgen nichts bestellt ist. Die Seite des
/// Caterers lässt sich nur mit der Anmeldung der eingebetteten Ansicht
/// lesen (meal_fetcher.dart); deshalb merkt sich die App das Ergebnis und
/// zeigt es, bis es erneuert ist.
///
/// Grenzen:
/// - Stand = letzter Abruf ([MealEntry.at]); ändert jemand die Bestellung
///   anderswo, sieht die App das erst beim nächsten Abruf (spätestens nach
///   [mealRefreshEvery] beim Öffnen von Heute).
/// - [MealEntry.unreadable]: Der letzte Versuch ließ sich nicht lesen
///   (anderer Caterer, abgemeldet); die gespeicherten Wochen bleiben, bis
///   [MealEntry.readAt] zu alt ist (mealStaleAfter).
class MealEntry {
  const MealEntry({
    required this.at,
    this.weeks = const [],
    this.unreadable = false,
    this.balance,
    DateTime? readAt,
  }) : _readAt = readAt;

  final DateTime? _readAt;

  /// Letztes erfolgreiches Lesen; [at] ist der letzte Versuch.
  ///
  /// Ursache (Prüfung 27.10.26): markUnreadable setzte [at] auf jetzt und
  /// behielt die alten Wochen – bei abgelaufener Anmeldung galt der alte
  /// Stand damit immer als frisch, und Heute wie die Sammelmeldung
  /// erinnerten an längst anderswo bestellte Tage (mealReminderDays).
  DateTime? get readAt => _readAt ?? (unreadable ? null : at);

  /// Guthaben beim letzten Abruf („18,00“); null = unbekannt.
  final String? balance;

  final DateTime at;
  final List<MealWeek> weeks;
  final bool unreadable;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    if (unreadable) 'unreadable': true,
    if (readAt case final r?) 'r': r.toIso8601String(),
    'balance': ?balance,
    'weeks': [for (final w in weeks) w.toJson()],
  };

  static MealEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return MealEntry(
      at: at,
      unreadable: j['unreadable'] == true,
      balance: j['balance'] as String?,
      readAt: DateTime.tryParse('${j['r']}'),
      weeks: [
        for (final w in (j['weeks'] as List? ?? const []))
          if (MealWeek.fromJson(w) case final x?) x,
      ],
    );
  }

  /// Tag [day] aus den gespeicherten Wochen; null = unbekannt.
  MealDay? dayOf(DateTime day) {
    for (final w in weeks) {
      for (final d in w.days) {
        if (d.day.year == day.year &&
            d.day.month == day.month &&
            d.day.day == day.day) {
          return d;
        }
      }
    }
    return null;
  }

  /// Ist in den gespeicherten Wochen etwas bestellt? Nur dann warnt Heute
  /// vor fehlender Bestellung – wer nie bestellt, bekommt keine tägliche
  /// Erinnerung (Abnahme 26.10.26).
  bool get ordersAtAll =>
      weeks.any((w) => w.days.any((d) => d.state == MealState.ordered));
}

const mealCacheKey = 'fork-mensa/weeks';

/// Wochentage (1 = Mo … 5 = Fr), an denen die Essens-Erinnerung gilt, je
/// Kind; fehlt der Eintrag, alle Schultage (Wunsch 27.10.26: „für alle
/// oder einzelne Wochentage deaktivieren“). Gilt für die Benachrichtigung
/// und den gelben Hinweis auf Heute.
const mealRemindKey = 'fork-mensa/remind';

const _allDays = {1, 2, 3, 4, 5};

Set<int> mealRemindDays(TypedSettings? s, String owner) {
  try {
    final raw = s?.getString(mealRemindKey);
    final v = raw == null ? null : jsonDecode(raw);
    final l = v is Map ? v[owner] : null;
    if (l is List)
      return {
        for (final x in l)
          if (x is int) x,
      };
  } catch (_) {}
  return _allDays;
}

void setMealRemindDays(TypedSettings s, String owner, Set<int> days) {
  Map<String, dynamic> all = {};
  try {
    final raw = s.getString(mealRemindKey);
    final v = raw == null ? null : jsonDecode(raw);
    if (v is Map<String, dynamic>) all = v;
  } catch (_) {}
  all[owner] = (days.toList()..sort());
  s.setString(mealRemindKey, jsonEncode(all));
}

/// Bestellfrist aus dem Hinweis der Seite („Bestellbar bis: 29.10.26
/// 08:30“); null, wenn die Seite keine nennt.
DateTime? mealDeadline(MealDay d) {
  final m = RegExp(
    r'bis:?\s*(\d{1,2})\.(\d{1,2})\.(\d{2,4}),?\s+(\d{1,2})[:.](\d{2})',
  ).firstMatch(d.note ?? '');
  if (m == null) return null;
  var y = int.parse(m[3]!);
  if (y < 100) y += 2000;
  return DateTime(
    y,
    int.parse(m[2]!),
    int.parse(m[1]!),
    int.parse(m[4]!),
    int.parse(m[5]!),
  );
}

DateTime _nextSchoolDay(DateTime d) {
  var x = DateTime(d.year, d.month, d.day + 1);
  while (x.weekday > DateTime.friday) {
    x = DateTime(x.year, x.month, x.day + 1);
  }
  return x;
}

/// Tage, für die jetzt an die Bestellung erinnert wird: noch offen
/// (MealState.open), Wochentag eingeschaltet, Kind bestellt überhaupt.
///
/// Zeitpunkt (Abnahme 27.10.26): Nennt die Seite eine Frist, nur wenn sie
/// in den nächsten 24 Stunden abläuft – bei einem Caterer der Familie endet sie um
/// 08:30 am Vortag, eine Erinnerung am Vortagnachmittag käme zu spät. Ohne
/// Frist: heute und die nächsten zwei Schultage. Grenze: Der Stand ist der
/// zuletzt gelesene (MealEntry.at).
List<DateTime> mealReminderDays(
  MealEntry? e,
  DateTime now, {
  Set<int> weekdays = _allDays,
}) {
  if (e == null || !e.ordersAtAll) return const [];
  // Nur mit frischem Stand (readAt): Älter als [mealStaleAfter] kann
  // anderswo längst bestellt sein – lieber keine Erinnerung als eine
  // falsche. Gilt gleich für Heute, App-Abgleich und Hintergrund.
  final read = e.readAt;
  if (read == null || now.difference(read) > mealStaleAfter) return const [];
  final today = DateTime(now.year, now.month, now.day);
  final second = _nextSchoolDay(_nextSchoolDay(today));
  final out = <DateTime>[];
  for (final w in e.weeks) {
    for (final d in w.days) {
      if (d.state != MealState.open) continue;
      if (!weekdays.contains(d.day.weekday)) continue;
      if (d.day.isBefore(today)) continue;
      final dl = mealDeadline(d);
      final due = dl != null
          ? now.isBefore(dl) && dl.difference(now) <= const Duration(hours: 24)
          : !d.day.isAfter(second);
      if (due) out.add(d.day);
    }
  }
  return out..sort();
}

/// Gemerkter Stand eines Kindes, soweit er zur eingetragenen Adresse
/// [address] gehört (mensaSameSite); null ohne Adresse oder wenn alle
/// gemerkten Wochen von einer anderen Seite stammen.
///
/// Ursache (Rückmeldung 01.11.26, Tablet): Eine kurz falsch eingetragene
/// Adresse (die des Geschwisters) hinterließ dessen Wochen unter dem Kind.
/// Das Löschen beim Ändern der Adresse (live_data.setMensaUrl, seit 9422)
/// erfasste Einträge aus älteren Versionen nicht, und „Essen“ zeigte die
/// Wochen ohne Prüfung der Seite. Jetzt zählen beim Anzeigen, Erinnern und
/// Bestellen nur Wochen der eingetragenen Seite. Grenze: Wochen ohne
/// Adresse (vor 9400 gelesen) gelten weiter.
MealEntry? mealEntryFor(MealEntry? e, String? address) {
  if (e == null || address == null) return null;
  final keep = [
    for (final w in e.weeks)
      if (w.url == null || mensaSameSite(address, w.url)) w,
  ];
  if (keep.length == e.weeks.length) return e;
  if (keep.isEmpty) return null;
  return MealEntry(
    at: e.at,
    weeks: keep,
    unreadable: e.unreadable,
    balance: e.balance,
    readAt: e.readAt,
  );
}

/// Adresse, von der aus die App die Wochen liest: die zuletzt gelesene
/// Wochenseite (MealWeek.url), sonst die eingetragene Adresse.
///
/// Ursache (Bildschirmfoto 27.10.26): Eingetragen ist oft die Startseite
/// des Caterers (Anmeldung). Nach der Anmeldung landet man dort auf einer
/// Hinweisseite; die Wochen kommen erst über „Kundenbereich“. Mit der
/// gemerkten Wochenseite (…/2026/46/) setzt mensaUrlForWeek die Woche
/// direkt ein. Grenze: Vor dem ersten erfolgreichen Lesen gilt die
/// eingetragene Adresse; dann hilft mealNavJs weiter.
///
/// Nur Wochenseiten desselben Caterers (Host wie [stored]). Ursache
/// (Rückmeldung 28.10.26, Tablet): Nach dem Ändern der Adresse auf einen
/// anderen Caterer öffnete „Essen“ weiter die gemerkte Wochenseite des
/// alten. Grenze: Wechselt ein Caterer selbst die Domain, gilt bis zum
/// nächsten Lesen die eingetragene Adresse.
String mealBaseUrl(String stored, MealEntry? e) {
  final host = Uri.tryParse(stored.trim())?.host ?? '';
  MealWeek? best;
  for (final w in e?.weeks ?? const <MealWeek>[]) {
    if (w.url == null) continue;
    if (host.isNotEmpty && Uri.tryParse(w.url!)?.host != host) continue;
    if (best == null || w.start.isAfter(best.start)) best = w;
  }
  return best?.url ?? stored;
}

/// Sucht auf einer Seite ohne Woche (Start- oder Hinweisseite) den Link
/// zur Essensbestellung („Essenbestellung“, „Speiseplan“, „Kundenbereich“,
/// „Menübestellung“), zuletzt einen Link, dessen Adresse „speiseplan“
/// enthält, und gibt seine Adresse zurück, sonst ''. Grenze: andere Wörter
/// erkennt es nicht.
const mealNavJs = r'''
(function () {
  var re = /(essen\s*bestellung|essenbestellung|essensbestellung|speiseplan|kundenbereich|men(ü|ue)\s*bestellung)/i;
  var as = document.querySelectorAll('a[href]');
  for (var k = 0; k < 3; k++) {
    for (var i = 0; i < as.length; i++) {
      var a = as[i], t = (a.textContent || '').trim();
      // Zuletzt: Link auf eine Speiseplan-Seite, auch mit anderem Text
      // (Übersicht nach der Anmeldung, Abrufverlauf 27.10.26).
      if (k === 2 ? !/speiseplan/i.test(a.getAttribute('href') || '') : !re.test(t)) continue;
      // Erst die direkte Bestellung, dann der Kundenbereich.
      if (k === 0 && /kundenbereich/i.test(t)) continue;
      var h = a.href || '';
      if (h.indexOf('http') === 0 && h.indexOf('#') !== h.length - 1) return h;
    }
  }
  return '';
})()
''';

/// Unter diesem Guthaben (Euro) warnt Heute „bitte Geld überweisen“
/// (Wunsch 27.10.26: „ab weniger als 15 EUR ein Hinweis“).
const mealLowBalance = 15.0;

/// Guthaben, wenn es unter [mealLowBalance] liegt und das Kind überhaupt
/// bestellt (sonst wäre der Hinweis Dauerrauschen); null sonst.
String? lowMealBalance(MealEntry? e) {
  final v = parseEuro(e?.balance);
  if (e == null || v == null || !e.ordersAtAll || v >= mealLowBalance) {
    return null;
  }
  return e.balance;
}

/// Älter als das (letztes erfolgreiches Lesen) erinnert die App nicht mehr
/// an offene Tage (mealReminderDays).
const mealStaleAfter = Duration(hours: 48);

/// Abruf nach so langer Zeit erneuern (beim Öffnen von Heute).
const mealRefreshEvery = Duration(hours: 3);

/// Gespeicherte Wochen aller Kinder direkt aus den Einstellungen lesen.
///
/// Für den Hintergrund (notify_task.dart): Dort darf [MealCache] nicht
/// gebunden werden – läuft der Abruf bei offener App im Haupt-Isolate,
/// hinge der Speicher danach an der schon geschlossenen Datenbank des
/// Hintergrund-Containers (unabhängige Prüfung 27.10.26).
Map<String, MealEntry> readMealEntries(TypedSettings s) {
  final out = <String, MealEntry>{};
  try {
    final raw = s.getString(mealCacheKey);
    final v = raw == null ? null : jsonDecode(raw);
    if (v is Map) {
      for (final e in v.entries) {
        if (MealEntry.fromJson(e.value) case final x?) out['${e.key}'] = x;
      }
    }
  } catch (_) {
    // Unlesbar – wie leer; der nächste Abruf schreibt neu.
  }
  return out;
}

/// Bestellen und Abbestellen in der App (MealOrderRunner) eingeschaltet?
///
/// Ursache (Prüfung auf Massentauglichkeit 03.11.26): Die App drückt dabei
/// unsichtbar die Knöpfe der Caterer-Seite – es geht um Geld, ein Umbau der
/// Seite träfe viele Familien zugleich, und die Nutzungsbedingungen der
/// Caterer sind ungeklärt. Für einen Rollout deshalb eine Testfunktion:
/// neu eingerichtet aus, „Bestellen“ öffnet dann die Seite des Caterers.
/// Grenze: Wer schon Essenswochen in der App hat (bisherige Nutzer), behält
/// sie eingeschaltet, bis er sie selbst ausschaltet.
const mealOrderInAppKey = 'fork-mensa/order-in-app';

bool mealOrderInApp(TypedSettings? s) => s?.getBool(mealOrderInAppKey) ?? false;

/// Voreinstellung einmal festlegen und merken (MealCache.attach): bisherige
/// Nutzer mit gelesenen Wochen an, neue aus. Sonst schaltete sich die
/// Funktion bei neuen Nutzern ein, sobald die erste Woche gelesen ist.
void settleMealOrderInApp(TypedSettings s) {
  try {
    if (s.getBool(mealOrderInAppKey) != null) return;
    s.setBool(mealOrderInAppKey, readMealEntries(s).isNotEmpty);
  } catch (_) {}
}

void setMealOrderInApp(TypedSettings s, bool on) =>
    s.setBool(mealOrderInAppKey, on);

/// Wer zuletzt auf welcher Seite eines Caterers angemeldet bzw. geöffnet
/// war (geräteweit, Host → `{owner, name}`; Schlüssel wie MensaPage).
///
/// Ursache (Prüfung 27.10.26): Alle eingebetteten Ansichten teilen einen
/// Cookie-Speicher. Haben Geschwister beim selben Caterer getrennte Konten,
/// las der unsichtbare Abruf für B die noch gültige Sitzung von A und
/// speicherte A's Woche unter B – und hätte auf A's Konto bestellt.
/// MealFetcher und MealOrderRunner prüfen deshalb diesen Eintrag.
const mensaLastKey = 'fork-mensa/last';

/// Einträge je Hauptdomain (mensaSiteKey). Ältere Einträge standen unter
/// dem genauen Host; liegen dort für eine Domain verschiedene Kinder (z. B.
/// mit und ohne „www.“), ist unklar, wer zuletzt angemeldet war – dann gilt
/// [_unknownOwner], das zu keinem Kind passt: Abruf meldet neu an, Bestellen
/// unterbleibt, bis jemand die Seite übernimmt.
const _unknownOwner = '?';

Map<String, dynamic> _readLast(TypedSettings? s) {
  try {
    final raw = s?.getString(mensaLastKey);
    final v = raw == null ? null : jsonDecode(raw);
    if (v is! Map<String, dynamic>) return {};
    final out = <String, dynamic>{};
    for (final e in v.entries) {
      final k = mensaSiteKey(e.key);
      final old = out[k];
      if (old is Map && e.value is Map && old['owner'] != e.value['owner']) {
        out[k] = {'owner': _unknownOwner, 'name': ''};
      } else {
        out[k] = e.value;
      }
    }
    return out;
  } catch (_) {
    return {};
  }
}

/// Gesetzt von [forgetMensaOwners]: Die eingebetteten Seiten gehörten
/// zuletzt einem Angebot der Schule – Wert ist das Konto, das sie
/// übernommen hat (claimPortalWeb). Ein Caterer ohne eigenen Eintrag gilt
/// dann für die Kinder ANDERER Konten als „unbekannt angemeldet“
/// ([_unknownOwner]) statt als frei.
const mensaForeignKey = 'fork-mensa/foreign-by';

/// Alle „zuletzt angemeldet“-Einträge vergessen – nach dem Leeren aller
/// Cookies durch ein Angebot der Schule (web_owner.dart claimPortalWeb,
/// Konto [by]). Ursache: Sonst hielte die Essensseite das alte Kind für
/// angemeldet, obwohl seine Anmeldung beim Caterer weg ist.
///
/// Danach gilt jeder Caterer für die Kinder anderer Konten als „unbekannt
/// angemeldet“ statt als frei ([mensaForeignKey]). Ursache (Prüfung
/// Stufe 3, 09.12.26): Meldete sich danach Kind B über die Angebote beim
/// Caterer an (Caterer ist zugleich Angebot der Schule), übernahm Kind A
/// beim Öffnen von „Essen“ die Sitzung, weil ein leerer Eintrag „gehört
/// dem, der zuerst liest“ hieß – Lesen und Bestellen liefen über B's
/// Konto. Mit „unbekannt“ leert der Abruf und meldet sich mit dem
/// hinterlegten Zugang neu an (meal_fetcher.dart), Bestellen unterbleibt
/// (meal_order.dart), die Essensseite zeigt „anderes Kind angemeldet“.
///
/// Nicht für das einzige Essenskind des übernehmenden Kontos
/// (Nachprüfung 09.12.26, Befund A2; Regel in [mensaLastOwner]): Galt es
/// für alle, leerte bei einem einzigen Kind jeder Essensabruf nach Moodle
/// oder den Angeboten alle Cookies – und das nächste Öffnen von Moodle
/// leerte wieder (forgetPortalWebOwner), im Kreis. Ohne hinterlegten Zugang liest „Heute“ das Essen erst wieder, wenn man
/// sich auf der Essensseite anmeldet.
void forgetMensaOwners(TypedSettings? s, {String? by}) {
  if (s == null) return;
  try {
    s.setString(mensaLastKey, null);
    s.setString(mensaForeignKey, by ?? _unknownOwner);
  } catch (_) {}
}

/// Kind, das zuletzt auf [host] war; null = unbekannt und frei;
/// [_unknownOwner] = unbekannt, aber womöglich von jemand anderem belegt.
///
/// [asker] („Konto:Kind“, LiveSnapshot.mensaOwner): Ein leerer Eintrag ist
/// nur frei, wenn das Konto, das die Seiten zuletzt übernommen hat
/// ([mensaForeignKey]), genau dieses eine Essenskind kennt
/// ([mensaOwnersKey]). Ursache (Nachprüfung 09.12.26): Geschwister hängen
/// im Schulportal meist an EINEM Elternkonto – „eigenes Konto = frei“
/// ließ dort die Übernahme der Sitzung wieder zu. Grenze: Ein Kind, das
/// sich auf diesem Gerät noch nie beim Caterer angemeldet hat, ist nicht
/// bekannt; bis dahin zählt das Konto als „ein Kind“.
String? mensaLastOwner(TypedSettings? s, String host, {String? asker}) {
  final e = _readLast(s)[mensaSiteKey(host)];
  if (e is Map) return e['owner'] as String?;
  try {
    final by = s?.getString(mensaForeignKey);
    if (by == null) return null;
    if (asker != null && by != _unknownOwner && asker.startsWith('$by:')) {
      final siblings = [
        for (final o in _readOwners(s))
          if (o != asker && o.startsWith('$by:')) o,
      ];
      if (siblings.isEmpty) return null;
    }
    return _unknownOwner;
  } catch (_) {}
  return null;
}

/// Essenskinder („Konto:Kind“), die sich auf diesem Gerät je beim Caterer
/// angemeldet haben ([setMensaLastOwner]); für [mensaLastOwner].
const mensaOwnersKey = 'fork-mensa/owners';

/// Essenskinder eines entfernten Kontos aus der Liste nehmen
/// (account_removal.dart). Ursache (Prüfung 10.12.26): Sonst zählte ein
/// Konto mit nur einem Kind weiter als „mit Geschwistern“, und
/// mensaLastOwner lieferte nach jedem Angebotsbesuch „unbekannt“.
void dropMensaOwnersOf(TypedSettings s, int localId) {
  try {
    final owners = _readOwners(s);
    final rest = [
      for (final o in owners)
        if (!o.startsWith('$localId:')) o,
    ];
    if (rest.length != owners.length) {
      s.setString(mensaOwnersKey, jsonEncode(rest));
    }
  } catch (_) {}
}

List<String> _readOwners(TypedSettings? s) {
  try {
    final v = jsonDecode(s?.getString(mensaOwnersKey) ?? '[]');
    return v is List ? [for (final o in v) '$o'] : const [];
  } catch (_) {
    return const [];
  }
}

/// Name des Kindes, das zuletzt auf [host] war ('' = unbekannt).
String mensaLastName(TypedSettings? s, String host) {
  final e = _readLast(s)[mensaSiteKey(host)];
  return e is Map ? '${e['name'] ?? ''}' : '';
}

void setMensaLastOwner(
  TypedSettings? s,
  String host,
  String owner, {
  String? name,
}) {
  if (s == null) return;
  final last = _readLast(s);
  final key = mensaSiteKey(host);
  final old = last[key];
  last[key] = {
    'owner': owner,
    'name':
        name ??
        (old is Map && old['owner'] == owner ? '${old['name'] ?? ''}' : ''),
  };
  try {
    s.setString(mensaLastKey, jsonEncode(last));
    final owners = _readOwners(s);
    if (owner != _unknownOwner && !owners.contains(owner)) {
      // Höchstens 20 – genug für jede Familie, begrenzt den Eintrag.
      final next = [...owners, owner];
      s.setString(
        mensaOwnersKey,
        jsonEncode(next.sublist(next.length > 20 ? next.length - 20 : 0)),
      );
    }
  } catch (_) {}
}

/// Gemeinsamer Speicher; [attach] einmal mit den geräteweiten Einstellungen.
class MealCache {
  MealCache._();
  static final instance = MealCache._();

  TypedSettings? _settings;

  /// Geräteweite Einstellungen, an die der Speicher gebunden ist
  /// (z. B. für mealRemindDays).
  TypedSettings? get settings => _settings;

  /// Demo (demo_meals.dart): fester Stand für jedes Kind, nichts wird
  /// gespeichert oder neu gelesen. null = echte Daten.
  MealEntry Function(String owner)? demo;

  final notifier = ValueNotifier<Map<String, MealEntry>>(const {});

  /// Kinder, deren Woche Heute gleich neu lesen soll (MealRefresh), auch
  /// wenn der letzte Versuch frisch ist. Ursache (unabhängige Prüfung
  /// 02.11.26): Nach dem Hinterlegen eines Zugangs bei gleicher Adresse
  /// las Heute bis zum Neustart nicht neu (MealRefresh._tried).
  final refreshRequests = ValueNotifier<Set<String>>(const {});

  void requestRefresh(String owner) =>
      refreshRequests.value = {...refreshRequests.value, owner};

  void takeRefresh(String owner) => refreshRequests.value = {
    for (final o in refreshRequests.value)
      if (o != owner) o,
  };

  void attach(TypedSettings s) {
    if (identical(s, _settings)) return;
    _settings = s;
    settleMealOrderInApp(s);
    final out = readMealEntries(s);
    // Aufruf aus initState (MealRefresh, MealWeekPage) fällt in den Aufbau;
    // Heute hört auf [notifier] – erst nach dem Bild melden, sonst
    // „setState() called during build“ (Demo-Test 27.10.26).
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => notifier.value = out,
      );
    } else {
      notifier.value = out;
    }
  }

  /// Nach einer Einstellungsänderung (z. B. Erinnerungstage) Heute neu
  /// aufbauen lassen, ohne die Daten zu ändern.
  void touch() => notifier.value = {...notifier.value};

  MealEntry? of(String owner) => demo?.call(owner) ?? notifier.value[owner];

  /// Wie [of], aber nur Wochen der eingetragenen Seite [address]
  /// (mealEntryFor). Demo: unverändert (erfundene Adressen).
  MealEntry? ofSite(String owner, String? address) => address == null
      ? null
      : demo != null
      ? of(owner)
      : mealEntryFor(of(owner), address);

  /// Neue Wochen übernehmen: gleiche Woche ersetzt, höchstens drei Wochen
  /// (die jüngsten) je Kind.
  ///
  /// Stammen die neuen Wochen von einer anderen Seite als die gemerkten
  /// (mensaSameSite), ersetzen sie diese samt Guthaben, statt sich mit ihnen
  /// zu mischen (Rückmeldung 01.11.26, siehe mealEntryFor).
  void put(String owner, List<MealWeek> weeks, {DateTime? at}) {
    final old = of(owner);
    final site = weeks.map((w) => w.url).nonNulls.firstOrNull;
    bool same(MealWeek w) =>
        site == null || w.url == null || mensaSameSite(site, w.url);
    final foreign = old?.weeks.any((w) => !same(w)) ?? false;
    final byStart = <DateTime, MealWeek>{
      for (final w in old?.weeks ?? const <MealWeek>[])
        if (same(w)) w.start: w,
      for (final w in weeks) w.start: w,
    };
    final keep = byStart.values.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    final when = at ?? DateTime.now();
    _store(
      owner,
      MealEntry(
        at: when,
        readAt: when,
        balance:
            [
              for (final w in weeks)
                if (w.balance != null) w.balance!,
            ].lastOrNull ??
            (foreign ? null : old?.balance),
        weeks: (keep.take(3).toList()
          ..sort((a, b) => a.start.compareTo(b.start))),
      ),
    );
  }

  /// Gespeicherte Wochen eines Kindes verwerfen – beim Wechsel des
  /// Caterers (live_data.setMensaUrl). Ursache (Rückmeldung 28.10.26):
  /// Speiseplan, Guthaben und Erinnerungen des alten Caterers blieben
  /// sonst stehen, bis der neue einmal gelesen war.
  void forget(String owner) {
    if (demo != null || !notifier.value.containsKey(owner)) return;
    final next = {...notifier.value}..remove(owner);
    notifier.value = next;
    try {
      _settings?.setString(
        mealCacheKey,
        jsonEncode({for (final x in next.entries) x.key: x.value.toJson()}),
      );
    } catch (_) {}
  }

  /// Seite ließ sich nicht lesen; gespeicherte Wochen bleiben erhalten.
  void markUnreadable(String owner, {DateTime? at}) => _store(
    owner,
    MealEntry(
      at: at ?? DateTime.now(),
      weeks: of(owner)?.weeks ?? const [],
      unreadable: true,
      balance: of(owner)?.balance,
      readAt: of(owner)?.readAt,
    ),
  );

  void _store(String owner, MealEntry e) {
    if (demo != null) return;
    final next = {...notifier.value, owner: e};
    notifier.value = next;
    try {
      _settings?.setString(
        mealCacheKey,
        jsonEncode({for (final x in next.entries) x.key: x.value.toJson()}),
      );
    } catch (_) {}
  }

  @visibleForTesting
  void reset() {
    _settings = null;
    notifier.value = const {};
  }
}

/// Alles zum Essen eines entfernten Kontos [localId] vergessen: Wochen
/// (MealCache), Erinnerungstage, „zuletzt angemeldet“ und – über
/// [forgetLogin] – die gemerkten Caterer-Zugänge je Kind ([kids], dazu
/// immer '' für Schülerkonten bzw. noch nicht geladene Kinder).
///
/// Ursache (Sicherheitsprüfung 03.11.26): removeAccountFromDevice löschte
/// Portal-Passwort, Dateien und Cookies, aber nicht die Caterer-Zugänge
/// (`fork-mensa-login/konto:kind` im Keystore) – auf weitergegebenen oder
/// geteilten Geräten blieben sie verwaist liegen. Grenze: Der Keystore lässt
/// sich nicht nach Präfix durchsuchen; Kinder, deren Schlüssel weder in der
/// Adressliste noch im MealCache stehen, findet die App nicht.
Future<void> forgetMealAccount(
  TypedSettings? shared,
  int localId, {
  Iterable<String> kids = const [],
  required Future<void> Function(String owner) forgetLogin,
}) async {
  final prefix = '$localId:';
  final owners = <String>{
    '$prefix',
    for (final k in kids) '$prefix$k',
    for (final o in MealCache.instance.notifier.value.keys)
      if (o.startsWith(prefix)) o,
  };
  for (final o in owners) {
    MealCache.instance.forget(o);
    await forgetLogin(o);
  }
  if (shared == null) return;
  try {
    final raw = shared.getString(mealRemindKey);
    final v = raw == null ? null : jsonDecode(raw);
    if (v is Map<String, dynamic>) {
      v.removeWhere((k, _) => k.startsWith(prefix));
      shared.setString(mealRemindKey, jsonEncode(v));
    }
  } catch (_) {}
  try {
    final last = _readLast(shared)
      ..removeWhere(
        (_, e) => e is Map && '${e['owner'] ?? ''}'.startsWith(prefix),
      );
    shared.setString(mensaLastKey, jsonEncode(last));
  } catch (_) {}
  dropMensaOwnersOf(shared, localId);
}
