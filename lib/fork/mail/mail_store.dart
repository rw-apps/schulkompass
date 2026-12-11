import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:liblanis/liblanis.dart' show SecretStore, TypedSettings;

import '../../bridge/flutter_secret_store.dart';
import 'payment_request.dart';

/// Verbundene Elternadressen (Microsoft 365) und die Auswahl der Liste
/// „Nachrichten“ (Entwurf mail-alle/mail-auswahl-familie, Abnahme 03.12.26).
///
/// Ablage:
/// - Adressen und Auswahl geräteweit in den gemeinsamen Einstellungen
///   ([mailAccountsKey], [mailSelectionKey]) – nichts Geheimes, nur Adresse,
///   zugeordnete Konten und Ordnerwahl.
/// - Das Erneuerungstoken je Adresse im geschützten Speicher
///   ([mailSecrets], Android Keystore wie das Schulportal-Passwort). Ein
///   Passwort sieht die App nie; die Anmeldung läuft auf der Seite von
///   Microsoft (ms_mail.dart).
///
/// Zuordnung: Eine Adresse gehört zu einem oder mehreren Konten der App
/// ([MailAccount.accountIds], localId des Schulportal-Kontos). Ursache
/// (Rückfrage 03.12.26): Gibt eine Schule Geschwistern eine gemeinsame
/// Elternadresse, erschiene jede Mail sonst doppelt. Die Kontoart spielt
/// keine Rolle – auch ein Schülerkonto darf eine Elternadresse tragen
/// (Abnahme 03.12.26: eine Schule hat für ein Kind nur ein Schülerkonto).
class MailAccount {
  const MailAccount({
    required this.address,
    required this.accountIds,
    this.needsLogin = false,
    this.student = false,
  });

  /// Adresse in Kleinbuchstaben; zugleich Schlüssel.
  final String address;

  /// Konten der App, denen die Adresse zugeordnet ist (nie leer; eine
  /// Adresse ohne Konto wird entfernt, [MailStore.unlink]).
  final Set<int> accountIds;

  /// Erneuern abgelehnt (Passwort geändert, Freigabe entzogen): Die Liste
  /// lässt die Adresse weg ([MailStore.selection]), das Kindblatt bietet
  /// „Neu anmelden“.
  final bool needsLogin;

  /// Nur aus Schülerkonten verbunden (Entwurf 08.12.26): Bezeichnung
  /// „Schüleradresse“ und nie mit Geschwistern geteilt
  /// (mail_connect_flow.dart). Für Zahlungen zählt das seit 9563 nicht mehr
  /// ([MailStore.takesPayments], Entscheidung 11.12.26). Grenze: Erst ab
  /// 9546 gesetzt – eine vorher aus einem Schülerkonto verbundene Adresse
  /// heißt bis zum Neu-Verbinden „Elternadresse“.
  final bool student;

  MailAccount copyWith({
    Set<int>? accountIds,
    bool? needsLogin,
    bool? student,
  }) => MailAccount(
    address: address,
    accountIds: accountIds ?? this.accountIds,
    needsLogin: needsLogin ?? this.needsLogin,
    student: student ?? this.student,
  );

  Map<String, dynamic> toJson() => {
    'a': address,
    'k': (accountIds.toList()..sort()),
    if (needsLogin) 'x': true,
    if (student) 's': true,
  };

  static MailAccount? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = j['a'];
    final k = j['k'];
    if (a is! String || a.isEmpty || k is! List) return null;
    final ids = {
      for (final x in k)
        if (x is int) x,
    };
    if (ids.isEmpty) return null;
    return MailAccount(
      address: a,
      accountIds: ids,
      needsLogin: j['x'] == true,
      student: j['s'] == true,
    );
  }
}

const mailAccountsKey = 'fork-mail/accounts';

/// Auswahl der Liste ([MailStore.selection]); fehlt der Eintrag, gelten
/// Schulportal und Posteingänge.
const mailSelectionKey = 'fork-mail/selection';

/// Austauschbar für Tests.
SecretStore mailSecrets = FlutterSecretStore();

String _tokenKey(String address) => 'fork-mail-token/$address';

/// Quelle der Liste: Schulportal eines Kontos oder ein Ordner einer
/// Elternadresse. Als Text gespeichert ([key]), damit die Auswahl ohne
/// Netz gelesen werden kann.
@immutable
sealed class MailSource {
  const MailSource();

  String get key;

  static MailSource? parse(String s) {
    if (s.startsWith('p:')) {
      final id = int.tryParse(s.substring(2));
      return id == null ? null : PortalSource(id);
    }
    if (s.startsWith('m:')) {
      // m:<adresse>|<ordner-id>; Graph-Ordner-IDs sind Base64 (URL-sicher)
      // und enthalten kein „|“.
      final rest = s.substring(2);
      final i = rest.indexOf('|');
      if (i <= 0 || i == rest.length - 1) return null;
      return FolderSource(rest.substring(0, i), rest.substring(i + 1));
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is MailSource && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

class PortalSource extends MailSource {
  const PortalSource(this.accountId);
  final int accountId;
  @override
  String get key => 'p:$accountId';
}

/// Ordner [folderId] der Adresse [address]. Der Posteingang heißt immer
/// [inboxAlias] (Graph versteht den Namen in jeder Abfrage), damit die
/// Grundeinstellung ohne vorherigen Ordnerabruf funktioniert.
class FolderSource extends MailSource {
  const FolderSource(this.address, this.folderId);
  final String address;
  final String folderId;
  @override
  String get key => 'm:$address|$folderId';
}

const inboxAlias = 'inbox';

/// Adressen, deren Zahlungen in diesem App-Lauf schon gesucht wurden
/// (payments_route.dart syncPaymentsOnce). Hier statt dort, damit
/// [MailStore.unlink] sie austragen kann: Ursache (Nachprüfung 09.12.26) –
/// trennte man eine Adresse und verband sie im selben Lauf neu, wurde nicht
/// mehr gesucht.
final paymentsSyncedThisRun = <String>{};

/// Lese- und Schreibzugriff auf Adressen, Auswahl und Token.
class MailStore {
  MailStore(this.settings, {SecretStore? secrets})
    : _secrets = secrets ?? mailSecrets;

  final TypedSettings settings;
  final SecretStore _secrets;

  /// Zahlungen aus [address] annehmen? Solange sie verbunden ist
  /// (PaymentRegister.put) – auch aus einem Schülerkonto (Entscheidung
  /// 11.12.26). Ursache: An manchen Schulen gibt es eine Elternadresse,
  /// aber noch kein Elternkonto im Schulportal; die Adresse hängt dann am
  /// Schülerkonto, und die Übersicht „Zahlungen“ fehlte. Doppelte Zahlungen
  /// aus zwei Postfächern desselben Kindes verhindert die Regel „eine
  /// Adresse je Konto“: Verbinden gibt es nur für ein Konto ohne Adresse
  /// (settings_page.dart, mail_sources_sheet.dart), eine zweite Adresse
  /// ersetzt die erste (mail_connect_flow.dart _connectMore). Grenze: Ist
  /// dasselbe Kind mit Schüler- und Elternkonto auf dem Gerät, kann jedes
  /// Konto eine eigene Adresse haben; schickt die Schule dieselbe Forderung
  /// an beide, steht sie doppelt da (distinctPayments fasst nur gleiche
  /// Konten zusammen, paymentOwnerKeys).
  bool takesPayments(String address) =>
      accounts().any((a) => a.address == address.toLowerCase());

  List<MailAccount> accounts() {
    try {
      final raw = settings.getString(mailAccountsKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is! List) return const [];
      return [for (final j in v) ?MailAccount.fromJson(j)];
    } catch (_) {
      return const [];
    }
  }

  void _save(List<MailAccount> list) {
    settings.setString(
      mailAccountsKey,
      list.isEmpty ? null : jsonEncode([for (final a in list) a.toJson()]),
    );
    mailRevision.value++;
  }

  /// Adressen eines Kontos; mit [usable] ohne die abgelaufenen.
  List<MailAccount> of(int accountId, {bool usable = false}) => [
    for (final a in accounts())
      if (a.accountIds.contains(accountId) && !(usable && a.needsLogin)) a,
  ];

  /// Verbindet [address] mit Konto [accountId] und merkt das Token. Gibt es
  /// die Adresse schon (Geschwister, erneute Anmeldung), kommt nur das Konto
  /// dazu und das neue Token ersetzt das alte. Eine neue Adresse kommt mit
  /// ihrem Posteingang in eine schon bestehende eigene Auswahl.
  ///
  /// [student]: aus einem Schülerkonto verbunden ([MailAccount.student]);
  /// null lässt den bisherigen Stand (Neu anmelden). Verbindet ein
  /// Elternkonto dieselbe Adresse, ist sie keine reine Schüleradresse mehr.
  Future<void> link(
    int accountId,
    String address,
    String refreshToken, {
    bool? student,
  }) async {
    final a = address.trim().toLowerCase();
    await _secrets.write(_tokenKey(a), refreshToken);
    final list = accounts().toList();
    final i = list.indexWhere((x) => x.address == a);
    if (i < 0) {
      list.add(
        MailAccount(
          address: a,
          accountIds: {accountId},
          student: student ?? false,
        ),
      );
      final own = _stored().folders;
      if (own != null) {
        _store(_stored().hiddenPortals, {...own, FolderSource(a, inboxAlias)});
      }
      // Ab heute verbunden: frühere Aufforderungen sind Altfälle
      // (paymentIsLegacy, Abnahme 09.12.26).
      PaymentSince(settings).set(a, DateTime.now());
    } else {
      // Der Tag des Verbindens bleibt: Seit 9563 sucht die App auch in
      // Schüleradressen Zahlungen (takesPayments); vorher setzte ein
      // Elternkonto, das eine Schüleradresse dazunahm, ihn neu.
      list[i] = list[i].copyWith(
        accountIds: {...list[i].accountIds, accountId},
        needsLogin: false,
        student: list[i].student && (student ?? true),
      );
      // Hat die Adresse in der eigenen Auswahl keinen Ordner mehr (alles
      // abgewählt), bringt die erneute Anmeldung den Posteingang zurück –
      // sonst zeigte sie nach dem Verbinden still nichts.
      final own = _stored().folders;
      if (own != null && !own.any((f) => f.address == a)) {
        _store(_stored().hiddenPortals, {...own, FolderSource(a, inboxAlias)});
      }
    }
    _save(list);
  }

  /// Fügt Konto [accountId] einer schon verbundenen [address] hinzu, ohne
  /// neue Anmeldung (Geschwister an derselben Schule, Entwurf 08.12.26
  /// „weitere Elternadresse“). Das Token gehört der Adresse und bleibt.
  /// Grenze: Unbekannte Adresse – nichts (erst [link]).
  void share(int accountId, String address) {
    final list = accounts().toList();
    final i = list.indexWhere((x) => x.address == address);
    if (i < 0 || list[i].accountIds.contains(accountId)) return;
    list[i] = list[i].copyWith(accountIds: {...list[i].accountIds, accountId});
    _save(list);
  }

  /// Trennt [address] von Konto [accountId]; ohne weiteres Konto wird die
  /// Adresse samt Token und Ordnerwahl entfernt.
  Future<void> unlink(int accountId, String address) async {
    final list = accounts().toList();
    final i = list.indexWhere((x) => x.address == address);
    if (i < 0) return;
    final rest = {...list[i].accountIds}..remove(accountId);
    if (rest.isNotEmpty) {
      list[i] = list[i].copyWith(accountIds: rest);
      _save(list);
      return;
    }
    final gone = list.removeAt(i);
    _save(list);
    await _secrets.delete(_tokenKey(address));
    // Tag des Verbindens an die übrigen Adressen desselben Kindes (gleiche
    // Konten) weitergeben, bevor er wegfällt (PaymentSince.inherit).
    String owner(Set<int> ids) => ([...ids]..sort()).join(',');
    PaymentSince(settings).inherit(address, [
      for (final a in list)
        if (owner(a.accountIds) == owner(gone.accountIds)) a.address,
    ]);
    // Neu verbunden im selben App-Lauf: wieder suchen (syncPaymentsOnce).
    paymentsSyncedThisRun.remove(address);
    PaymentMarks(settings).dropAddress(address);
    PaymentRegister(settings).dropAddress(address);
    PaymentReceipts(settings).dropAddress(address);
    PaymentSince(settings).dropAddress(address);
    final st = _stored();
    if (st.folders != null) {
      _store(st.hiddenPortals, {
        for (final f in st.folders!)
          if (f.address != address) f,
      });
    }
  }

  /// Konto wird vom Gerät entfernt (account_removal.dart): alle seine
  /// Adressen trennen, das Konto aus der Auswahl streichen.
  Future<void> unlinkAccount(int accountId) async {
    for (final a in of(accountId)) {
      await unlink(accountId, a.address);
    }
    final st = _stored();
    if (st.hiddenPortals.contains(accountId)) {
      _store({...st.hiddenPortals}..remove(accountId), _folders());
    }
  }

  Future<String?> readToken(String address) =>
      _secrets.read(_tokenKey(address));

  /// Neues Erneuerungstoken nach dem Erneuern (Microsoft gibt dabei meist
  /// ein neues aus; ms_mail.dart MsMail.refresh).
  Future<void> writeToken(String address, String token) =>
      _secrets.write(_tokenKey(address), token);

  void markNeedsLogin(String address, bool value) {
    final list = accounts().toList();
    final i = list.indexWhere((x) => x.address == address);
    if (i < 0 || list[i].needsLogin == value) return;
    list[i] = list[i].copyWith(needsLogin: value);
    _save(list);
  }

  // ---- Auswahl ------------------------------------------------------------
  //
  // Gespeichert als {"hp": [abgewählte Schulportal-Konten], "f": [gewählte
  // Ordner]}. Ursache: Das Schulportal ist für jedes Konto vorgewählt, auch
  // für später hinzugefügte – eine Liste der gewählten Konten müsste jedes
  // neue Konto nachtragen. Ordner dagegen sind bis auf den Posteingang
  // abgewählt (Abnahme 03.12.26: Gesendet, Entwürfe, Archiv erst auf
  // Wunsch); ohne „f“ gelten die Posteingänge aller Adressen.

  ({Set<int> hiddenPortals, Set<FolderSource>? folders}) _stored() {
    try {
      final raw = settings.getString(mailSelectionKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is! Map) return (hiddenPortals: <int>{}, folders: null);
      final hp = v['hp'];
      final f = v['f'];
      return (
        hiddenPortals: {
          if (hp is List)
            for (final x in hp)
              if (x is int) x,
        },
        folders: f is! List
            ? null
            : {
                for (final x in f)
                  if (x is String)
                    if (MailSource.parse(x) case final FolderSource s) s,
              },
      );
    } catch (_) {
      return (hiddenPortals: <int>{}, folders: null);
    }
  }

  void _store(Set<int> hiddenPortals, Set<FolderSource> folders) {
    settings.setString(
      mailSelectionKey,
      jsonEncode({
        'hp': (hiddenPortals.toList()..sort()),
        'f': (folders.map((x) => x.key).toList()..sort()),
      }),
    );
    mailRevision.value++;
  }

  Set<FolderSource> _folders() =>
      _stored().folders ??
      {for (final a in accounts()) FolderSource(a.address, inboxAlias)};

  /// Gewählte Quellen für die Konten [accountIds] (die gerade sichtbaren
  /// Kinder): Schulportal je Konto, sofern nicht abgewählt, und die
  /// gewählten Ordner der Adressen dieser Konten. Adressen mit
  /// [MailAccount.needsLogin] fehlen, bis neu angemeldet ist.
  Set<MailSource> selection(Iterable<int> accountIds) {
    final ids = accountIds.toSet();
    final usable = {
      for (final a in accounts())
        if (!a.needsLogin && a.accountIds.any(ids.contains)) a.address,
    };
    final hidden = _stored().hiddenPortals;
    return {
      for (final id in ids)
        if (!hidden.contains(id)) PortalSource(id),
      for (final f in _folders())
        if (usable.contains(f.address)) f,
    };
  }

  /// Speichert die Auswahl für die sichtbaren Konten [accountIds]; Quellen
  /// anderer Konten (ein Kind ist oben nicht gewählt) bleiben unberührt.
  ///
  /// Adressen mit [MailAccount.needsLogin] zählen nicht als sichtbar: Das
  /// Blatt bietet sie nicht zur Wahl an ([selection] lässt sie weg), ihre
  /// Ordnerwahl bleibt deshalb erhalten. Ursache (Prüfbefund 03.12.26):
  /// Vorher löschte „Anzeigen“ bei abgelaufener Anmeldung die Ordnerwahl
  /// dieser Adresse für immer.
  /// [portals]: Konten, deren Schulportal im Blatt angeboten war. Nur deren
  /// Abwahl wird gemerkt – sonst schrieb ein „Anzeigen“, solange die
  /// App-Liste eines Kontos noch nicht geladen war (offers() noch false),
  /// das Portal dauerhaft in die abgewählten (Gesamtprüfung 04.12.26).
  void setSelection(
    Iterable<int> accountIds,
    Set<MailSource> chosen, {
    Set<int>? portals,
  }) {
    final ids = accountIds.toSet();
    final hidden = _stored().hiddenPortals;
    final visible = {
      for (final a in accounts())
        if (!a.needsLogin && a.accountIds.any(ids.contains)) a.address,
    };
    _store(
      {
        for (final id in hidden)
          if (!ids.contains(id) || (portals != null && !portals.contains(id)))
            id,
        for (final id in ids)
          if ((portals == null || portals.contains(id)) &&
              !chosen.contains(PortalSource(id)))
            id,
      },
      {
        for (final f in _folders())
          if (!visible.contains(f.address)) f,
        for (final s in chosen)
          if (s is FolderSource && visible.contains(s.address)) s,
      },
    );
  }
}

/// Ändert sich bei jeder Änderung an Adressen oder Auswahl; Listen und
/// Kindblatt hören darauf.
final mailRevision = ValueNotifier<int>(0);
