import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show HandshakeException, HttpException, SocketException, TlsException;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/mail/mail_feed.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_notify.dart';
import 'package:lanis/fork/notify/summary.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/reply_recipients.dart';
import 'package:lanis/fork/mail/ms_mail.dart';

// Nur erfundene Adressen (example.org) und Inhalte.

TypedSettings memSettings() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

/// Antwortet je Pfad mit vorgegebenem JSON; merkt sich die Anfragen.
/// Absender einer echten Zahlungsmail (Schulmanager) und die Kopfzeile, mit
/// der Microsoft sie als echt vermerkt (paymentSenderAuthentic).
const schoolSender = {
  'emailAddress': {
    'name': 'Musterschule via Schulmanager Online',
    'address': 'mail@schulmanager-mail1.de',
  },
};
const schoolHeaders = [
  {'name': 'Received', 'value': 'from x by y'},
  {
    'name': 'Authentication-Results',
    'value':
        'spf=pass (sender IP is 192.0.2.1) smtp.mailfrom=schulmanager-mail1.de; '
        'dkim=pass (signature was verified) header.d=schulmanager-mail1.de;'
        'dmarc=pass action=none header.from=schulmanager-mail1.de;'
        'compauth=pass reason=100',
  },
];

class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.routes);
  final Map<String, Object Function(RequestOptions)> routes;
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(o);
    final key = '${o.method} ${o.uri.path}';
    final h = routes[key];
    // Absenderprüfung der Zahlungsmails (MailGraph.paymentSenderVerified):
    // ohne eigene Route der echte Schulmanager.
    if (h == null &&
        o.method == 'GET' &&
        o.uri.queryParameters[r'$select'] == 'from,internetMessageHeaders') {
      return ResponseBody.fromString(
        jsonEncode({
          'from': schoolSender,
          'internetMessageHeaders': schoolHeaders,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (h == null) {
      return ResponseBody.fromString(
        '{"error":{"code":"nf"}}',
        404,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final r0 = h(o);
    // Eine Future-Antwort hält die Abfrage an (langsames Postfach).
    final r = r0 is Future ? await r0 : r0;
    final (status, body) = r is (int, Object) ? r : (200, r);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const tokenPath = 'POST /organizations/oauth2/v2.0/token';

void main() {
  group('MailStore', () {
    late MailStore store;
    setUp(() => store = MailStore(memSettings(), secrets: MemorySecretStore()));

    test('Verbinden, Geschwister, Trennen', () async {
      await store.link(1, 'Eltern.A@example.org', 'rt1');
      expect(store.accounts().single.address, 'eltern.a@example.org');
      expect(await store.readToken('eltern.a@example.org'), 'rt1');
      // gleiche Adresse für ein zweites Kind: keine zweite Adresse
      await store.link(2, 'eltern.a@example.org', 'rt2');
      expect(store.accounts().single.accountIds, {1, 2});
      expect(await store.readToken('eltern.a@example.org'), 'rt2');
      await store.unlink(1, 'eltern.a@example.org');
      expect(store.accounts().single.accountIds, {2});
      await store.unlink(2, 'eltern.a@example.org');
      expect(store.accounts(), isEmpty);
      expect(await store.readToken('eltern.a@example.org'), isNull);
    });

    test('Grundauswahl: Schulportal und Posteingänge', () async {
      await store.link(1, 'a@example.org', 'r');
      expect(store.selection([1, 2]), {
        const PortalSource(1),
        const PortalSource(2),
        const FolderSource('a@example.org', inboxAlias),
      });
      // Kind 2 allein sichtbar: die Adresse von Kind 1 fehlt
      expect(store.selection([2]), {const PortalSource(2)});
    });

    test('Auswahl je sichtbarer Kinder, Rest bleibt', () async {
      await store.link(1, 'a@example.org', 'r');
      await store.link(2, 'b@example.org', 'r');
      // nur Kind 1 sichtbar: Portal ab, Unterordner dazu
      store.setSelection(
        [1],
        {
          const FolderSource('a@example.org', inboxAlias),
          const FolderSource('a@example.org', 'F1'),
        },
      );
      expect(store.selection([1, 2]), {
        const PortalSource(2),
        const FolderSource('a@example.org', inboxAlias),
        const FolderSource('a@example.org', 'F1'),
        const FolderSource('b@example.org', inboxAlias),
      });
      // ein neues Konto ohne Eintrag ist mit seinem Schulportal gewählt
      expect(store.selection([3]), {const PortalSource(3)});
      // neue Adresse kommt mit Posteingang in die eigene Auswahl
      await store.link(3, 'c@example.org', 'r');
      expect(
        store.selection([3]),
        contains(const FolderSource('c@example.org', inboxAlias)),
      );
    });

    test('abgelaufene Adresse fehlt in der Auswahl', () async {
      await store.link(1, 'a@example.org', 'r');
      store.markNeedsLogin('a@example.org', true);
      expect(store.selection([1]), {const PortalSource(1)});
      expect(store.of(1, usable: true), isEmpty);
      // erneut anmelden hebt es auf
      await store.link(1, 'a@example.org', 'r2');
      expect(store.of(1, usable: true), hasLength(1));
    });

    test(
      'abgelaufene Adresse: Speichern des Blatts behält ihre Ordner',
      () async {
        await store.link(1, 'a@example.org', 'r');
        store.setSelection(
          [1],
          {
            const PortalSource(1),
            const FolderSource('a@example.org', inboxAlias),
            const FolderSource('a@example.org', 'F1'),
          },
        );
        store.markNeedsLogin('a@example.org', true);
        // Blatt ohne die abgelaufene Adresse gespeichert
        store.setSelection([1], {const PortalSource(1)});
        await store.link(1, 'a@example.org', 'r2');
        expect(
          store.selection([1]),
          contains(const FolderSource('a@example.org', 'F1')),
        );
      },
    );

    test(
      'neu anmelden bringt den Posteingang zurück, wenn alles abgewählt war',
      () async {
        await store.link(1, 'a@example.org', 'r');
        store.setSelection([1], {const PortalSource(1)});
        expect(store.selection([1]), {const PortalSource(1)});
        await store.link(1, 'a@example.org', 'r2');
        expect(
          store.selection([1]),
          contains(const FolderSource('a@example.org', inboxAlias)),
        );
      },
    );

    test('Konto entfernen räumt Adressen und Auswahl', () async {
      await store.link(1, 'a@example.org', 'r');
      store.setSelection([1], {});
      await store.unlinkAccount(1);
      expect(store.accounts(), isEmpty);
      expect(store.selection([1]), {const PortalSource(1)});
    });

    test('Quellen-Schlüssel', () {
      expect(MailSource.parse('p:4'), const PortalSource(4));
      expect(
        MailSource.parse('m:a@example.org|AQMk-x_y='),
        const FolderSource('a@example.org', 'AQMk-x_y='),
      );
      expect(MailSource.parse('m:|x'), isNull);
      expect(MailSource.parse('m:a@example.org|'), isNull);
      expect(MailSource.parse('q:1'), isNull);
    });
  });

  group('Ordnerbaum', () {
    test('Posteingang mit Unterordnern zuerst, Rest nach Namen', () {
      final tree = buildFolderTree([
        {
          'id': 'S',
          'displayName': 'Gesendete Elemente',
          'parentFolderId': 'ROOT',
        },
        {
          'id': 'I',
          'displayName': 'Posteingang',
          'parentFolderId': 'ROOT',
          'unreadItemCount': 2,
        },
        {'id': 'A', 'displayName': 'Archiv', 'parentFolderId': 'ROOT'},
        {
          'id': 'K',
          'displayName': 'Klassenfahrt',
          'parentFolderId': 'I',
          'unreadItemCount': 1,
        },
        {'id': 'E', 'displayName': 'Elternbeirat', 'parentFolderId': 'I'},
        {'id': 'K2', 'displayName': 'Fotos', 'parentFolderId': 'K'},
      ], inboxId: 'I');
      expect(tree.map((f) => '${'-' * f.depth}${f.name}'), [
        'Posteingang',
        '-Elternbeirat',
        '-Klassenfahrt',
        '--Fotos',
        'Archiv',
        'Gesendete Elemente',
      ]);
      expect(tree.first.isInbox, isTrue);
      expect(tree.first.unread, 2);
      expect(tree[1].parentId, inboxAlias);
    });
  });

  group('Graph lesen', () {
    test('Seite, Absender, Weiterblättern', () {
      final p = parseMailPage({
        'value': [
          {
            'id': 'm1',
            'subject': 'Elternbrief',
            'from': {
              'emailAddress': {
                'name': 'Sekretariat',
                'address': 's@example.org',
              },
            },
            'receivedDateTime': '2026-12-03T13:12:00Z',
            'isRead': false,
            'hasAttachments': true,
          },
          {
            'id': 'm2',
            'from': {
              'emailAddress': {'name': '', 'address': 'x@example.org'},
            },
          },
          {'subject': 'ohne id'},
        ],
        '@odata.nextLink': 'https://graph.microsoft.com/v1.0/next',
      });
      expect(p.items, hasLength(2));
      expect(p.items.first.sender, 'Sekretariat');
      expect(p.items.first.attachments, isTrue);
      expect(p.items[1].sender, 'x@example.org');
      expect(p.items[1].subject, '');
      expect(p.next, endsWith('/next'));
    });

    test('Anhänge ohne eingebettete Bilder', () {
      final a = parseAttachments({
        'value': [
          {
            'id': '1',
            'name': 'Brief.pdf',
            'size': 1000,
            'contentType': 'application/pdf',
          },
          {'id': '2', 'name': 'logo.png', 'isInline': true},
        ],
      });
      expect(a.map((x) => x.name), ['Brief.pdf']);
    });

    test('Token-Antwort', () {
      final t = parseTokens({
        'access_token': 'a',
        'expires_in': '3599',
        'refresh_token': 'r',
      });
      expect(t.expiresIn, const Duration(seconds: 3599));
      expect(t.refreshToken, 'r');
      expect(() => parseTokens({}), throwsA(isA<MsLoginRejected>()));
    });
  });

  group('MailGraph mit Token', () {
    late MailStore store;
    setUp(() async {
      store = MailStore(memSettings(), secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt-old');
    });

    test('erneuert einmal, merkt neues Token, gelesen markieren', () async {
      var refreshes = 0;
      final ad = FakeAdapter({
        tokenPath: (o) {
          refreshes++;
          expect(o.data.toString(), contains('rt-old'));
          return {
            'access_token': 'at',
            'expires_in': 3600,
            'refresh_token': 'rt-new',
          };
        },
        'GET /v1.0/me/mailFolders/inbox/messages': (o) {
          expect(o.headers['Authorization'], 'Bearer at');
          return {'value': []};
        },
        'PATCH /v1.0/me/messages/m1': (o) => {'id': 'm1'},
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      // zwei Abfragen gleichzeitig: nur ein Erneuern
      await Future.wait([
        g.messages('a@example.org', inboxAlias),
        g.messages('a@example.org', inboxAlias),
      ]);
      await g.markRead('a@example.org', 'm1');
      expect(refreshes, 1);
      expect(await store.readToken('a@example.org'), 'rt-new');
      final patch = ad.calls.firstWhere((c) => c.method == 'PATCH');
      expect(patch.data, {'isRead': true});
    });

    test('abgelehntes Erneuern markiert die Adresse', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => (400, {'error': 'invalid_grant'}),
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await expectLater(
        g.messages('a@example.org', inboxAlias),
        throwsA(isA<MailNeedsLogin>()),
      );
      expect(store.accounts().single.needsLogin, isTrue);
    });

    test(
      'jede OAuth-Ablehnung (400/401) markiert, vorübergehend nicht',
      () async {
        for (final (status, code, rejected) in [
          (400, 'unauthorized_client', true),
          (401, 'invalid_client', true),
          (400, 'temporarily_unavailable', false),
        ]) {
          final ad = FakeAdapter({
            tokenPath: (o) => (status, {'error': code}),
          });
          await expectLater(
            MsMail.refresh('rt', dio: Dio()..httpClientAdapter = ad),
            rejected
                ? throwsA(isA<MsLoginRejected>())
                : throwsA(isA<DioException>()),
            reason: code,
          );
        }
      },
    );

    test('Senden: unklar nur nach dem Abschicken', () async {
      Object Function(RequestOptions) answer = (o) => (504, {});
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'POST /v1.0/me/sendMail': (o) => answer(o),
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      Future<void> send() =>
          g.sendNew('a@example.org', to: const [], subject: 's', text: 't');
      await expectLater(send(), throwsA(isA<MailSendUnclear>()));
      final post = ad.calls.lastWhere((c) => c.uri.path.endsWith('/sendMail'));
      expect(post.receiveTimeout, MailGraph.sendTimeout);
      expect(post.sendTimeout, MailGraph.sendTimeout);
      answer = (o) => (
        400,
        {
          'error': {'code': 'ErrorInvalidRecipients'},
        },
      );
      await expectLater(
        send(),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            400,
          ),
        ),
      );
      // Verbindung vor den Kopfzeilen geschlossen: Anfrage war unterwegs.
      answer = (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'closed',
        error: const HttpException(
          'Connection closed before full header was received',
        ),
      );
      await expectLater(send(), throwsA(isA<MailSendUnclear>()));
      // TLS bricht nach dem Aufbau ab: unklar; Aufbau gescheitert: nicht.
      answer = (o) =>
          throw DioException(requestOptions: o, error: const TlsException('x'));
      await expectLater(send(), throwsA(isA<MailSendUnclear>()));
      answer = (o) => throw DioException(
        requestOptions: o,
        error: const HandshakeException('x'),
      );
      await expectLater(send(), throwsA(isNot(isA<MailSendUnclear>())));
      // Kein Verbindungsaufbau: sicher nicht gesendet.
      answer = (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'no route',
        error: const SocketException('no route'),
      );
      await expectLater(send(), throwsA(isNot(isA<MailSendUnclear>())));
    });

    test('Senden: Zeitlimit beim Token-Erneuern ist nicht unklar', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 20),
          requestOptions: o,
        ),
        'POST /v1.0/me/sendMail': (o) => fail('darf nicht senden'),
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await expectLater(
        g.sendNew('a@example.org', to: const [], subject: 's', text: 't'),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.receiveTimeout,
          ),
        ),
      );
    });

    test('Netzfehler beim Erneuern markiert nicht', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => (503, {'error': 'temporarily_unavailable'}),
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await expectLater(
        g.messages('a@example.org', inboxAlias),
        throwsA(isA<DioException>()),
      );
      expect(store.accounts().single.needsLogin, isFalse);
    });

    test('401 trotz Token: einmal mit neuem Token wiederholen', () async {
      var n = 0;
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at${n++}', 'expires_in': 3600},
        'GET /v1.0/me/messages/m1': (o) =>
            o.headers['Authorization'] == 'Bearer at0'
            ? (
                401,
                {
                  'error': {'code': 'InvalidAuthenticationToken'},
                },
              )
            : {
                'id': 'm1',
                'subject': 'S',
                'body': {'content': ' Text '},
              },
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      final d = await g.message('a@example.org', 'm1');
      expect(d.body, 'Text');
      expect(n, 2);
    });

    test('Token nicht zurückschreiben, wenn inzwischen getrennt', () async {
      late Completer<void> gate;
      gate = Completer<void>();
      final ad = FakeAdapter({
        tokenPath: (o) => {
          'access_token': 'at',
          'expires_in': 3600,
          'refresh_token': 'rt-new',
        },
        'GET /v1.0/me/mailFolders/inbox/messages': (o) => {'value': []},
      });
      final slow = _SlowStore(store, gate);
      final g = MailGraph(slow, dio: Dio()..httpClientAdapter = ad);
      final f = g.messages('a@example.org', inboxAlias);
      await Future<void>.delayed(Duration.zero);
      await store.unlink(1, 'a@example.org');
      gate.complete();
      await expectLater(f, throwsA(isA<MailNeedsLogin>()));
      expect(await store.readToken('a@example.org'), isNull);
    });

    test('Token geht nur an Graph-Adressen', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await expectLater(
        g.messages(
          'a@example.org',
          inboxAlias,
          next: 'https://evil.example.org/x',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(ad.calls.where((c) => c.uri.host == 'evil.example.org'), isEmpty);
    });

    test('Suche nur aus Anführungszeichen: normale Liste', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/mailFolders/inbox/messages': (o) {
          expect(o.uri.queryParameters.containsKey(r'$search'), isFalse);
          return {'value': []};
        },
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await g.messages('a@example.org', inboxAlias, search: '""');
    });

    test('Mail als Text angefordert', () async {
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'GET /v1.0/me/messages/m1': (o) {
          // Volltext als Text, dauerhafte Kennungen (MailGraph._send).
          expect(
            o.headers['Prefer'],
            'outlook.body-content-type="text", IdType="ImmutableId"',
          );
          return {'id': 'm1', 'hasAttachments': true};
        },
        'GET /v1.0/me/messages/m1/attachments': (o) => {
          'value': [
            {'id': 'x', 'name': 'a.pdf', 'size': 5},
          ],
        },
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      final d = await g.message('a@example.org', 'm1');
      expect(d.attachments.single.name, 'a.pdf');
    });
  });

  group('Hintergrund: Sammelmeldung', () {
    test(
      'ungelesen, Posteingang, letzte 7 Tage; geteilte Adresse einmal',
      () async {
        final store = MailStore(memSettings(), secrets: MemorySecretStore());
        await store.link(1, 'a@example.org', 'rt');
        await store.link(2, 'a@example.org', 'rt');
        await store.link(3, 'c@example.org', 'rt');
        store.markNeedsLogin('c@example.org', true);
        final ad = FakeAdapter({
          tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
          'GET /v1.0/me/mailFolders/inbox/messages': (o) {
            final f = o.uri.queryParameters[r'$filter']!;
            expect(f, startsWith('receivedDateTime ge 2026-11-26'));
            expect(f, endsWith('and isRead eq false'));
            expect(o.uri.queryParameters[r'$orderby'], 'receivedDateTime desc');
            return {
              'value': [
                {
                  'id': 'n',
                  'subject': 'Neu',
                  'isRead': false,
                  'receivedDateTime': '2026-12-02T08:00:00Z',
                  'from': {
                    'emailAddress': {'name': 'Sekretariat'},
                  },
                },
                {
                  'id': 'g',
                  'subject': 'Gelesen',
                  'isRead': true,
                  'receivedDateTime': '2026-12-02T08:00:00Z',
                },
              ],
            };
          },
        });
        final r = await buildMailSummary(
          store: store,
          graph: MailGraph(store, dio: Dio()..httpClientAdapter = ad),
          owners: {1: 'Lena', 2: 'Tim', 3: 'Jonas'},
          t: forkL10nFor('de'),
          now: DateTime(2026, 12, 3, 12),
        );
        expect(r[1]!.map((i) => i.key), ['m|mail:a@example.org|n']);
        expect(
          r[1]!.single.line(forkL10nFor('de'), DateTime(2026, 12, 3)),
          'Lena + Tim: E-Mail von Sekretariat: Neu',
        );
        expect(r[2], isEmpty); // gemeinsame Adresse nur beim ersten Konto
        expect(r[3], isEmpty); // abgelaufen: Zeilen fallen weg
      },
    );

    test('gelesene Mail fällt sofort aus der Sammelmeldung', () async {
      final shared = memSettings();
      putSummaryItems(shared, '1/mail', [
        const SummaryItem(
          key: 'm|mail:a@example.org|n',
          kind: SummaryKind.message,
          name: '',
          text: 'x',
        ),
        const SummaryItem(
          key: 'm|mail:a@example.org|k',
          kind: SummaryKind.message,
          name: '',
          text: 'y',
        ),
      ]);
      await dropSummaryItems(
        shared,
        forkL10nFor('de'),
        key: 'm|mail:a@example.org|n',
      );
      putSummaryItems(shared, '2/mail', [
        const SummaryItem(
          key: 'm|mail:b@example.org|z',
          kind: SummaryKind.message,
          name: '',
          text: 'z',
        ),
      ]);
      await dropSummaryItems(
        shared,
        forkL10nFor('de'),
        prefix: mailSummaryPrefix('b@example.org'),
      );
      expect(allSummaryItems(shared, DateTime(2026, 12, 3)).map((i) => i.key), [
        'm|mail:a@example.org|k',
      ]);
    });

    test('Fehler beim Abruf: nur Zeilen dieser Adresse bleiben', () async {
      final store = MailStore(memSettings(), secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final ad = FakeAdapter({
        tokenPath: (o) => (503, {'error': 'temporarily_unavailable'}),
      });
      const old = SummaryItem(
        key: 'm|mail:a@example.org|x',
        kind: SummaryKind.message,
        name: '',
        text: 'x',
      );
      const other = SummaryItem(
        key: 'm|mail:weg@example.org|y',
        kind: SummaryKind.message,
        name: '',
        text: 'y',
      );
      final r = await buildMailSummary(
        store: store,
        graph: MailGraph(store, dio: Dio()..httpClientAdapter = ad),
        previous: (_) => [old, other],
        owners: {1: ''},
        t: forkL10nFor('de'),
        now: DateTime(2026, 12, 3),
      );
      expect(r[1]!.map((x) => x.key), [old.key]);
    });
  });

  group('Antworten', () {
    MailDetail detail({
      List<MailRecipient> to = const [],
      List<MailRecipient> cc = const [],
    }) => MailDetail(
      id: 'm',
      subject: 'Skifahrt',
      from: 'Sport',
      to: const [],
      cc: const [],
      received: null,
      body: '',
      read: true,
      attachments: const [],
      fromRecipient: const MailRecipient('Sport', 'sport@example.org'),
      toRecipients: to,
      ccRecipients: cc,
    );
    const me = MailRecipient('Eltern Lena', 'Eltern.Lena@example.org');
    const list = MailRecipient('Eltern 9c', 'eltern-9c@example.org');
    const kl = MailRecipient('Klassenleitung', 'kl@example.org');

    test('Antworten: nur Absender', () {
      final r = replyRecipients(
        detail(to: [list]),
        'eltern.lena@example.org',
        all: false,
      );
      expect(r.to.map((c) => c.recipient.address), ['sport@example.org']);
      expect(r.cc, isEmpty);
    });

    test('Allen antworten, direkt adressiert: alle gewählt, ohne mich', () {
      final r = replyRecipients(
        detail(
          to: [me, kl],
          cc: [const MailRecipient('', 'SPORT@example.org')],
        ),
        'eltern.lena@example.org',
        all: true,
      );
      expect(r.to.map((c) => c.recipient.address), [
        'sport@example.org',
        'kl@example.org',
      ]);
      expect(r.to.every((c) => c.selected && !c.likelyList), isTrue);
      expect(r.cc, isEmpty); // Absender nicht doppelt
    });

    test('Allen antworten über Verteiler: Rest vermutet, nicht gewählt', () {
      final r = replyRecipients(
        detail(to: [list], cc: [kl]),
        'eltern.lena@example.org',
        all: true,
      );
      expect(r.to.first.selected, isTrue);
      expect(r.to[1].recipient, list);
      expect(r.to[1].selected, isFalse);
      expect(r.to[1].likelyList, isTrue);
      expect(r.cc.single.selected, isFalse);
    });

    test('Antwortadresse einer anderen Domain wird erkannt '
        '(Sicherheitsprüfung 09.12.26)', () {
      MailDetail d(List<MailRecipient> replyTo) => MailDetail(
        id: 'm',
        subject: 's',
        from: 'Verwaltung',
        to: const [],
        cc: const [],
        received: null,
        body: '',
        read: true,
        attachments: const [],
        fromRecipient: const MailRecipient(
          'Verwaltung',
          'verwaltung@schule.example',
        ),
        replyTo: replyTo,
      );
      const other = MailRecipient(
        'Sekretariat',
        'sekretariat@schul-post.example',
      );
      const same = MailRecipient('Sekretariat', 'sekretariat@schule.example');
      const own = 'eltern.lena@eltern.schule.example';
      expect(
        replyElsewhere(d([other]), [other], own: own),
        'verwaltung@schule.example',
      );
      expect(replyElsewhere(d([same]), [same], own: own), isNull);
      expect(replyElsewhere(d([]), [other], own: own), isNull);
      // Wie beim Schulmanager: Absender fremd, Antwort an die eigene Schule.
      final sm = MailDetail(
        id: 'm',
        subject: 's',
        from: 'Musterschule via Schulmanager Online',
        to: const [],
        cc: const [],
        received: null,
        body: '',
        read: true,
        attachments: const [],
        fromRecipient: const MailRecipient('x', 'mail@schulmanager-mail1.de'),
        replyTo: const [same],
      );
      expect(replyElsewhere(sm, [same], own: own), isNull);
      // Nicht beliebig weit hinauf: eine bloße Endung zählt nicht.
      const tld = MailRecipient('x', 'a@example');
      expect(
        replyElsewhere(
          MailDetail(
            id: 'm',
            subject: 's',
            from: 'v',
            to: const [],
            cc: const [],
            received: null,
            body: '',
            read: true,
            attachments: const [],
            fromRecipient: const MailRecipient('v', 'v@schule.example'),
            replyTo: const [tld],
          ),
          [tld],
          own: own,
        ),
        'v@schule.example',
      );
    });

    test('eigene Mail (Gesendet): an die ursprünglichen Empfänger, direkt', () {
      final d = MailDetail(
        id: 'm',
        subject: 's',
        from: 'Ich',
        to: const [],
        cc: const [],
        received: null,
        body: '',
        read: true,
        attachments: const [],
        fromRecipient: me,
        toRecipients: const [kl, list],
        ccRecipients: const [],
      );
      final one = replyRecipients(d, 'eltern.lena@example.org', all: false);
      expect(one.to.map((c) => c.recipient), [kl, list]);
      final all = replyRecipients(d, 'eltern.lena@example.org', all: true);
      expect(all.to.every((c) => c.selected && !c.likelyList), isTrue);
    });

    test('„Antwort an“ vor dem Absender, Absender abgewählt dazu', () {
      final d = MailDetail(
        id: 'm',
        subject: 's',
        from: 'noreply',
        to: const [],
        cc: const [],
        received: null,
        body: '',
        read: true,
        attachments: const [],
        fromRecipient: const MailRecipient('System', 'noreply@example.org'),
        replyTo: const [MailRecipient('Sekretariat', 'sek@example.org')],
        toRecipients: const [me],
        ccRecipients: const [],
      );
      expect(
        replyRecipients(d, me.address, all: false).to.single.recipient.address,
        'sek@example.org',
      );
      final all = replyRecipients(d, me.address, all: true).to;
      expect(all.map((c) => c.recipient.address), [
        'sek@example.org',
        'noreply@example.org',
      ]);
      expect(all[1].selected, isFalse);
    });

    test('Antworttext als HTML mit Zeilenumbrüchen', () {
      expect(
        replyCommentHtml('Hallo <Frau> A & B\nZeile 2'),
        'Hallo &lt;Frau&gt; A &amp; B<br>Zeile 2',
      );
    });

    test('Betreff und Adressprüfung', () {
      expect(replySubject('Skifahrt'), 'AW: Skifahrt');
      expect(replySubject('AW: Skifahrt'), 'AW: Skifahrt');
      expect(replySubject('re:x'), 're:x');
      expect(plausibleAddress('a@example.org'), isTrue);
      expect(plausibleAddress('a@b'), isFalse);
      expect(plausibleAddress('a b@example.org'), isFalse);
    });

    test('Graph: Antworten, neue Mail, Vorschläge', () async {
      final store = MailStore(memSettings(), secrets: MemorySecretStore());
      await store.link(1, 'a@example.org', 'rt');
      final ad = FakeAdapter({
        tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
        'POST /v1.0/me/messages/m1/reply': (o) => (202, {}),
        'POST /v1.0/me/sendMail': (o) => (202, {}),
        'GET /v1.0/me/messages': (o) {
          expect(o.uri.queryParameters[r'$search'], '"ber"');
          return {
            'value': [
              {
                'from': {
                  'emailAddress': {
                    'name': 'Familie Berger',
                    'address': 'berger@example.org',
                  },
                },
                'toRecipients': [
                  {
                    'emailAddress': {'name': 'Ich', 'address': 'a@example.org'},
                  },
                  {
                    'emailAddress': {
                      'name': 'Andere',
                      'address': 'x@example.org',
                    },
                  },
                ],
              },
            ],
          };
        },
      });
      final g = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
      await g.reply(
        'a@example.org',
        'm1',
        to: [kl],
        text: 'Hallo',
        attachments: [
          const OutgoingAttachment('a.txt', 'text/plain', [104, 105]),
        ],
      );
      final r =
          ad.calls.firstWhere((c) => c.uri.path.endsWith('/reply')).data as Map;
      expect(r['comment'], 'Hallo');
      expect(MailRecipient('', 'x@example.org').toJson(), {
        'emailAddress': {'address': 'x@example.org'},
      });
      expect((r['message'] as Map)['toRecipients'], [kl.toJson()]);
      expect(
        ((r['message'] as Map)['attachments'] as List).single['contentBytes'],
        'aGk=',
      );
      await g.sendNew(
        'a@example.org',
        to: [kl],
        subject: 'Krank',
        text: 'Text',
      );
      final n =
          ad.calls.firstWhere((c) => c.uri.path.endsWith('/sendMail')).data
              as Map;
      expect((n['message'] as Map)['subject'], 'Krank');
      expect(n['saveToSentItems'], true);
      final sug = await g.suggest('a@example.org', 'ber');
      expect(sug.map((x) => x.address), ['berger@example.org']);
    });
  });

  group('MergedFeed', () {
    test(
      'zeigt nur bis zur Grenze und lädt die haltende Quelle nach',
      () async {
        final a = PagedLoader([
          [d(10), d(9), d(8)],
          [d(3), d(2)],
        ]);
        final b = PagedLoader([
          [d(7), d(5)],
          [d(4), d(1)],
        ]);
        final f = MergedFeed<String>([a, b]);
        expect(f.visible, isEmpty);
        await f.loadMore();
        // A bis 8, B bis 5: Grenze 8 (jüngster der ältesten)
        expect(f.visible.map((e) => e.time.day), [10, 9, 8]);
        await f.loadMore(); // lädt A nach (hielt die Grenze)
        expect(a.calls, 2);
        expect(b.calls, 1);
        // A ist zu Ende, B bis 5: Grenze 5
        expect(f.visible.map((e) => e.time.day), [10, 9, 8, 7, 5]);
        await f.loadMore();
        expect(f.hasMore, isFalse);
        expect(f.visible.map((e) => e.time.day), [10, 9, 8, 7, 5, 4, 3, 2, 1]);
      },
    );

    test(
      'setItems ersetzt das Portal, ohne Mail-Seiten neu zu laden',
      () async {
        final a = PagedLoader([
          [d(9), d(5)],
        ]);
        final portal = PagedLoader([
          [d(7)],
        ]);
        final f = MergedFeed<String>([portal, a]);
        await f.loadMore();
        expect(f.visible.map((e) => e.time.day), [9, 7, 5]);
        f.setItems(portal, [d(8), d(6)]);
        expect(f.visible.map((e) => e.time.day), [9, 8, 6, 5]);
        expect(a.calls, 1);
      },
    );

    test(
      'langsame Quelle hält fertige nicht auf, meldet jede einzeln',
      () async {
        final portal = PagedLoader([
          [d(9), d(4)],
        ]);
        final slow = GateLoader([d(10), d(6)]);
        final f = MergedFeed<String>([portal, slow]);
        var slots = 0;
        final run = f.loadMore(onSlot: () => slots++);
        await Future<void>.delayed(Duration.zero);
        // Portal fertig, Postfach lädt noch: Portal ganz sichtbar.
        expect(slots, 1);
        expect(f.waiting, isTrue);
        expect(f.visible.map((e) => e.time.day), [9, 4]);
        slow.gate.complete();
        await run;
        expect(slots, 2);
        expect(f.waiting, isFalse);
        // Postfach bis 6, hat weitere Seiten: Grenze 6.
        expect(f.visible.map((e) => e.time.day), [10, 9, 6]);
      },
    );

    test('langsamer Ordner schiebt die Grenze nach vorn (Grenze)', () async {
      final portal = PagedLoader([
        [d(20), d(3)],
      ]);
      final a = PagedLoader([
        [d(19), d(5)],
        [d(2)],
      ]);
      final b = GateLoader([d(25), d(15)]);
      final f = MergedFeed<String>([portal, a, b]);
      final run = f.loadMore();
      await Future<void>.delayed(Duration.zero);
      // B lädt noch: Grenze von A (5), Portal bis 5 sichtbar.
      expect(f.visible.map((e) => e.time.day), [20, 19, 5]);
      b.gate.complete();
      await run;
      // B bis 15 mit weiteren Seiten: Grenze 15, die 5 aus A fällt bis
      // zum Nachladen heraus (dokumentierte Grenze in MergedFeed).
      expect(f.visible.map((e) => e.time.day), [25, 20, 19, 15]);
    });

    test('waiting: vor dem Laden und nach einem Fehler aus', () async {
      final f = MergedFeed<String>([FailLoader()]);
      expect(f.waiting, isFalse);
      final run = f.loadMore();
      expect(f.waiting, isTrue);
      await run;
      expect(f.waiting, isFalse);
      expect(f.failed, hasLength(1));
    });

    test('fehlerhafte Quelle blockiert nicht', () async {
      final a = PagedLoader([
        [d(9), d(2)],
      ]);
      final f = MergedFeed<String>([a, FailLoader()]);
      await f.loadMore();
      expect(f.visible.map((e) => e.time.day), [9, 2]);
      expect(f.failed, hasLength(1));
      expect(f.hasMore, isFalse);
    });
  });
}

(DateTime, String) d(int day) => (DateTime(2026, 11, day), 'n$day');

class PagedLoader extends FeedLoader<String> {
  PagedLoader(this.pages);
  final List<List<(DateTime, String)>> pages;
  int calls = 0;
  @override
  Future<({List<(DateTime, String)> items, bool more})> next() async {
    final p = pages[calls++];
    return (items: p, more: calls < pages.length);
  }
}

/// Erste Seite erst, wenn [gate] öffnet; danach weitere Seiten.
class GateLoader extends FeedLoader<String> {
  GateLoader(this.page);
  final List<(DateTime, String)> page;
  final gate = Completer<void>();
  @override
  Future<({List<(DateTime, String)> items, bool more})> next() async {
    await gate.future;
    return (items: page, more: true);
  }
}

class FailLoader extends FeedLoader<String> {
  @override
  Future<({List<(DateTime, String)> items, bool more})> next() =>
      Future.error(StateError('weg'));
}

/// Hält das Lesen des Tokens an, bis [gate] öffnet (Wettlauf mit Trennen).
class _SlowStore extends MailStore {
  _SlowStore(MailStore inner, this.gate)
    : _inner = inner,
      super(inner.settings);
  final MailStore _inner;
  final Completer<void> gate;
  var _first = true;
  @override
  Future<String?> readToken(String address) async {
    final t = await _inner.readToken(address);
    if (_first) {
      _first = false;
      await gate.future;
    }
    return t;
  }

  @override
  Future<void> writeToken(String address, String token) =>
      _inner.writeToken(address, token);
}
