import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/mensa_catalog.dart';
import 'package:lanis/fork/settings_transfer.dart';
import 'package:lanis/fork/ui/live/live_data.dart' show mensaUrlSetting;
import 'package:lanis/fork/ui/settings/transfer_page.dart';
import 'package:liblanis/liblanis.dart';

import '../helpers/test_app.dart';

/// Sammelfenster neue Essensseiten (Wunsch 12.12.26, Abnahme Entwurf
/// „sammel“). Erfundene Konten und Adressen.
void main() {
  AccountSummary acc(int id, String user) => AccountSummary(
    localId: id,
    schoolID: 1234,
    username: user,
    schoolName: 'Muster-Gymnasium',
    creationDate: DateTime(2026),
  );
  final changes = <MensaChange>[
    (
      account: acc(1, 'lena.muster'),
      before: const [],
      after: const ['https://bestellung.beispiel-catering.example'],
    ),
    (
      account: acc(2, 'mia.muster'),
      before: const [],
      after: const ['https://mensa-login.example'],
    ),
    (
      account: acc(3, 'paul.muster'),
      before: const [],
      // Gemischt: eine unbekannte Seite reicht für „unbekannt“.
      after: const [
        'https://essen.beispiel-catering.example',
        'https://mensa-login.example',
      ],
    ),
  ];
  String? known(String s) =>
      s.contains('beispiel-catering') ? 'Beispiel Catering' : null;

  Future<Set<int>?> open(WidgetTester t, Future<void> Function() act) async {
    Set<int>? result = {-1};
    await pumpTestApp(
      t,
      locale: const Locale('de'),
      child: Builder(
        builder: (c) => TextButton(
          onPressed: () async => result = await showDialog<Set<int>>(
            context: c,
            builder: (_) =>
                MensaChangesDialog(changes: changes, catererOf: known),
          ),
          child: const Text('los'),
        ),
      ),
    );
    await t.tap(find.text('los'));
    await t.pumpAndSettle();
    await act();
    await t.pumpAndSettle();
    return result;
  }

  testWidgets('bekannte vorab angehakt, unbekannte in eigener Gruppe', (
    t,
  ) async {
    final r = await open(t, () async {
      expect(find.text('Bekannte Caterer'), findsOneWidget);
      expect(find.text('Unbekannte Seiten'), findsOneWidget);
      final boxes = t.widgetList<Checkbox>(find.byType(Checkbox)).toList();
      expect(boxes.map((b) => b.value), [true, false, false]);
      expect(
        find.text('Beispiel Catering · bestellung.beispiel-catering.example'),
        findsOneWidget,
      );
      await t.tap(find.text('Übernehmen'));
    });
    expect(r, {0});
  });

  testWidgets('unbekannte anhaken übernimmt sie mit', (t) async {
    final r = await open(t, () async {
      await t.tap(find.text('mia.muster · Muster-Gymnasium'));
      await t.pump();
      await t.tap(find.text('Übernehmen'));
    });
    expect(r, {0, 1});
  });

  testWidgets('nichts angehakt: Übernehmen gesperrt; Alle behalten', (t) async {
    final r = await open(t, () async {
      await t.tap(find.text('lena.muster · Muster-Gymnasium'));
      await t.pump();
      final b = t.widget<FilledButton>(find.byType(FilledButton));
      expect(b.onPressed, isNull);
      await t.tap(find.text('Alle behalten'));
    });
    expect(r, <int>{});
  });

  testWidgets('confirmMensaChanges: mehrere Konten = ein Fenster', (t) async {
    final db = LanisDatabase.open();
    addTearDown(db.dispose);
    final a = <AccountSummary>[];
    for (final u in ['lena.muster', 'mia.muster']) {
      final id = await db.addAccount(
        schoolId: 1234,
        schoolName: 'Muster-Gymnasium',
        username: u,
        password: 'x',
      );
      a.add(
        AccountSummary(
          localId: id,
          schoolID: 1234,
          username: u,
          schoolName: 'Muster-Gymnasium',
          creationDate: DateTime(2026),
        ),
      );
    }
    final data = {
      for (final x in a)
        transferAccountKey(x.schoolID, x.username): {
          'fork/$mensaUrlSetting': LanisDatabase.encodeValue(
            'https://essen-bestellen.example/',
          ),
        },
    };
    Set<String>? skip = {'unberührt'};
    await pumpTestApp(
      t,
      locale: const Locale('de'),
      child: Builder(
        builder: (c) => TextButton(
          onPressed: () async =>
              skip = await confirmMensaChanges(c, db, data, a),
          child: const Text('los'),
        ),
      ),
    );
    await t.tap(find.text('los'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(2));
    // Unbekannte Seite, nichts angehakt: die zweite wird angehakt.
    await t.tap(find.text('mia.muster · Muster-Gymnasium'));
    await t.pump();
    await t.tap(find.text('Übernehmen'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(skip, {'1234:lena.muster'});
  });

  test('echter Katalog: nur derselbe Host gilt als bekannt', () {
    // Adressen aus dem Katalog gelesen statt hier genannt.
    final c = mensaCatalog.firstWhere((c) => c.prefix == null);
    final host = Uri.parse(c.url).host;
    final bare = host.startsWith('www.') ? host.substring(4) : host;
    expect(knownMensaCaterer('https://$host'), c.name);
    expect(knownMensaCaterer('https://www.$bare'), c.name);
    // Andere Unterdomain derselben Hauptdomain: unbekannt.
    expect(knownMensaCaterer('https://fremd.$bare'), isNull);
    expect(knownMensaCaterer('https://mensa-login.example'), isNull);
    // Mandanten-Plattform: der Host allein reicht nicht.
    for (final m in mensaCatalog.where((c) => c.prefix != null)) {
      expect(knownMensaCaterer('https://${Uri.parse(m.url).host}'), isNull);
    }
  });
}
