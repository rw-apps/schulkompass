import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/crash_redact.dart';

// Erfundene Werte.
void main() {
  test('Abfragewerte, Zugangsdaten, Mail, Cookies, Schlüssel weg', () {
    final r = redactCrashReport(
      'Could not open URL: https://portal.example/x.php?a=view&id=4711&k=abc\n'
      'https://max:geheim@host.example/\n'
      'Absender max.muster@schule.example\n'
      'cookie: sid=0123456789abcdef; i=1234\n'
      'Authorization: Bearer eyJhbGciOi.payload.sig\n'
      'refresh_token=AbCdEf123\n'
      'key a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6\n'
      'StateError: Bad state at main.dart:12',
    );
    expect(r, contains('x.php?a=…&id=…&k=…'));
    expect(r, isNot(contains('geheim')));
    expect(r, isNot(contains('max.muster')));
    expect(r, isNot(contains('0123456789abcdef')));
    expect(r, contains('i=1234'), reason: 'Schulnummer bleibt');
    expect(r, isNot(contains('eyJhbGciOi')));
    expect(r, isNot(contains('AbCdEf123')));
    expect(r, isNot(contains('a1b2c3d4e5f6a1b2')));
    expect(r, contains('StateError: Bad state at main.dart:12'));
  });

  test('Fehlercodes und Stapel bleiben, JSON und Zitate werden geschwärzt '
      '(Nachprüfung 09.12.26)', () {
    final r = redactCrashReport(
      'DioException status code: 500, Error code: -6\n'
      '#3 _ScrollNotificationObserverState.build (package:flutter_local_'
      'notifications_platform_interface/src/x.dart:12)\n'
      '{"access_token":"abc123","password":"geheim"}\n'
      "password: 'geheim wort'\n"
      'PHPSESSID=q1w2e3; session=zz9\n'
      'GET /x/max.muster%40schule.example/y\n'
      'https://portal.example/a.php?i=1234&s=xy',
    );
    expect(r, contains('status code: 500'));
    expect(r, contains('Error code: -6'));
    expect(r, contains('_ScrollNotificationObserverState.build'));
    expect(r, contains('flutter_local_notifications_platform_interface'));
    expect(r, isNot(contains('abc123')));
    expect(r, isNot(contains('geheim')));
    expect(r, isNot(contains('q1w2e3')));
    expect(r, isNot(contains('zz9')));
    expect(r, isNot(contains('max.muster')));
    expect(r, contains('a.php?i=1234&s=…'));
  });
}
