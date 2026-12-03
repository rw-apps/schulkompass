// Eltern-E-Mail über Microsoft 365 (Wunsch 03.12.26) – Auswertung der
// Graph-Antworten und Testseite, ohne Netz; alle Daten erfunden.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/mail/ms_mail.dart';
import 'package:lanis/fork/ui/settings/mail_test_page.dart';

void main() {
  test('Konto und Mails aus den Graph-Antworten', () {
    final r = parseProbe(
      {'mail': null, 'userPrincipalName': 'eltern.test@example.org'},
      {
        'value': [
          {
            'subject': 'Elternbrief Dezember',
            'receivedDateTime': '2026-12-01T07:30:00Z',
            'isRead': false,
          },
          {'subject': null, 'isRead': true},
          'kaputt',
        ],
      },
    );
    expect(r.account, 'eltern.test@example.org');
    expect(r.messages, hasLength(2));
    expect(r.messages.first.subject, 'Elternbrief Dezember');
    expect(r.messages.first.read, isFalse);
    expect(r.messages.first.received, isNotNull);
    expect(r.messages.last.subject, '');
    expect(r.messages.last.received, isNull);
  });

  test('Fehlertext nennt den Microsoft-Code', () {
    final e = DioException(
      requestOptions: RequestOptions(path: '/me'),
      response: Response(
        requestOptions: RequestOptions(path: '/me'),
        statusCode: 403,
        data: {
          'error': {
            'code': 'ErrorAccessDenied',
            'message': 'Access is denied.',
          },
        },
      ),
    );
    expect(describeMsError(e), '403 · ErrorAccessDenied: Access is denied.');
  });

  test('Registrierung: Umleitung passt zum Android-Schema', () {
    final gradle = File('android/app/build.gradle').readAsStringSync();
    final scheme = RegExp(
      r"appAuthRedirectScheme:\s*'([^']+)'",
    ).firstMatch(gradle)?.group(1);
    expect(scheme, isNotNull);
    expect(MsMail.redirectUri, startsWith('$scheme://'));
    expect(MsMail.readScopes, isNot(contains('Mail.Send')));
    expect(MsMail.scopes, containsAll(['Mail.ReadWrite', 'offline_access']));
  });

  testWidgets('Testseite zeigt Konto und Betreffs', (t) async {
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: MailTestPage(
            initialResult: MsMailProbe(
              account: 'eltern.test@example.org',
              messages: [
                (
                  subject: 'Elternbrief Dezember',
                  received: DateTime(2026, 12, 1, 8, 30),
                  read: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text('Zugriff klappt: eltern.test@example.org'),
      findsOneWidget,
    );
    expect(find.text('Elternbrief Dezember'), findsOneWidget);
    expect(find.text('Bei Microsoft anmelden'), findsOneWidget);
  });
}
