// Absenderprüfung der Zahlungsmails (Sicherheitsprüfung 09.12.26):
// zugelassene Domain und DMARC aus der obersten Authentication-Results.
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/mail/payment_request.dart';

import 'mail_data_test.dart' show memSettings;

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
}
