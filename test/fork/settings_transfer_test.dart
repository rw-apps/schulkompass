import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/ui/settings/transfer_page.dart';
import 'package:lanis/fork/absences.dart';
import 'package:lanis/fork/homework_ledger.dart';
import 'package:lanis/fork/settings_transfer.dart';
import 'package:lanis/fork/ui/live/live_data.dart'
    show
        lessonTimesCatalogSetting,
        mensaUrlSetting,
        showPhotoFor,
        showPhotoKey,
        showPhotoSetting,
        showPhotosSetting,
        storeShowPhoto;
import 'package:liblanis/liblanis.dart';

import '../helpers/test_app.dart';

// Erfundene Konten und Werte.
String enc(String s) => LanisDatabase.encodeValue(s);
String? dec(String raw) => LanisDatabase.decodeValue(raw)?.toString();

void main() {
  final now = DateTime(2026, 10, 18, 12);

  test('Datei: nur bekannte Schlüssel, Konto über Schule und Name', () {
    expect(transferAccountKey(1234, ' Max.Muster '), '1234:max.muster');
    final text = buildTransfer({
      '1234:max.muster': {
        'stundenplan.php/fork-lesson-times': enc('{"start":"08:00"}'),
        'fork/fork-mensa-urls': null,
        'geheim/passwort': enc('x'),
      },
    }, now: now);
    expect(text, isNot(contains('passwort')));
    final back = parseTransfer(text)!;
    expect(back.keys, ['1234:max.muster']);
    expect(back['1234:max.muster']!.keys, [
      'stundenplan.php/fork-lesson-times',
    ]);
    expect(parseTransfer('{"format":"anderes"}'), isNull);
    expect(parseTransfer('kein json'), isNull);
    // Eine manipulierte Datei schreibt keine fremden Schlüssel.
    expect(
      parseTransfer(
        '{"format":"schulportal-eingaben","accounts":{"1:a":{"x/y":"1"}}}',
      )!['1:a'],
      isEmpty,
    );
  });

  test('Übernehmen: Haken zusammenführen, Rest ersetzen', () {
    HomeworkItem h(String e) =>
        HomeworkItem(course: 'm', entry: e, subject: 'M', text: e);
    final here = HomeworkLedger.empty
        .put(h('1').record(done: now, now: now), now)
        .put(h('2').record(done: now, now: now), now);
    final later = now.add(const Duration(hours: 1));
    final there = HomeworkLedger.empty
        .put(h('2').record(now: later), later) // dort wieder geöffnet, neuer
        .put(h('3').record(done: later, now: later), later);
    final merged = HomeworkLedger.decode(
      dec(
        mergeValue(
          homeworkLedgerSetting,
          enc(there.encode()),
          enc(here.encode()),
          decode: dec,
          encode: enc,
        ),
      ),
    );
    expect(merged['m|1']?.isDone, isTrue);
    expect(merged['m|2']?.isDone, isFalse);
    expect(merged['m|3']?.isDone, isTrue);

    final sent = decodeSent(
      dec(
        mergeValue(
          absenceSentSetting,
          enc(encodeSent({'a': later})),
          enc(encodeSent({'a': now, 'b': now})),
          decode: dec,
          encode: enc,
        ),
      ),
    );
    expect(sent, {'a': later, 'b': now});

    expect(
      mergeValue(
        'stundenplan.php/fork-lesson-times',
        enc('neu'),
        enc('alt'),
        decode: dec,
        encode: enc,
      ),
      enc('neu'),
    );
    expect(
      mergeValue(
        homeworkLedgerSetting,
        enc('x'),
        null,
        decode: dec,
        encode: enc,
      ),
      enc('x'),
    );
  });

  testWidgets('Seite: Senden und Übernehmen ohne Überlauf', (t) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    addTearDown(LanisClient.reset);
    await pumpTestApp(
      t,
      child: const TransferPage(),
      locale: const Locale('de'),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Als Datei senden'), findsOneWidget);
    expect(find.text('Datei übernehmen'), findsOneWidget);
  });

  test('Zeiten ohne Prüf-Merker setzen den Merker zurück', () async {
    final db = LanisDatabase.open();
    addTearDown(db.dispose);
    final id = await db.addAccount(
      schoolId: 1234,
      schoolName: 'Muster-Gymnasium',
      username: 'max.muster',
      password: 'x',
    );
    final a = AccountSummary(
      localId: id,
      schoolID: 1234,
      username: 'max.muster',
      schoolName: '',
      creationDate: DateTime(2026),
    );
    db.setAccountSetting(id, lessonTimesCatalogSetting, enc('1'));
    // Datei von vor 9508: Zeiten, kein Merker → wieder ungeprüft.
    applyTransferValues(
      db,
      {
        '1234:max.muster': {
          'stundenplan.php/fork-lesson-times': enc('{"start":"07:45"}'),
        },
      },
      [a],
    );
    expect(db.getAccountSetting(id, lessonTimesCatalogSetting), isNull);
    // Mit Merker: übernommen, Zeiten gelten als geprüft.
    applyTransferValues(
      db,
      {
        '1234:max.muster': {
          'stundenplan.php/fork-lesson-times': enc('{"start":"07:45"}'),
          lessonTimesCatalogSetting: enc('1'),
        },
      },
      [a],
    );
    expect(dec(db.getAccountSetting(id, lessonTimesCatalogSetting)!), '1');
    // Merker ohne Zeiten wird nicht übernommen.
    db.deleteAccountSetting(id, lessonTimesCatalogSetting);
    applyTransferValues(
      db,
      {
        '1234:max.muster': {lessonTimesCatalogSetting: enc('1')},
      },
      [a],
    );
    expect(db.getAccountSetting(id, lessonTimesCatalogSetting), isNull);
  });

  test(
    'Foto-Wahl je Kind geht mit aufs neue Gerät (Prüfung 09.12.26)',
    () async {
      final db = LanisDatabase.open();
      addTearDown(db.dispose);
      final shared = TypedSettings.shared(db);
      Future<AccountSummary> add(String user) async {
        final id = await db.addAccount(
          schoolId: 1234,
          schoolName: 'Muster-Gymnasium',
          username: user,
          password: 'x',
        );
        return AccountSummary(
          localId: id,
          schoolID: 1234,
          username: user,
          schoolName: '',
          creationDate: DateTime(2026),
        );
      }

      final a = await add('max.muster');
      final acc = TypedSettings.account(db, a.localId);
      // Frühere Ablage (9556–9558) gilt weiter …
      shared.setBool(showPhotoKey(a.localId), false);
      expect(showPhotoFor(shared, acc, a.localId), isFalse);
      // … neue Wahl landet am Konto, die frühere verschwindet.
      storeShowPhoto(shared, acc, a.localId, false);
      expect(shared.getBool(showPhotoKey(a.localId)), isNull);
      expect(showPhotoFor(shared, acc, a.localId), isFalse);
      // Übertragen: Datei trägt die Wahl, das neue Gerät übernimmt sie.
      final file = buildTransfer(collectTransferValues(db, [a]), now: now);
      final db2 = LanisDatabase.open();
      addTearDown(db2.dispose);
      final id2 = await db2.addAccount(
        schoolId: 1234,
        schoolName: 'Muster-Gymnasium',
        username: 'max.muster',
        password: 'x',
      );
      applyTransferValues(db2, parseTransfer(file)!, [
        AccountSummary(
          localId: id2,
          schoolID: 1234,
          username: 'max.muster',
          schoolName: '',
          creationDate: DateTime(2026),
        ),
      ]);
      expect(
        showPhotoFor(
          TypedSettings.shared(db2),
          TypedSettings.account(db2, id2),
          id2,
        ),
        isFalse,
      );
      expect(
        TypedSettings.account(db2, id2).getBool(showPhotoSetting),
        isFalse,
      );
      // Alte Wahl nur geräteweit: geht trotzdem mit (Nachprüfung 09.12.26).
      final c = await add('lea.muster');
      shared.setBool(showPhotoKey(c.localId), false);
      final rawC = collectTransferValues(db, [
        c,
      ]).values.single[showPhotoSetting];
      expect(LanisDatabase.decodeValue(rawC), false);
      // Ohne eigene Wahl: frühere Einstellung für alle, sonst an.
      final b = await add('erika.muster');
      final accB = TypedSettings.account(db, b.localId);
      expect(showPhotoFor(shared, accB, b.localId), isTrue);
      shared.setBool(showPhotosSetting, false);
      expect(showPhotoFor(shared, accB, b.localId), isFalse);
    },
  );

  test('Andere Essensseite aus der Datei: erkannt und beim Behalten '
      'übersprungen (Sicherheitsprüfung 09.12.26)', () async {
    final db = LanisDatabase.open();
    addTearDown(db.dispose);
    final id = await db.addAccount(
      schoolId: 1234,
      schoolName: 'Muster-Gymnasium',
      username: 'max.muster',
      password: 'x',
    );
    final a = AccountSummary(
      localId: id,
      schoolID: 1234,
      username: 'max.muster',
      schoolName: 'Muster-Gymnasium',
      creationDate: DateTime(2026),
    );
    const key = 'fork/$mensaUrlSetting';
    db.setAccountSetting(id, key, enc('https://bestellung.caterer.example/'));
    Map<String, Map<String, String>> file(String url) => {
      '1234:max.muster': {key: enc(url)},
    };
    // Gleiche Seite: keine Rückfrage.
    expect(
      transferMensaChanges(db, file('https://bestellung.caterer.example/x'), [
        a,
      ]),
      isEmpty,
    );
    final ch = transferMensaChanges(
      db,
      file('https://essen-bestellen.example/'),
      [a],
    );
    expect(ch.single.before, ['https://bestellung.caterer.example']);
    expect(ch.single.after, ['https://essen-bestellen.example']);
    // http wird ohnehin zu https (normalizeMensaUrl): gleiche Seite.
    expect(
      transferMensaChanges(db, file('http://bestellung.caterer.example/'), [a]),
      isEmpty,
    );
    applyTransferValues(
      db,
      file('https://essen-bestellen.example/'),
      [a],
      skipMensaFor: {'1234:max.muster'},
    );
    expect(
      dec(db.getAccountSetting(id, key)!),
      'https://bestellung.caterer.example/',
    );
  });
}
