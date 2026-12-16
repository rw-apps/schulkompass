import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_notify.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';
import 'package:lanis/fork/ui/kit.dart';
import 'package:lanis/fork/ui/messages/payments_page.dart';
import 'package:lanis/fork/ui/messages/payments_route.dart';
import 'package:liblanis/liblanis.dart';

import 'mail_data_test.dart'
    show FakeAdapter, memSettings, schoolSender, tokenPath;

// Erfundene Namen, Beträge, Adressen.
final de = forkL10nFor('de');

const receiptText =
    'Sehr geehrte Erziehungsberechtigte von Lena Muster,\n\n'
    'Ihre Überweisung in Höhe von 12,00 € haben wir erhalten. Damit ist der '
    'Betrag beglichen.\n\n'
    'Mit freundlichen Grüßen\n'
    'Musterschule';

RegisteredPayment req(
  String id, {
  String address = 'a@example.org',
  String label = 'Theater',
  int cents = 1200,
  DateTime? due,
  DateTime? received,
  bool reminder = false,
}) => RegisteredPayment(
  address: address,
  id: id,
  firstLabel: label,
  count: 1,
  cents: cents,
  due: due,
  received: received,
  reminder: reminder,
);

PaymentReceipt rec(
  String id,
  DateTime day, {
  String address = 'a@example.org',
  int cents = 1200,
}) => PaymentReceipt(address: address, id: id, cents: cents, received: day);

void main() {
  group('parsePaymentReceipt', () {
    test('Betrag aus dem Satz der Vorlage', () {
      expect(parsePaymentReceipt('Überweisung eingegangen', receiptText), 1200);
      expect(
        parsePaymentReceipt(
          'x',
          'Ihre Überweisung in Höhe von 1.234,50 € haben wir erhalten.',
        ),
        123450,
      );
      // Zeilenumbrüche und geschützte Leerzeichen im Satz.
      expect(
        parsePaymentReceipt(
          '',
          'Ihre Überweisung in Höhe\nvon 48,00 € haben wir erhalten.',
        ),
        4800,
      );
    });

    test('ohne den ganzen Satz oder als Aufforderung: null', () {
      expect(parsePaymentReceipt('Überweisung eingegangen', 'Danke!'), isNull);
      expect(
        parsePaymentReceipt(
          'Zahlungsaufforderung',
          'Ihre Überweisung in Höhe von 12,00 € haben wir erhalten.',
        ),
        isNull,
      );
      expect(
        parsePaymentReceipt(
          '',
          'Bitte überweisen Sie den Betrag in Höhe von 12,00 € bis zum '
              '1. März 2099.',
        ),
        isNull,
      );
    });
  });

  group('matchPaymentReceipts', () {
    test('eine passende Zahlung: bestätigt', () {
      final m = matchPaymentReceipts(
        [req('z1', received: DateTime(2026, 11, 2))],
        [rec('e1', DateTime(2026, 11, 10))],
      );
      expect(m.confirmed['a@example.org|z1'], DateTime(2026, 11, 10));
      expect(m.groups, isEmpty);
      expect(m.receiptTargets['a@example.org|e1']!.single.id, 'z1');
    });

    test('Bestätigung vor der Aufforderung, anderer Betrag, andere '
        'Adresse: keine Zuordnung', () {
      final m = matchPaymentReceipts(
        [req('z1', received: DateTime(2026, 11, 20))],
        [
          rec('e1', DateTime(2026, 11, 10)),
          rec('e2', DateTime(2026, 11, 25), cents: 1300),
          rec('e3', DateTime(2026, 11, 25), address: 'b@example.org'),
        ],
      );
      expect(m.confirmed, isEmpty);
      expect(m.receiptTargets, isEmpty);
    });

    test('am selben Tag wie die Aufforderung: zählt', () {
      final m = matchPaymentReceipts(
        [req('z1', received: DateTime(2026, 11, 10))],
        [rec('e1', DateTime(2026, 11, 10))],
      );
      expect(m.confirmed.keys, ['a@example.org|z1']);
    });

    test('zwei gleiche Beträge, eine Bestätigung: Gruppe, kein Raten', () {
      final reqs = [
        req(
          'z1',
          due: DateTime(2026, 12, 12),
          received: DateTime(2026, 11, 20),
        ),
        req(
          'z2',
          label: 'Klassenkasse',
          due: DateTime(2026, 12, 15),
          received: DateTime(2026, 11, 24),
        ),
      ];
      final m = matchPaymentReceipts(reqs, [rec('e1', DateTime(2026, 12, 2))]);
      expect(m.confirmed, isEmpty);
      final g = m.groups['a@example.org|z1']!;
      expect((g.size, g.confirmed, g.last), (2, 1, DateTime(2026, 12, 2)));
      expect(m.groups['a@example.org|z2']!.key, g.key);
      expect(m.receiptTargets['a@example.org|e1']!.map((r) => r.id), [
        'z1',
        'z2',
      ]);

      // Zweite Bestätigung: beide bestätigt, Tag der letzten.
      final both = matchPaymentReceipts(reqs, [
        rec('e1', DateTime(2026, 12, 2)),
        rec('e2', DateTime(2026, 12, 4)),
      ]);
      expect(both.groups, isEmpty);
      expect(both.confirmed, {
        'a@example.org|z1': DateTime(2026, 12, 4),
        'a@example.org|z2': DateTime(2026, 12, 4),
      });
    });

    test('erste Zahlung bestätigt, zweite kommt später: eindeutig', () {
      final m = matchPaymentReceipts(
        [
          req('z1', received: DateTime(2026, 9, 1), due: DateTime(2026, 9, 20)),
          req(
            'z2',
            received: DateTime(2026, 11, 1),
            due: DateTime(2026, 11, 20),
          ),
        ],
        [rec('e1', DateTime(2026, 9, 10)), rec('e2', DateTime(2026, 11, 10))],
      );
      expect(m.confirmed, {
        'a@example.org|z1': DateTime(2026, 9, 10),
        'a@example.org|z2': DateTime(2026, 11, 10),
      });
    });

    test('Erinnerung ist dieselbe Zahlung', () {
      final m = matchPaymentReceipts(
        [
          req(
            'z1',
            due: DateTime(2026, 12, 1),
            received: DateTime(2026, 11, 1),
          ),
          // Erinnerung mit neuer Frist.
          req(
            'z2',
            due: DateTime(2026, 12, 15),
            received: DateTime(2026, 12, 3),
            reminder: true,
          ),
        ],
        [rec('e1', DateTime(2026, 12, 5))],
      );
      expect(m.groups, isEmpty);
      expect(m.confirmed.keys.toSet(), {
        'a@example.org|z1',
        'a@example.org|z2',
      });
      expect(
        {for (final k in m.confirmed.keys) m.paymentOf[k]},
        {'a@example.org|z1'},
      );
    });

    test('ganz gleiche Mails an EINE Adresse (Geschwister): Gruppe statt '
        'falscher Bestätigung', () {
      final m = matchPaymentReceipts(
        [
          for (final id in ['z1', 'z1b'])
            req(
              id,
              due: DateTime(2026, 12, 1),
              received: DateTime(2026, 11, 1),
            ),
        ],
        [rec('e1', DateTime(2026, 11, 5))],
      );
      expect(m.confirmed, isEmpty);
      expect(m.groups['a@example.org|z1b']!.size, 2);
    });

    test('Aufforderung ohne Eingangstag nimmt keine Bestätigung auf', () {
      final m = matchPaymentReceipts(
        [req('z1')],
        [rec('e1', DateTime(2026, 11, 5))],
      );
      expect(m.confirmed, isEmpty);
      expect(m.receiptTargets, isEmpty);
    });

    test('überzählige Bestätigung nach dem Schließen: ohne Zuordnung', () {
      final m = matchPaymentReceipts(
        [req('z1', received: DateTime(2026, 11, 1))],
        [rec('e1', DateTime(2026, 11, 5)), rec('e2', DateTime(2026, 11, 6))],
      );
      expect(m.receiptTargets.keys, ['a@example.org|e1']);
    });

    test('Gruppe wächst: neue Zahlung kommt in die offene Gruppe', () {
      final m = matchPaymentReceipts(
        [
          req('z1', received: DateTime(2026, 11, 1)),
          req('z2', received: DateTime(2026, 11, 2)),
          req('z3', received: DateTime(2026, 11, 10)),
        ],
        [rec('e1', DateTime(2026, 11, 5)), rec('e2', DateTime(2026, 11, 12))],
      );
      final g = m.groups['a@example.org|z3']!;
      expect((g.size, g.confirmed), (3, 2));
      expect(m.groups['a@example.org|z1']!.key, g.key);
    });

    test('ohne Erinnerung im Betreff: zwei Zahlungen', () {
      final m = matchPaymentReceipts(
        [
          req(
            'z1',
            due: DateTime(2026, 12, 1),
            received: DateTime(2026, 11, 1),
          ),
          req(
            'z2',
            due: DateTime(2026, 12, 15),
            received: DateTime(2026, 12, 3),
          ),
        ],
        [rec('e1', DateTime(2026, 12, 5))],
      );
      expect(m.groups.length, 2);
    });
  });

  test('possiblyOpenPayments: Gruppe nur so oft, wie Bestätigungen fehlen', () {
    final reqs = [
      req('z1', due: DateTime(2026, 12, 15), received: DateTime(2026, 11, 20)),
      req(
        'z2',
        label: 'Klassenkasse',
        due: DateTime(2026, 12, 12),
        received: DateTime(2026, 11, 24),
      ),
      req('z3', cents: 850, due: DateTime(2026, 12, 18)),
    ];
    final m = matchPaymentReceipts(reqs, [rec('e1', DateTime(2026, 12, 2))]);
    // Fester Tag: Ohne now hing der Test am heutigen Datum – nach den
    // Fristen der Gruppe (12./15.12.) wählt die Funktion eine andere Zahlung
    // (Testlauf 16.12.26 rot). Die Tests unten nutzen ebenfalls den 06.12.
    final now = DateTime(2026, 12, 6);
    expect(possiblyOpenPayments(reqs, m, const {}, now: now).map((r) => r.id), [
      'z3',
      'z2', // früheste Frist der Gruppe
    ]);
    // Eine selbst markiert: die andere bleibt (die Bestätigung war
    // wahrscheinlich die markierte).
    expect(
      possiblyOpenPayments(reqs, m, {
        'a@example.org|z2': DateTime(2026, 12, 1),
      }, now: now).map((r) => r.id),
      ['z3', 'z1'],
    );
  });

  test('possiblyOpenPayments: abgelaufene Frist verdrängt die kommende '
      'nicht', () {
    final reqs = [
      req('z1', due: DateTime(2026, 12, 1), received: DateTime(2026, 11, 1)),
      req(
        'z2',
        label: 'Klassenkasse',
        due: DateTime(2026, 12, 8),
        received: DateTime(2026, 11, 2),
      ),
    ];
    final m = matchPaymentReceipts(reqs, [rec('e1', DateTime(2026, 11, 5))]);
    expect(
      possiblyOpenPayments(
        reqs,
        m,
        const {},
        now: DateTime(2026, 12, 6),
      ).map((r) => r.id),
      ['z2'],
    );
  });

  test('possiblyOpenPayments: zwei Adressen am selben Kind', () {
    final reqs = [
      req('x1', address: 'x@example.org', due: DateTime(2026, 12, 8)),
      req('y1', address: 'y@example.org', due: DateTime(2026, 12, 8)),
    ];
    String owner(String _) => '1';
    // Beide offen: nur eine Zeile.
    expect(
      possiblyOpenPayments(
        reqs,
        PaymentMatch.empty,
        const {},
        now: DateTime(2026, 12, 6),
        owner: owner,
      ).map((r) => r.id),
      ['x1'],
    );
    // Kopie an x markiert: y gilt mit.
    expect(
      possiblyOpenPayments(
        reqs,
        PaymentMatch.empty,
        {'x@example.org|x1': DateTime(2026, 12, 1)},
        now: DateTime(2026, 12, 6),
        owner: owner,
      ),
      isEmpty,
    );
  });

  test('confirmedByCopy: Geschwister an zwei Adressen, gleiche Forderung '
      'an verschiedenen Tagen – keine falsche Bestätigung', () {
    final reqs = [
      for (final a in ['x@example.org', 'y@example.org']) ...[
        req(
          '${a[0]}1',
          address: a,
          due: DateTime(2026, 12, 15),
          received: DateTime(2026, 11, 1),
        ),
        req(
          '${a[0]}2',
          address: a,
          due: DateTime(2026, 12, 15),
          received: DateTime(2026, 11, 10),
        ),
      ],
    ];
    final m = matchPaymentReceipts(reqs, [
      rec('e1', DateTime(2026, 11, 3), address: 'x@example.org'),
    ]);
    expect(m.confirmed.keys, ['x@example.org|x1']);
    expect(confirmedByCopy(reqs, m, (_) => '1,2'), isEmpty);
    // Erst wenn an x@ beide bestätigt sind, gelten die Kopien an y@ mit.
    final both = matchPaymentReceipts(reqs, [
      rec('e1', DateTime(2026, 11, 3), address: 'x@example.org'),
      rec('e2', DateTime(2026, 11, 12), address: 'x@example.org'),
    ]);
    expect(confirmedByCopy(reqs, both, (_) => '1,2').keys.toSet(), {
      'y@example.org|y1',
      'y@example.org|y2',
    });
  });

  test('possiblyOpenPayments: bevorzugt die nicht abgemeldete Adresse', () {
    final reqs = [
      req('x1', address: 'x@example.org', due: DateTime(2026, 12, 8)),
      req('y1', address: 'y@example.org', due: DateTime(2026, 12, 8)),
    ];
    expect(
      possiblyOpenPayments(
        reqs,
        PaymentMatch.empty,
        const {},
        now: DateTime(2026, 12, 6),
        owner: (_) => '1',
        active: (a) => a != 'x@example.org',
      ).map((r) => r.id),
      ['y1'],
    );
  });

  test('paymentsNeedingAttention: markierte Aufforderung, Erinnerung '
      'zählt nicht', () {
    PaymentEntry e(String id, DateTime? paid) => PaymentEntry(
      title: id,
      cents: 1200,
      due: DateTime(2026, 12, 20),
      received: null,
      kidName: null,
      kidColor: 0,
      paidOn: paid,
      address: 'a',
      id: id,
      paymentKey: 'a|1',
    );
    expect(
      paymentsNeedingAttention([e('1', DateTime(2026, 12, 1)), e('1r', null)]),
      0,
    );
  });

  test('paymentsNeedingAttention zählt Zahlungen, nicht Zeilen', () {
    PaymentEntry e(
      String id, {
      String? group,
      String? payment,
      DateTime? confirmed,
    }) => PaymentEntry(
      title: id,
      cents: 1200,
      due: DateTime(2026, 12, 20),
      received: null,
      kidName: null,
      kidColor: 0,
      paidOn: null,
      address: 'a',
      id: id,
      confirmedOn: confirmed,
      groupKey: group,
      groupConfirmed: group == null ? 0 : 1,
      groupSize: group == null ? 0 : 2,
      paymentKey: payment,
    );
    expect(
      paymentsNeedingAttention([
        e('1', group: 'g', payment: 'a|1'),
        e('1r', group: 'g', payment: 'a|1'), // Erinnerung zu 1
        e('2', group: 'g', payment: 'a|2'),
        e('3'),
        e('4', confirmed: DateTime(2026, 12, 1)),
      ]),
      2,
    );
  });

  test('todayPayments: bestätigt fällt heraus', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    final now = DateTime(2026, 12, 5);
    final reg = PaymentRegister(s);
    for (final (id, cents) in [('z1', 1200), ('z2', 850)]) {
      reg.put(
        'a@example.org',
        id,
        linked: true,
        trusted: true,
        items: [PaymentItem('Posten $id', cents)],
        cents: cents,
        due: DateTime(2026, 12, 12),
        received: DateTime(2026, 11, 20),
        now: now,
      );
    }
    PaymentReceipts(s).put(
      'a@example.org',
      'e1',
      linked: true,
      trusted: true,
      cents: 1200,
      received: DateTime(2026, 12, 2),
      now: now,
    );
    expect(todayPayments(store, 1, now).map((p) => p.id), ['z2']);
  });

  test('Bestätigungen: nur verbunden, Frist, Trennen räumt ab', () async {
    final s = memSettings();
    final r = PaymentReceipts(s);
    final now = DateTime(2026, 12, 5);
    r.put(
      'a',
      'e0',
      linked: false,
      trusted: true,
      cents: 1,
      received: now,
      now: now,
    );
    r.put(
      'a',
      'e1',
      linked: true,
      trusted: true,
      cents: 1,
      received: null,
      now: now,
    );
    r.put(
      'a',
      'e2',
      linked: true,
      trusted: true,
      cents: 1,
      received: DateTime(2025, 1, 1),
      now: now,
    );
    expect(r.entries(now: now), isEmpty);
    r.put(
      'a',
      'e3',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      now: now,
    );
    expect(r.entries(now: now).single.cents, 1200);
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    r.put(
      'a@example.org',
      'e4',
      linked: true,
      trusted: true,
      cents: 5,
      received: now,
      now: now,
    );
    await store.unlink(1, 'a@example.org');
    expect(r.entries(now: now).map((e) => e.address), ['a']);
  });

  test('kopierte Bestätigung (gleiche Message-ID) zählt einmal', () {
    final s = memSettings();
    final r = PaymentReceipts(s);
    final now = DateTime(2026, 12, 5);
    const mid = '<abc123@mail.example.org>';
    r.put(
      'a',
      'e1',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      messageId: mid,
      now: now,
    );
    // Kopie im Unterordner: neue Kennung, gleiche Message-ID.
    r.put(
      'a',
      'e1-kopie',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      messageId: mid,
      now: now,
    );
    expect(r.entries(now: now).map((e) => e.id), ['e1']);
    expect(r.keyFor('a', 'e1-kopie', mid, 1200), 'a|e1');
    expect(r.keyFor('a', 'e2', '<anders@mail.example.org>', 1200), 'a|e2');
    // Keine Message-ID im Klartext gespeichert, nur das Kürzel.
    expect(s.getString(paymentReceiptsKey), isNot(contains('example.org')));
    // Andere Adresse: eigene Bestätigung (eigene Elternadresse).
    r.put(
      'b',
      'e1',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      messageId: mid,
      now: now,
    );
    expect(r.entries(now: now).length, 2);
    // Ohne Message-ID kein Abgleich.
    r.put(
      'a',
      'e3',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      now: now,
    );
    r.put(
      'a',
      'e4',
      linked: true,
      trusted: true,
      cents: 1200,
      received: now,
      now: now,
    );
    expect(r.entries(now: now).length, 4);
  });

  test('alte Bestätigungen ohne Kürzel werden beim nächsten Sehen '
      'bereinigt; anderer Betrag ist keine Kopie', () {
    final s = memSettings();
    final now = DateTime(2026, 12, 5);
    const mid = '<abc123@mail.example.org>';
    // Stand vor dem Abgleich: Original und Kopie, beide ohne 'm'.
    s.setString(
      paymentReceiptsKey,
      '{"a|e1":{"c":1200,"r":"2026-12-04","s":true},'
      '"a|e1k":{"c":1200,"r":"2026-12-04","s":true}}',
    );
    final r = PaymentReceipts(s);
    expect(r.entries(now: now).length, 2);
    for (final id in ['e1', 'e1k']) {
      r.put(
        'a',
        id,
        linked: true,
        trusted: true,
        cents: 1200,
        received: DateTime(2026, 12, 4),
        messageId: mid,
        now: now,
      );
    }
    expect(r.entries(now: now).map((e) => e.id), ['e1']);
    // Gleiche Message-ID, anderer Betrag: eigene Bestätigung.
    r.put(
      'a',
      'e2',
      linked: true,
      trusted: true,
      cents: 850,
      received: now,
      messageId: mid,
      now: now,
    );
    expect(r.entries(now: now).length, 2);
  });

  test('parseMailPage liest die Message-ID', () {
    final p = parseMailPage({
      'value': [
        {'id': 'x', 'internetMessageId': '<m@example.org>'},
        {'id': 'y'},
      ],
    });
    expect(p.items.map((m) => m.messageId), ['<m@example.org>', '']);
    expect(p.items.first.asRead().messageId, '<m@example.org>');
  });

  test('Benachrichtigung: Eingang, Erinnerung, Frist für Zahlung', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    final now = DateTime(2026, 12, 5, 12);
    final reg = PaymentRegister(s);
    // Bekannt: Theater (bestätigt durch die ungelesene Mail unten), Zoo
    // (Frist in 2 Tagen, offen), Mensa (Frist in 2 Tagen, selbst markiert).
    for (final (id, label, cents) in [
      ('z1', 'Theater', 1200),
      ('z2', 'Ausflug Zoo', 850),
      ('z3', 'Mensa', 3000),
    ]) {
      reg.put(
        'a@example.org',
        id,
        linked: true,
        trusted: true,
        items: [PaymentItem(label, cents)],
        cents: cents,
        due: DateTime(2026, 12, 7),
        received: DateTime(2026, 11, 20),
        now: now,
      );
    }
    PaymentMarks(s).mark('a@example.org', 'z3', DateTime(2026, 12, 1));
    String request(String label, String amount) =>
        'Sehr geehrte Erziehungsberechtigte von Lena Muster, folgender '
        'Betrag fällt für Ihr Kind an: $label $amount € Summe $amount € '
        'Bitte überweisen Sie den Betrag in Höhe von $amount € bis zum '
        '20. Dezember 2026 auf unser Konto';
    final ad = FakeAdapter({
      tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
      'GET /v1.0/me/mailFolders/inbox/messages': (o) => {
        'value': [
          {
            'id': 'e1',
            'subject': 'Überweisung eingegangen',
            'isRead': false,
            'receivedDateTime': '2026-12-04T08:00:00Z',
            'from': schoolSender,
            'bodyPreview': receiptText,
          },
          {
            'id': 'e2',
            'subject': 'Überweisung eingegangen',
            'isRead': false,
            'receivedDateTime': '2026-12-04T09:00:00Z',
            'from': schoolSender,
            'bodyPreview': receiptText.replaceAll('12,00', '99,00'),
          },
          {
            'id': 'r1',
            'subject': 'Zahlungserinnerung',
            'isRead': false,
            'receivedDateTime': '2026-12-04T10:00:00Z',
            'from': schoolSender,
            'bodyPreview':
                'Zahlungsaufforderung. ${request('Kopiergeld', '5,00')}',
          },
        ],
      },
      'GET /v1.0/me/mailFolders/deleteditems': (o) => {'id': 'DEL'},
      'GET /v1.0/me/mailFolders/sentitems': (o) => {'id': 'SENT'},
      'GET /v1.0/me/mailFolders/drafts': (o) => {'id': 'DRAFT'},
      'GET /v1.0/me/messages': (o) => {'value': const []},
    });
    final r = await buildMailSummary(
      store: store,
      graph: MailGraph(store, dio: Dio()..httpClientAdapter = ad),
      owners: {1: 'Lena'},
      t: de,
      now: now,
    );
    final lines = [for (final i in r[1]!) i.line(de, now)];
    expect(lines, [
      'Lena: Zahlung eingegangen: Theater',
      'Lena: Eingang einer Zahlung bestätigt',
      startsWith('Lena: Zahlungserinnerung: Kopiergeld bis '),
      startsWith('Lena · '),
    ]);
    // Frist für Zahlung nur für den offenen Zoo, mit Tag statt „in 3 Tagen“.
    expect(lines.last, endsWith(': Frist für Zahlung Ausflug Zoo'));
    expect(r[1]!.last.day, DateTime(2026, 12, 7));
    // Kein Betrag auf dem Sperrbildschirm.
    for (final l in lines) {
      expect(l, isNot(contains('€')));
    }
    expect(
      storedPaymentMatch(s, now: now).confirmed.keys,
      contains('a@example.org|z1'),
    );
  });

  testWidgets('Übersicht: Gruppenkarte mit Stand und fehlender Bestätigung', (
    t,
  ) async {
    PaymentEntry e(String id, String title, int day) => PaymentEntry(
      title: title,
      cents: 1200,
      due: DateTime(2026, 12, day),
      received: DateTime(2026, 11, 20),
      kidName: 'Lena',
      kidColor: 0,
      paidOn: null,
      address: 'a',
      id: id,
      groupKey: 'g',
      groupConfirmed: 1,
      groupSize: 2,
      groupConfirmedOn: DateTime(2026, 12, 2),
    );
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        theme: ThemeData(fontFamily: kitFont),
        home: PaymentsPage(
          now: DateTime(2026, 12, 5),
          entries: [
            // Eine Frist schon vorbei, eine kommend: Die Karte bleibt ganz.
            e('1', 'Theater', 1),
            e('2', 'Klassenkasse', 15),
          ],
        ),
      ),
    );
    expect(find.textContaining('1 von 2 Eingängen bestätigt'), findsOneWidget);
    expect(
      find.text('Für eine der Zahlungen fehlt die Eingangsbestätigung noch'),
      findsOneWidget,
    );
    expect(find.text('Theater'), findsOneWidget);
    expect(find.text('Klassenkasse'), findsOneWidget);
    expect(find.text('LETZTE 3 MONATE'), findsNothing);
  });
}
