// Absenderprüfung der Zahlungsmails (Sicherheitsprüfung 09.12.26):
// zugelassene Domain und DMARC aus der obersten Authentication-Results.
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/mail/payment_request.dart';

import 'package:dio/dio.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_notify.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:liblanis/liblanis.dart' show MemorySecretStore;

import 'mail_data_test.dart' show FakeAdapter, memSettings, tokenPath;

void main() {
  const from = 'mail@schulmanager-mail1.de';
  List<({String name, String value})> h(List<String> results) => [
    (name: 'Received', value: 'from x'),
    for (final r in results) (name: 'Authentication-Results', value: r),
  ];
  const pass =
      'spf=pass smtp.mailfrom=schulmanager-mail1.de; dkim=pass '
      'header.d=schulmanager-mail1.de;dmarc=pass action=none '
      'header.from=schulmanager-mail1.de;compauth=pass reason=100';

  test('zugelassene Domain', () {
    expect(paymentSenderAllowed(from), isTrue);
    expect(paymentSenderAllowed('MAIL@Schulmanager-Mail1.DE'), isTrue);
    expect(paymentSenderAllowed('mail@schulmanager-mail2.de'), isFalse);
    expect(paymentSenderAllowed('x@schulmanager-mail1.de.example'), isFalse);
    expect(paymentSenderAllowed(''), isFalse);
    expect(paymentSenderAllowed(null), isFalse);
  });

  test('Aufbau einer echten Schulmanager-Mail (anonymisiert): erkannt', () {
    // Gleicher Aufbau wie die Kopfzeilen einer echten Zahlungsmail
    // (09.12.26), Adressen und Kennungen erfunden.
    expect(
      paymentSenderAuthentic(from, [
        (name: 'Received', value: 'from a.example by b.example with HTTPS'),
        (
          name: 'Authentication-Results',
          value:
              'mx.microsoft.com 1; spf=pass (sender IP is 192.0.2.7) '
              'smtp.mailfrom=schulmanager-mail1.de; dkim=pass (signature was '
              'verified) header.d=schulmanager-mail1.de;dmarc=pass '
              'action=none header.from=schulmanager-mail1.de;compauth=pass '
              'reason=100',
        ),
        (name: 'Received-SPF', value: 'Pass'),
        (name: 'DKIM-Signature', value: 'v=1; d=schulmanager-mail1.de; s=x'),
      ]),
      isTrue,
    );
  });

  test('Angaben nur am Anfang eines Abschnitts, Domain als ganzes Wort, '
      'eine passende Unterschrift genügt (Nachprüfung 9556)', () {
    List<({String name, String value})> one(String v) => [
      (name: 'Authentication-Results', value: v),
    ];
    // Zweite Unterschrift des Hosters vorn: trotzdem echt.
    expect(
      paymentSenderAuthentic(
        from,
        one(
          'dkim=pass header.d=hoster.example; dkim=pass '
          'header.d=schulmanager-mail1.de;dmarc=pass '
          'header.from=schulmanager-mail1.de',
        ),
      ),
      isTrue,
    );
    // Vorgetäuscht im Kommentar eines anderen Abschnitts.
    expect(
      paymentSenderAuthentic(
        from,
        one(
          'spf=pass (x dkim=pass header.d=schulmanager-mail1.de) '
          'smtp.mailfrom=x.example; dkim=none;dmarc=pass '
          'header.from=schulmanager-mail1.de',
        ),
      ),
      isFalse,
    );
    // Domain mit Anhängsel.
    expect(
      paymentSenderAuthentic(
        from,
        one(
          'dkim=pass header.d=schulmanager-mail1.de_x;dmarc=pass '
          'header.from=schulmanager-mail1.de',
        ),
      ),
      isFalse,
    );
  });

  test('ohne DKIM der Domain nicht echt, auch bei DMARC pass', () {
    expect(
      paymentSenderAuthentic(from, [
        (
          name: 'Authentication-Results',
          value:
              'spf=pass smtp.mailfrom=schulmanager-mail1.de; dkim=none; '
              'dmarc=pass action=none header.from=schulmanager-mail1.de',
        ),
      ]),
      isFalse,
    );
    expect(
      paymentSenderAuthentic(from, [
        (
          name: 'Authentication-Results',
          value:
              'dkim=pass header.d=anderer-kunde.example;dmarc=pass '
              'header.from=schulmanager-mail1.de',
        ),
      ]),
      isFalse,
    );
  });

  test('echt nur mit DMARC pass für dieselbe Domain in der obersten Zeile', () {
    expect(paymentSenderAuthentic(from, h([pass])), isTrue);
    expect(
      paymentSenderAuthentic(
        from,
        h([pass.replaceAll('dmarc=pass', 'dmarc=fail')]),
      ),
      isFalse,
    );
    // Andere Domain in header.from.
    expect(
      paymentSenderAuthentic(
        from,
        h(['dmarc=pass action=none header.from=angreifer.example']),
      ),
      isFalse,
    );
    // Gefälschte Zeile unten, oben fail.
    expect(
      paymentSenderAuthentic(
        from,
        h(['dmarc=fail header.from=schulmanager-mail1.de', pass]),
      ),
      isFalse,
    );
    // Ohne Zeile, fremde Absenderdomain.
    expect(paymentSenderAuthentic(from, h([])), isFalse);
    expect(paymentSenderAuthentic('a@angreifer.example', h([pass])), isFalse);
    // bestguesspass zählt nicht.
    expect(
      paymentSenderAuthentic(
        from,
        h([
          'dmarc=bestguesspass action=none header.from=schulmanager-mail1.de',
        ]),
      ),
      isFalse,
    );
  });

  test(
    'nur geprüfte Einträge zählen; ungeprüfte werden zur Prüfung genannt',
    () {
      final s = memSettings();
      final reg = PaymentRegister(s);
      void put(String id, bool? trusted) => reg.put(
        'a@example.org',
        id,
        linked: true,
        items: const [PaymentItem('Ausflug', 1500)],
        cents: 1500,
        due: DateTime(2026, 12, 20),
        received: DateTime(2026, 12, 1),
        now: DateTime(2026, 12, 9),
        trusted: trusted,
      );
      put('ok', true);
      put('neu', null);
      put('falsch', false);
      expect(reg.entries(now: DateTime(2026, 12, 9)).map((e) => e.id), ['ok']);
      expect(reg.unverifiedIds('a@example.org'), ['neu']);
      // Ein späterer Aufruf ohne Ergebnis behält das alte.
      put('ok', null);
      expect(reg.trustOf('a@example.org', 'ok'), isTrue);
      reg.setTrusted('a@example.org', 'neu', true);
      expect(reg.entries(now: DateTime(2026, 12, 9)), hasLength(2));
    },
  );

  group('verifyPaymentSenders (Nachprüfung 9556)', () {
    const a = 'a@example.org';
    final now = DateTime(2026, 12, 9);

    Future<(MailStore, MailGraph, FakeAdapter)> setup(
      Map<String, Object Function(RequestOptions)> routes,
    ) async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, a, 'rt');
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        ...routes,
      });
      return (store, MailGraph(store, dio: Dio()..httpClientAdapter = ad), ad);
    }

    void putReq(MailStore store, String id, {DateTime? received}) =>
        PaymentRegister(store.settings).put(
          a,
          id,
          linked: true,
          items: const [PaymentItem('Ausflug', 1500)],
          cents: 1500,
          due: DateTime(2026, 12, 20),
          received: received ?? DateTime(2026, 12, 1),
          now: now,
          trusted: null,
        );

    test('gelöschte Bestätigung zählt weiter, gelöschte Aufforderung fällt '
        'weg, markierte bleibt', () async {
      final (store, g, _) = await setup({
        'GET /v1.0/me/messages/b1': (o) => (404, {'error': {}}),
        // Seit 9556 eingetragen, vor der Prüfung gelöscht: zählt nicht.
        'GET /v1.0/me/messages/b2': (o) => (404, {'error': {}}),
        'GET /v1.0/me/messages/z1': (o) => (404, {'error': {}}),
        'GET /v1.0/me/messages/zx': (o) => (404, {'error': {}}),
      });
      // Bestätigung von vor 9556 (ohne 'g'): zählt nach dem Löschen weiter.
      store.settings.setString(
        paymentReceiptsKey,
        '{"$a|b1":{"c":1500,"r":"2026-12-03"},'
        '"$a|b2":{"c":900,"r":"2026-12-03","g":true}}',
      );
      putReq(store, 'z1');
      putReq(store, 'zx');
      PaymentMarks(store.settings).mark(a, 'zx', DateTime(2026, 12, 2));
      PaymentRegister(store.settings).remove(a, 'zx');
      expect(await verifyPaymentSenders(store, g, a), isTrue);
      expect(
        PaymentReceipts(store.settings).entries(now: now).map((e) => e.id),
        ['b1'],
      );
      final all = PaymentRegister(
        store.settings,
      ).entries(now: now, withRemoved: true);
      expect(all.map((e) => e.id), ['zx']);
    });

    test('markiert, ohne Papierkorb endgültig gelöscht: bleibt für den '
        'Erinnerungs-Hinweis', () async {
      final (store, g, _) = await setup({
        'GET /v1.0/me/messages/zm': (o) => (404, {'error': {}}),
      });
      putReq(store, 'zm');
      PaymentMarks(store.settings).mark(a, 'zm', DateTime(2026, 12, 2));
      await verifyPaymentSenders(store, g, a);
      final all = PaymentRegister(
        store.settings,
      ).entries(now: now, withRemoved: true);
      expect(all.map((e) => e.id), ['zm']);
      expect(PaymentRegister(store.settings).entries(now: now), isEmpty);
    });

    test('Fehler: bleibt ungeprüft und meldet false', () async {
      final (store, g, _) = await setup({
        'GET /v1.0/me/messages/z1': (o) => (500, {'error': {}}),
      });
      putReq(store, 'z1');
      expect(await verifyPaymentSenders(store, g, a), isFalse);
      expect(PaymentRegister(store.settings).unverifiedIds(a), ['z1']);
    });

    void putReceipt(MailStore store, String id, {DateTime? received}) =>
        PaymentReceipts(store.settings).put(
          a,
          id,
          linked: true,
          cents: 1500,
          received: received ?? DateTime(2026, 12, 3),
          now: now,
          trusted: null,
        );

    test('Aufforderungen und Bestätigungen abwechselnd (Rückmeldung '
        '11.12.26)', () async {
      final (store, g, _) = await setup({});
      putReq(store, 'z1', received: DateTime(2026, 12, 5));
      putReq(store, 'z2', received: DateTime(2026, 12, 4));
      putReceipt(store, 'b1', received: DateTime(2026, 12, 6));
      putReceipt(store, 'b2', received: DateTime(2026, 12, 5));
      expect(await verifyPaymentSenders(store, g, a, maxChecks: 2), isFalse);
      // Je die neueste von beiden Sorten – vorher erst alle Aufforderungen.
      expect(PaymentRegister(store.settings).unverifiedIds(a), ['z2']);
      expect(PaymentReceipts(store.settings).unverifiedIds(a), ['b2']);
    });

    test('verifyAllPaymentSenders: Runden bis alles geprüft ist', () async {
      final (store, g, _) = await setup({});
      for (var i = 0; i < 5; i++) {
        putReq(store, 'z$i', received: DateTime(2026, 12, 1 + i));
        putReceipt(store, 'b$i', received: DateTime(2026, 12, 2 + i));
      }
      expect(await verifyAllPaymentSenders(store, g, a, maxChecks: 3), isTrue);
      expect(PaymentRegister(store.settings).unverifiedIds(a), isEmpty);
      expect(PaymentReceipts(store.settings).unverifiedIds(a), isEmpty);
    });

    test('verifyAllPaymentSenders: Runde ohne Fortschritt beendet', () async {
      final (store, g, ad) = await setup({
        'GET /v1.0/me/messages/z1': (o) => (500, {'error': {}}),
      });
      putReq(store, 'z1');
      expect(await verifyAllPaymentSenders(store, g, a, maxChecks: 3), isFalse);
      // Genau ein Versuch: Die Runde ändert nichts, die Schleife endet.
      expect(
        ad.calls.where((o) => o.uri.path == '/v1.0/me/messages/z1').length,
        1,
      );
      expect(PaymentRegister(store.settings).unverifiedIds(a), ['z1']);
    });

    test('verifyAllPaymentSenders: eine scheitert, die übrigen werden '
        'geprüft', () async {
      final (store, g, _) = await setup({
        'GET /v1.0/me/messages/z1': (o) => (500, {'error': {}}),
      });
      for (var i = 1; i <= 4; i++) {
        putReq(store, 'z$i', received: DateTime(2026, 12, i));
      }
      expect(await verifyAllPaymentSenders(store, g, a, maxChecks: 2), isFalse);
      expect(PaymentRegister(store.settings).unverifiedIds(a), ['z1']);
    });

    test('Begrenzung: neueste zuerst, Rest meldet false', () async {
      final (store, g, _) = await setup({});
      putReq(store, 'alt', received: DateTime(2026, 11, 1));
      putReq(store, 'neu', received: DateTime(2026, 12, 5));
      expect(await verifyPaymentSenders(store, g, a, maxChecks: 1), isFalse);
      expect(PaymentRegister(store.settings).unverifiedIds(a), ['alt']);
      expect(await verifyPaymentSenders(store, g, a), isTrue);
      expect(PaymentRegister(store.settings).unverifiedIds(a), isEmpty);
    });

    test(
      'Kopie einer als gefälscht erkannten Bestätigung wird gespeichert',
      () {
        final r = PaymentReceipts(memSettings());
        for (final (id, trusted) in [('f', false), ('k', true)]) {
          r.put(
            a,
            id,
            linked: true,
            cents: 1500,
            received: DateTime(2026, 12, 3),
            messageId: '<gleich@example.org>',
            now: now,
            trusted: trusted,
          );
        }
        expect(r.entries(now: now).map((e) => e.id), ['k']);
      },
    );
  });
}
