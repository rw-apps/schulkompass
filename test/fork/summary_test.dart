import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/notify/notify_keys.dart';
import 'package:lanis/fork/notify/summary.dart';
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:liblanis/liblanis.dart' show TypedSettings;

/// Sammel-Benachrichtigung „Das Wichtigste“ (summary.dart) – Daten.
final de = forkL10nFor('de');

TypedSettings mem() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

void main() {
  mainMealTarget();
  mainTarget();
  mainAlerted();
  final now = DateTime(2026, 10, 27, 10);
  final next = DateTime(2026, 10, 28);

  test('Änderungen: heute nur Offenes, morgen alles, mit Raumwechsel', () {
    final items = changeSummaryItems(
      scope: '1',
      name: 'Jonas',
      now: now,
      next: next,
      t: de,
      endOf: {'1.': 8 * 60 + 45, '5.': 12 * 60 + 30},
      changes: [
        ChangeItem(
          day: DateTime(2026, 10, 27),
          slot: '1.',
          subject: 'Deutsch',
          kind: ChangeKind.cancelled,
        ),
        ChangeItem(
          day: DateTime(2026, 10, 27),
          slot: '5.',
          subject: 'Sport',
          kind: ChangeKind.cancelled,
        ),
        ChangeItem(
          day: next,
          slot: '3.',
          subject: 'Musik',
          kind: ChangeKind.substitution,
          detail: 'Herr X',
        ),
        ChangeItem(
          day: next,
          slot: '4.',
          subject: 'Ethik',
          kind: ChangeKind.roomChange,
          detail: 'R2',
        ),
        ChangeItem(
          day: DateTime(2026, 10, 29),
          slot: '1.',
          subject: 'Mathe',
          kind: ChangeKind.cancelled,
        ),
      ],
    );
    expect(items.length, 3);
    expect(items[2].kind, SummaryKind.room);
    expect(items[2].line(de, now), contains('Morgen: 4. Ethik'));
    expect(items[0].line(de, now), startsWith('Jonas · Heute: 5. Sport – '));
    expect(items[0].kind, SummaryKind.cancelled);
    expect(items[1].line(de, now), contains('Morgen: 3. Musik'));
    // Nach Mitternacht heißt derselbe Eintrag „Heute“.
    expect(
      items[1].line(de, DateTime(2026, 10, 28, 6)),
      contains('Heute: 3. Musik'),
    );
    // Schlüssel ohne Fachnamen (Kürzel im Hintergrund, Name in der App).
    final again = changeSummaryItems(
      scope: '1',
      name: '',
      now: now,
      next: next,
      t: de,
      changes: [
        ChangeItem(
          day: next,
          slot: '3.',
          subject: 'MU',
          kind: ChangeKind.substitution,
        ),
      ],
    );
    expect(again.single.key, items[1].key);
  });

  test('Quellen: ersetzen, sortieren, vergangene Tage, Konten/Themen', () {
    final s = mem();
    putSummaryItems(
      s,
      '1/meals',
      mealSummaryItems(name: 'Mika', owner: '1:', days: [next], t: de),
    );
    putSummaryItems(
      s,
      '1/messages',
      messageSummaryItems(
        scope: '1',
        name: 'Lena',
        unread: [(id: 'a', from: 'Frau Sommer', subject: 'Ausflug')],
        t: de,
      ),
    );
    putSummaryItems(
      s,
      '2/plan',
      changeSummaryItems(
        scope: '2',
        name: 'Jonas',
        now: now,
        next: next,
        t: de,
        changes: [
          ChangeItem(
            day: next,
            slot: '1.',
            subject: 'Deutsch',
            kind: ChangeKind.cancelled,
          ),
        ],
      ),
    );
    putSummaryItems(
      s,
      '2/messages',
      messageSummaryItems(
        scope: '2',
        name: 'Jonas',
        unread: [(id: 'a', from: 'Frau Sommer', subject: 'Ausflug')],
        t: de,
      ),
    );
    var all = allSummaryItems(s, now);
    expect(
      [for (final i in all) i.kind],
      [
        SummaryKind.cancelled,
        SummaryKind.message,
        SummaryKind.message,
        SummaryKind.meal,
      ],
      reason: 'gleiche Rundnachricht an zwei Konten = zwei Zeilen',
    );
    expect(all[1].line(de, now), 'Lena: Nachricht von Frau Sommer: Ausflug');
    expect(all[3].line(de, now), 'Mika · Morgen: Essen noch nicht bestellt');
    // Am Tag danach sind Plan und Essen vergangen.
    expect(allSummaryItems(s, DateTime(2026, 10, 29, 7)).length, 2);
    // Konto 2 ohne Nachrichten-Benachrichtigung, Konto 1 ganz erlaubt.
    pruneSummarySources(s, {
      '1': {'plan', 'messages', 'meals'},
      '2': {'plan', 'meals'},
    });
    all = allSummaryItems(s, now);
    expect(all.where((i) => i.kind == SummaryKind.message).length, 1);
    // Konto 2 gelöscht.
    pruneSummarySources(s, {
      '1': {'plan', 'messages', 'meals'},
    });
    expect(allSummaryItems(s, now).length, 2);
  });

  test('Name in den Zeilen: eine Regel für App und Hintergrund '
      '(Prüfung 27.10.26)', () {
    String n({required bool multi, required bool parent}) =>
        summaryName(' Lena ', multiAccount: multi, parent: parent);
    expect(n(multi: false, parent: false), '');
    expect(n(multi: true, parent: false), 'Lena');
    expect(n(multi: false, parent: true), 'Lena');
  });

  test('Erlaubt-Liste lesen und schreiben', () {
    final s = mem();
    writeSummaryAllowed(s, {
      '3': {'plan', 'meals'},
    });
    expect(readSummaryAllowed(s), {
      '3': {'plan', 'meals'},
    });
  });
}

class _Plugin implements FlutterLocalNotificationsPlugin {
  final loud = <bool>[];
  final visibility = <NotificationVisibility?>[];
  final payloads = <String?>[];
  var active = false;
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #show) {
      final d = i.namedArguments[#notificationDetails] as NotificationDetails;
      loud.add(!(d.android?.silent ?? false));
      visibility.add(d.android?.visibility);
      payloads.add(i.namedArguments[#payload] as String?);
      active = true;
      return Future<void>.value();
    }
    if (i.memberName == #cancel) {
      active = false;
      return Future<void>.value();
    }
    if (i.memberName == #getActiveNotifications) {
      return Future.value(<ActiveNotification>[
        if (active) const ActiveNotification(id: summaryNotificationId),
      ]);
    }
    return super.noSuchMethod(i);
  }
}

void mainTarget() {
  // Nachprüfung 08.12.26: Ein stiller Lauf ohne Neues zeigt die Meldung neu
  // und darf das Ziel „Nachrichten“ nicht auf „Heute“ zurücksetzen.
  test('Ziel Nachrichten übersteht den stillen Lauf', () async {
    final s = mem();
    final p = _Plugin();
    putSummaryItems(s, '1/plan', [
      SummaryItem(
        key: 'c|1|x',
        kind: SummaryKind.cancelled,
        name: '',
        text: 'Mathe – fällt aus',
        day: DateTime(2026, 12, 9),
      ),
    ]);
    await showSummary(s, de, now: DateTime(2026, 12, 8, 7), plugin: p);
    expect(p.payloads.last, contains('target=today'));
    putSummaryItems(s, '1/messages', const [
      SummaryItem(
        key: 'm|1|7',
        kind: SummaryKind.message,
        name: '',
        text: 'Frage',
      ),
    ]);
    await showSummary(s, de, now: DateTime(2026, 12, 8, 8), plugin: p);
    expect(p.payloads.last, contains('target=messages'));
    await showSummary(s, de, now: DateTime(2026, 12, 8, 9), plugin: p);
    expect(p.payloads.last, contains('target=messages'));
  });
}

void mainMealTarget() {
  test('nur Essen eines Kindes: Ziel Essen mit Konto', () async {
    final s = mem();
    final p = _Plugin();
    putSummaryItems(s, '7/meals', [
      SummaryItem(
        key: 'e|7:1|2026-12-9',
        kind: SummaryKind.meal,
        name: '',
        text: 'Essen noch nicht bestellt',
        day: DateTime(2026, 12, 9),
      ),
    ]);
    await showSummary(s, de, now: DateTime(2026, 12, 8, 7), plugin: p);
    expect(p.payloads.last, contains('target=meal'));
    expect(p.payloads.last, contains('account=7'));
  });
}

void mainAlerted() {
  // Nachprüfung Bereich 3 (04.12.26): Fällt eine Zeile still heraus
  // (Abmelden) und kommt im nächsten Lauf zurück, klingelt sie nicht erneut.
  test('still gekürzt: zurückkehrende Zeile klingelt nicht', () async {
    final s = mem();
    final p = _Plugin();
    const mail = SummaryItem(
      key: 'm|mail:eltern@example.org|1',
      kind: SummaryKind.message,
      name: '',
      text: 'Wandertag',
    );
    putSummaryItems(s, '1/mail', const [mail]);
    await showSummary(s, de, plugin: p);
    expect(p.loud, [true]);
    // Konto 1 abgemeldet: still gekürzt.
    writeSummaryAllowed(s, {});
    pruneSummarySources(s, {});
    await showSummary(s, de, alert: false, plugin: p);
    // Nächster Lauf: dieselbe Mail unter dem Geschwister.
    putSummaryItems(s, '2/mail', const [mail]);
    await showSummary(s, de, plugin: p);
    // Kein neuer lauter Aufruf (vorher: zweites `true`).
    expect(p.loud, [true]);
  });

  test('Sperrbildschirm: standardmäßig ausgeblendet, abschaltbar', () async {
    final s = mem();
    final p = _Plugin();
    const item = SummaryItem(
      key: 'c|1|x',
      kind: SummaryKind.cancelled,
      name: '',
      text: 'Musik fällt aus',
    );
    putSummaryItems(s, '1/plan', const [item]);
    await showSummary(s, de, plugin: p);
    expect(p.visibility.last, NotificationVisibility.secret);
    s.setBool(notifyHideLockScreenKey, false);
    await showSummary(s, de, alert: false, plugin: p);
    expect(p.visibility.last, NotificationVisibility.private);
  });
}
