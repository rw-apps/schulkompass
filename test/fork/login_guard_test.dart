import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/login_guard.dart';
import 'package:liblanis/liblanis.dart';

TypedSettings _mem() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

void main() {
  final now = DateTime(2026, 10, 19, 8);

  test('Abgelehntes Passwort: nur kurze gesalzene Kennung, alte Form wird '
      'umgeschrieben (Sicherheitsprüfung 09.12.26)', () {
    final m = <String, String?>{};
    final s = TypedSettings(
      read: (k) => m[k],
      write: (k, v) => m[k] = v,
      delete: m.remove,
    );
    noteLoginResult(s, 'geheim1', WrongCredentialsException(), now: now);
    final v = m.values.whereType<String>().single;
    expect(v, matches(RegExp(r'"v2:[0-9a-f]{16}:[0-9a-f]{4}"')));
    expect(passwordRejected(s, 'geheim1'), isTrue);
    expect(passwordRejected(s, 'geheim2'), isFalse);
    // Vor 9555: voller SHA-256 von 'geheim1'.
    m.clear();
    s.setString(
      'fork-auth/rejected-password',
      '1bfdbcd27fcaef3d5ac75f5473f6d764d4cfe83160dc067a92a19d55747e88b9',
    );
    expect(passwordRejected(s, 'geheim1'), isTrue);
    expect(
      s.getString('fork-auth/rejected-password'),
      matches(RegExp(r'^v2:[0-9a-f]{16}:[0-9a-f]{4}$')),
    );
    expect(passwordRejected(s, 'geheim1'), isTrue);
    // Alte Form, anderes Passwort: wird gelöscht.
    s.setString(
      'fork-auth/rejected-password',
      '1bfdbcd27fcaef3d5ac75f5473f6d764d4cfe83160dc067a92a19d55747e88b9',
    );
    expect(passwordRejected(s, 'geheim2'), isFalse);
    expect(s.getString('fork-auth/rejected-password'), isNull);
  });

  test(
    'Sperre des Portals: bis zum Ende kein Versuch, auch nicht auf Knopfdruck',
    () {
      final s = _mem();
      noteLoginResult(s, 'pw', LoginTimeoutException('16'), now: now);
      expect(
        () => checkLoginAllowed(
          s,
          'pw',
          userInitiated: true,
          now: now.add(const Duration(seconds: 10)),
        ),
        throwsA(
          isA<LoginTimeoutException>().having((e) => e.time, 'time', '12'),
        ),
      );
      // Nach Ende (+5 s Luft) wieder erlaubt.
      checkLoginAllowed(
        s,
        'pw',
        userInitiated: false,
        now: now.add(const Duration(seconds: 22)),
      );
    },
  );

  test(
    'abgelehntes Passwort: automatisch nicht mehr, auf Knopfdruck schon',
    () {
      final s = _mem();
      noteLoginResult(s, 'alt', WrongCredentialsException(), now: now);
      expect(
        () => checkLoginAllowed(s, 'alt', userInitiated: false, now: now),
        throwsA(isA<WrongCredentialsException>()),
      );
      checkLoginAllowed(s, 'alt', userInitiated: true, now: now);
      // Neues Passwort hebt die Sperre der App auf.
      checkLoginAllowed(s, 'neu', userInitiated: false, now: now);
    },
  );

  test('Erfolg löscht beides', () {
    final s = _mem();
    noteLoginResult(s, 'pw', WrongCredentialsException(), now: now);
    noteLoginResult(s, 'pw', LoginTimeoutException('60'), now: now);
    noteLoginResult(s, 'pw', null, now: now);
    expect(lockedUntil(s, now: now), isNull);
    expect(passwordRejected(s, 'pw'), isFalse);
  });

  test('das Passwort selbst wird nicht gespeichert', () {
    final m = <String, String?>{};
    final s = TypedSettings(
      read: (k) => m[k],
      write: (k, v) => m[k] = v,
      delete: m.remove,
    );
    noteLoginResult(s, 'geheim123', WrongCredentialsException(), now: now);
    expect(m.values.join(), isNot(contains('geheim123')));
  });

  test('guardedLogin fragt das Portal während der Sperre nicht', () async {
    final s = _mem();
    noteLoginResult(s, 'pw', LoginTimeoutException('300'), now: DateTime.now());
    var called = false;
    await expectLater(
      guardedLogin(s, 'pw', () async => called = true, userInitiated: true),
      throwsA(isA<LoginTimeoutException>()),
    );
    expect(called, isFalse);
  });

  test('guardedLogin merkt Ablehnung und hebt sie bei Erfolg auf', () async {
    final s = _mem();
    await expectLater(
      guardedLogin<void>(
        s,
        'pw',
        () async => throw WrongCredentialsException(),
      ),
      throwsA(isA<WrongCredentialsException>()),
    );
    expect(passwordRejected(s, 'pw'), isTrue);
    await guardedLogin(s, 'pw', () async => 1, userInitiated: true);
    expect(passwordRejected(s, 'pw'), isFalse);
  });

  test('restoreLastLogin: Anmeldung ändert das Startkonto nicht', () async {
    // Ursache (Prüfung 27.10.26): Session.authenticate setzt last_login je
    // Konto; nach jedem Hintergrundlauf startete die App mit dem zuletzt
    // geprüften Konto.
    final db = LanisDatabase.open();
    final a = await db.addAccount(
      schoolId: 1,
      schoolName: 'Schule A',
      username: 'anna',
      password: 'x',
    );
    final b = await db.addAccount(
      schoolId: 2,
      schoolName: 'Schule B',
      username: 'ben',
      password: 'x',
    );
    await db.updateLastLogin(a, at: DateTime(2026, 10, 27, 7));
    final beforeB = (await db.getAccount(b))?.lastLogin;
    await db.updateLastLogin(b, at: DateTime(2026, 10, 27, 9));
    await restoreLastLogin(db, b, beforeB);
    expect((await db.getPreferredStartupAccount())?.localId, a);

    final beforeA = (await db.getAccount(a))?.lastLogin;
    await db.updateLastLogin(a, at: DateTime(2026, 10, 27, 10));
    await restoreLastLogin(db, a, beforeA);
    expect((await db.getAccount(a))?.lastLogin, DateTime(2026, 10, 27, 7));
    db.dispose();
  });
}
