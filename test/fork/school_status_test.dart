import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/school_status.dart';
import 'package:lanis/fork/notify/notify_task.dart'
    show schoolReadyItems, summaryTopicsFor;
import 'package:lanis/fork/onboarding/onboarding_pages.dart';
import 'package:lanis/fork/ui/settings/mail_check_sheet.dart';
import 'package:liblanis/liblanis.dart';

import 'mail_data_test.dart' show FakeAdapter, memSettings;

// Erfundene Schulnummern, Domains und Kennungen (example.org).
const tenant = '11111111-2222-3333-4444-555555555555';
final de = forkL10nFor('de');

Dio fake(FakeAdapter a) => Dio()..httpClientAdapter = a;

FlutterAppAuthPlatformException consentError() =>
    FlutterAppAuthPlatformException(
      code: 'x',
      message: 'x',
      platformErrorDetails: FlutterAppAuthPlatformErrorDetails(
        errorDescription: 'AADSTS90094: Admin approval required.',
      ),
    );

void main() {
  group('SchoolStatusStore', () {
    test('unbekannt, eigene Beobachtung, Dienst – die jüngere gilt', () {
      final s = SchoolStatusStore(memSettings());
      expect(s.of('1001'), SchoolMail.unknown);
      s.observe('1001', SchoolMail.pending, now: DateTime(2026, 12, 1));
      expect(s.of('1001'), SchoolMail.pending);
      // Dienst kennt die Freigabe seit dem 2.12. (jünger): freigegeben.
      s.fromServer(
        '1001',
        SchoolMail.released,
        since: DateTime(2026, 12, 2),
        now: DateTime(2026, 12, 2, 12),
      );
      expect(s.of('1001'), SchoolMail.released);
      expect(s.releasedSince('1001'), DateTime(2026, 12, 2, 12));
      // Gerät sieht danach eine entzogene Freigabe: in Vorbereitung, auch
      // wenn ein späterer Abruf noch die alte Freigabe liefert.
      s.observe('1001', SchoolMail.pending, now: DateTime(2026, 12, 3));
      s.fromServer(
        '1001',
        SchoolMail.released,
        since: DateTime(2026, 12, 2),
        now: DateTime(2026, 12, 4),
      );
      expect(s.of('1001'), SchoolMail.pending);
      expect(s.releasedSince('1001'), isNull);
      // Leere Schulnummer: nichts.
      s.observe('', SchoolMail.released);
      expect(s.of(''), SchoolMail.unknown);
    });

    test('„unbekannt“ vom Dienst überschreibt keine eigene Beobachtung', () {
      final s = SchoolStatusStore(memSettings())
        ..observe('1001', SchoolMail.released, now: DateTime(2026, 12, 1));
      s.fromServer('1001', SchoolMail.unknown, now: DateTime(2026, 12, 2));
      expect(s.of('1001'), SchoolMail.released);
      expect(s.releasedSince('1001'), DateTime(2026, 12, 1));
      // Ohne Änderungszeit gewinnt der Dienst (er führt alle Geräte).
      s.fromServer('1001', SchoolMail.pending, now: DateTime(2026, 12, 3));
      expect(s.of('1001'), SchoolMail.pending);
    });

    test('Freigabe-Zeitpunkt bleibt bei erneuter Bestätigung', () {
      final s = SchoolStatusStore(memSettings());
      s.observe('1001', SchoolMail.released, now: DateTime(2026, 12, 1));
      s.fromServer('1001', SchoolMail.released, now: DateTime(2026, 12, 4));
      expect(s.releasedSince('1001'), DateTime(2026, 12, 1));
    });
  });

  group('Domain und Microsoft-Prüfung', () {
    test('mailDomain', () {
      expect(mailDomain(' Eltern.A@Schule.Example.ORG '), 'schule.example.org');
      expect(mailDomain('ohne-at'), isNull);
      expect(mailDomain('@example.org'), isNull);
      expect(mailDomain('a@localhost'), isNull);
      expect(mailDomain('a@exa mple.org'), isNull);
      // Punycode wie im Browser (RFC 3492): müller → xn--mller-kva.
      expect(
        mailDomain('a@Schule.Müller.example'),
        'schule.xn--mller-kva.example',
      );
      expect(punycode('bücher'), 'bcher-kva');
      expect(punycode('münchen'), 'mnchen-3ya');
      expect(punycode('straße'), 'strae-oqa');
      expect(punycode('üöä'), '4ca9ar');
    });

    test('tokenTenant liest tid, sonst null', () {
      String jwt(Map<String, Object> body) =>
          'x.${base64Url.encode(utf8.encode(jsonEncode(body))).replaceAll('=', '')}.y';
      expect(tokenTenant(jwt({'tid': tenant})), tenant);
      expect(tokenTenant(jwt({'oid': 'x'})), isNull);
      expect(tokenTenant('kein-token'), isNull);
    });

    test('Freischalten nur mit Statusdienst', () {
      // Die Texte versprechen „Schulkompass fragt gesammelt an“ und „steht
      // beim Kind Verbinden“ – ohne Dienst stimmt beides nicht (Prüfbefund
      // 06.12.26).
      expect(!mailPublic || schoolStatusBase.isNotEmpty, isTrue);
    });

    test('Microsoft-Schule: Kennung aus dem Aussteller', () async {
      final ad = FakeAdapter({
        'GET /schule.example.org/v2.0/.well-known/openid-configuration': (o) =>
            {'issuer': 'https://login.microsoftonline.com/$tenant/v2.0'},
      });
      expect(
        await microsoftTenantOf('schule.example.org', dio: fake(ad)),
        tenant,
      );
      // Nur die Domain geht hinaus, keine Adresse.
      expect(ad.calls.single.uri.toString(), isNot(contains('@')));
    });

    test('kein Microsoft (400) und Privatkonto: null', () async {
      final ad = FakeAdapter({
        'GET /privat.example.org/v2.0/.well-known/openid-configuration': (o) =>
            (400, {'error': 'invalid_tenant'}),
        'GET /outlook.example.org/v2.0/.well-known/openid-configuration': (o) => {
          'issuer':
              'https://login.microsoftonline.com/$microsoftConsumerTenant/v2.0',
        },
      });
      expect(
        await microsoftTenantOf('privat.example.org', dio: fake(ad)),
        isNull,
      );
      expect(
        await microsoftTenantOf('outlook.example.org', dio: fake(ad)),
        isNull,
      );
    });

    test('Netzfehler wirft weiter (nicht „kein Microsoft“)', () async {
      final ad = FakeAdapter({
        'GET /schule.example.org/v2.0/.well-known/openid-configuration': (o) =>
            (503, {'error': 'x'}),
      });
      expect(
        () => microsoftTenantOf('schule.example.org', dio: fake(ad)),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('SchoolStatusService', () {
    test('ohne Dienst nur lokal, mit Dienst Abruf und Meldung', () async {
      final local = SchoolStatusService(
        SchoolStatusStore(memSettings()),
        base: '',
      );
      expect(await local.refresh('1001'), SchoolMail.unknown);
      await local.report('1001', SchoolReport.consentMissing);
      expect(local.store.of('1001'), SchoolMail.pending);

      final ad = FakeAdapter({
        'GET /status': (o) => {'zustand': 'released'},
        'POST /meldung': (o) => {'ok': true},
      });
      final svc = SchoolStatusService(
        SchoolStatusStore(memSettings()),
        base: 'https://status.example.org',
        dio: fake(ad),
      );
      expect(await svc.refresh('1001'), SchoolMail.released);
      expect(ad.calls.first.uri.queryParameters['schule'], '1001');
      await svc.report('1002', SchoolReport.signedIn, tenant: tenant);
      expect(ad.calls.last.data, {
        'schule': '1002',
        'tenant': tenant,
        'ergebnis': 'angemeldet',
      });
      expect(svc.store.of('1002'), SchoolMail.released);
    });

    test('Dienst nicht erreichbar: bisheriger Stand bleibt', () async {
      final store = SchoolStatusStore(memSettings())
        ..observe('1001', SchoolMail.pending);
      final svc = SchoolStatusService(
        store,
        base: 'https://status.example.org',
        dio: fake(
          FakeAdapter({
            'GET /status': (o) => (500, {'e': 1}),
          }),
        ),
      );
      expect(await svc.refresh('1001'), SchoolMail.pending);
    });
  });

  group('checkAndConnect', () {
    Future<MailCheckOutcome> run(
      WidgetTester t,
      String address, {
      String? tenantResult,
      bool tenantThrows = false,
      Future<String?> Function(String, String)? connect,
    }) async {
      late MailCheckOutcome out;
      await t.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (_, ref, _) {
              () async {
                out = await checkAndConnect(
                  ref,
                  de,
                  accountId: 1,
                  school: '1001',
                  address: address,
                  tenantOf: (_) async {
                    if (tenantThrows) throw Exception('offline');
                    return tenantResult;
                  },
                  connect: connect,
                );
              }();
              return const SizedBox();
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      return out;
    }

    testWidgets('alle Ausgänge', (t) async {
      expect(
        await run(t, 'kein-at'),
        isA<MailCheckRetry>().having(
          (r) => r.message,
          'message',
          de.mailCheckInvalid,
        ),
      );
      expect(
        await run(t, 'a@schule.example.org', tenantThrows: true),
        isA<MailCheckRetry>().having(
          (r) => r.message,
          'message',
          de.mailCheckOffline,
        ),
      );
      expect(await run(t, 'a@privat.example.org'), isA<MailCheckNone>());
      String? hint;
      expect(
        await run(
          t,
          ' a@schule.example.org ',
          tenantResult: tenant,
          connect: (h, _) async => (hint = h, 'a@schule.example.org').$2,
        ),
        isA<MailCheckConnected>(),
      );
      expect(hint, 'a@schule.example.org');
      expect(
        await run(
          t,
          'a@schule.example.org',
          tenantResult: tenant,
          connect: (_, _) async => throw consentError(),
        ),
        isA<MailCheckPending>(),
      );
      expect(
        await run(
          t,
          'a@schule.example.org',
          tenantResult: tenant,
          connect: (_, _) async => null,
        ),
        isA<MailCheckRetry>().having((r) => r.message, 'message', isNull),
      );
    });
  });

  group('Oberfläche', () {
    Future<void> pump(WidgetTester t, Widget home) async {
      t.view.physicalSize = const Size(1080, 2424);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: home,
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('Einstieg: vier Zustände (Entwurf status-1)', (t) async {
      MailCheckOutcome? next = const MailCheckPending();
      await pump(
        t,
        AccountAddedPage(
          accounts: const [
            'Schule 1 · Lena',
            'Schule 2 · Tim',
            'Schule 3 · Mia',
            'Schule 4 · Ben',
          ],
          onConnectMail: (i) async => null,
          onCheckMail: (i) async => next,
          mailStatus: const [
            SchoolMail.released,
            SchoolMail.pending,
            SchoolMail.unknown,
            SchoolMail.none,
          ],
        ),
      );
      expect(find.text(de.mailOnbLine), findsOneWidget);
      expect(find.text(de.mailOnbConnect), findsOneWidget);
      expect(find.text(de.mailOnbPending), findsOneWidget);
      expect(find.text(de.mailOnbCheck), findsOneWidget);
      // Prüfen ergibt „in Vorbereitung“: zwei Zeilen „in Vorbereitung“.
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text(de.mailOnbPending), findsNWidgets(2));
      expect(find.text(de.mailOnbCheck), findsNothing);
    });

    testWidgets('Einstieg: Geschwister derselben Schule folgen', (t) async {
      await pump(
        t,
        AccountAddedPage(
          accounts: const ['Schule 3 · Mia', 'Schule 3 · Ida'],
          onConnectMail: (i) async => null,
          onCheckMail: (i) async => const MailCheckPending(),
          mailStatus: const [SchoolMail.unknown, SchoolMail.unknown],
          mailSchools: const ['1003', '1003'],
        ),
      );
      await t.tap(find.text(de.mailOnbCheckAction).first);
      await t.pumpAndSettle();
      expect(find.text(de.mailOnbPending), findsNWidgets(2));
    });

    testWidgets('Einstieg: kein Microsoft lässt „Prüfen“ stehen, '
        'verbunden zeigt die Adresse', (t) async {
      final results = <MailCheckOutcome?>[
        const MailCheckNone(),
        const MailCheckConnected('mia@schule.example.org'),
      ];
      await pump(
        t,
        AccountAddedPage(
          accounts: const ['Schule 3 · Mia'],
          onConnectMail: (i) async => null,
          onCheckMail: (i) async => results.removeAt(0),
          mailStatus: const [SchoolMail.unknown],
        ),
      );
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text(de.mailOnbCheck), findsOneWidget);
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text('mia@schule.example.org'), findsOneWidget);
      expect(find.text(de.mailDisconnect), findsOneWidget);
    });

    testWidgets('Prüfen-Blatt: ungültig, kein Microsoft, in Vorbereitung', (
      t,
    ) async {
      final answers = <MailCheckOutcome>[
        MailCheckRetry(de.mailCheckInvalid),
        const MailCheckNone(),
      ];
      MailCheckOutcome? closed;
      await pump(
        t,
        Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () async => closed = await showMailCheckSheet(
                c,
                kidName: 'Mia',
                school: 'Birkenschule',
                colorIndex: 2,
                onCheck: (_) async => answers.removeAt(0),
              ),
              child: const Text('öffnen'),
            ),
          ),
        ),
      );
      await t.tap(find.text('öffnen'));
      await t.pumpAndSettle();
      expect(find.text(de.mailCheckTitle('Mia')), findsOneWidget);
      expect(find.text(de.mailCheckPrivacy), findsOneWidget);
      await t.enterText(find.byType(TextField), 'falsch');
      await t.pump();
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text(de.mailCheckInvalid), findsOneWidget);
      await t.enterText(find.byType(TextField), 'mia@privat.example.org');
      await t.pump();
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text(de.mailCheckNone), findsOneWidget);
      await t.tap(find.text(de.close));
      await t.pumpAndSettle();
      expect(closed, isA<MailCheckNone>());

      answers.add(const MailCheckPending());
      await t.tap(find.text('öffnen'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'mia@schule.example.org');
      await t.pump();
      await t.tap(find.text(de.mailOnbCheckAction));
      await t.pumpAndSettle();
      expect(find.text(de.mailNeedsAdmin), findsOneWidget);
      await t.tap(find.text(de.understood));
      await t.pumpAndSettle();
      expect(closed, isA<MailCheckPending>());
    });
  });

  test('Sammelmeldung „jetzt verfügbar“: nur Eltern ohne Adresse, '
      '7 Tage', () async {
    final s = memSettings();
    final mail = MailStore(s, secrets: MemorySecretStore());
    await mail.link(3, 'c@example.org', 'rt');
    final status = SchoolStatusStore(s)
      ..observe('1001', SchoolMail.released, now: DateTime(2026, 12, 1))
      ..observe('1002', SchoolMail.pending, now: DateTime(2026, 12, 1));
    Map<int, List<String>> lines(DateTime now) => {
      for (final e in schoolReadyItems(
        accounts: const [1, 2, 3, 4],
        offered: const {1, 2, 3},
        schools: const {1: '1001', 2: '1002', 3: '1001', 4: '1001'},
        mail: mail,
        status: status,
        wantsMail: (_) => true,
        nameOf: (id) => 'Kind $id',
        t: de,
        now: now,
      ).entries)
        e.key: [for (final i in e.value) i.line(de, now)],
    };
    expect(lines(DateTime(2026, 12, 3)), {
      1: ['Kind 1: ${de.summarySchoolReady}'],
      2: <String>[], // in Vorbereitung
      3: <String>[], // schon verbunden
      4: <String>[], // Lehrkraft (nicht angeboten)
    });
    expect(lines(DateTime(2026, 12, 9))[1], isEmpty);
  });

  test('Quelle „school“ übersteht das Aufräumen (Schalter Nachrichten)', () {
    final acc = memSettings();
    expect(summaryTopicsFor(acc), contains('school'));
    acc.setBool('notification-nachrichten.php', false);
    expect(summaryTopicsFor(acc), isNot(contains('school')));
  });
}
