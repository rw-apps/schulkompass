import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/ms_mail.dart';
import 'package:lanis/fork/notify/notify_task.dart' show summaryTopicsFor;
import 'package:lanis/fork/ui/settings/mail_connect_flow.dart';
import 'package:liblanis/liblanis.dart';

import 'mail_data_test.dart' show memSettings;

// Erfundene Konten, Schulnummern und Adressen (example.org).
final de = forkL10nFor('de');

FlutterAppAuthPlatformException authError(String description) =>
    FlutterAppAuthPlatformException(
      code: 'x',
      message: 'x',
      platformErrorDetails: FlutterAppAuthPlatformErrorDetails(
        errorDescription: description,
      ),
    );

MsConnected conn(String address) => MsConnected(
  address: address,
  accessToken: 'at',
  refreshToken: 'rt-$address',
  until: DateTime(2030),
);

const lena = MailKid(
  id: 1,
  name: 'Lena',
  schoolId: '1001',
  type: AccountType.parent,
);
const jonas = MailKid(
  id: 2,
  name: 'Jonas',
  schoolId: '1001',
  colorIndex: 1,
  type: AccountType.parent,
);
const tim = MailKid(
  id: 3,
  name: 'Tim',
  schoolId: '1002',
  type: AccountType.parent,
);
const mia = MailKid(
  id: 4,
  name: 'Mia',
  schoolId: '1001',
  type: AccountType.student,
);

void main() {
  group('classifyMailError', () {
    test('Freigabe fehlt: 90094, 90095, 65001, 50105', () {
      for (final c in ['90094', '90095', '65001', '50105']) {
        expect(
          classifyMailError(authError('AADSTS$c: x')),
          isA<MailAttemptRelease>(),
          reason: c,
        );
      }
    });

    test('nicht nutzbar: privates oder unbekanntes Konto', () {
      for (final c in ['50020', '500200', '50034']) {
        expect(
          classifyMailError(authError('AADSTS$c: x')),
          isA<MailAttemptUnusable>(),
          reason: c,
        );
      }
    });

    test('Zustimmung abgelehnt (65004) wie Abbrechen', () {
      expect(
        classifyMailError(authError('AADSTS65004: declined')),
        isA<MailAttemptCancelled>(),
      );
    });

    test('sonst Fehler mit Code zum Weitergeben', () {
      final r = classifyMailError(StateError('kaputt'));
      expect(r, isA<MailAttemptFailed>());
      expect((r as MailAttemptFailed).detail, contains('kaputt'));
      expect(r.offline, isFalse);
    });

    test('Abbruch und Erfolg', () async {
      expect(
        await attemptMailLogin(connect: () async => null),
        isA<MailAttemptCancelled>(),
      );
      expect(
        await attemptMailLogin(connect: () async => conn('a@example.org')),
        isA<MailAttemptOk>(),
      );
      expect(
        await attemptMailLogin(
          connect: () async => throw authError('AADSTS90094: x'),
        ),
        isA<MailAttemptRelease>(),
      );
    });

    test('mailConnectError: Freigabe fehlt als Satz', () {
      expect(
        mailConnectError(de, authError('AADSTS90094: x')),
        de.mailNeedsRelease,
      );
      expect(
        mailConnectError(de, StateError('x')),
        startsWith(de.mailConnectFailed),
      );
    });
  });

  group('MailStore', () {
    test(
      'share fügt Konto ohne Token hinzu; unbekannte Adresse nicht',
      () async {
        final s = MailStore(memSettings(), secrets: MemorySecretStore());
        await s.link(1, 'a@example.org', 'rt');
        s.share(2, 'a@example.org');
        s.share(2, 'b@example.org');
        expect(s.accounts().single.accountIds, {1, 2});
      },
    );

    test('Zahlungen aus jeder verbundenen Adresse, auch aus einem '
        'Schülerkonto (Entscheidung 11.12.26)', () async {
      final s = MailStore(memSettings(), secrets: MemorySecretStore());
      await s.link(4, 'kind@example.org', 'rt', student: true);
      expect(s.takesPayments('kind@example.org'), isTrue);
      expect(s.accounts().single.student, isTrue);
      // Neu anmelden (student null) lässt den Stand.
      await s.link(4, 'kind@example.org', 'rt2');
      expect(s.accounts().single.student, isTrue);
      await s.link(1, 'kind@example.org', 'rt3', student: false);
      expect(s.accounts().single.student, isFalse);
      expect(s.takesPayments('kind@example.org'), isTrue);
      await s.link(1, 'eltern@example.org', 'rt');
      expect(s.takesPayments('eltern@example.org'), isTrue);
      expect(s.takesPayments('fremd@example.org'), isFalse);
    });
  });

  test('Sammelmeldung: keine Quelle „school“ mehr (alte Zeilen räumt '
      'pruneSummarySources ab)', () {
    expect(summaryTopicsFor(memSettings()), isNot(contains('school')));
  });

  group('runMailConnect', () {
    late MailStore store;

    Future<void> pump(
      WidgetTester t,
      Future<void> Function(BuildContext, WidgetRef) body,
    ) async {
      t.view.physicalSize = const Size(1080, 2424);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final s = memSettings();
      store = MailStore(s, secrets: MemorySecretStore());
      debugMailGraph = MailGraph(store);
      addTearDown(() => debugMailGraph = null);
      await t.pumpWidget(
        ProviderScope(
          overrides: [sharedOverAccountSettingsProvider.overrideWithValue(s)],
          child: MaterialApp(
            localizationsDelegates: ForkL10n.localizationsDelegates,
            supportedLocales: ForkL10n.supportedLocales,
            locale: const Locale('de'),
            home: Consumer(
              builder: (c, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => body(c, ref),
                  child: const Text('los'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('los'));
      await t.pumpAndSettle();
    }

    List<String> addresses(int id) => [for (final a in store.of(id)) a.address];

    testWidgets('Freigabe fehlt: Satz und Link für die Schule', (t) async {
      bool? changed;
      await pump(t, (c, ref) async {
        changed = await runMailConnect(
          c,
          ref,
          target: lena,
          attempt: () async => const MailAttemptRelease(),
        );
      });
      expect(find.text(de.mailNeedsRelease), findsOneWidget);
      expect(find.text(de.mailShareSchoolInfo), findsOneWidget);
      await t.tap(find.text(de.close));
      await t.pumpAndSettle();
      expect(changed, isFalse);
      expect(store.accounts(), isEmpty);
    });

    testWidgets('nicht nutzbar und Abbruch', (t) async {
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: lena,
          attempt: () async => const MailAttemptUnusable(),
        );
      });
      expect(find.text(de.mailResultUnusable), findsOneWidget);
      expect(find.text(de.mailShareSchoolInfo), findsNothing);
      await t.tap(find.text(de.close));
      await t.pumpAndSettle();
      bool? changed;
      await t.pumpWidget(const SizedBox());
      await pump(t, (c, ref) async {
        changed = await runMailConnect(
          c,
          ref,
          target: lena,
          attempt: () async => const MailAttemptCancelled(),
        );
      });
      expect(changed, isFalse);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('Elternadresse gilt für Geschwister derselben Schule, nicht '
        'für andere Schule, Schülerkonto oder schon verbundene', (t) async {
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: lena,
          family: const [lena, jonas, tim, mia],
          attempt: () async => MailAttemptOk(conn('eltern@example.org')),
        );
      });
      expect(find.text(de.mailResultOk), findsOneWidget);
      expect(find.text(de.mailSharedWith('Jonas')), findsOneWidget);
      expect(find.text(de.mailMoreQuestion), findsOneWidget);
      expect(addresses(1), ['eltern@example.org']);
      expect(addresses(2), ['eltern@example.org']);
      expect(addresses(3), isEmpty);
      expect(addresses(4), isEmpty);
      await t.tap(find.text(de.mailMoreNo));
      await t.pumpAndSettle();
      expect(find.text(de.mailMoreQuestion), findsNothing);
    });

    testWidgets('ohne Geschwister: keine Frage', (t) async {
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: tim,
          family: const [lena, tim],
          attempt: () async => MailAttemptOk(conn('tim@example.org')),
        );
      });
      expect(find.text(de.mailResultOk), findsOneWidget);
      expect(find.text(de.mailMoreQuestion), findsNothing);
      expect(find.text(de.done), findsOneWidget);
    });

    testWidgets('Schülerkonto: Schuladresse, nicht geteilt, mit Zahlungen', (
      t,
    ) async {
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: mia,
          family: const [lena, jonas, mia],
          attempt: () async => MailAttemptOk(conn('mia@example.org')),
        );
      });
      expect(find.text(de.mailStudentTitle), findsOneWidget);
      expect(find.text(de.mailMoreQuestion), findsNothing);
      expect(addresses(4), ['mia@example.org']);
      expect(addresses(1), isEmpty);
      expect(store.takesPayments('mia@example.org'), isTrue);
    });

    testWidgets('weitere Adresse: gewähltes Kind bekommt nur die neue', (
      t,
    ) async {
      final answers = [
        MailAttemptOk(conn('eltern.lena@example.org')),
        MailAttemptOk(conn('eltern.jonas@example.org')),
      ];
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: lena,
          family: const [lena, jonas],
          attempt: () async => answers.removeAt(0),
        );
      });
      await t.tap(find.text(de.mailMoreYes));
      await t.pumpAndSettle();
      expect(
        find.text(de.mailMoreWho('eltern.jonas@example.org')),
        findsOneWidget,
      );
      await t.tap(find.text('Jonas'));
      await t.pumpAndSettle();
      await t.tap(find.text(de.mailMoreApply));
      await t.pumpAndSettle();
      expect(addresses(1), ['eltern.lena@example.org']);
      expect(addresses(2), ['eltern.jonas@example.org']);
      expect(
        await store.readToken('eltern.jonas@example.org'),
        'rt-eltern.jonas@example.org',
      );
    });

    testWidgets('weitere Adresse: dieselbe noch einmal – Hinweis', (t) async {
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: lena,
          family: const [lena, jonas],
          attempt: () async => MailAttemptOk(conn('eltern@example.org')),
        );
      });
      await t.tap(find.text(de.mailMoreYes));
      await t.pumpAndSettle();
      expect(find.text(de.mailMoreSame), findsOneWidget);
      expect(addresses(2), ['eltern@example.org']);
    });

    Future<void> more(WidgetTester t, List<String> pick) async {
      final answers = [
        MailAttemptOk(conn('eltern@example.org')),
        MailAttemptOk(conn('neu@example.org')),
      ];
      await pump(t, (c, ref) async {
        await runMailConnect(
          c,
          ref,
          target: lena,
          family: const [lena, jonas],
          attempt: () async => answers.removeAt(0),
        );
      });
      await t.tap(find.text(de.mailMoreYes));
      await t.pumpAndSettle();
      for (final n in pick) {
        await t.tap(find.text(n));
        await t.pumpAndSettle();
      }
      await t.tap(find.text(de.mailMoreApply));
      // forgetMailbox räumt Dateien und Meldungen mit echtem Ein-/Ausgang
      // auf (clearMailFiles, dropSummaryItems) – außerhalb der Testuhr
      // abwarten.
      for (var i = 0; i < 5; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
    }

    testWidgets('weitere Adresse für das Zielkind: Geschwister behält die '
        'erste', (t) async {
      await more(t, ['Lena']);
      expect(addresses(1), ['neu@example.org']);
      expect(addresses(2), ['eltern@example.org']);
    });

    testWidgets('weitere Adresse für alle: erste samt Token weg', (t) async {
      await more(t, ['Lena', 'Jonas']);
      expect(addresses(1), ['neu@example.org']);
      expect(addresses(2), ['neu@example.org']);
      expect(store.accounts().map((a) => a.address), ['neu@example.org']);
      expect(await store.readToken('eltern@example.org'), isNull);
    });
  });
}
