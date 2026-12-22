import 'package:lanis/bridge/login_telemetry.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import 'package:lanis/bridge/lanis_bootstrap.dart' show bootstrapOverrides;

import '../../error_log.dart';
import '../../portal_fault.dart';
import '../../kid_colors.dart';
import '../../login_guard.dart';
import '../../l10n/l10n.dart';
import '../kid_chips.dart';
import '../kit.dart';
import 'live_data.dart';

/// Ein Konto der Familie mit seinem geladenen Stand.
///
/// [container] ist null für das aktive Konto (App-ProviderScope); weitere
/// Konten haben einen eigenen Container ([FamilyScope]).
class FamilyMember {
  const FamilyMember({
    required this.accountId,
    required this.snapshot,
    required this.colorIndex,
    this.container,
  });

  final int accountId;
  final LiveSnapshot snapshot;
  final int colorIndex;
  final ProviderContainer? container;

  bool get active => container == null;

  /// [child] mit den Providern und Daten dieses Kontos. Ursache: Bestehende
  /// Seiten (Unterricht, Nachrichten, Krankmeldung, Kursseite, Unterhaltung)
  /// lesen Parser und Sitzung über `ref` und den Stand über [LiveData]; mit
  /// diesem Rahmen arbeiten sie unverändert für jedes Konto.
  ///
  /// Der Stand kommt bei jedem Aufbau neu aus [FamilyData] (dasselbe Konto
  /// über [accountId]), nicht der beim Öffnen. Ursache (Rückmeldung
  /// 20.10.26): Eine so geöffnete Seite – Archiv „Erledigte Hausaufgaben“,
  /// Kursseite – behielt den Stand vom Öffnen; nach „Wieder offen“ blieb die
  /// Zeile stehen, obwohl gespeichert war. Grenze: Ohne [FamilyData] über
  /// der Seite (Vollbild über dem Navigator der App) bleibt es beim Stand
  /// vom Öffnen.
  ///
  /// Auch der Container kommt aus dem aktuellen Stand ([FamilyData]), nicht
  /// der beim Öffnen. Ursache (Prüfung 27.10.26): Nach einem Kontowechsel
  /// (Einstellungen → Konten) ist das bisher weitere Konto B aktiv, sein
  /// Familien-Container ist entsorgt (_FamilyScopeState._drop). Eine noch offene Unterseite von B las weiter diesen Container –
  /// Absturz „disposed container“. Jetzt liest sie den App-Container, sobald
  /// B aktiv ist. Ein Wechsel des Containers baut die Seite neu auf
  /// ([ObjectKey]), damit kein `ref` am alten Container hängen bleibt.
  /// Grenze: Fehlt das Konto in [FamilyData] (gelöscht, noch nicht geladen),
  /// bleibt es beim Stand vom Öffnen; die offenen Unterseiten schließt
  /// PreviewShell beim Kontowechsel ohnehin (_AccountSwitchWatch).
  Widget scope(Widget child) {
    return Builder(
      builder: (context) {
        final current =
            FamilyData.of(
              context,
            ).where((m) => m.accountId == accountId).firstOrNull ??
            this;
        final data = LiveData(
          snapshot: current.snapshot,
          child: _MemberMarker(member: current, child: child),
        );
        final c = current.container;
        return KeyedSubtree(
          key: ObjectKey(c),
          child: c == null
              ? data
              : UncontrolledProviderScope(container: c, child: data),
        );
      },
    );
  }

  /// Konto, in dessen Rahmen [context] liegt (null = aktives Konto ohne
  /// Rahmen).
  static FamilyMember? around(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_MemberMarker>()?.member;
}

/// Merkt sich das Konto eines [FamilyMember.scope] für neu geöffnete Seiten.
///
/// Ursache: Eine Seite, die man aus „Unterricht“ eines weiteren Kontos
/// öffnet, liegt im Navigator des Reiters – und der hängt am Rahmen des
/// AKTIVEN Kontos. Ohne erneuten Rahmen (nav.dart, pushInTab/pushFullScreen)
/// läsen Unterhaltung oder Abgabe die Sitzung des falschen Kontos.
class _MemberMarker extends InheritedWidget {
  const _MemberMarker({required this.member, required super.child});

  final FamilyMember member;

  @override
  bool updateShouldNotify(_MemberMarker old) => old.member != member;
}

/// Alle Konten des Geräts, aktives zuerst nach Kontoreihenfolge sortiert.
class FamilyData extends InheritedWidget {
  const FamilyData({
    super.key,
    required this.members,
    required super.child,
    this.selectedAccount,
    this.onSelect,
    this.showAll = true,
    this.onSelectAll,
    this.failures = const [],
    this.onRetry,
  });

  final List<FamilyMember> members;

  /// Weitere Konten, deren Anmeldung fehlschlug (Passwort abgelehnt, Sperre
  /// des Portals, keine Verbindung …), mit „Erneut versuchen“ ([onRetry]).
  /// Ursache (Rückmeldung 19.10.26): Vorher fehlte ein solches Kind einfach,
  /// ohne Hinweis.
  final List<FamilyFailure> failures;
  final void Function(int accountId)? onRetry;

  /// Gewähltes Kind (Konto) für Kalender, Unterricht, Nachrichten und Mehr –
  /// EINE Wahl für alle Reiter. Ursache (Rückmeldung 17.10.26): Jeder
  /// Bereich merkte sich seine eigene Wahl; nach dem Reiterwechsel stand
  /// wieder das erste Kind da. Grenze: gilt bis zum Neustart der App.
  final int? selectedAccount;
  final void Function(int accountId)? onSelect;

  /// „Alle“ gewählt – gilt für jeden Bereich, der „Alle“ anbietet (Heute,
  /// Unterricht, Nachrichten, Kalender-Termine); Bereiche ohne „Alle“
  /// zeigen dann [selectedAccount] bzw. das erste Kind. Wer ein Kind wählt
  /// ([onSelect]), beendet „Alle“ überall. Ursache (Rückmeldung 20.10.26):
  /// „Alle“ merkte sich jeder Bereich selbst und begann neu mit „Alle“ –
  /// beim Reiterwechsel sprang die Wahl zwischen „Alle“ und den Kindern.
  final bool showAll;
  final VoidCallback? onSelectAll;

  /// Leer, solange nichts geladen ist (oder in Tests ohne Familie).
  static List<FamilyMember> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FamilyData>()?.members ??
      const [];

  static FamilyData? scopeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FamilyData>();

  @override
  bool updateShouldNotify(FamilyData old) => true;
}

/// Lädt neben dem aktiven Konto alle weiteren Konten des Geräts und stellt
/// sie als [FamilyData] bereit.
///
/// Ursache (Rückmeldung 17.10.26): Mit zwei Konten (Elternkonto Schule A,
/// Schülerkonto Schule B) zeigte die App nur das zuletzt angelegte; das
/// andere war nur über „Konto wechseln“ erreichbar. Gewünscht ist eine
/// gemeinsame Ansicht aller Kinder.
///
/// Wie: liblanis führt je ProviderContainer genau ein angemeldetes Konto
/// (activeAccountProvider/sessionProvider). Für jedes weitere Konto entsteht
/// ein eigener Container mit derselben Datenbank (eine Verbindung,
/// lanisDatabaseProvider.overrideWithValue) und eigener Sitzung samt
/// Cookie-Speicher (LanisSession.jar). Darin läuft ein unsichtbares
/// [LiveDataScope] – dieselbe Ladelogik wie für das aktive Konto.
///
/// Grenze: Jedes Konto meldet sich beim Start selbst an (einige Sekunden
/// mehr); scheitert die Anmeldung (Passwort geändert, offline), fehlt dieses
/// Kind in den Ansichten. Stattdessen steht es in [FamilyData.failures] mit
/// „Erneut versuchen“ ([FamilyData.onRetry]); nur unerwartete Fehler kommen
/// ins Fehlerprotokoll („family“).
class FamilyScope extends ConsumerStatefulWidget {
  const FamilyScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FamilyScope> createState() => _FamilyScopeState();
}

/// Fehlgeschlagene Anmeldung eines weiteren Kontos.
class FamilyFailure {
  const FamilyFailure({required this.account, required this.error});

  final AccountSummary account;
  final Object error;
}

class _FamilyScopeState extends ConsumerState<FamilyScope> {
  final _containers = <int, ProviderContainer>{};

  /// Konten, deren Anmeldung fehlschlug – bis „Erneut versuchen“ kein neuer
  /// Versuch. Ursache (Fund 19.10.26): Ein fehlgeschlagenes Konto fiel aus
  /// [_containers] und galt beim nächsten Aufbau (der ständig vorkommt)
  /// wieder als neu – die App meldete sich in schneller Folge immer wieder
  /// falsch an, und das Portal sperrte das Konto mit wachsender Wartezeit,
  /// auch für die Webseite.
  final _failed = <int, Object>{};
  final _hosts = <int, Widget>{};
  final _snaps = <int, LiveSnapshot>{};
  int? _selected;

  /// „Alle“ (FamilyData.showAll); zu Beginn an wie bisher je Bereich.
  bool _all = true;

  @override
  void initState() {
    super.initState();
    // Farbe in den Einstellungen gewählt oder Eingaben übernommen.
    settingsRevision.addListener(_onSettings);
  }

  void _onSettings() {
    _colors = null;
    if (mounted) setState(() {});
  }

  /// Farben je Konto, zuletzt gelesen für [_colorsFor] (Kontonummern in
  /// Reihenfolge). Ursache (Prüfung 27.10.26): build las sie bei JEDEM
  /// Aufbau synchron aus der Datenbank (ein SELECT je Konto) – und gebaut
  /// wird bei jeder Änderung eines Kontos ([_report]). Neu gelesen wird
  /// nur, wenn sich die Konten ändern oder eine Farbe gewählt bzw. Eingaben
  /// übernommen wurden ([settingsRevision], settings_page.dart und
  /// device_transfer_page.dart zählen hoch). Grenze: Wer die Farbe an
  /// [settingsRevision] vorbei speichert, sieht sie erst nach dem nächsten
  /// Kontowechsel.
  Map<int, int>? _colors;
  List<int> _colorsFor = const [];

  Map<int, int> _colorsOf(List<int> ids) {
    final cached = _colors;
    if (cached != null && listEquals(ids, _colorsFor)) return cached;
    final db = ref.read(lanisDatabaseProvider);
    final assigned = assignKidColors(ids, {
      for (final id in ids) id: storedKidColor(TypedSettings.account(db, id)),
    });
    for (final e in assigned.fresh.entries) {
      storeKidColor(TypedSettings.account(db, e.key), e.value);
    }
    _colorsFor = ids;
    return _colors = assigned.colors;
  }

  @override
  void dispose() {
    settingsRevision.removeListener(_onSettings);
    // Ohne Abmelden (Entscheidung 11.12.26, _drop). Ursache (Prüfbefund 9567): Die
    // Familie wird auch abgebaut, wenn die App zur Anmeldung zurückspringt
    // (auth_redirect.dart → /startup); dann ging für jedes weitere Kind
    // `logout=all` hinaus – womöglich auch an andere Handys mit demselben
    // Konto –, und gleich danach meldete die neue Familie es wieder an.
    // Grenze: Beim Schließen der App läuft dispose meist gar nicht; die
    // Cookies liegen nur im Speicher.
    for (final id in [..._containers.keys]) {
      _drop(id);
    }
    super.dispose();
  }

  /// Container eines Kontos freigeben – ohne Abmelden im Portal.
  ///
  /// Ursache (Entscheidung 11.12.26): `logout=all` beendete womöglich
  /// dasselbe Konto auf anderen Handys der Familie (geteilte Schülerkonten);
  /// ist das Konto gerade zum aktiven geworden, hätte es auch die neue
  /// Sitzung der App treffen können. Vorher meldete _drop gelöschte Konten
  /// ab (bis 9567 auch beim Abbau der Familie). Grenze: Die Sitzung
  /// bleibt im Portal gültig, bis sie dort abläuft; ihr Cookie liegt nur im
  /// Speicher und ist mit dem Container weg.
  void _drop(int id) {
    final c = _containers.remove(id);
    _hosts.remove(id);
    _snaps.remove(id);
    c?.dispose();
  }

  /// Erneut anmelden (Knopf): auf ausdrücklichen Wunsch, darf also auch ein
  /// schon abgelehntes Passwort noch einmal versuchen (login_guard.dart).
  void _retry(int id) {
    setState(() => _failed.remove(id));
    _start(id, user: true);
  }

  Future<void> _start(int id, {bool user = false}) async {
    final c = ProviderContainer(
      overrides: [
        ...bootstrapOverrides,
        lanisDatabaseProvider.overrideWithValue(
          ref.read(lanisDatabaseProvider),
        ),
      ],
    );
    _containers[id] = c;
    final db = ref.read(lanisDatabaseProvider);
    try {
      final before = (await db.getAccount(id))?.lastLogin;
      await c.read(activeAccountProvider.notifier).select(id);
      final account = c.read(activeAccountProvider);
      // Login-Link einer eben bestandenen Passwort-Prüfung einlösen
      // (changeAccountPassword → „Erneut versuchen“), statt sich ein zweites
      // Mal anzumelden. Ursache (Prüfung 27.10.26, Befund 9). Grenze: sonst
      // (Start, späteres Erneut versuchen) keiner – eigene Anmeldung.
      // Nur bei „Erneut versuchen“ (user) – beim Hinzufügen eines Kontos
      // startet dieser Container parallel zur Anmeldung der App und nahm ihr
      // den Link weg (Prüfung 28.10.26); dann meldete sich die App selbst an.
      final url = user ? takeLoginUrl(id) : null;
      await guardedLogin(
        TypedSettings.account(db, id),
        account?.password ?? '',
        () => authenticateWithLoginTelemetry(
          c.read(sessionProvider.notifier),
          withLoginUrl: url,
        ),
        userInitiated: user,
      );
      // Anmelden setzt last_login; die App startet mit dem Konto mit dem
      // jüngsten Wert (getPreferredStartupAccount). Ohne Zurücksetzen wäre
      // nach jedem Start ein anderes Konto „aktiv“ (Einstellungen, Abmelden).
      // Nicht, wenn das Konto inzwischen aktiv ist (Container verworfen):
      // Dann hat die App es eben selbst angemeldet, und ihr frischer Wert
      // muss bleiben (Prüfung 27.10.26).
      if (_containers[id] == c) await restoreLastLogin(db, id, before);
    } catch (e, st) {
      // Während der Anmeldung zum aktiven Konto geworden (build → _drop):
      // Der Fehler ist dann nur „Container entsorgt“ (StateError) – weder
      // Protokoll noch Fehlschlag. Ursache (Prüfung 27.10.26): Er stand als
      // „family“-Fehler im Bericht, und das Kind galt als nicht angemeldet.
      if (_containers[id] != c) return;
      // Nur unerwartete Fehler ins Protokoll – wie beim Hauptkonto
      // (AuthController._recordUnexpected). Ursache (Fehlerbericht 26.10.26:
      // „family · WrongCredentialsException“): Ein abgelehntes Passwort oder
      // eine Störung des Portals ist kein Fehler der App und stand trotzdem
      // als „Problem erkannt“ im Bericht.
      if (portalFault(e).kind == FaultKind.other) {
        ErrorLog.instance.record('family', e, st);
      }
      _containers.remove(id);
      c.dispose();
      if (mounted) setState(() => _failed[id] = e);
      return;
    }
    if (!mounted || _containers[id] != c) {
      c.dispose();
      return;
    }
    setState(() {
      _hosts[id] = UncontrolledProviderScope(
        container: c,
        child: LiveDataScope(child: _Report(onSnapshot: (s) => _report(id, s))),
      );
    });
  }

  void _report(int id, LiveSnapshot s) {
    if (!mounted || !_containers.containsKey(id)) return;
    final old = _snaps[id];
    // Gleiche Daten: kein Neuaufbau der ganzen Familie. Ursache (Prüfung
    // 27.10.26): LiveDataScope baut bei jedem Aufbau einen neuen
    // LiveSnapshot – `identical` traf nie zu. Grenze: Jede echte Änderung
    // (neuer Feed-Stand, Eingabe) baut weiterhin alles neu.
    if (old != null && sameLiveData(old, s)) return;
    setState(() => _snaps[id] = s);
  }

  @override
  Widget build(BuildContext context) {
    // .value statt asData: Beim Neuladen der Kontoliste (nach jeder
    // Anmeldung, Session.authenticate) bleibt der alte Stand sichtbar –
    // sonst würden kurz alle weiteren Konten verworfen und neu angemeldet.
    final loaded = ref.watch(accountsProvider).value;
    final accounts = loaded ?? const <AccountSummary>[];
    final activeId = ref.watch(activeAccountProvider)?.localId;
    final others = {
      for (final a in accounts)
        if (a.localId != activeId) a.localId,
    };
    // Nicht mehr benötigte Container (gelöscht oder jetzt aktiv) freigeben,
    // neue anstoßen – nach dem Bauen, nie währenddessen.
    final stale = _containers.keys.where((id) => !others.contains(id)).toList();
    final fresh = others
        .where((id) => !_containers.containsKey(id) && !_failed.containsKey(id))
        .toList();
    // Fehlschläge vergessen, wenn das Konto weg oder jetzt aktiv ist.
    _failed.removeWhere((id, _) => !others.contains(id));
    if (loaded != null && (stale.isNotEmpty || fresh.isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final id in stale) {
          _drop(id);
        }
        for (final id in fresh) {
          if (!_containers.containsKey(id)) _start(id);
        }
        if (stale.isNotEmpty) setState(() {});
      });
    }

    final main = LiveData.of(context);
    final members = <FamilyMember>[];
    // Reihenfolge und Farbe nach Anlage des Kontos (localId), nicht nach
    // der Kontoliste: Die sortiert nach letzter Anmeldung (liblanis
    // listAccounts) – nach dem Wechseln tauschten die Kinder Platz und Farbe
    // (Bildschirmfoto 17.10.26). Auch nicht nach Ladereihenfolge.
    final ordered = [...accounts]
      ..sort((a, b) => a.localId.compareTo(b.localId));
    // Feste Farbe je Konto (kid_colors.dart); neue Konten bekommen die erste
    // freie und behalten sie.
    final colors = _colorsOf([for (final a in ordered) a.localId]);
    for (final a in ordered) {
      final color = colors[a.localId]!;
      if (a.localId == activeId) {
        if (main != null) {
          members.add(
            FamilyMember(
              accountId: a.localId,
              snapshot: main,
              colorIndex: color,
            ),
          );
        }
      } else if (_snaps[a.localId] case final s?) {
        members.add(
          FamilyMember(
            accountId: a.localId,
            snapshot: s,
            colorIndex: color,
            container: _containers[a.localId],
          ),
        );
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        FamilyData(
          members: members,
          selectedAccount: _selected,
          onSelect: (id) => setState(() {
            _selected = id;
            _all = false;
          }),
          showAll: _all,
          onSelectAll: () => setState(() => _all = true),
          failures: [
            for (final a in ordered)
              if (_failed[a.localId] case final e?)
                FamilyFailure(account: a, error: e),
          ],
          onRetry: _retry,
          child: widget.child,
        ),
        // Zwischengespeicherte Widgets: Ein Neuaufbau hier baut die weiteren
        // Konten nicht neu (sonst neuer Stand → _report → Neuaufbau …).
        // Mit Schlüssel je Konto. Ursache (Prüfbefund 12.12.26): Ohne ihn
        // ordnete Flutter nach Position zu – wurde ab drei Konten ein
        // mittleres entfernt, lief der Lade-Zustand von Kind X für Kind Y
        // weiter (Fehler von X erschienen bei Y).
        for (final e in _hosts.entries)
          KeyedSubtree(
            key: ValueKey('host-${e.key}'),
            child: Offstage(child: e.value),
          ),
      ],
    );
  }
}

/// Meldet den Stand eines weiteren Kontos nach oben.
class _Report extends StatelessWidget {
  const _Report({required this.onSnapshot});

  final void Function(LiveSnapshot s) onSnapshot;

  @override
  Widget build(BuildContext context) {
    final s = LiveData.of(context);
    if (s != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onSnapshot(s));
    }
    return const SizedBox.shrink();
  }
}

/// Bei mehreren Konten: Auswahl des Kindes oben, darunter [builder] im
/// Rahmen dieses Kontos ([FamilyMember.scope]). Für Bereiche, die je Kind
/// getrennt bleiben (Unterricht, Nachrichten, Mehr).
///
/// Ursache: Kurse und Unterhaltungen zweier Schulen in einer Liste wären
/// unübersichtlich, und Schreiben braucht ohnehin ein Konto. Die Wahl
/// (Kind oder „Alle“) gilt für alle Bereiche gemeinsam (FamilyData).
/// Grenze: bis zum Neustart.
class FamilySwitch extends StatefulWidget {
  const FamilySwitch({super.key, required this.child, this.kidName, this.all});

  /// Seite mit echten Daten (liest LiveData.of und ref).
  final Widget child;

  /// Ansicht über alle Kinder (Pille „Alle“ vorn, voreingestellt); null =
  /// nur einzelne Kinder. Ursache (Wunsch 18.10.26, Nachrichten): Wer
  /// mehrere Kinder hat, will neue Nachrichten an einer Stelle sehen. Die
  /// Wahl „Alle“ ist Teil der gemeinsamen Kindwahl (FamilyData.showAll).
  final Widget Function(BuildContext context, List<FamilyMember> members)? all;

  /// Name eines Kontos für die Auswahl (Standard: Vorname aus dem Stand).
  final String Function(FamilyMember m)? kidName;

  @override
  State<FamilySwitch> createState() => _FamilySwitchState();
}

class _FamilySwitchState extends State<FamilySwitch> {
  /// Nur ohne FamilyScope (Tests): eigene Wahl.
  int? _account;
  late bool _ownAll = widget.all != null;

  @override
  Widget build(BuildContext context) {
    final scope = FamilyData.scopeOf(context);
    final members = scope?.members ?? const <FamilyMember>[];
    if (members.length < 2) return widget.child;
    final shared = scope?.onSelect != null;
    // „Alle“ gemeinsam für alle Bereiche (FamilyData.showAll), nur hier
    // angeboten, wenn der Bereich eine Ansicht dafür hat.
    final all =
        widget.all != null &&
        (shared && scope?.onSelectAll != null ? scope!.showAll : _ownAll);
    final wanted = shared ? scope?.selectedAccount : _account;
    final sel =
        members.where((m) => m.accountId == wanted).firstOrNull ??
        members.first;
    return PinnedKidChips(
      chips: KidChips(
        allLabel: widget.all == null ? null : context.t.forEveryone,
        kids: [
          for (final m in members)
            (
              name: widget.kidName?.call(m) ?? kidLabel(m.snapshot),
              color: m.colorIndex,
            ),
        ],
        selected: all ? -1 : members.indexOf(sel),
        onSelect: (i) {
          if (i < 0) {
            final pickAll = scope?.onSelectAll;
            if (shared && pickAll != null) {
              pickAll();
            } else {
              setState(() => _ownAll = true);
            }
            return;
          }
          final id = members[i].accountId;
          final pick = scope?.onSelect;
          if (pick != null) {
            pick(id);
          } else {
            setState(() {
              _ownAll = false;
              _account = id;
            });
          }
        },
      ),
      child: FamilyArea(
        withAll: widget.all != null,
        child: all
            ? KeyedSubtree(
                key: const ValueKey('family-all'),
                child: widget.all!(context, members),
              )
            : KeyedSubtree(
                key: ValueKey('family-${sel.accountId}'),
                child: sel.scope(widget.child),
              ),
      ),
    );
  }
}

/// Merkt sich unter einer [FamilySwitch], ob der Bereich „Alle“ anbietet –
/// für die Kind-Pillen seiner Unterseiten ([SubpageKidChips], nav.dart
/// liest es beim Öffnen).
class FamilyArea extends InheritedWidget {
  const FamilyArea({super.key, required this.withAll, required super.child});

  final bool withAll;

  /// false ohne [FamilySwitch] darüber (z. B. Tests, ein Konto).
  static bool withAllOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FamilyArea>()?.withAll ?? false;

  @override
  bool updateShouldNotify(FamilyArea old) => old.withAll != withAll;
}

/// Kind-Pillen auch auf Unterseiten eines Kindes (Fachseite, Abwesenheiten,
/// Hausaufgaben-Archiv, Dateiablage) – an derselben Stelle wie auf der
/// Übersicht (PinnedKidChips). Gewählt ist das Kind, dem die Seite gehört
/// ([FamilyMember.around]). Ein anderes Kind (oder „Alle“) führt zurück zur
/// Übersicht des Bereichs und wählt dort um.
///
/// Ursache (Rückmeldung 21.10.26, Entscheidung „B“): Auf der Fachseite
/// fehlte oben die Kinderwahl, und nichts zeigte, wessen Fach es ist.
/// Grenze: Eingabe-Seiten (Neue Nachricht, Krankmeldung, Unterhaltung mit
/// Antwortfeld) und Einstellungen bekommen keine Pillen – ein Wechsel ließe
/// dort Getipptes verloren gehen bzw. Einstellungen gehören keinem Kind.
class SubpageKidChips extends StatelessWidget {
  const SubpageKidChips({super.key, required this.child, this.withAll = false});

  final Widget child;

  /// Pille „Alle“ vorn wie auf der Übersicht des Bereichs.
  final bool withAll;

  @override
  Widget build(BuildContext context) {
    final scope = FamilyData.scopeOf(context);
    final members = scope?.members ?? const <FamilyMember>[];
    if (scope == null || members.length < 2) return child;
    final me = FamilyMember.around(context);
    final own = me == null
        ? -2
        : members.indexWhere((m) => m.accountId == me.accountId);
    return PinnedKidChips(
      // Zurück links in der Pillenzeile; die Seite selbst zeigt keinen
      // eigenen Pfeil (BackInChips).
      leading: IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: Icon(Icons.arrow_back, color: Kit.of(context).p.ink),
        tooltip: context.t.back,
      ),
      chips: KidChips(
        allLabel: withAll ? context.t.forEveryone : null,
        kids: [
          for (final m in members)
            (name: kidLabel(m.snapshot), color: m.colorIndex),
        ],
        selected: own,
        onSelect: (i) {
          if (i == own) return;
          final pickAll = scope.onSelectAll;
          final pick = scope.onSelect;
          // Erst zurück zur Übersicht, dann umwählen: Die Unterseite gehört
          // dem bisherigen Kind und wird verworfen.
          Navigator.of(context).popUntil((r) => r.isFirst);
          if (i < 0) {
            pickAll?.call();
          } else {
            pick?.call(members[i].accountId);
          }
        },
      ),
      child: BackInChips(child: child),
    );
  }
}

/// Anzeigename eines Kontos: Vorname des Kindes, sonst die Schule.
String kidLabel(LiveSnapshot s) {
  final n = s.firstName.trim();
  return n.isNotEmpty ? n : s.schoolName;
}

/// Kind wählen (Blatt von unten mit den Kind-Pillen), null = abgebrochen.
/// Gemeinsam für „Alle“-Ansichten (Nachrichten: Schreiben, Unterricht:
/// Archiv), die eine Aktion nur für ein Konto ausführen können.
Future<FamilyMember?> pickFamilyMember(
  BuildContext context,
  List<FamilyMember> members, {
  required String title,
}) => showModalBottomSheet<FamilyMember>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  backgroundColor: Kit.of(context).p.card,
  builder: (sheet) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Kit.of(sheet).sheetTitle),
          const SizedBox(height: Sp.m),
          KidChips(
            kids: [
              for (final m in members)
                (name: kidLabel(m.snapshot), color: m.colorIndex),
            ],
            selected: -1,
            onSelect: (i) => Navigator.of(sheet).pop(members[i]),
          ),
        ],
      ),
    ),
  ),
);

/// Tragen zwei Stände dieselben Daten? Nur die Daten zählen (Feeds und
/// Eingaben, je identisch), nicht die Rückruf-Funktionen – die sind je
/// Aufbau neu, arbeiten aber auf dem Zustand desselben LiveDataScope.
bool sameLiveData(LiveSnapshot a, LiveSnapshot b) =>
    identical(a.session, b.session) &&
    identical(a.supported, b.supported) &&
    identical(a.timetable, b.timetable) &&
    identical(a.lessons, b.lessons) &&
    identical(a.substitutions, b.substitutions) &&
    identical(a.calendar, b.calendar) &&
    identical(a.conversations, b.conversations) &&
    identical(a.substitutionHistory, b.substitutionHistory) &&
    a.planSeen == b.planSeen &&
    identical(a.userChoice, b.userChoice) &&
    identical(a.ownNames, b.ownNames) &&
    identical(a.lessonTimes, b.lessonTimes) &&
    identical(a.courseScan, b.courseScan) &&
    identical(a.homework, b.homework) &&
    identical(a.mensa, b.mensa) &&
    identical(a.kids, b.kids) &&
    identical(a.classChoice, b.classChoice) &&
    a.classExpired == b.classExpired &&
    identical(a.photo, b.photo) &&
    a.electionOpen == b.electionOpen &&
    // Fehlte bis 9482 (Rückmeldung 05.11.26): Die neu gelesene Meldungsliste
    // galt als „keine Änderung“, die Familie behielt den alten Stand –
    // „Heute krank gemeldet“ und „Krankmeldungen“ erschienen nie.
    identical(a.absences, b.absences) &&
    identical(a.storedSickDays, b.storedSickDays) &&
    a.accountKey == b.accountKey;
