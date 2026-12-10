import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/mensa.dart';
import 'package:lanis/fork/mensa_login.dart';
import 'package:lanis/fork/mensa_store.dart';
import 'package:liblanis/liblanis.dart' show MemorySecretStore, TypedSettings;

// Befunde der unabhängigen Prüfung 02.11.26 (Essen, 9464–9466).
void main() {
  TypedSettings mem([Map<String, String?>? m]) {
    final map = m ?? <String, String?>{};
    return TypedSettings(
      read: (k) => map[k],
      write: (k, v) => map[k] = v,
      delete: map.remove,
    );
  }

  test('Besitzer je Hauptdomain: www. und ohne sind eine Seite', () {
    final s = mem();
    setMensaLastOwner(s, 'caterer.example', '1:a');
    // Bestellung prüft den Host der Wochenseite nach Umleitung.
    expect(mensaLastOwner(s, 'www.caterer.example'), '1:a');
    expect(mensaLastOwner(s, 'anders.example'), isNull);
  });

  test('alte Einträge mit verschiedenen Kindern je Domain: unbekannt', () {
    final s = mem()
      ..setString(
        mensaLastKey,
        jsonEncode({
          'caterer.example': {'owner': '1:a', 'name': ''},
          'www.caterer.example': {'owner': '2:', 'name': ''},
        }),
      );
    final o = mensaLastOwner(s, 'www.caterer.example');
    expect(o, isNot('1:a'));
    expect(o, isNot('2:'));
    expect(o, isNotNull);
  });

  test('Nach dem Leeren durch ein Angebot gilt ein Caterer als unbekannt '
      'belegt, nicht als frei (Prüfung Stufe 3, 09.12.26)', () {
    final s = mem();
    setMensaLastOwner(s, 'caterer.example', '1:a');
    forgetMensaOwners(s, by: '2');
    // Sonst übernähme Kind A die Sitzung, die Kind B über die Angebote
    // geöffnet hat.
    final o = mensaLastOwner(s, 'caterer.example');
    expect(o, isNotNull);
    expect(o, isNot('1:a'));
    expect(mensaLastOwner(s, 'anderer.example'), isNotNull);
    // Meldet sich ein Kind an, gehört die Seite ihm.
    setMensaLastOwner(s, 'caterer.example', '2:b');
    expect(mensaLastOwner(s, 'caterer.example'), '2:b');
  });

  test('Übernommen vom eigenen Konto: frei, kein Dauer-Leeren '
      '(Nachprüfung 09.12.26, A2)', () {
    final s = mem();
    forgetMensaOwners(s, by: '1');
    // Einzelkind: Moodle/Angebote und Essen gehören demselben Konto.
    expect(mensaLastOwner(s, 'caterer.example', asker: '1:a'), isNull);
    // Kind eines anderen Kontos: womöglich fremd belegt.
    expect(mensaLastOwner(s, 'caterer.example', asker: '2:b'), isNotNull);
    expect(mensaLastOwner(s, 'caterer.example', asker: '12:b'), isNotNull);
    expect(mensaLastOwner(s, 'caterer.example'), isNotNull);
    // Ohne bekanntes Konto gilt es für alle als belegt.
    forgetMensaOwners(s);
    expect(mensaLastOwner(s, 'caterer.example', asker: '1:a'), isNotNull);
  });

  test('Geschwister im selben Elternkonto: weiter belegt', () {
    final s = mem();
    setMensaLastOwner(s, 'caterer.example', '1:a');
    setMensaLastOwner(s, 'caterer.example', '1:b');
    setMensaLastOwner(s, 'caterer.example', '12:c');
    forgetMensaOwners(s, by: '1');
    expect(mensaLastOwner(s, 'caterer.example', asker: '1:a'), isNotNull);
    expect(mensaLastOwner(s, 'caterer.example', asker: '1:b'), isNotNull);
    // Konto 12 hat nur ein Kind – „1:“ ist nicht „12:“.
    forgetMensaOwners(s, by: '12');
    expect(mensaLastOwner(s, 'caterer.example', asker: '12:c'), isNull);
  });

  test('Zugang nur auf demselben Host (bis auf www.)', () {
    expect(
      mensaSameHost('https://www.essen.example/a', 'https://essen.example/b'),
      isTrue,
    );
    expect(
      mensaSameHost(
        'https://mandant1.plattform.example/',
        'https://mandant2.plattform.example/',
      ),
      isFalse,
    );
    expect(mensaSameHost(null, 'https://essen.example/'), isFalse);
  });

  test('andere Bestellseite: Host oder erster Pfadteil', () {
    const a = 'https://www.plattform.example/mandant-a/login';
    expect(
      mensaOtherPage(a, 'https://plattform.example/mandant-a/woche'),
      isFalse,
    );
    expect(
      mensaOtherPage(a, 'https://www.plattform.example/mandant-b/login'),
      isTrue,
    );
    expect(mensaOtherPage(a, 'https://anders.example/mandant-a/login'), isTrue);
    expect(mensaOtherPage(null, a), isTrue);
    expect(mensaOtherPage(null, null), isFalse);
  });

  test('readMensaLogin(site:) nur für denselben Host', () async {
    mensaSecrets = MemorySecretStore();
    await saveMensaLogin(
      '1:a',
      const MensaLogin(host: 'www.essen.example', user: 'u', pass: 'p'),
    );
    expect(
      await readMensaLogin('1:a', site: 'https://essen.example/x'),
      isNotNull,
    );
    expect(
      await readMensaLogin('1:a', site: 'https://anders.example/'),
      isNull,
    );
    expect(await readMensaLogin('1:a'), isNotNull);
  });

  test('Neu-Lesen erbitten und abholen', () {
    final c = MealCache.instance;
    c.requestRefresh('1:a');
    c.requestRefresh('1:b');
    expect(c.refreshRequests.value, {'1:a', '1:b'});
    c.takeRefresh('1:a');
    expect(c.refreshRequests.value, {'1:b'});
    c.takeRefresh('1:b');
  });

  test('Konto entfernt: seine Essenskinder fallen aus der Liste', () {
    final s = mem()
      ..setString(mensaOwnersKey, jsonEncode(['1:Lena', '1:Tim', '2:Ben']));
    dropMensaOwnersOf(s, 1);
    final left = '${s.getString(mensaOwnersKey)}';
    expect(left, contains('2:Ben'));
    expect(left, isNot(contains('1:')));
  });
}
