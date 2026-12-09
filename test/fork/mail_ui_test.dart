import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:lanis/fork/mail/mail_graph.dart';
import 'package:lanis/fork/mail/mail_store.dart';
import 'package:lanis/fork/mail/payment_request.dart';
import 'package:lanis/fork/ui/live/family.dart';
import 'package:lanis/fork/ui/live/live_data.dart';
import 'package:lanis/fork/ui/segments.dart';
import 'package:lanis/fork/ui/messages/live_messages_page.dart';
import 'package:lanis/fork/ui/settings/mail_test_page.dart';
import 'package:liblanis/liblanis.dart';

import 'mail_data_test.dart'
    show FakeAdapter, memSettings, schoolHeaders, schoolSender, tokenPath;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'payment_test.dart' as pay show lined;

// Erfundene Konten, Adressen (example.org) und Inhalte.
final _checkers = <ConnectionChecker>[];

LiveSnapshot _snap(int id, String first, List<OverviewEntry> msgs) {
  final c = ConnectionChecker();
  _checkers.add(c);
  final session = LanisSession(
    account: ClearTextAccount(
      localId: id,
      schoolID: 1000 + id,
      username: 'u$id',
      password: '',
      schoolName: 'Schule $id',
      accountType: AccountType.parent,
    ),
    config: const LanisConfig(),
    connectionChecker: c,
  )..userData = {'vorname': first};
  return LiveSnapshot(
    session: session,
    supported: const {'nachrichten.php'},
    timetable: const Feed(),
    lessons: const Feed(),
    substitutions: const Feed(),
    calendar: const Feed(),
    conversations: Feed(content: msgs),
    userChoice: const {},
    ownNames: const {},
    setUserChoice: (_) {},
    setOwnNames: (_) {},
    nameTeacher: (_, _) {},
    refresh: () async {},
    refreshMessages: () async {},
    setMensaUrl: (_, _) {},
  );
}

OverviewEntry _m(String id, String title, String date) => OverviewEntry(
  id: id,
  title: title,
  shortName: 'AB',
  fullName: 'Alt, Anna',
  date: date,
  unread: false,
  hidden: false,
);

Map<String, dynamic> _mail(
  String id,
  String subject,
  String at, {
  bool read = false,
  bool att = false,
}) => {
  'id': id,
  'subject': subject,
  'from': {
    'emailAddress': {'name': 'Sekretariat', 'address': 's@example.org'},
  },
  'receivedDateTime': at,
  'isRead': read,
  'hasAttachments': att,
};

// Nachladen läuft über Rückrufe nach dem Bild (Fußzeile); mehrmals
// pumpen, bis alle Seiten da sind. Kein runAsync: Es hängt hier.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpAndSettle();
  }
}

void main() {
  late TypedSettings settings;
  late MailStore store;
  late FakeAdapter ad;
  var patched = 0;

  setUp(() async {
    patched = 0;
    settings = memSettings();
    store = MailStore(settings, secrets: MemorySecretStore());
    await store.link(1, 'eltern.a@example.org', 'rt');
    ad = FakeAdapter({
      tokenPath: (o) => {'access_token': 'at', 'expires_in': 3600},
      'GET /v1.0/me/mailFolders/inbox/messages': (o) =>
          o.uri.queryParameters.containsKey(r'$skiptoken')
          ? {
              'value': [
                _mail(
                  'm3',
                  'Alte Rundmail',
                  '2026-09-01T08:00:00Z',
                  read: true,
                ),
              ],
            }
          : {
              'value': [
                _mail(
                  'm1',
                  'Elternbrief Januar',
                  '2026-10-16T13:00:00Z',
                  att: true,
                ),
                _mail('m2', 'Skifahrt', '2026-10-10T09:00:00Z', read: true),
              ],
              '@odata.nextLink':
                  'https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages?\$skiptoken=X',
            },
      'GET /v1.0/me/mailFolders/inbox': (o) => {'id': 'INBOX'},
      'GET /v1.0/me/mailFolders': (o) => {
        'value': [
          {
            'id': 'INBOX',
            'displayName': 'Posteingang',
            'parentFolderId': 'R',
            'childFolderCount': 1,
            'unreadItemCount': 1,
          },
          {
            'id': 'SENT',
            'displayName': 'Gesendete Elemente',
            'parentFolderId': 'R',
          },
        ],
      },
      'GET /v1.0/me/mailFolders/INBOX/childFolders': (o) => {
        'value': [
          {
            'id': 'TRIP',
            'displayName': 'Klassenfahrt',
            'parentFolderId': 'INBOX',
            'unreadItemCount': 1,
          },
        ],
      },
      'GET /v1.0/me/mailFolders/TRIP/messages': (o) => {
        'value': [_mail('m9', 'Packliste', '2026-10-12T10:00:00Z')],
      },
      'GET /v1.0/me/messages/m1': (o) => {
        ..._mail('m1', 'Elternbrief Januar', '2026-10-16T13:00:00Z', att: true),
        'toRecipients': [
          {
            'emailAddress': {'name': 'Eltern 9c', 'address': 'x@example.org'},
          },
        ],
        'body': {
          'contentType': 'text',
          'content': 'Liebe Eltern, anbei die Termine.',
        },
      },
      'GET /v1.0/me/messages/m1/attachments': (o) => {
        'value': [
          {
            'id': 'a1',
            'name': 'Termine.pdf',
            'size': 240000,
            'contentType': 'application/pdf',
          },
        ],
      },
      'PATCH /v1.0/me/messages/m1': (o) {
        patched++;
        return {'id': 'm1'};
      },
      'POST /v1.0/me/messages/m1/reply': (o) => (202, <String, dynamic>{}),
      'POST /v1.0/me/sendMail': (o) => (202, <String, dynamic>{}),
    });
    debugMailGraph = MailGraph(store, dio: Dio()..httpClientAdapter = ad);
  });

  tearDown(() {
    debugMailGraph = null;
    for (final c in _checkers) {
      c.dispose();
    }
    _checkers.clear();
  });

  Future<void> pump(WidgetTester t, {bool wait = true}) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final a = _snap(1, 'Lena', [
      _m('p1', 'Vokabeltest verschoben', '14.10.2026 11:05'),
    ]);
    final b = _snap(2, 'Tim', [_m('p2', 'AG-Zeiten', '01.10.2026 09:00')]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedOverAccountSettingsProvider.overrideWithValue(settings),
        ],
        child: MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: Scaffold(
            body: LiveData(
              snapshot: a,
              child: FamilyData(
                members: [
                  FamilyMember(accountId: 1, snapshot: a, colorIndex: 0),
                  FamilyMember(accountId: 2, snapshot: b, colorIndex: 1),
                ],
                child: FamilySwitch(
                  all: (_, members) => LiveAllMessagesPage(members: members),
                  child: const Text('Seite eines Kindes'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (wait) await settle(t);
  }

  double y(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

  testWidgets('Portal und Elternadresse in einer Liste, nach Zeit', (t) async {
    await pump(t);
    expect(t.takeException(), isNull);
    expect(find.byTooltip('Schulportal + E-Mail'), findsOneWidget);
    // Platzhalter der Suche nennt die Quellen (Entwurf Post-Kopf B).
    expect(find.text('Schulportal + E-Mail durchsuchen'), findsOneWidget);
    expect(find.text('Schule 1 · Elternadresse'), findsNWidgets(3));
    expect(find.text('Schule 1 · Schulportal'), findsOneWidget);
    expect(find.text('Schule 2 · Schulportal'), findsOneWidget);
    // 16.10. Mail, 14.10. Portal, 10.10. Mail; das Portal vom 01.10. erst,
    // wenn die nächste Mailseite (bis 01.09.) geladen ist – sie folgt, weil
    // das Listenende im Bild ist.
    expect(y(t, 'Elternbrief Januar') < y(t, 'Vokabeltest verschoben'), isTrue);
    expect(y(t, 'Vokabeltest verschoben') < y(t, 'Skifahrt'), isTrue);
    expect(y(t, 'Skifahrt') < y(t, 'AG-Zeiten'), isTrue);
    expect(y(t, 'AG-Zeiten') < y(t, 'Alte Rundmail'), isTrue);
    expect(find.byIcon(Icons.attach_file), findsOneWidget);
    expect(find.text('1 ungelesen'), findsOneWidget);
  });

  testWidgets(
    'langsames Postfach: Portal sofort, Hinweis bis die Mails da sind',
    (t) async {
      final gate = Completer<void>();
      final inbox = ad.routes['GET /v1.0/me/mailFolders/inbox/messages']!;
      ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) async {
        await gate.future;
        return inbox(o);
      };
      await pump(t, wait: false);
      // Kein pumpAndSettle: Der Ladekreis dreht, bis das Postfach antwortet.
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Vokabeltest verschoben'), findsOneWidget);
      expect(find.text('AG-Zeiten'), findsOneWidget);
      expect(find.text('E-Mails werden noch geladen …'), findsOneWidget);
      expect(find.text('Elternbrief Januar'), findsNothing);
      // Kein „Alles gelesen“ und kein „Ältere … werden geladen“ beim Warten.
      expect(find.text('Wird geladen …'), findsOneWidget);
      expect(find.text('Alles gelesen'), findsNothing);
      expect(find.text('Ältere Nachrichten werden geladen …'), findsNothing);
      gate.complete();
      await settle(t);
      expect(find.text('E-Mails werden noch geladen …'), findsNothing);
      expect(find.text('Elternbrief Januar'), findsOneWidget);
      expect(
        y(t, 'Elternbrief Januar') < y(t, 'Vokabeltest verschoben'),
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Postfach antwortet nie: nach dem Zeitlimit nicht erreichbar', (
    t,
  ) async {
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) =>
        Completer<Object>().future;
    await pump(t, wait: false);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('E-Mails werden noch geladen …'), findsOneWidget);
    await t.pump(const Duration(seconds: 13));
    await t.pump();
    expect(find.text('E-Mails werden noch geladen …'), findsNothing);
    expect(
      find.text('eltern.a@example.org: gerade nicht erreichbar.'),
      findsOneWidget,
    );
    expect(find.text('Vokabeltest verschoben'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Aktualisieren: alte Liste bleibt, bis das Postfach antwortet', (
    t,
  ) async {
    await pump(t);
    final gate = Completer<void>();
    final inbox = ad.routes['GET /v1.0/me/mailFolders/inbox/messages']!;
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) async {
      await gate.future;
      return inbox(o);
    };
    await t.fling(find.text('Elternbrief Januar'), const Offset(0, 400), 1000);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.text('E-Mails werden noch geladen …'), findsOneWidget);
    expect(find.text('Elternbrief Januar'), findsOneWidget);
    gate.complete();
    await settle(t);
    expect(find.text('E-Mails werden noch geladen …'), findsNothing);
    expect(find.text('Elternbrief Januar'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Suche während des Aktualisierens: Suchliste bleibt', (t) async {
    await pump(t);
    final gate = Completer<void>();
    final inbox = ad.routes['GET /v1.0/me/mailFolders/inbox/messages']!;
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) async {
      if (!o.uri.queryParameters.containsKey(r'$search')) await gate.future;
      return inbox(o);
    };
    await t.fling(find.text('Elternbrief Januar'), const Offset(0, 400), 1000);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    // Zeile mit Suche bleibt gleich hoch, mit und ohne Schließen-Knopf
    // (Entwurf Post-Kopf B, Nachprüfung 08.12.26).
    final before = t.getSize(find.byType(TextField).first).height;
    await t.enterText(find.byType(TextField).first, 'Vokabel');
    await t.testTextInput.receiveAction(TextInputAction.search);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    gate.complete();
    await settle(t);
    expect(find.byTooltip('Suche beenden'), findsOneWidget);
    expect(t.getSize(find.byType(TextField).first).height, before);
    // Das Aktualisieren setzt seinen Feed nicht über die Suche.
    expect(find.text('Vokabeltest verschoben'), findsOneWidget);
    expect(find.text('AG-Zeiten'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Auswahl: Unterordner anhaken, Portal von Tim abwählen', (
    t,
  ) async {
    await pump(t);
    await t.tap(find.byTooltip('Schulportal + E-Mail'));
    await settle(t);
    expect(find.text('Was soll die Liste zeigen?'), findsOneWidget);
    expect(find.text('SCHULE 1'), findsOneWidget);
    expect(find.text('Posteingang'), findsOneWidget); // Untertitel der Adresse
    await t.tap(find.byIcon(Icons.expand_more));
    await settle(t);
    await t.tap(find.text('Klassenfahrt'));
    await t.pump();
    expect(find.text('2 von 3 Ordnern'), findsOneWidget);
    // Schulportal von Tim (zweite Portalzeile) abwählen
    await t.tap(find.text('Schulportal').last);
    await t.tap(find.text('Anzeigen'));
    await settle(t);
    expect(store.selection([1, 2]), {
      const PortalSource(1),
      const FolderSource('eltern.a@example.org', inboxAlias),
      const FolderSource('eltern.a@example.org', 'TRIP'),
    });
    expect(find.text('Packliste'), findsOneWidget);
    expect(
      find.text('Schule 1 · Elternadresse · Klassenfahrt'),
      findsOneWidget,
    );
    expect(find.text('AG-Zeiten'), findsNothing);
  });

  testWidgets('Mail öffnen: Text, Anhang, als gelesen markiert', (t) async {
    await pump(t);
    await t.tap(find.text('Elternbrief Januar'));
    await settle(t);
    expect(find.text('Schule 1 · Elternadresse'), findsOneWidget);
    expect(find.text('Von: Sekretariat'), findsOneWidget);
    expect(find.text('An: Eltern 9c'), findsOneWidget);
    expect(find.text('Termine.pdf'), findsOneWidget);
    expect(find.text('Liebe Eltern, anbei die Termine.'), findsOneWidget);
    expect(patched, 1);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Alles gelesen'), findsOneWidget);
    // Neuaufbau von oben (neuer Portalstand): Punkt bleibt weg, keine
    // neuen Mail-Abfragen (Prüfbefund 03.12.26).
    final before = ad.calls.length;
    mailRevision.value++;
    await settle(t);
    expect(find.text('Alles gelesen'), findsOneWidget);
    expect(ad.calls.length, before);
  });

  testWidgets('Gefälschter Absender: Warnung statt Karte, nichts gespeichert '
      '(Absenderprüfung 09.12.26)', (t) async {
    final preview = pay.lined.replaceAll(RegExp(r'\s+'), ' ');
    // Absenderadresse wie der Schulmanager, aber DMARC nicht bestanden.
    final summary = {
      ..._mail(
        'z1',
        'Musterschule: Zahlungsaufforderung',
        '2026-10-20T08:00:00Z',
      ),
      'from': schoolSender,
      'bodyPreview': preview.substring(0, 255),
    };
    const spoofed = [
      {
        'name': 'Authentication-Results',
        'value':
            'spf=fail smtp.mailfrom=schulmanager-mail1.de; dkim=none; '
            'dmarc=fail action=none header.from=schulmanager-mail1.de',
      },
      // Vom Absender mitgeschickt – zählt nicht, nur die oberste.
      {
        'name': 'Authentication-Results',
        'value': 'dmarc=pass header.from=schulmanager-mail1.de',
      },
    ];
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) => {
      'value': [summary],
    };
    ad.routes['GET /v1.0/me/messages/z1'] = (o) => {
      ...summary,
      'internetMessageHeaders': spoofed,
      'body': {'contentType': 'text', 'content': pay.lined},
    };
    ad.routes['PATCH /v1.0/me/messages/z1'] = (o) => {'id': 'z1'};
    await pump(t);
    await settle(t);
    // Nach der Prüfung: gewöhnliche Mailzeile.
    expect(find.text('Musterschule: Zahlungsaufforderung'), findsOneWidget);
    await t.tap(find.text('Musterschule: Zahlungsaufforderung'));
    await settle(t);
    expect(find.text('Absender nicht bestätigt'), findsOneWidget);
    expect(find.text('mail@schulmanager-mail1.de'), findsOneWidget);
    expect(find.byTooltip('IBAN kopieren'), findsNothing);
    expect(find.text('Als bezahlt markieren'), findsNothing);
    expect(PaymentRegister(settings).entries(), isEmpty);
  });

  testWidgets('Zahlungsaufforderung: Liste, Karte, kopieren, bezahlt', (
    t,
  ) async {
    final preview = pay.lined.replaceAll(RegExp(r'\s+'), ' ');
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) => {
      'value': [
        {
          ..._mail(
            'z1',
            'Musterschule: Zahlungsaufforderung',
            '2026-10-20T08:00:00Z',
          ),
          'from': schoolSender,
          'bodyPreview': preview.substring(0, 255),
        },
      ],
    };
    ad.routes['GET /v1.0/me/messages/z1'] = (o) => {
      ..._mail(
        'z1',
        'Musterschule: Zahlungsaufforderung',
        '2026-10-20T08:00:00Z',
      ),
      'body': {'contentType': 'text', 'content': pay.lined},
      'from': schoolSender,
      'internetMessageHeaders': schoolHeaders,
    };
    ad.routes['GET /v1.0/me/messages/z1/attachments'] = (o) => {
      'value': [
        {
          'id': 'g1',
          'name': 'GiroCode Musterschule.png',
          'contentType': 'image/png',
          'size': 3000,
          'isInline': true,
        },
      ],
    };
    ad.routes['PATCH /v1.0/me/messages/z1'] = (o) => {'id': 'z1'};
    final clip = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clip.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(t);
    final due = DateFormat('ccc d.M.', 'de').format(DateTime(2099, 1, 15));
    expect(find.text('Zahlung: Skifahrt Klasse 8 · 280,00 €'), findsOneWidget);
    // Absender bleibt (Schutz vor fremden Mails mit eigener IBAN).
    expect(
      find.text('Musterschule via Schulmanager Online · bis $due'),
      findsOneWidget,
    );

    // Kein Reiter „Nachrichten | Zahlungen“ mehr (Abnahme 09.12.26): die
    // Übersicht liegt unter „Mehr“ und hinter der Zeile auf „Heute“.
    expect(find.byType(PillSegments), findsNothing);

    await t.tap(find.text('Zahlung: Skifahrt Klasse 8 · 280,00 €'));
    await settle(t);
    expect(find.text('280,00 €'), findsOneWidget);
    expect(find.text('DE02 1203 0000 0000 2020 51'), findsOneWidget);
    await t.tap(find.byTooltip('IBAN kopieren'));
    await t.pump();
    expect(clip.last, 'DE02120300000000202051');
    expect(find.text('IBAN kopiert'), findsOneWidget);
    await t.tap(find.byTooltip('Verwendungszweck kopieren'));
    await t.pump();
    expect(clip.last, '1234 5678 9012 Muster, Lena 8B');

    await t.ensureVisible(find.text('GiroCode verwenden'));
    await t.tap(find.text('GiroCode verwenden'));
    await settle(t);
    expect(find.text('Mit anderem Gerät scannen'), findsOneWidget);
    expect(find.text('An Banking-App geben oder speichern'), findsOneWidget);
    await t.tapAt(const Offset(20, 20));
    await settle(t);

    // Rückfrage ohne Eingangsbestätigung (Abnahme 09.12.26): Abbrechen
    // lässt alles, wie es war.
    await t.ensureVisible(find.text('Als bezahlt markieren'));
    await t.tap(find.text('Als bezahlt markieren'));
    await settle(t);
    expect(find.text('Als bezahlt markieren?'), findsOneWidget);
    expect(
      find.textContaining('noch keine Eingangsbestätigung'),
      findsOneWidget,
    );
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(find.textContaining('Als bezahlt markiert am'), findsNothing);
    await t.tap(find.text('Als bezahlt markieren'));
    await settle(t);
    await t.tap(find.text('Trotzdem markieren'));
    await settle(t);
    expect(find.textContaining('Als bezahlt markiert am'), findsOneWidget);
    // Zurücknehmen fragt nicht nach.
    await t.tap(find.text('Doch nicht bezahlt'));
    await settle(t);
    expect(find.text('Als bezahlt markieren?'), findsNothing);
    expect(find.text('Als bezahlt markieren'), findsOneWidget);
    await t.tap(find.text('Als bezahlt markieren'));
    await settle(t);
    await t.tap(find.text('Trotzdem markieren'));
    await settle(t);
    expect(find.text('Doch nicht bezahlt'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(
      find.text('Musterschule via Schulmanager Online · Als bezahlt markiert'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('Suche: Mails per Graph, Portal lokal', (t) async {
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) {
      expect(o.uri.queryParameters[r'$search'], '"Ski"');
      expect(o.uri.queryParameters.containsKey(r'$orderby'), isFalse);
      return {
        'value': [_mail('m2', 'Skifahrt', '2026-10-10T09:00:00Z', read: true)],
      };
    };
    await pump(t);
    await t.enterText(find.byType(TextField), 'Ski');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
    expect(find.text('Skifahrt'), findsOneWidget);
    expect(find.text('Vokabeltest verschoben'), findsNothing);
  });

  testWidgets('abgelaufene Anmeldung: Hinweis statt Mails', (t) async {
    store.markNeedsLogin('eltern.a@example.org', true);
    await pump(t);
    expect(find.textContaining('Anmeldung abgelaufen'), findsOneWidget);
    expect(find.text('Elternbrief Januar'), findsNothing);
    expect(find.text('Vokabeltest verschoben'), findsOneWidget);
  });

  testWidgets('lädt ältere Seiten erst beim Scrollen', (t) async {
    var pages = 0;
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) {
      final n = int.tryParse(o.uri.queryParameters[r'$skiptoken'] ?? '0')!;
      pages++;
      return {
        'value': [
          for (var i = 0; i < 25; i++)
            _mail(
              'p$n-$i',
              'Mail $n-$i',
              DateTime.utc(
                2026,
                10,
                16,
              ).subtract(Duration(hours: n * 25 + i)).toIso8601String(),
              read: true,
            ),
        ],
        if (n < 39)
          '@odata.nextLink':
              'https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages?\$skiptoken=${n + 1}',
      };
    };
    await pump(t);
    expect(pages, lessThanOrEqualTo(2));
    for (var i = 0; i < 3; i++) {
      await t.drag(
        find.textContaining(RegExp(r'^Mail \d')).first,
        const Offset(0, -3000),
      );
      await settle(t);
    }
    await settle(t);
    expect(pages, greaterThan(2));
    expect(pages, lessThan(40));
  });

  testWidgets('gemeinsame Adresse steht im Blatt einmal', (t) async {
    await store.link(2, 'eltern.a@example.org', 'rt');
    await pump(t);
    expect(find.text('Schule 1 + Schule 2 · Elternadresse'), findsWidgets);
    await t.tap(find.byTooltip('Schulportal + E-Mail'));
    await settle(t);
    expect(find.text('Elternadresse'), findsOneWidget);
    expect(find.textContaining('Schule 1 + Schule 2'), findsWidgets);
  });

  testWidgets('Verbinden, Trennen, neu anmelden bei offener Liste', (t) async {
    await pump(t);
    await store.link(2, 'eltern.b@example.org', 'rt');
    await settle(t);
    expect(find.byTooltip('Schulportal + 2 E-Mail-Adressen'), findsOneWidget);
    await store.unlink(2, 'eltern.b@example.org');
    await settle(t);
    expect(find.byTooltip('Schulportal + E-Mail'), findsOneWidget);
    store.markNeedsLogin('eltern.a@example.org', true);
    await settle(t);
    expect(find.text('Elternbrief Januar'), findsNothing);
    expect(find.textContaining('Anmeldung abgelaufen'), findsOneWidget);
    await store.link(1, 'eltern.a@example.org', 'rt2');
    await settle(t);
    expect(find.text('Elternbrief Januar'), findsOneWidget);
    expect(find.textContaining('Anmeldung abgelaufen'), findsNothing);
  });

  Map<String, dynamic> body(String pathEnd) =>
      ad.calls.lastWhere((c) => c.uri.path.endsWith(pathEnd)).data
          as Map<String, dynamic>;

  testWidgets('Erinnerung: Liste und Karte nennen die frühere Markierung', (
    t,
  ) async {
    final preview = pay.lined.replaceAll(RegExp(r'\s+'), ' ');
    // Frühere Mail derselben Zahlung, schon als bezahlt markiert.
    PaymentRegister(settings).put(
      'eltern.a@example.org',
      'z0',
      linked: true,
      trusted: true,
      items: const [PaymentItem('Skifahrt Klasse 8', 28000)],
      cents: 28000,
      due: DateTime(2099, 1, 15),
      received: DateTime(2026, 10, 1),
    );
    PaymentMarks(
      settings,
    ).mark('eltern.a@example.org', 'z0', DateTime(2026, 10, 5));
    final summary = {
      ..._mail(
        'z1',
        'Erinnerung: Zahlungsaufforderung',
        '2026-10-20T08:00:00Z',
      ),
      'from': schoolSender,
      'bodyPreview': preview.substring(0, 255),
    };
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) => {
      'value': [summary],
    };
    ad.routes['GET /v1.0/me/messages/z1'] = (o) => {
      ...summary,
      'body': {'contentType': 'text', 'content': pay.lined},
      'from': schoolSender,
      'internetMessageHeaders': schoolHeaders,
    };
    ad.routes['PATCH /v1.0/me/messages/z1'] = (o) => {'id': 'z1'};
    await pump(t);
    expect(
      find.text(
        'Musterschule via Schulmanager Online · Gleiche Zahlung markiert',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Zahlung: Skifahrt Klasse 8 · 280,00 €'));
    await settle(t);
    expect(
      find.text(
        'Gleiche Zahlung am 05.10.2026 als bezahlt markiert – vor erneutem '
        'Überweisen Kontoauszug prüfen.',
      ),
      findsOneWidget,
    );
    // Kopieren und Markieren bleiben (kann eine neue Forderung sein).
    expect(find.byTooltip('IBAN kopieren'), findsOneWidget);
    expect(find.text('Als bezahlt markieren'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'gewählter Papierkorb: Zahlungsmail als gewöhnliche Mail, zählt nicht',
    (t) async {
      final preview = pay.lined.replaceAll(RegExp(r'\s+'), ' ');
      // Der Unterordner aus dem Aufbau gilt hier als Papierkorb.
      ad.routes['GET /v1.0/me/mailFolders/deleteditems'] = (o) => {
        'id': 'TRIP',
      };
      ad.routes['GET /v1.0/me/mailFolders/sentitems'] = (o) => {'id': 'SENT'};
      ad.routes['GET /v1.0/me/mailFolders/drafts'] = (o) => {'id': 'DRAFT'};
      ad.routes['GET /v1.0/me/mailFolders/TRIP/messages'] = (o) => {
        'value': [
          {
            ..._mail('z5', 'Zahlungsaufforderung', '2026-10-12T10:00:00Z'),
            'from': schoolSender,
            'bodyPreview': preview.substring(0, 255),
          },
        ],
      };
      store.setSelection(
        [1, 2],
        {
          const PortalSource(1),
          const PortalSource(2),
          const FolderSource('eltern.a@example.org', inboxAlias),
          const FolderSource('eltern.a@example.org', 'TRIP'),
        },
      );
      await pump(t);
      // Seit 9556 als gewöhnliche Mail: Im Papierkorb wird sie nicht
      // eingetragen und damit nicht geprüft – ungeprüft keine Zahlungszeile.
      expect(find.text('Zahlungsaufforderung'), findsOneWidget);
      expect(find.text('Zahlung: Skifahrt Klasse 8 · 280,00 €'), findsNothing);
      expect(PaymentRegister(settings).entries(), isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Zahlung im Papierkorb: beim Öffnen aus der Übersicht', (
    t,
  ) async {
    final preview = pay.lined.replaceAll(RegExp(r'\s+'), ' ');
    final summary = {
      ..._mail(
        'z1',
        'Musterschule: Zahlungsaufforderung',
        '2026-10-20T08:00:00Z',
      ),
      'from': schoolSender,
      'bodyPreview': preview.substring(0, 255),
    };
    ad.routes['GET /v1.0/me/mailFolders/inbox/messages'] = (o) => {
      'value': [summary],
    };
    // Inzwischen in Outlook gelöscht: Ordner ist der Papierkorb.
    ad.routes['GET /v1.0/me/messages/z1'] = (o) => {
      ...summary,
      'parentFolderId': 'DEL',
      'body': {'contentType': 'text', 'content': pay.lined},
      'from': schoolSender,
      'internetMessageHeaders': schoolHeaders,
    };
    ad.routes['GET /v1.0/me/mailFolders/deleteditems'] = (o) => {'id': 'DEL'};
    ad.routes['GET /v1.0/me/mailFolders/sentitems'] = (o) => {'id': 'SENT'};
    ad.routes['GET /v1.0/me/mailFolders/drafts'] = (o) => {'id': 'DRAFT'};
    ad.routes['PATCH /v1.0/me/messages/z1'] = (o) => {'id': 'z1'};
    await pump(t);
    final reg = PaymentRegister(settings);
    expect(reg.entries().map((e) => e.id), ['z1']); // aus dem Posteingang
    await t.tap(find.text('Zahlung: Skifahrt Klasse 8 · 280,00 €'));
    await settle(t);
    expect(reg.entries(), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Testseite: Hinweis vor dem Verbinden, Abbrechen verbindet nicht',
    (t) async {
      final a = _snap(1, 'Lena', const []);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedOverAccountSettingsProvider.overrideWithValue(settings),
          ],
          child: MaterialApp(
            localizationsDelegates: ForkL10n.localizationsDelegates,
            supportedLocales: ForkL10n.supportedLocales,
            locale: const Locale('de'),
            home: FamilyData(
              members: [FamilyMember(accountId: 1, snapshot: a, colorIndex: 0)],
              child: const MailTestPage(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final before = store.accounts().length;
      await t.tap(find.text('Elternadresse verbinden'));
      await t.pumpAndSettle();
      expect(find.text('Entwicklerfunktion'), findsOneWidget);
      expect(find.textContaining('kein Passwort'), findsOneWidget);
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(find.text('Entwicklerfunktion'), findsNothing);
      expect(store.accounts().length, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Senden unklar (504): Hinweis auf Gesendete Elemente', (t) async {
    ad.routes['POST /v1.0/me/messages/m1/reply'] = (o) => (504, {});
    await pump(t);
    await t.tap(find.text('Elternbrief Januar'));
    await settle(t);
    await t.tap(find.text('Antworten'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'Danke!');
    await t.pump();
    await t.tap(find.text('Senden'));
    await settle(t);
    expect(find.textContaining('„Gesendete Elemente“'), findsOneWidget);
    expect(find.text('Gesendet.'), findsNothing);
    expect(find.text('AW: Elternbrief Januar'), findsOneWidget); // Text bleibt
  });

  testWidgets('Antworten: an den Absender, Text, gesendet', (t) async {
    await pump(t);
    await t.tap(find.text('Elternbrief Januar'));
    await settle(t);
    await t.tap(find.text('Antworten'));
    await settle(t);
    expect(find.text('AW: Elternbrief Januar'), findsOneWidget);
    expect(find.text('Sekretariat'), findsOneWidget);
    expect(find.text('an Sekretariat'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'Danke!');
    await t.pump();
    await t.tap(find.text('Senden'));
    await settle(t);
    final b = body('/reply');
    expect(b['comment'], 'Danke!');
    expect(((b['message'] as Map)['toRecipients'] as List).single, {
      'emailAddress': {'name': 'Sekretariat', 'address': 's@example.org'},
    });
    expect(find.text('Gesendet.'), findsOneWidget);
  });

  testWidgets('Allen antworten: vermuteter Verteiler nicht gewählt', (t) async {
    await pump(t);
    await t.tap(find.text('Elternbrief Januar'));
    await settle(t);
    await t.tap(find.text('Allen antworten'));
    await settle(t);
    expect(find.text('1 von 2 gewählt'), findsOneWidget);
    await t.tap(find.text('Sekretariat'));
    await settle(t);
    expect(find.textContaining('vermutlich Verteiler'), findsOneWidget);
    expect(find.text('Alle auswählen'), findsOneWidget);
    await t.tap(find.text('Fertig'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'x');
    await t.pump();
    await t.tap(find.text('Senden'));
    await settle(t);
    final to = (body('/reply')['message'] as Map)['toRecipients'] as List;
    expect(to.map((r) => (r as Map)['emailAddress']['address']), [
      's@example.org',
    ]);
  });

  testWidgets('Neue E-Mail: Weg wählen, Empfänger hinzufügen, senden', (
    t,
  ) async {
    await pump(t);
    await t.tap(find.byTooltip('Neue Nachricht'));
    await settle(t);
    expect(find.text('Neue Nachricht – wie?'), findsOneWidget);
    await t.tap(find.text('Als E-Mail'));
    await settle(t);
    expect(find.text('Neue E-Mail'), findsOneWidget);
    await t.tap(find.text('Empfänger hinzufügen'));
    await settle(t);
    final sheetField = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        )
        .first;
    await t.enterText(sheetField, 'kein-at');
    await t.tap(find.text('Hinzufügen'));
    await t.pump();
    expect(find.text('Keine gültige E-Mail-Adresse.'), findsOneWidget);
    // „Fertig“ übernimmt die eingetippte Adresse ohne „Hinzufügen“.
    await t.enterText(sheetField, 'lehrer@example.org');
    await t.tap(find.text('Fertig'));
    await settle(t);
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Krankmeldung');
    await t.enterText(fields.at(1), 'Lena ist krank.');
    await t.pump();
    await t.tap(find.text('Senden'));
    await settle(t);
    final m = body('/sendMail')['message'] as Map;
    expect(m['subject'], 'Krankmeldung');
    expect((m['body'] as Map)['content'], 'Lena ist krank.');
    expect(
      (m['toRecipients'] as List).single['emailAddress']['address'],
      'lehrer@example.org',
    );
  });

  testWidgets('ab 10 Empfängern fragt Senden nach', (t) async {
    ad.routes['GET /v1.0/me/messages/m1'] = (o) => {
      ..._mail('m1', 'Elternbrief Januar', '2026-10-16T13:00:00Z'),
      'toRecipients': [
        {
          'emailAddress': {'name': 'Ich', 'address': 'eltern.a@example.org'},
        },
        for (var i = 0; i < 11; i++)
          {
            'emailAddress': {
              'name': 'Familie $i',
              'address': 'f$i@example.org',
            },
          },
      ],
      'body': {'content': 'x'},
    };
    await pump(t);
    await t.tap(find.text('Elternbrief Januar'));
    await settle(t);
    await t.tap(find.text('Allen antworten'));
    await settle(t);
    expect(find.text('an 12 Empfänger'), findsOneWidget);
    // ohne Text ist Senden gesperrt
    await t.tap(find.text('Senden'));
    await settle(t);
    expect(find.text('An 12 Empfänger senden?'), findsNothing);
    await t.enterText(find.byType(TextField).last, 'Gern dabei.');
    await t.pump();
    await t.tap(find.text('Senden'));
    await settle(t);
    expect(find.text('An 12 Empfänger senden?'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(ad.calls.where((c) => c.uri.path.endsWith('/reply')), isEmpty);
  });
}
