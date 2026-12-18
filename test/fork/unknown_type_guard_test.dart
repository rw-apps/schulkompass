import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (5.4): Der Hintergrundlauf behandelt ein Konto ohne gespeicherte
/// Kontoart nicht als Schülerkonto. Ursache: Ein Lehrerkonto las sonst den
/// Vertretungsplan der ganzen Schule mit dem Schülerparser und meldete jede
/// Vertretung einzeln (die Flut, die 5.2 abstellt). Stattdessen meldet sich
/// der Lauf mit Benutzerseite an (Kontoart erkennen) und überspringt das
/// Konto, wenn die Art unbekannt bleibt.
void main() {
  final src = File('lib/background_service.dart').readAsStringSync();

  // Nur Codezeilen: Der Kommentar in background_service.dart nennt den
  // alten Ausdruck als Ursache.
  final code = src
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  test('kein Rückfall auf Schülerkonto', () {
    expect(code, isNot(contains('?? AccountType.student')));
  });

  test('fehlende Art: Anmeldung mit Daten, sonst Konto überspringen', () {
    final start = src.indexOf('var accountType = account.accountType;');
    expect(start, greaterThan(0));
    final end = src.indexOf('for (final applet in AppDefinitions', start);
    expect(end, greaterThan(start));
    final block = src.substring(start, end);
    expect(block, contains('login(withData: true)'));
    expect(block, contains('accountTypeOrNull'));
    expect(block, contains('continue;'));
  });

  test('normaler Lauf bleibt ohne Benutzerseite', () {
    expect(src, contains('authenticate(withoutData: !withData)'));
    expect(src, contains('if (!authenticated) await login();'));
  });
}
