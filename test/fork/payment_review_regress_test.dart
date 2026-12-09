// Rückfälle der Nachprüfung 09.12.26 (Zahlungen), synthetische Daten.
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';
import 'package:lanis/fork/ui/messages/payments_page.dart';
import 'package:lanis/fork/ui/messages/payments_route.dart';

import 'mail_data_test.dart' show memSettings;

final de = forkL10nFor('de');

void main() {
  test('Erinnerung nach der Frist mit ganz neuer Frist ist dieselbe Zahlung '
      '(S7)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    PaymentSince(s).set('a@example.org', DateTime(2026, 9, 1));
    final now = DateTime(2026, 12, 9, 9);
    final reg = PaymentRegister(s);
    reg.put(
      'a@example.org',
      'auf',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Klassenfahrt', 9000)],
      cents: 9000,
      due: DateTime(2026, 11, 23),
      received: DateTime(2026, 11, 2),
      now: now,
    );
    reg.put(
      'a@example.org',
      'eri',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Klassenfahrt', 9000)],
      cents: 9000,
      due: DateTime(2026, 12, 21),
      received: DateTime(2026, 12, 7),
      subject: 'Zahlungserinnerung Klassenfahrt',
      now: now,
    );
    expect(todayPayments(store, 1, now).map((p) => p.id), ['eri']);
    PaymentReceipts(s).put(
      'a@example.org',
      'r',
      linked: true,
      trusted: true,
      cents: 9000,
      received: DateTime(2026, 12, 8),
      messageId: 'rc',
      now: now,
    );
    expect(todayPayments(store, 1, now), isEmpty);
    expect(
      paymentsNeedingAttention(
        livePaymentEntries(de, store, const [], now: now),
      ),
      0,
    );
  });

  test('Kopie ohne Frist an zweiter Adresse desselben Kindes zählt einmal und '
      'gilt mit der Bestätigung der ersten (S4)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    await store.link(1, 'b@example.org', 'rt');
    for (final a in ['a@example.org', 'b@example.org']) {
      PaymentSince(s).set(a, DateTime(2026, 9, 1));
    }
    final now = DateTime(2026, 12, 9, 9);
    final reg = PaymentRegister(s);
    reg.put(
      'a@example.org',
      'x',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: DateTime(2026, 12, 20),
      received: DateTime(2026, 12, 1),
      full: true,
      now: now,
    );
    reg.put(
      'b@example.org',
      'y',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt', 28000)],
      cents: 28000,
      due: null,
      received: DateTime(2026, 12, 1),
      now: now,
    );
    expect(todayPayments(store, 1, now), hasLength(1));
    expect(
      paymentsNeedingAttention(
        livePaymentEntries(de, store, const [], now: now),
      ),
      1,
    );
    PaymentReceipts(s).put(
      'a@example.org',
      'r',
      linked: true,
      trusted: true,
      cents: 28000,
      received: DateTime(2026, 12, 5),
      messageId: 'rc',
      now: now,
    );
    expect(todayPayments(store, 1, now), isEmpty);
  });

  test(
    'Eigene und gemeinsame Adresse: Heute zählt wie die Übersicht (S2)',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, 'eigen@example.org', 'rt');
      await store.link(1, 'gemeinsam@example.org', 'rt');
      store.share(2, 'gemeinsam@example.org');
      for (final a in ['eigen@example.org', 'gemeinsam@example.org']) {
        PaymentSince(s).set(a, DateTime(2026, 9, 1));
      }
      final now = DateTime(2026, 12, 9, 9);
      final reg = PaymentRegister(s);
      void put(String a, String id) => reg.put(
        a,
        id,
        linked: true,
        trusted: true,
        items: const [PaymentItem('Wandertag', 1500)],
        cents: 1500,
        due: DateTime(2026, 12, 20),
        received: DateTime(2026, 12, 1),
        messageId: '<$id@schule.example>',
        now: now,
      );
      put('eigen@example.org', 'k1');
      put('gemeinsam@example.org', 's1');
      expect(todayPayments(store, 1, now), hasLength(2));
    },
  );

  test('Trennen der zuerst verbundenen Adresse verschiebt den Altfall-Tag '
      'nicht (S5)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'vater@example.org', 'rt');
    await store.link(1, 'mutter@example.org', 'rt');
    PaymentSince(s).set('vater@example.org', DateTime(2026, 9, 1));
    PaymentSince(s).set('mutter@example.org', DateTime(2026, 12, 9));
    final now = DateTime(2026, 12, 9, 12);
    PaymentRegister(s).put(
      'mutter@example.org',
      'm',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Ausflug', 1500)],
      cents: 1500,
      due: DateTime(2026, 10, 15),
      received: DateTime(2026, 10, 1),
      now: now,
    );
    expect(todayPayments(store, 1, now), hasLength(1));
    await store.unlink(1, 'vater@example.org');
    expect(todayPayments(store, 1, now), hasLength(1));
    expect(PaymentSince(s).of('mutter@example.org'), DateTime(2026, 9, 1));
  });

  test('Trennen gibt den Sync-Vermerk frei', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    paymentsSyncedThisRun.add('a@example.org');
    await store.unlink(1, 'a@example.org');
    expect(paymentsSyncedThisRun, isNot(contains('a@example.org')));
  });

  test('Erinnerung zur 2. Rate nach bestätigter 1. Rate bleibt eigene '
      'Zahlung (Nachprüfung 9555, P1)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    PaymentSince(s).set('a@example.org', DateTime(2026, 9, 1));
    final now = DateTime(2026, 11, 20, 9);
    final reg = PaymentRegister(s);
    reg.put(
      'a@example.org',
      'r1',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Klassenfahrt', 15000)],
      cents: 15000,
      due: DateTime(2026, 11, 1),
      received: DateTime(2026, 10, 15),
      now: now,
    );
    PaymentReceipts(s).put(
      'a@example.org',
      'b1',
      linked: true,
      trusted: true,
      cents: 15000,
      received: DateTime(2026, 10, 30),
      messageId: 'b1',
      now: now,
    );
    reg.put(
      'a@example.org',
      'r2',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Klassenfahrt', 15000)],
      cents: 15000,
      due: DateTime(2026, 12, 1),
      received: DateTime(2026, 11, 10),
      subject: 'Erinnerung: 2. Rate Klassenfahrt',
      now: now,
    );
    expect(todayPayments(store, 1, now).map((p) => p.id), ['r2']);
  });
}
