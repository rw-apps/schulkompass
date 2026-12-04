import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';

import 'mail_data_test.dart' show FakeAdapter, memSettings, tokenPath;

// Erfundene Schule, Namen, Beträge; Test-IBAN mit gültiger Prüfziffer.

/// Wie der Text einer Zahlungsaufforderung als reiner Text (Tabelle mit
/// Tabulatoren, Zeilen je Angabe).
const lined =
    'Sehr geehrte Erziehungsberechtigte von Lena Muster, \n'
    'folgender Betrag fällt für Ihr Kind an: \n'
    'Skifahrt Klasse 8 \t280,00 € \t\n'
    'Summe \t280,00 € \t\n'
    'Bitte überweisen Sie den Betrag in Höhe von 280,00 € bis zum '
    '15. Januar 2099 auf unser Konto: \n'
    ' \n'
    'QR-Code zum Scannen in einer Banking-App\n'
    'Kontoinhaber: Land Hessen, Musterschule\n'
    'IBAN: DE02 1203 0000 0000 2020 51\n'
    'BIC: TESTDEFF\n'
    'Bank: Testbank Frankfurt\n'
    '\n'
    'Bitte geben Sie folgenden Verwendungszweck an:\n'
    '\n'
    '1234 5678 9012        Muster, Lena 8B \n'
    'Wenn Sie mehrere Zahlungsaufforderungen erhalten, überweisen Sie '
    'bitte einzeln.\n'
    'Mit freundlichen Grüßen\n'
    'Musterschule';

void main() {
  test('erkennt Posten, Summe, Frist, Konto und Verwendungszweck', () {
    final p = parsePaymentRequest('Musterschule: Zahlungsaufforderung', lined)!;
    expect(p.items.map((i) => (i.label, i.cents)), [
      ('Skifahrt Klasse 8', 28000),
    ]);
    expect(p.totalCents, 28000);
    expect(p.due, DateTime(2099, 1, 15));
    expect(p.holder, 'Land Hessen, Musterschule');
    expect(p.iban, 'DE02120300000000202051');
    expect(p.ibanGrouped, 'DE02 1203 0000 0000 2020 51');
    expect(p.bic, 'TESTDEFF');
    expect(p.bank, 'Testbank Frankfurt');
    expect(p.purpose, '1234 5678 9012 Muster, Lena 8B');
  });

  test('auch ohne Zeilen und mit Betrag in eigener Zeile', () {
    // Wie Microsoft die Tabelle umsetzt, ist unbelegt: alles in einer
    // Zeile bzw. Name und Betrag untereinander.
    final flat = lined.replaceAll('\n', ' ');
    final p = parsePaymentRequest('Zahlungsaufforderung', flat)!;
    expect(p.totalCents, 28000);
    expect(p.iban, 'DE02120300000000202051');
    expect(p.purpose, '1234 5678 9012 Muster, Lena 8B');
    final split = lined.replaceAll(' \t280,00', '\n280,00');
    final q = parsePaymentRequest('Zahlungsaufforderung', split)!;
    expect(q.items.single.label, 'Skifahrt Klasse 8');
  });

  test('mehrere Posten, Tausenderpunkt, Datum in Ziffern', () {
    final body = lined
        .replaceAll(
          'Skifahrt Klasse 8 \t280,00 € \t\n',
          'Skifahrt Klasse 8 \t1.000,00 € \t\nBusfahrt \t34,50 € \t\n',
        )
        .replaceAll('Summe \t280,00 €', 'Summe \t1.034,50 €')
        .replaceAll('in Höhe von 280,00', 'in Höhe von 1.034,50')
        .replaceAll('15. Januar 2099', '03.02.2099');
    final p = parsePaymentRequest('Zahlungsaufforderung', body)!;
    expect(p.items.map((i) => i.cents), [100000, 3450]);
    expect(p.totalCents, 103450);
    expect(formatCents(p.totalCents), '1.034,50');
    expect(p.due, DateTime(2099, 2, 3));
  });

  test('keine Zahlung: falsche IBAN, fehlendes Stichwort, kein Zweck', () {
    expect(
      parsePaymentRequest(
        'Zahlungsaufforderung',
        lined.replaceAll('DE02 1203', 'DE03 1203'),
      ),
      isNull,
    );
    expect(
      parsePaymentRequest(
        'Elternbrief',
        lined.replaceAll('Zahlungsaufforderungen', 'Briefe'),
      ),
      isNull,
    );
    expect(
      parsePaymentRequest(
        'Zahlungsaufforderung',
        lined.substring(0, lined.indexOf('Bitte geben')),
      ),
      isNull,
    );
    // Unmögliches Datum: Frist fehlt, Zahlung bleibt.
    final p = parsePaymentRequest(
      'Zahlungsaufforderung',
      lined.replaceAll('15. Januar 2099', '31.02.2099'),
    )!;
    expect(p.due, isNull);
  });

  test('Vorschau: Betrag und Frist, abgeschnitten nur Betrag', () {
    final preview = lined.replaceAll(RegExp(r'\s+'), ' ');
    final p = parsePaymentPreview(
      'Musterschule: Zahlungsaufforderung',
      preview,
    )!;
    expect(p.items.single.label, 'Skifahrt Klasse 8');
    expect(p.totalCents, 28000);
    expect(p.due, DateTime(2099, 1, 15));
    final cut = preview.substring(0, preview.indexOf('bis zum') + 4);
    final q = parsePaymentPreview('Musterschule: Zahlungsaufforderung', cut)!;
    expect(q.totalCents, 28000);
    expect(q.due, isNull);
    expect(parsePaymentPreview('Elternbrief', 'Liebe Eltern'), isNull);
  });

  group('lieber null als falsch (Nachprüfung 04.12.26)', () {
    String with_(String from, String to) {
      expect(lined.contains(from), isTrue, reason: from);
      return lined.replaceAll(from, to);
    }

    PaymentRequest? parse(String body) =>
        parsePaymentRequest('Zahlungsaufforderung', body);

    test('leerer Zweck oder Schlussformel als Zweck', () {
      expect(
        parse(with_('1234 5678 9012        Muster, Lena 8B \n', '')),
        isNull,
      );
      expect(
        parse(
          with_(
            '1234 5678 9012        Muster, Lena 8B \nWenn Sie',
            'Mit freundlichen Grüßen\nWenn Sie',
          ),
        ),
        isNull,
      );
    });

    test('Zweck über zwei Zeilen, zu lang, ganzer Satz', () {
      final two = parse(
        with_('1234 5678 9012        Muster', '1234 5678 9012\nMuster'),
      )!;
      expect(two.purpose, '1234 5678 9012 Muster, Lena 8B');
      expect(
        parse(with_('Muster, Lena 8B', 'Muster, Lena 8B ${'x' * 130}')),
        isNull,
      );
      expect(
        parse(with_('Muster, Lena 8B', 'Muster, Lena 8B Danke! Bis bald.')),
        isNull,
      );
    });

    test('Summe widerspricht Posten oder „in Höhe von“', () {
      expect(parse(with_('Summe \t280,00', 'Summe \t250,00')), isNull);
      expect(parse(with_('in Höhe von 280,00', 'in Höhe von 250,00')), isNull);
      expect(
        parse(with_('\t280,00\u00a0€ \t\n', '\t-280,00\u00a0€ \t\n')),
        isNull,
      );
    });

    test('ohne Summe-Zeile: Posten endet vor „Bitte überweisen“', () {
      final p = parse(with_('Summe \t280,00\u00a0€ \t\n', ''))!;
      expect(p.items.map((i) => i.label), ['Skifahrt Klasse 8']);
      expect(p.totalCents, 28000);
    });

    test('zwei verschiedene IBANs', () {
      expect(
        parse(
          with_(
            'Kontoinhaber:',
            'Förderverein IBAN: DE89 3704 0044 0532 0130 00\nKontoinhaber:',
          ),
        ),
        isNull,
      );
    });

    test('Datum im Postennamen ist keine Frist', () {
      final p = parse(
        with_('Skifahrt Klasse 8 \t', 'Skifahrt vom 10. bis 15. März 2098 \t'),
      )!;
      expect(p.due, DateTime(2099, 1, 15));
    });

    test('Vorschau nach dem ersten von zwei Posten abgeschnitten', () {
      expect(
        parsePaymentPreview(
          'Zahlungsaufforderung',
          'folgender Betrag fällt für Ihr Kind an: Skifahrt 250,00 € Busfahrt 30,',
        ),
        isNull,
      );
    });

    test('Ziffernzeile mit Hinweissatz statt Name', () {
      expect(
        parse(
          with_(
            '1234 5678 9012        Muster, Lena 8B \n',
            '1234 5678 9012\nBitte überweisen Sie für jedes Kind einzeln.\n',
          ),
        ),
        isNull,
      );
      expect(
        parse(
          with_(
            '1234 5678 9012        Muster, Lena 8B \n',
            '1234 5678 9012\nHinweis zur Zahlung\n',
          ),
        ),
        isNull,
      );
    });

    test('Grußformel direkt nach dem Zweck in einer Zeile', () {
      final flat = with_(
        'Wenn Sie mehrere',
        'Herzliche Grüße Musterschule. Wenn Sie mehrere',
      ).replaceAll('\n', ' ');
      expect(parse(flat)?.purpose, '1234 5678 9012 Muster, Lena 8B');
    });

    test('„bis spätestens“ und spätere Daten nach „Konto“', () {
      final p = parse(
        with_('bis zum 15. Januar 2099', 'bis spätestens 15. Januar 2099'),
      )!;
      expect(p.due, DateTime(2099, 1, 15));
      final q = parse(
        with_('bis zum 15. Januar 2099 ', '').replaceAll(
          'Musterschule\n',
          'Musterschule\nRückfragen bis 1. Februar 2099\n',
        ),
      )!;
      expect(q.due, isNull);
    });

    test('IBAN mit Tippfehler neben gültiger IBAN', () {
      expect(
        parse(
          with_('DE02 1203', 'DE03 1203').replaceAll(
            'Kontoinhaber:',
            'Förderverein IBAN: DE89 3704 0044 0532 0130 00\nKontoinhaber:',
          ),
        ),
        isNull,
      );
    });

    test('Betrag zum Kopieren ohne Tausenderpunkt', () {
      expect(formatCents(128000), '1.280,00');
      expect(formatCents(128000, group: false), '1280,00');
    });
  });

  test('Trennen bei Geschwistern: Marken bleiben', () async {
    final settings = memSettings();
    final store = MailStore(settings, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    await store.link(2, 'a@example.org', 'rt');
    PaymentMarks(settings).mark('a@example.org', 'm1', DateTime(2026, 12, 6));
    await store.unlink(1, 'a@example.org');
    expect(PaymentMarks(settings).paidOn('a@example.org', 'm1'), isNotNull);
  });

  test(
    'Graph: Anhangsabfrage scheitert, Zahlungsmail öffnet trotzdem',
    () async {
      final store = MailStore(memSettings(), secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/messages/z1': (o) => {
          'id': 'z1',
          'subject': 'Zahlungsaufforderung',
          'hasAttachments': false,
          'body': {'contentType': 'text', 'content': lined},
        },
        'GET /v1.0/me/messages/z1/attachments': (o) => (
          403,
          {
            'error': {'code': 'ErrorAccessDenied'},
          },
        ),
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      final d = await g.message('a@example.org', 'z1');
      expect(d.inlineImages, isEmpty);
      expect(parsePaymentRequest(d.subject, d.body), isNotNull);
    },
  );

  test('bezahlt markieren, zurücknehmen, beim Trennen löschen', () async {
    final settings = memSettings();
    final marks = PaymentMarks(settings);
    final rev = paymentRevision.value;
    marks.mark('a@example.org', 'm1', DateTime(2026, 12, 5, 18));
    expect(marks.paidOn('a@example.org', 'm1'), DateTime(2026, 12, 5));
    expect(paymentRevision.value, rev + 1);
    marks.mark('a@example.org', 'm1', null);
    expect(marks.paidOn('a@example.org', 'm1'), isNull);
    marks.mark('a@example.org', 'm2', DateTime(2026, 12, 6));
    marks.mark('b@example.org', 'm3', DateTime(2026, 12, 6));
    final store = MailStore(settings, secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    await store.unlink(1, 'a@example.org');
    expect(marks.paidOn('a@example.org', 'm2'), isNull);
    expect(marks.paidOn('b@example.org', 'm3'), isNotNull);
  });

  test('Graph: GiroCode-Bild auch ohne hasAttachments, Vorschau', () async {
    final store = MailStore(memSettings(), secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    final ad = FakeAdapter({
      tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
      'GET /v1.0/me/messages/z1': (o) => {
        'id': 'z1',
        'subject': 'Musterschule: Zahlungsaufforderung',
        'hasAttachments': false,
        'body': {'contentType': 'text', 'content': lined},
      },
      'GET /v1.0/me/messages/z1/attachments': (o) => {
        'value': [
          {
            'id': 'g1',
            'name': 'GiroCode Musterschule.png',
            'contentType': 'image/png',
            'size': 3000,
            'isInline': true,
          },
          {
            'id': 'f1',
            'name': 'Infos.pdf',
            'contentType': 'application/pdf',
            'size': 9000,
            'isInline': false,
          },
        ],
      },
      'GET /v1.0/me/mailFolders/inbox/messages': (o) => {
        'value': [
          {'id': 'z1', 'subject': 'S', 'bodyPreview': 'Vorschau'},
        ],
      },
    });
    final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
    final d = await g.message('a@example.org', 'z1');
    expect(d.inlineImages.single.id, 'g1');
    expect(d.attachments.single.id, 'f1');
    final page = await g.messages('a@example.org', 'inbox');
    expect(page.items.single.preview, 'Vorschau');
    final sel = ad.calls
        .firstWhere((c) => c.uri.path.endsWith('/inbox/messages'))
        .uri
        .queryParameters[r'$select']!;
    expect(sel, contains('bodyPreview'));
  });

  test('Vorschau endet mitten im Jahr: keine Frist statt 2020', () {
    const cut =
        'folgender Betrag fällt für Ihr Kind an: Skifahrt 280,00 € '
        'Summe 280,00 € Bitte überweisen Sie den Betrag in Höhe von '
        '280,00 € bis zum 15.01.20';
    final p = parsePaymentPreview('Zahlungsaufforderung', cut)!;
    expect(p.totalCents, 28000);
    expect(p.due, isNull);
  });
}
