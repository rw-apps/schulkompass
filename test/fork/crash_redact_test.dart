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
}
