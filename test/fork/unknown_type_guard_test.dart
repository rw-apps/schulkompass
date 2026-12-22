import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Wächter (5.4): Der Hintergrundlauf behandelt ein Konto ohne gespeicherte
/// Kontoart nicht als Schülerkonto. Ursache: Ein Lehrerkonto las sonst den
/// Vertretungsplan der ganzen Schule mit dem Schülerparser und meldete jede
/// Vertretung einzeln (die Flut, die 5.2 abstellt). Stattdessen meldet sich
/// der Lauf mit Benutzerseite an (Kontoart erkennen) und überspringt das
/// Konto, wenn die Art unbekannt bleibt.
///
/// Grenze (Nachprüfung 22.12.26): Der Wächter liest nur den Quelltext –
/// Reihenfolge der Zeilen, nicht den Ablauf. Anmeldefehler, Nachtlauf und
/// das Speichern der Art prüft er nicht; dafür bräuchte es einen Lauf von
/// callbackDispatcher mit nachgebautem Portal.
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
    final end = src.indexOf('if (!authenticated) await login();', start);
    expect(end, greaterThan(start));
    final block = src.substring(start, end);
    expect(block, contains('login(withData: true)'));
    expect(block, contains('accountTypeOrNull'));
    expect(block, contains('break;'));
  });

  test('Kontoart erst ermitteln, wenn in diesem Lauf eine Aufgabe ansteht '
      '(nicht nachts, nicht bei ausgeschalteten Meldungen)', () {
    final loop = src.indexOf('for (final applet in AppDefinitions');
    final night = src.indexOf('if (night &&', loop);
    final off = src.indexOf('if (!enabled) continue;', loop);
    final detect = src.indexOf('login(withData: true)', loop);
    expect(loop, greaterThan(0));
    expect(night, greaterThan(loop));
    expect(off, greaterThan(night));
    expect(detect, greaterThan(off));
    expect(src.indexOf('login(withData: true)'), detect, reason: 'nur dort');
  });

  test('normaler Lauf bleibt ohne Benutzerseite', () {
    expect(src, contains('authenticate(withoutData: !withData)'));
    expect(src, contains('if (!authenticated) await login();'));
  });
}
