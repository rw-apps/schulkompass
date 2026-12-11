import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_notify.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';
import 'package:lanis/fork/ui/kit.dart';
import 'package:lanis/fork/ui/messages/payments_page.dart';
import 'package:lanis/fork/ui/messages/payments_route.dart';
import 'package:lanis/fork/ui/today/kid_hints.dart';
import 'package:lanis/fork/ui/today/today_model.dart';

import 'mail_data_test.dart'
    show FakeAdapter, memSettings, schoolSender, tokenPath;
import 'payment_test.dart' show lined;

// Erfundene Namen, Beträge, Adressen.
final de = forkL10nFor('de');

void main() {
  test('Liste der Zahlungen: eintragen, Frist behalten, alte weg', () {
    final s = memSettings();
    final reg = PaymentRegister(s);
    final now = DateTime(2027, 1, 12);
    reg.put(
      'a@example.org',
      'm1',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: DateTime(2027, 1, 15),
      received: DateTime(2026, 12, 3, 8),
      now: now,
    );
    // Vorschau ohne Frist ersetzt die bekannte Frist nicht.
    reg.put(
      'a@example.org',
      'm1',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: null,
      received: DateTime(2026, 12, 3, 8),
      now: now,
    );
    reg.put(
      'a@example.org',
      'alt',
      linked: true,
      trusted: true,
      items: const [],
      cents: 500,
      due: DateTime(2025, 1, 1),
      received: null,
      now: now,
    );
    // Beim nächsten Eintrag fällt die über 400 Tage alte heraus.
    reg.put(
      'b@example.org',
      'm2',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Theater', 1200), PaymentItem('Bus', 300)],
      cents: 1500,
      due: DateTime(2027, 1, 20),
      received: null,
      now: now,
    );
    final e = {for (final r in reg.entries()) r.id: r};
    expect(e.keys.toSet(), {'m1', 'm2'});
    expect(e['m1']!.due, DateTime(2027, 1, 15));
    expect(e['m1']!.firstLabel, 'Skifahrt');
    expect(e['m2']!.count, 2);
    expect(paymentTitle(de, e['m2']!.items), 'Theater + 1 weitere');
    reg.dropAddress('a@example.org');
    expect(reg.entries().map((r) => r.id), ['m2']);
  });

  test(
    'Liste: veraltet nie eintragen, Volltext hat Vorrang, nur verbunden',
    () {
      final s = memSettings();
      final reg = PaymentRegister(s);
      final now = DateTime(2027, 1, 12);
      final rev = paymentRevision.value;
      for (var i = 0; i < 3; i++) {
        reg.put(
          'a@example.org',
          'uralt',
          linked: true,
          trusted: true,
          items: const [],
          cents: 100,
          due: DateTime(2025, 1, 1),
          received: null,
          now: now,
        );
      }
      expect(reg.entries(), isEmpty);
      expect(paymentRevision.value, rev);
      reg.put(
        'a@example.org',
        'm',
        linked: true,
        trusted: true,
        full: true,
        items: const [PaymentItem('Skifahrt', 25000), PaymentItem('Bus', 3000)],
        cents: 28000,
        due: DateTime(2027, 1, 15),
        received: null,
        now: now,
      );
      reg.put(
        'a@example.org',
        'm',
        linked: true,
        trusted: true,
        items: const [PaymentItem('Skifahrt', 25000)],
        cents: 25000,
        due: null,
        received: null,
        now: now,
      );
      final e = reg.entries().single;
      expect((e.count, e.cents, e.due), (2, 28000, DateTime(2027, 1, 15)));
      reg.put(
        'x@example.org',
        'getrennt',
        linked: false,
        trusted: true,
        items: const [],
        cents: 1,
        due: DateTime(2027, 1, 15),
        received: null,
        now: now,
      );
      expect(reg.entries().map((r) => r.id), ['m']);
      reg.remove('a@example.org', 'm');
      expect(reg.entries(), isEmpty);
    },
  );

  test('Heute: Doppel einmal, Geschwister nur beim ersten Konto', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    await store.link(2, 'a@example.org', 'rt');
    final reg = PaymentRegister(s);
    final now = DateTime(2027, 1, 12, 9);
    for (final (id, rec) in [
      ('erst', DateTime(2026, 12, 3)),
      ('erinnerung', DateTime(2027, 1, 8)),
    ]) {
      reg.put(
        'a@example.org',
        id,
        linked: true,
        trusted: true,
        items: const [PaymentItem('Skifahrt', 28000)],
        cents: 28000,
        due: DateTime(2027, 1, 15),
        received: rec,
        now: now,
      );
    }
    final one = todayPayments(store, 1, now);
    expect(one.map((p) => p.id), ['erinnerung']);
    expect(todayPayments(store, 2, now), isEmpty);
    // Erstmail als bezahlt markiert: die ganze Zahlung gilt als markiert.
    PaymentMarks(s).mark('a@example.org', 'erst', now);
    expect(todayPayments(store, 1, now), isEmpty);
  });

  test('Zusammenfassen: je Kind getrennt, ohne Frist nach Eingangstag', () {
    RegisteredPayment r(
      String addr,
      String id, {
      DateTime? due,
      DateTime? rec,
    }) => RegisteredPayment(
      address: addr,
      id: id,
      firstLabel: 'Kopiergeld',
      count: 1,
      cents: 1000,
      due: due,
      received: rec,
    );
    final due = DateTime(2027, 1, 30);
    final names = {'a': 'Lena', 'b': 'Tim', 'c': 'Lena'};
    final d = distinctPayments(
      [
        r('a', '1', due: due),
        r('b', '2', due: due),
        r('c', '3', due: due), // zweite Adresse am selben Kind
        r('a', 'm1', rec: DateTime(2026, 11, 1)),
        r('a', 'm2', rec: DateTime(2026, 12, 1)),
      ],
      (_) => false,
      owner: (x) => names[x.address]!,
    );
    expect(d.length, 4);
    expect(d.where((x) => x.due != null).map((x) => names[x.address]).toSet(), {
      'Lena',
      'Tim',
    });
  });

  test(
    'Hintergrund: Treffer im Papierkorb nehmen die Zahlung heraus',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final reg = PaymentRegister(s);
      reg.put(
        'a@example.org',
        'z0',
        linked: true,
        trusted: true,
        items: const [PaymentItem('Skifahrt', 28000)],
        cents: 28000,
        due: DateTime(2099, 1, 15),
        received: null,
      );
      final preview = lined.replaceAll(RegExp(r'\s+'), ' ').substring(0, 255);
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/mailFolders/deleteditems': (o) => {'id': 'DEL'},
        'GET /v1.0/me/mailFolders/sentitems': (o) => {'id': 'SENT'},
        'GET /v1.0/me/mailFolders/drafts': (o) => {'id': 'DRAFT'},
        'GET /v1.0/me/messages': (o) => {
          'value': [
            {
              'id': 'z0',
              'subject': 'Zahlungsaufforderung',
              'from': schoolSender,
              'bodyPreview': preview,
              'parentFolderId': 'DEL',
            },
            {
              'id': 'fw',
              'subject': 'WG: Zahlungsaufforderung',
              'from': schoolSender,
              'bodyPreview': preview,
              'parentFolderId': 'SENT',
            },
          ],
        },
      });
      await syncPayments(
        store,
        MailGraph(store, dio: Dio()..httpClientAdapter = ad),
        'a@example.org',
      );
      expect(reg.entries(), isEmpty);
    },
  );

  test('Erinnerung: gleiche Zahlung schon markiert (similarPaidOn)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    await store.link(1, 'a2@example.org', 'rt'); // zweite Adresse, selbes Kind
    await store.link(2, 'b@example.org', 'rt'); // Geschwister, eigene Adresse
    await store.link(3, 'g@example.org', 'rt'); // Geschwister, gemeinsam
    await store.link(4, 'g@example.org', 'rt');
    final reg = PaymentRegister(s);
    final marks = PaymentMarks(s);
    void put(
      String address,
      String id, {
      String label = 'Skifahrt',
      int cents = 28000,
      DateTime? due,
      DateTime? received,
      DateTime? marked,
    }) {
      reg.put(
        address,
        id,
        linked: true,
        trusted: true,
        items: [PaymentItem(label, cents)],
        cents: cents,
        due: due,
        received: received,
        now: DateTime(2027, 1, 11),
      );
      if (marked != null) marks.mark(address, id, marked);
    }

    put(
      'a2@example.org',
      'z0',
      due: DateTime(2027, 1, 15),
      received: DateTime(2026, 12, 1),
      marked: DateTime(2026, 12, 5),
    );
    put(
      'b@example.org',
      'zb',
      due: DateTime(2027, 1, 15),
      received: DateTime(2026, 12, 1),
      marked: DateTime(2026, 12, 6),
    );
    DateTime? similar(
      String address, {
      String id = 'z1',
      String label = 'Skifahrt',
      int cents = 28000,
      DateTime? due,
      DateTime? received,
      bool noDue = false,
      bool noReceived = false,
    }) => similarPaidOn(
      store,
      address: address,
      id: id,
      cents: cents,
      firstLabel: label,
      due: noDue ? null : due ?? DateTime(2027, 1, 22),
      received: noReceived ? null : received ?? DateTime(2027, 1, 11),
    );
    expect(similar('a@example.org'), DateTime(2026, 12, 5));
    // Sich selbst zählt nicht; anderer Posten oder Betrag auch nicht.
    expect(similar('a2@example.org', id: 'z0'), isNull);
    expect(similar('a@example.org', label: 'Theater'), isNull);
    expect(similar('a@example.org', cents: 28001), isNull);
    // Frist einen Monat später: eher der nächste Monatsbetrag.
    expect(similar('a@example.org', due: DateTime(2027, 2, 15)), isNull);
    // Markierte Mail kam später, oder mehr als 92 Tage früher: nicht.
    expect(similar('a@example.org', received: DateTime(2026, 11, 30)), isNull);
    expect(similar('a@example.org', received: DateTime(2027, 3, 4)), isNull);
    expect(
      similar('a@example.org', received: DateTime(2027, 3, 3)),
      DateTime(2026, 12, 5),
    );
    // Ohne Fristen nur 21 Tage Eingangsabstand (Monatsbetrag ohne Frist).
    expect(
      similar('a@example.org', noDue: true, received: DateTime(2026, 12, 22)),
      DateTime(2026, 12, 5),
    );
    expect(
      similar('a@example.org', noDue: true, received: DateTime(2026, 12, 23)),
      isNull,
    );
    // Nur eine Seite mit Daten: Frist allein genügt, ohne beides nicht.
    expect(similar('a@example.org', noReceived: true), DateTime(2026, 12, 5));
    expect(similar('a@example.org', noReceived: true, noDue: true), isNull);
    // Geschwister mit eigener Adresse: deren Markierung gilt nicht.
    put('b@example.org', 'zb2', due: DateTime(2027, 1, 22));
    expect(similar('a@example.org', id: 'x'), DateTime(2026, 12, 5));
    expect(marks.paidOn('a2@example.org', 'z0'), isNotNull);
    // Grenze: gemeinsame Adresse von Geschwistern gilt als ein Kind.
    put(
      'g@example.org',
      'g0',
      due: DateTime(2027, 1, 15),
      received: DateTime(2026, 12, 1),
      marked: DateTime(2026, 12, 7),
    );
    expect(similar('g@example.org'), DateTime(2026, 12, 7));
    // Selbst markiert: kein Hinweis, die eigene Marke gilt.
    marks.mark('a@example.org', 'z1', DateTime(2027, 1, 12));
    expect(similar('a@example.org'), isNull);
  });

  test('Erinnerung: Tagesabstand stimmt über die Zeitumstellung', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    PaymentRegister(s).put(
      'a@example.org',
      'z0',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Ausflug', 900)],
      cents: 900,
      due: DateTime(2027, 3, 14),
      received: DateTime(2027, 3, 1),
      now: DateTime(2027, 3, 1),
    );
    PaymentMarks(s).mark('a@example.org', 'z0', DateTime(2027, 3, 2));
    DateTime? at(DateTime due) => PaymentSimilarity(store).paidOn(
      address: 'a@example.org',
      id: 'z1',
      cents: 900,
      firstLabel: 'Ausflug',
      due: due,
      received: DateTime(2027, 3, 20),
    );
    // 14.3. → 4.4. = 21 Tage (über die Umstellung am 28.3.), 5.4. = 22.
    expect(at(DateTime(2027, 4, 4)), DateTime(2027, 3, 2));
    expect(at(DateTime(2027, 4, 5)), isNull);
  });

  test('Erinnerung: markierte Mail gelöscht – Hinweis bleibt', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    final reg = PaymentRegister(s);
    final marks = PaymentMarks(s);
    reg.put(
      'a@example.org',
      'z0',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: DateTime(2099, 1, 15),
      received: DateTime(2026, 12, 1),
    );
    marks.mark('a@example.org', 'z0', DateTime(2026, 12, 5));
    reg.remove('a@example.org', 'z0'); // gelöscht/Papierkorb
    expect(reg.entries(), isEmpty); // Übersicht zeigt sie nicht mehr
    DateTime? similar() => similarPaidOn(
      store,
      address: 'a@example.org',
      id: 'z1',
      cents: 28000,
      firstLabel: 'Skifahrt',
      due: DateTime(2099, 1, 20),
      received: DateTime(2027, 1, 11),
    );
    expect(similar(), DateTime(2026, 12, 5));
    // Marke zurückgenommen: ausgeblendeter Eintrag ganz weg.
    marks.mark('a@example.org', 'z0', null);
    expect(reg.entries(withRemoved: true), isEmpty);
    expect(similar(), isNull);
    // Kommt die markierte Mail zurück, steht sie wieder in der Übersicht.
    marks.mark('a@example.org', 'z0', DateTime(2026, 12, 5));
    reg.put(
      'a@example.org',
      'z0',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: DateTime(2099, 1, 15),
      received: DateTime(2026, 12, 1),
    );
    reg.remove('a@example.org', 'z0');
    reg.put(
      'a@example.org',
      'z0',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: DateTime(2099, 1, 15),
      received: DateTime(2026, 12, 1),
    );
    expect(reg.entries().map((e) => e.id), ['z0']);
    // Trennen löscht auch ausgeblendete Einträge.
    reg.remove('a@example.org', 'z0');
    reg.dropAddress('a@example.org');
    expect(reg.entries(withRemoved: true), isEmpty);
    // Ohne Marke wird beim Entfernen gleich gelöscht.
    reg.put(
      'a@example.org',
      'z2',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Theater', 1200)],
      cents: 1200,
      due: null,
      received: DateTime(2026, 12, 1),
    );
    reg.remove('a@example.org', 'z2');
    expect(reg.entries(withRemoved: true), isEmpty);
  });

  test('Liste: zu alte Einträge fallen auch ohne Schreiben weg', () {
    final s = memSettings();
    final reg = PaymentRegister(s);
    reg.put(
      'a@example.org',
      'alt',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Theater', 1200)],
      cents: 1200,
      due: DateTime(2026, 1, 10),
      received: null,
      now: DateTime(2026, 1, 1),
    );
    expect(reg.entries(now: DateTime(2027, 2, 13)), hasLength(1));
    // 400 Tage nach der Frist: nicht mehr geliefert (PRIVACY.md-Frist).
    expect(reg.entries(now: DateTime(2027, 2, 15)), isEmpty);
  });

  test(
    'Mail kennt ihren Ordner; Papierkorb/Gesendet/Entwürfe gesammelt',
    () async {
      final store = MailStore(memSettings(), secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/mailFolders/deleteditems': (o) => {'id': 'DEL'},
        'GET /v1.0/me/mailFolders/sentitems': (o) => {'id': 'SENT'},
        'GET /v1.0/me/mailFolders/drafts': (o) => {'id': 'DRAFT'},
        'GET /v1.0/me/messages/x1': (o) {
          expect(o.uri.queryParameters[r'$select'], contains('parentFolderId'));
          return {
            'id': 'x1',
            'subject': 'Hallo',
            'parentFolderId': 'SENT',
            'body': {'contentType': 'text', 'content': 'Text'},
          };
        },
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      expect((await g.message('a@example.org', 'x1')).folderId, 'SENT');
      expect(await g.skipFolderIds('a@example.org'), {'DEL', 'SENT', 'DRAFT'});
    },
  );

  test('Übersicht: ohne Bestätigung oben, erledigt, Archiv', () {
    PaymentEntry e(
      String id,
      DateTime? due, {
      DateTime? paid,
      DateTime? confirmed,
    }) => PaymentEntry(
      title: id,
      cents: 100,
      due: due,
      received: DateTime(2026, 9, 1),
      kidName: null,
      kidColor: 0,
      paidOn: paid,
      confirmedOn: confirmed,
      address: 'a',
      id: id,
    );
    final now = DateTime(2027, 1, 12, 9);
    final s = splitPayments([
      e('spaeter', DateTime(2027, 2, 1)),
      e('bald', DateTime(2027, 1, 15)),
      e('heute', DateTime(2027, 1, 12)),
      e('vorbei', DateTime(2026, 12, 1)),
      // Älter als 3 Monate, aber nie bestätigt: bleibt oben.
      e('alt', DateTime(2026, 9, 30)),
      e('ohneFrist', null),
      e('bezahlt', DateTime(2027, 1, 20), paid: DateTime(2027, 1, 10)),
      e(
        'bestaetigt',
        DateTime(2026, 12, 20),
        confirmed: DateTime(2026, 12, 18),
      ),
      e(
        'altBestaetigt',
        DateTime(2026, 8, 1),
        confirmed: DateTime(2026, 7, 30),
      ),
    ], now);
    expect(s.open.map((x) => x.id), [
      'alt',
      'vorbei',
      'heute',
      'bald',
      'spaeter',
      'ohneFrist',
    ]);
    expect(s.done.map((x) => x.id), ['bezahlt', 'bestaetigt']);
    expect(s.archive.map((x) => x.id), ['altBestaetigt']);
  });

  test('Übersicht: Gruppe und Erinnerung wie auf Heute', () {
    PaymentEntry e(
      String id, {
      String? group,
      int conf = 0,
      String? key,
      DateTime? paid,
    }) => PaymentEntry(
      title: id,
      cents: 1200,
      due: DateTime(2027, 1, 5),
      received: DateTime(2026, 12, 1),
      kidName: null,
      kidColor: 0,
      paidOn: paid,
      address: 'a',
      id: id,
      groupKey: group,
      groupSize: group == null ? 0 : 2,
      groupConfirmed: conf,
      paymentKey: key,
    );
    final now = DateTime(2027, 1, 12, 9);
    // 1 von 2 bestätigt: beide Zeilen oben, gezählt wird eine Zahlung.
    final half = [e('g1', group: 'g', conf: 1), e('g2', group: 'g', conf: 1)];
    expect(splitPayments(half, now).open.length, 2);
    expect(paymentsNeedingAttention(half), 1);
    // 2 von 2 bestätigt: erledigt.
    final full = [e('g1', group: 'g', conf: 2), e('g2', group: 'g', conf: 2)];
    expect(splitPayments(full, now).open, isEmpty);
    expect(splitPayments(full, now).done.length, 2);
    // Aufforderung markiert: ihre Erinnerung gilt mit.
    final reminder = [
      e('auf', key: 'p', paid: DateTime(2027, 1, 2)),
      e('erinnerung', key: 'p'),
    ];
    expect(splitPayments(reminder, now).open, isEmpty);
    expect(paymentsNeedingAttention(reminder), 0);
  });

  group('Heute und Übersicht zählen gleich (Nachprüfung 09.12.26)', () {
    test(
      'Erinnerung mit neuer Frist: eine Zeile, nach Marke erledigt',
      () async {
        final s = memSettings();
        final store = MailStore(s, secrets: MemorySecretStore());
        await store.link(1, 'a@example.org', 'rt');
        final reg = PaymentRegister(s);
        final now = DateTime(2027, 1, 12, 9);
        reg.put(
          'a@example.org',
          'auf',
          linked: true,
          trusted: true,
          items: const [PaymentItem('Skifahrt', 28000)],
          cents: 28000,
          due: DateTime(2027, 1, 5),
          received: DateTime(2026, 12, 20),
          now: now,
        );
        reg.put(
          'a@example.org',
          'eri',
          linked: true,
          trusted: true,
          items: const [PaymentItem('Skifahrt', 28000)],
          cents: 28000,
          due: DateTime(2027, 1, 19),
          received: DateTime(2027, 1, 8),
          subject: 'Zahlungserinnerung Skifahrt',
          now: now,
        );
        var e = livePaymentEntries(de, store, const [], now: now);
        expect(splitPayments(e, now).open.map((x) => x.id), ['eri']);
        expect(paymentsNeedingAttention(e), 1);
        expect(todayPayments(store, 1, now).map((p) => p.id), ['eri']);
        PaymentMarks(s).mark('a@example.org', 'auf', now);
        e = livePaymentEntries(de, store, const [], now: now);
        final sp = splitPayments(e, now);
        expect(sp.open, isEmpty);
        // Es vertritt die markierte Mail, nicht die unmarkierte Erinnerung.
        expect(sp.done.map((x) => x.id), ['auf']);
        expect(sp.done.single.paidOn, isNotNull);
        expect(todayPayments(store, 1, now), isEmpty);
      },
    );

    for (final newestAt in ['a', 'b']) {
      test(
        'zwei Adressen, Bestätigung nur an einer (neueste an $newestAt@)',
        () async {
          final s = memSettings();
          final store = MailStore(s, secrets: MemorySecretStore());
          await store.link(1, 'a@example.org', 'rt');
          await store.link(1, 'b@example.org', 'rt');
          // Verbunden vor allen Mails: keine Altfälle (paymentIsLegacy).
          for (final a in ['a@example.org', 'b@example.org']) {
            PaymentSince(s).set(a, DateTime(2026, 9, 1));
          }
          final reg = PaymentRegister(s);
          final now = DateTime(2027, 1, 12, 9);
          for (final (id, due, rec) in [
            ('sep', DateTime(2026, 9, 30), DateTime(2026, 9, 10, 8)),
            ('okt', DateTime(2026, 10, 30), DateTime(2026, 10, 10, 8)),
          ]) {
            for (final addr in ['a', 'b']) {
              reg.put(
                '$addr@example.org',
                '$addr-$id',
                linked: true,
                trusted: true,
                items: const [PaymentItem('Kopiergeld', 1200)],
                cents: 1200,
                due: due,
                received: rec.add(Duration(days: addr == newestAt ? 1 : 0)),
                now: now,
              );
            }
          }
          PaymentReceipts(s).put(
            'a@example.org',
            'r1',
            linked: true,
            trusted: true,
            cents: 1200,
            received: DateTime(2026, 11, 2),
            messageId: 'x1',
            now: now,
          );
          final e = livePaymentEntries(de, store, const [], now: now);
          expect(paymentsNeedingAttention(e), 1);
          expect(todayPayments(store, 1, now).length, 1);
        },
      );
    }

    test('Schule schickt eine Forderung erneut (gleiche Adresse)', () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final reg = PaymentRegister(s);
      final now = DateTime(2027, 1, 12, 9);
      void put(String id, DateTime due, DateTime rec) => reg.put(
        'a@example.org',
        id,
        linked: true,
        trusted: true,
        items: const [PaymentItem('Kopiergeld', 1200)],
        cents: 1200,
        due: due,
        received: rec,
        now: now,
      );
      PaymentSince(s).set('a@example.org', DateTime(2026, 9, 1));
      put('sep', DateTime(2026, 9, 30), DateTime(2026, 9, 10));
      put('okt', DateTime(2026, 10, 30), DateTime(2026, 10, 10));
      PaymentReceipts(s).put(
        'a@example.org',
        'r1',
        linked: true,
        trusted: true,
        cents: 1200,
        received: DateTime(2026, 11, 2),
        messageId: 'x1',
        now: now,
      );
      put('sep2', DateTime(2026, 9, 30), DateTime(2026, 11, 20));
      final e = livePaymentEntries(de, store, const [], now: now);
      expect(paymentsNeedingAttention(e), todayPayments(store, 1, now).length);
    });
  });

  group('Altfälle beim ersten Verbinden (Abnahme 09.12.26)', () {
    final since = DateTime(2027, 1, 12);
    test(
      'paymentIsLegacy: Frist, ohne Frist, bestätigt, nach dem Verbinden',
      () {
        bool legacy(DateTime? due, DateTime? rec, {DateTime? confirmed}) =>
            paymentIsLegacy(due, rec, since, confirmedOn: confirmed);
        // Frist läuft noch bzw. höchstens 4 Wochen vorbei: weiter offen.
        expect(legacy(DateTime(2027, 2, 1), DateTime(2027, 1, 2)), isFalse);
        expect(legacy(DateTime(2026, 12, 15), DateTime(2026, 12, 1)), isFalse);
        // Genau 28 Tage vorher noch nicht, 29 Tage schon.
        expect(legacy(DateTime(2026, 12, 15), null), isFalse);
        expect(legacy(DateTime(2026, 12, 14), null), isTrue);
        // Ohne Frist zählt der Eingang.
        expect(legacy(null, DateTime(2026, 12, 20)), isFalse);
        expect(legacy(null, DateTime(2026, 11, 1)), isTrue);
        // Schon bestätigt: Archiv, gleich wie alt.
        expect(
          legacy(
            DateTime(2027, 2, 1),
            DateTime(2027, 1, 5),
            confirmed: DateTime(2027, 1, 10),
          ),
          isTrue,
        );
        // Nach dem Verbinden eingegangen: nie Altfall.
        expect(legacy(DateTime(2026, 9, 1), DateTime(2027, 1, 13)), isFalse);
        expect(
          legacy(null, DateTime(2027, 1, 13), confirmed: DateTime(2027, 1, 14)),
          isFalse,
        );
        // Erst nach dem Verbinden bestätigt: kein Altfall (erledigt, nicht
        // gleich Archiv).
        expect(
          legacy(
            DateTime(2027, 2, 1),
            DateTime(2027, 1, 5),
            confirmed: DateTime(2027, 1, 20),
          ),
          isFalse,
        );
        expect(paymentIsLegacy(DateTime(2020, 1, 1), null, null), isFalse);
      },
    );

    test(
      'Heute und Übersicht: alt ins Archiv, Erinnerung danach zählt',
      () async {
        final s = memSettings();
        final store = MailStore(s, secrets: MemorySecretStore());
        await store.link(1, 'a@example.org', 'rt');
        PaymentSince(s).set('a@example.org', since);
        final reg = PaymentRegister(s);
        final now = DateTime(2027, 1, 20, 9);
        void put(String id, String label, DateTime? due, DateTime rec) =>
            reg.put(
              'a@example.org',
              id,
              linked: true,
              trusted: true,
              items: [PaymentItem(label, 1500)],
              cents: 1500,
              due: due,
              received: rec,
              now: now,
            );
        put('alt', 'Wandertag', DateTime(2026, 6, 1), DateTime(2026, 5, 10));
        put('neu', 'Theater', DateTime(2027, 1, 5), DateTime(2026, 12, 20));
        put('kino', 'Kino', DateTime(2026, 5, 1), DateTime(2026, 4, 10));
        var e = livePaymentEntries(de, store, const [], now: now);
        var sp = splitPayments(e, now);
        expect(sp.open.map((x) => x.id), ['neu']);
        expect(sp.archive.map((x) => x.id).toSet(), {'alt', 'kino'});
        expect(paymentsNeedingAttention(e), 1);
        expect(todayPayments(store, 1, now).map((p) => p.id), ['neu']);
        // Die Schule erinnert nach dem Verbinden an den Wandertag.
        reg.put(
          'a@example.org',
          'erinnerung',
          linked: true,
          trusted: true,
          items: const [PaymentItem('Wandertag', 1500)],
          cents: 1500,
          due: DateTime(2027, 1, 30),
          received: DateTime(2027, 1, 15),
          subject: 'Zahlungserinnerung Wandertag',
          now: now,
        );
        e = livePaymentEntries(de, store, const [], now: now);
        sp = splitPayments(e, now);
        expect(sp.open.map((x) => x.id).toSet(), {'neu', 'erinnerung'});
        expect(paymentsNeedingAttention(e), 2);
        expect(todayPayments(store, 1, now).map((p) => p.id).toSet(), {
          'neu',
          'erinnerung',
        });
      },
    );

    test('zweite Adresse desselben Kindes später verbunden', () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'vater@example.org', 'rt');
      await store.link(1, 'mutter@example.org', 'rt');
      PaymentSince(s).set('vater@example.org', DateTime(2026, 10, 1));
      PaymentSince(s).set('mutter@example.org', DateTime(2026, 12, 9));
      final now = DateTime(2026, 12, 9, 12);
      for (final a in ['vater@example.org', 'mutter@example.org']) {
        PaymentRegister(s).put(
          a,
          'x-$a',
          linked: true,
          trusted: true,
          items: const [PaymentItem('Ausflug', 1500)],
          cents: 1500,
          due: DateTime(2026, 10, 15),
          received: DateTime(2026, 10, 1),
          now: now,
        );
      }
      final e = livePaymentEntries(de, store, const [], now: now);
      expect(paymentsNeedingAttention(e), 1);
      expect(todayPayments(store, 1, now).length, 1);
    });

    test('gemischte Gruppe: Altfall gilt als erledigt, die Bestätigung fällt '
        'auf die neue Zahlung (Abnahme 09.12.26)', () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      PaymentSince(s).set('a@example.org', DateTime(2026, 12, 1));
      final now = DateTime(2026, 12, 20, 9);
      final reg = PaymentRegister(s);
      reg.put(
        'a@example.org',
        'alt',
        linked: true,
        trusted: true,
        items: const [PaymentItem('Kopiergeld', 1200)],
        cents: 1200,
        due: DateTime(2026, 9, 1),
        received: DateTime(2026, 8, 20),
        now: now,
      );
      reg.put(
        'a@example.org',
        'neu',
        linked: true,
        trusted: true,
        items: const [PaymentItem('Werkstoff', 1200)],
        cents: 1200,
        due: null,
        received: DateTime(2026, 12, 10),
        now: now,
      );
      PaymentReceipts(s).put(
        'a@example.org',
        'r1',
        linked: true,
        trusted: true,
        cents: 1200,
        received: DateTime(2026, 12, 15),
        messageId: 'm1',
        now: now,
      );
      final e = livePaymentEntries(de, store, const [], now: now);
      expect(paymentsNeedingAttention(e), 0);
      expect(todayPayments(store, 1, now), isEmpty);
      final sp = splitPayments(e, now);
      expect(sp.open, isEmpty);
      expect(sp.archive.map((x) => x.id), contains('alt'));
    });

    test('link setzt den Tag nur für eine neue Adresse – auch nicht beim '
        'Wechsel von Schüler- zu Elternadresse (seit 9563)', () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'kind@example.org', 'rt', student: true);
      final t = DateTime.now();
      expect(
        PaymentSince(s).of('kind@example.org'),
        DateTime(t.year, t.month, t.day),
      );
      PaymentSince(s).set('kind@example.org', DateTime(2026, 1, 1));
      await store.link(2, 'kind@example.org', 'rt', student: false);
      expect(PaymentSince(s).of('kind@example.org'), DateTime(2026, 1, 1));
      // Erneute Anmeldung derselben Elternadresse lässt den Tag.
      PaymentSince(s).set('kind@example.org', DateTime(2026, 1, 1));
      await store.link(2, 'kind@example.org', 'rt2');
      expect(PaymentSince(s).of('kind@example.org'), DateTime(2026, 1, 1));
    });

    test(
      'Tag des Verbindens auch für eine Schüleradresse (seit 9563)',
      () async {
        final s = memSettings();
        final store = MailStore(s, secrets: MemorySecretStore());
        await store.link(4, 'kind@example.org', 'rt', student: true);
        PaymentSince(s).set('kind@example.org', DateTime(2026, 1, 1));
        expect(paymentSinceByAddress(store, DateTime(2026, 12, 11)), {
          'kind@example.org': DateTime(2026, 1, 1),
        });
      },
    );

    test('Umstieg: ohne gespeicherten Tag gilt der erste Abruf', () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      // Wie eine vor 9548 verbundene Adresse: kein Tag gespeichert.
      PaymentSince(s).dropAddress('a@example.org');
      expect(PaymentSince(s).of('a@example.org'), isNull);
      final now = DateTime(2027, 1, 20, 9);
      PaymentRegister(s).put(
        'a@example.org',
        'alt',
        linked: true,
        trusted: true,
        items: const [PaymentItem('Ausflug', 900)],
        cents: 900,
        due: DateTime(2026, 10, 1),
        received: DateTime(2026, 9, 10),
        now: now,
      );
      expect(todayPayments(store, 1, now), isEmpty);
      expect(PaymentSince(s).of('a@example.org'), DateTime(2027, 1, 20));
      // Trennen räumt den Tag ab.
      await store.unlink(1, 'a@example.org');
      expect(PaymentSince(s).of('a@example.org'), isNull);
    });
  });

  test(
    'Kopie derselben Mail in zweitem Ordner: eine Zahlung (09.12.26)',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      PaymentSince(s).set('a@example.org', DateTime(2026, 9, 1));
      final now = DateTime(2026, 12, 9, 9);
      final reg = PaymentRegister(s);
      for (final id in ['posteingang', 'archiv']) {
        reg.put(
          'a@example.org',
          id,
          linked: true,
          trusted: true,
          items: const [PaymentItem('Probefahrt', 16500)],
          cents: 16500,
          due: DateTime(2026, 11, 13),
          received: DateTime(2026, 10, 12),
          messageId: '<abc@schule.example>',
          now: now,
        );
      }
      PaymentReceipts(s).put(
        'a@example.org',
        'r1',
        linked: true,
        trusted: true,
        cents: 16500,
        received: DateTime(2026, 10, 26),
        messageId: '<rc@schule.example>',
        now: now,
      );
      final e = livePaymentEntries(de, store, const [], now: now);
      expect(paymentsNeedingAttention(e), 0);
      expect(e.every((x) => x.groupKey == null), isTrue);
      expect(e.where((x) => x.confirmedOn != null), isNotEmpty);
      expect(todayPayments(store, 1, now), isEmpty);
    },
  );

  test('Kopie: alter Eintrag heilt, Geschwister bleiben getrennt', () {
    final s = memSettings();
    final now = DateTime(2026, 12, 9, 9);
    final reg = PaymentRegister(s);
    void put(String id, {String messageId = '', bool full = false}) => reg.put(
      'a@example.org',
      id,
      linked: true,
      trusted: true,
      items: const [PaymentItem('Probefahrt', 16500)],
      cents: 16500,
      due: DateTime(2026, 11, 13),
      received: DateTime(2026, 10, 12),
      messageId: messageId,
      full: full,
      now: now,
    );
    PaymentReceipts(s).put(
      'a@example.org',
      'r1',
      linked: true,
      trusted: true,
      cents: 16500,
      received: DateTime(2026, 10, 26),
      messageId: '<rc@schule.example>',
      now: now,
    );
    // Alte Einträge ohne Kürzel: zwei Zahlungen, Gruppe.
    put('x1');
    put('x2');
    expect(storedPaymentMatch(s, now: now).groups, isNotEmpty);
    // Erneut eingetragen mit Message-ID: eine Zahlung, bestätigt.
    put('x1', messageId: '<m@schule.example>');
    put('x2', messageId: '<m@schule.example>');
    var m = storedPaymentMatch(s, now: now);
    expect(m.groups, isEmpty);
    expect(m.confirmed.length, 2);
    // Mailansicht ohne Message-ID behält das Kürzel.
    put('x1', full: true);
    m = storedPaymentMatch(s, now: now);
    expect(m.groups, isEmpty);
    // Geschwister an gemeinsamer Adresse: zwei echte Mails bleiben getrennt.
    put('x2', messageId: '<n@schule.example>');
    expect(storedPaymentMatch(s, now: now).groups, isNotEmpty);
  });

  testWidgets('Übersicht nennt Eingang der Mail und Tag der Bestätigung', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        theme: ThemeData(fontFamily: kitFont),
        home: Scaffold(
          body: PaymentsPage(
            now: DateTime(2026, 12, 9),
            onOpen: (_) {},
            archiveOpen: true,
            entries: [
              PaymentEntry(
                title: 'Probefahrt',
                cents: 16500,
                due: DateTime(2026, 11, 13),
                received: DateTime(2026, 10, 12),
                kidName: 'Tim',
                kidColor: 1,
                paidOn: null,
                confirmedOn: DateTime(2026, 10, 26),
                address: 'a',
                id: '1',
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Mail vom'), findsOneWidget);
    expect(find.textContaining('12.10.'), findsOneWidget);
    expect(find.textContaining('bestätigt am'), findsOneWidget);
    expect(find.textContaining('26.10.'), findsOneWidget);
  });

  test('Mehr: Stand der Zahlungen in einer Zeile', () {
    PaymentEntry e(String id, {DateTime? paid, DateTime? confirmed}) =>
        PaymentEntry(
          title: id,
          cents: 100,
          due: DateTime(2027, 1, 5),
          received: null,
          kidName: null,
          kidColor: 0,
          paidOn: paid,
          confirmedOn: confirmed,
          address: 'a',
          id: id,
        );
    final d = DateTime(2027, 1, 2);
    expect(paymentsSummary(de, const []), 'Noch keine Zahlung erkannt');
    expect(
      paymentsSummary(de, [
        e('1'),
        e('2'),
        e('3', confirmed: d),
        e('4', confirmed: d),
        e('5', confirmed: d, paid: d),
        e('6', paid: d),
      ]),
      '2 ohne Bestätigung · 3 bestätigt · 1 als bezahlt markiert',
    );
  });

  test(
    'Heute: ohne Bestätigung und Marke, auch nach der Frist, eigene Adresse',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      await store.link(2, 'b@example.org', 'rt');
      final reg = PaymentRegister(s);
      final now = DateTime(2027, 1, 12, 9);
      void put(String addr, String id, DateTime? due) => reg.put(
        addr,
        id,
        linked: true,
        trusted: true,
        items: [PaymentItem(id, 100)],
        cents: 100,
        due: due,
        received: DateTime(2027, 1, 2),
        now: now,
      );
      put('a@example.org', 'heute', DateTime(2027, 1, 12));
      put('a@example.org', 'spaet', DateTime(2027, 3, 1));
      put('a@example.org', 'gestern', DateTime(2027, 1, 11));
      put('a@example.org', 'ohneFrist', null);
      put('a@example.org', 'bezahlt', DateTime(2027, 1, 13));
      put('b@example.org', 'anderes', DateTime(2027, 1, 13));
      PaymentMarks(s).mark('a@example.org', 'bezahlt', now);
      final got = todayPayments(store, 1, now);
      expect(got.map((p) => p.id).toSet(), {
        'heute',
        'spaet',
        'gestern',
        'ohneFrist',
      });
      expect(got.firstWhere((p) => p.id == 'ohneFrist').due, isNull);
    },
  );

  test('Zeile auf Heute: neutral, eine je Kind', () {
    ChildToday kid(List<OpenPayment> p) => ChildToday(
      firstName: 'Lena',
      school: 'Musterschule',
      className: '8B',
      colorIndex: 0,
      payments: p,
    );
    final now = DateTime(2027, 1, 12, 7);
    final one = kidHints(
      kid([
        OpenPayment(
          title: 'Skifahrt Klasse 8',
          cents: 28000,
          due: DateTime(2027, 1, 15),
          address: 'a',
          id: '1',
        ),
      ]),
      now,
      de,
    ).where((h) => h.kind == HintKind.payment).single;
    expect(one.subject, 'Skifahrt Klasse 8 · 280,00 €');
    expect(one.what, startsWith('bis '));
    expect(one.day, isNull);
    final two = kidHints(
      kid([
        OpenPayment(
          title: 'Kopiergeld',
          cents: 500,
          due: DateTime(2027, 1, 22),
          address: 'a',
          id: '3',
        ),
        OpenPayment(
          title: 'Theater',
          cents: 1200,
          due: DateTime(2027, 1, 19),
          address: 'a',
          id: '2',
        ),
      ]),
      now,
      de,
    ).where((h) => h.kind == HintKind.payment).single;
    expect(two.subject, '2 Zahlungen · 17,00 €');
    expect(two.what, startsWith('nächste bis '));
    expect(two.what, contains('19.1.'));
    // Nach der Frist (Abnahme 09.12.26): sachlich „Frist war …“.
    OpenPayment p(String id, DateTime? due) =>
        OpenPayment(title: id, cents: 100, due: due, address: 'a', id: id);
    String what(List<OpenPayment> l) => kidHints(
      kid(l),
      now,
      de,
    ).where((h) => h.kind == HintKind.payment).single.what;
    expect(what([p('a', DateTime(2027, 1, 5))]), startsWith('Frist war '));
    expect(
      what([p('a', DateTime(2027, 1, 20)), p('b', DateTime(2027, 1, 5))]),
      startsWith('erste Frist war '),
    );
    expect(what([p('a', null)]), 'ohne Frist');
    expect(
      what([p('a', null), p('b', DateTime(2027, 1, 20))]),
      startsWith('nächste bis '),
    );
    // Eigene Gruppe „ZAHLUNG“ vor „HEUTE“ (groupHints).
    final groups = groupHints([
      KidHint(
        kind: HintKind.substitution,
        title: 'x',
        subject: 'x',
        what: 'x',
        day: DateTime(2027, 1, 12),
      ),
      one,
    ], DateTime(2027, 1, 12));
    expect(groups.map((g) => g.payments), [true, false]);
    for (final h in [one, two]) {
      expect(h.title.toLowerCase(), isNot(contains('offen')));
    }
  });

  test(
    'Benachrichtigung: Zahlung beim Eintreffen, Suche füllt die Liste',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final preview = lined.replaceAll(RegExp(r'\s+'), ' ').substring(0, 255);
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/mailFolders/inbox/messages': (o) => {
          'value': [
            {
              'id': 'z1',
              'subject': 'Musterschule: Zahlungsaufforderung',
              'isRead': false,
              'receivedDateTime': '2026-12-02T08:00:00Z',
              'from': schoolSender,
              'bodyPreview': preview,
            },
          ],
        },
        'GET /v1.0/me/messages': (o) => {
          'value': [
            {
              'id': 'z0',
              'subject': 'Musterschule: Zahlungsaufforderung',
              'isRead': true,
              'receivedDateTime': '2026-11-02T08:00:00Z',
              'from': schoolSender,
              'bodyPreview': preview,
            },
          ],
        },
      });
      final r = await buildMailSummary(
        store: store,
        graph: MailGraph(store, dio: Dio()..httpClientAdapter = ad),
        owners: {1: 'Lena'},
        t: de,
        now: DateTime(2026, 12, 3, 12),
      );
      // Dieselbe Aufforderung kam schon einen Monat früher (z0, gleiche
      // Frist): Die neue gilt als Erinnerung (remindsOf, Wunsch 05.12.26).
      expect(
        r[1]!.single.line(de, DateTime(2026, 12, 3)),
        startsWith('Lena: Zahlungserinnerung: Skifahrt Klasse 8 bis '),
      );
      // Die ungelesene Zahlungsmail kommt gleich mit (nicht erst über den
      // Suchindex).
      expect(PaymentRegister(s).entries().map((e) => e.id).toSet(), {
        'z0',
        'z1',
      });
      final search = ad.calls.firstWhere(
        (c) => c.uri.path == '/v1.0/me/messages',
      );
      expect(
        ad.calls
            .where((c) => c.uri.path == '/v1.0/me/messages')
            .map((c) => c.uri.queryParameters[r'$search'])
            .toSet(),
        {'"Zahlungsaufforderung"', '"Überweisung eingegangen"'},
      );
      expect(search.headers['Prefer'], 'IdType="ImmutableId"');
    },
  );

  testWidgets('Übersicht: ohne Bestätigung oben, erledigte sichtbar, '
      'Archiv zu', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        theme: ThemeData(fontFamily: kitFont),
        home: PaymentsPage(
          now: DateTime(2027, 1, 12),
          entries: [
            PaymentEntry(
              title: 'Skifahrt',
              cents: 28000,
              due: DateTime(2027, 1, 15),
              received: null,
              kidName: 'Lena',
              kidColor: 0,
              paidOn: null,
              address: 'a',
              id: '1',
            ),
            PaymentEntry(
              title: 'Wandertag',
              cents: 900,
              due: DateTime(2027, 1, 20),
              received: null,
              kidName: 'Tim',
              kidColor: 1,
              paidOn: DateTime(2027, 1, 2),
              address: 'b',
              id: '2',
            ),
            PaymentEntry(
              title: 'Wandertag 2026',
              cents: 900,
              due: DateTime(2026, 6, 20),
              received: null,
              kidName: 'Tim',
              kidColor: 1,
              paidOn: null,
              confirmedOn: DateTime(2026, 6, 18),
              address: 'b',
              id: '3',
            ),
            PaymentEntry(
              title: 'Kopiergeld alt',
              cents: 500,
              due: DateTime(2026, 5, 1),
              received: null,
              kidName: 'Tim',
              kidColor: 1,
              paidOn: null,
              address: 'b',
              id: '4',
              legacy: true,
            ),
          ],
        ),
      ),
    );
    expect(find.text('OHNE BESTÄTIGUNG'), findsOneWidget);
    expect(find.text('BESTÄTIGT ODER MARKIERT'), findsOneWidget);
    expect(find.text('Skifahrt'), findsOneWidget);
    // Markiert, Frist in den letzten 3 Monaten: sichtbar, nicht im Archiv.
    expect(find.text('Wandertag'), findsOneWidget);
    expect(find.textContaining('markiert am'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Skifahrt')).dy,
      lessThan(t.getTopLeft(find.text('Wandertag')).dy),
    );
    expect(find.text('Wandertag 2026'), findsNothing);
    // Altfall: nicht oben, im Archiv mit „vor dem Verbinden“.
    expect(find.text('Kopiergeld alt'), findsNothing);
    expect(find.text('Archiv · 2'), findsOneWidget);
    await t.tap(find.text('Archiv · 2'));
    await t.pumpAndSettle();
    expect(find.text('Wandertag 2026'), findsOneWidget);
    expect(find.text('Kopiergeld alt'), findsOneWidget);
    expect(find.textContaining('· vor dem Verbinden'), findsOneWidget);
    expect(find.textContaining('ffen'), findsNothing);
  });
}
