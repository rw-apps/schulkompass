import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (Entscheidung 11.12.26): Hintergrundlauf, Kontowechsel und
/// Familien-Neuaufbau melden nicht beim Schulportal ab – `logout=all`
/// beendete womöglich dasselbe Konto auf anderen Handys der Familie.
void main() {
  String src(String path) => File(path).readAsStringSync();

  test('Hintergrundlauf ruft kein deAuthenticate', () {
    expect(
      src('lib/background_service.dart'),
      isNot(contains('deAuthenticate(')),
    );
  });

  test('ActiveAccount.select meldet das vorige Konto nicht ab', () {
    final s = src('packages/liblanis/lib/src/providers/core_providers.dart');
    final start = s.indexOf('Future<void> select(int accountId)');
    final end = s.indexOf('Future<void> selectPreferred()');
    expect(start, greaterThan(0));
    expect(s.substring(start, end), isNot(contains('deAuthenticate(')));
  });

  test('Familie meldet nie ab', () {
    expect(
      src('lib/fork/ui/live/family.dart'),
      isNot(contains('deAuthenticate(')),
    );
  });

  test('Konto entfernen meldet nicht ab', () {
    final s = src('packages/liblanis/lib/src/providers/core_providers.dart');
    final start = s.indexOf('Future<void> remove(int id)');
    final end = s.indexOf('Future<void> setAccountType', start);
    expect(s.substring(start, end), contains('skipDeauthenticate: true'));
    expect(s.substring(start, end), isNot(contains('deAuthenticate(')));
  });
}
