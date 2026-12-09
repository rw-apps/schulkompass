// Altfälle in Gruppen: „Heute“ und Übersicht zählen gleich (Nachprüfung
// 9555, Teil 2; synthetische Daten).
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_notify.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';
import 'package:lanis/fork/ui/messages/payments_page.dart';
import 'package:lanis/fork/ui/messages/payments_route.dart';

TypedSettings memSettings() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

final de = forkL10nFor('de');

/// Heute (alle Kinder der Adresse) und Übersicht zählen gleich; liefert die
/// Kennungen auf „Heute“.
List<String> report(String name, MailStore store, DateTime now) {
  final e = livePaymentEntries(de, store, const [], now: now);
  final sp = splitPayments(e, now);
  final today = {
    for (final acc in [1, 2])
      for (final p in todayPayments(store, acc, now)) p.id,
  }.toList();
  expect(paymentsNeedingAttention(e), today.length, reason: name);
  expect(sp.open.where((x) => x.legacy), isEmpty, reason: name);
  return today;
}

void put(
  TypedSettings s,
  String a,
  String id,
  String label,
  int c,
  DateTime? due,
  DateTime rec,
  DateTime now, {
  String? subject,
}) {
  PaymentRegister(s).put(
    a,
    id,
    linked: true,
    trusted: true,
    items: [PaymentItem(label, c)],
    cents: c,
    due: due,
    received: rec,
    subject: subject,
    now: now,
  );
}

void rcpt(
  TypedSettings s,
  String a,
  String id,
  int c,
  DateTime rec,
  DateTime now,
) {
  PaymentReceipts(s).put(
    a,
    id,
    linked: true,
    trusted: true,
    cents: c,
    received: rec,
    messageId: id,
    now: now,
  );
}

void main() {
  const a = 'a@example.org';
  test('Q1 Altfall markiert: neue Zahlung kehrt zurück?', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    expect(report('Q1 vorher', store, now), isEmpty);
    PaymentMarks(s).mark(a, 'alt', DateTime(2026, 12, 20));
    expect(report('Q1 Altfall markiert', store, now), isEmpty);
  });

  test(
    'Q2 Altfall + erneut geschickte gleiche Forderung (ohne Erinnerung)',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, a, 'rt');
      PaymentSince(s).set(a, DateTime(2026, 12, 1));
      final now = DateTime(2026, 12, 20, 9);
      put(
        s,
        a,
        'alt',
        'Kopiergeld',
        1200,
        DateTime(2026, 9, 1),
        DateTime(2026, 8, 20),
        now,
      );
      put(
        s,
        a,
        'neu',
        'Kopiergeld',
        1200,
        DateTime(2026, 9, 1),
        DateTime(2026, 12, 5),
        now,
      );
      rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
      report('Q2', store, now);
    },
  );

  test(
    'Q3 Geschwister gemeinsame Adresse: zwei gleiche Altfälle + neue',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, a, 'rt');
      await store.link(2, a, 'rt');
      PaymentSince(s).set(a, DateTime(2026, 12, 1));
      final now = DateTime(2026, 12, 20, 9);
      put(
        s,
        a,
        'alt1',
        'Kopiergeld',
        1200,
        DateTime(2026, 9, 1),
        DateTime(2026, 8, 20),
        now,
      );
      put(
        s,
        a,
        'alt2',
        'Kopiergeld',
        1200,
        DateTime(2026, 9, 1),
        DateTime(2026, 8, 20),
        now,
      );
      put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
      rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
      report('Q3', store, now);
    },
  );

  test('Q4 Altfall + Erinnerung nach dem Verbinden (Frist verschoben) in '
      'Gruppe mit neuer', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 10, 1),
      DateTime(2026, 9, 20),
      now,
    );
    put(
      s,
      a,
      'eri',
      'Kopiergeld',
      1200,
      DateTime(2026, 10, 15),
      DateTime(2026, 12, 5),
      now,
      subject: 'Zahlungserinnerung',
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 2), now);
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    report('Q4', store, now);
  });

  test('Q5 Altfall an zweiter Adresse desselben Kindes', () async {
    const b = 'b@example.org';
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    await store.link(1, b, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    PaymentSince(s).set(b, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    put(s, b, 'neuB', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    put(
      s,
      b,
      'altB',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    report('Q5', store, now);
  });

  test(
    'Q6 Geschwister gemeinsame Adresse: Altfall + zwei neue gleiche',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, a, 'rt');
      await store.link(2, a, 'rt');
      PaymentSince(s).set(a, DateTime(2026, 12, 1));
      final now = DateTime(2026, 12, 20, 9);
      put(
        s,
        a,
        'alt',
        'Kopiergeld',
        1200,
        DateTime(2026, 9, 1),
        DateTime(2026, 8, 20),
        now,
      );
      put(s, a, 'n1', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
      put(s, a, 'n2', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
      rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
      report('Q6', store, now);
    },
  );

  test('Fristzeile der Meldung kennt die Altfall-Regel wie „Heute“', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    put(
      s,
      a,
      'neu',
      'Werkstoff',
      1200,
      DateTime(2026, 12, 22),
      DateTime(2026, 12, 10),
      now,
    );
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    final since = paymentSinceFor(s, [a], const {}, now);
    final items = dueSoonSummaryItems(
      t: de,
      address: a,
      name: 'Lena',
      entries: PaymentRegister(s).entries(now: now),
      match: storedPaymentMatch(s, now: now),
      marks: PaymentMarks(s).all(),
      now: now,
      legacy: (r) => paymentIsLegacy(r.due, r.received, since[r.address]),
    );
    expect(items, isEmpty);
    expect(todayPayments(store, 1, now), isEmpty);
  });

  test('Altfall zählt nicht als bestätigt, Mailansicht wie Übersicht '
      '(Nachprüfung 9555)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    final e = livePaymentEntries(de, store, const [], now: now);
    final alt = e.singleWhere((x) => x.id == 'alt');
    final neu = e.singleWhere((x) => x.id == 'neu');
    expect(alt.confirmedOn, isNull);
    expect(alt.groupSize, 0);
    expect(neu.confirmedOn, DateTime(2026, 12, 15));
    expect(paymentsSummary(de, e), isNot(contains('2')));
    final c = paymentConfirmation(store, a, 'neu', now: now);
    expect(c.confirmedOn, DateTime(2026, 12, 15));
    expect(c.group, isFalse);
    final cAlt = paymentConfirmation(store, a, 'alt', now: now);
    expect(cAlt.confirmedOn, isNull);
    expect(cAlt.group, isFalse);
  });

  test('Markierter, dann gelöschter Altfall bleibt abgezogen (R1)', () async {
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 9, 1),
      DateTime(2026, 8, 20),
      now,
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    PaymentMarks(s).mark(a, 'alt', DateTime(2026, 12, 20));
    PaymentRegister(s).remove(a, 'alt');
    expect(report('R1', store, now), isEmpty);
  });

  test(
    'Mailansicht: Original einer neuen Erinnerung bleibt in der Gruppe',
    () async {
      final s = memSettings();
      final store = MailStore(s, secrets: MemorySecretStore());
      await store.link(1, a, 'rt');
      PaymentSince(s).set(a, DateTime(2026, 12, 1));
      final now = DateTime(2026, 12, 20, 9);
      put(
        s,
        a,
        'alt',
        'Kopiergeld',
        1200,
        DateTime(2026, 10, 1),
        DateTime(2026, 9, 20),
        now,
      );
      put(
        s,
        a,
        'eri',
        'Kopiergeld',
        1200,
        DateTime(2026, 10, 15),
        DateTime(2026, 12, 5),
        now,
        subject: 'Zahlungserinnerung',
      );
      put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 2), now);
      rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
      final c = paymentConfirmation(store, a, 'alt', now: now);
      final c2 = paymentConfirmation(store, a, 'eri', now: now);
      expect(c.group, c2.group);
      expect(c.confirmedOn, c2.confirmedOn);
    },
  );

  test('Mailansicht: neu geschickte Kopie an zweiter Adresse erbt keine '
      'Altfall-Gruppe (Nachprüfung 9555, R1)', () async {
    const b = 'b@example.org';
    final s = memSettings();
    final store = MailStore(s, secrets: MemorySecretStore());
    await store.link(1, a, 'rt');
    await store.link(1, b, 'rt');
    PaymentSince(s).set(a, DateTime(2026, 12, 1));
    PaymentSince(s).set(b, DateTime(2026, 12, 3));
    final now = DateTime(2026, 12, 20, 9);
    put(
      s,
      a,
      'alt',
      'Kopiergeld',
      1200,
      DateTime(2026, 10, 1),
      DateTime(2026, 9, 20),
      now,
    );
    put(
      s,
      b,
      'altB',
      'Kopiergeld',
      1200,
      DateTime(2026, 10, 1),
      DateTime(2026, 12, 8),
      now,
    );
    put(s, a, 'neu', 'Werkstoff', 1200, null, DateTime(2026, 12, 10), now);
    rcpt(s, a, 'r1', 1200, DateTime(2026, 12, 15), now);
    report('R1', store, now);
    final row = livePaymentEntries(
      de,
      store,
      const [],
      now: now,
    ).firstWhere((x) => x.id == 'altB');
    final c = paymentConfirmation(store, b, 'altB', now: now);
    expect(c.confirmedOn, row.confirmedOn);
    expect(c.confirmedOn, isNull);
  });
}
