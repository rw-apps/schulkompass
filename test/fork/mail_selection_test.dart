import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork/mail/mail_store.dart';

import 'mail_data_test.dart' show memSettings;

void main() {
  test('Auswahl: Portal ohne Angebot bleibt unverändert', () async {
    final store = MailStore(memSettings(), secrets: MemorySecretStore());
    await store.link(1, 'a@example.org', 'rt');
    // Konto 2 bot (noch) kein Portal an: kein Eintrag „abgewählt“.
    store.setSelection(
      [1, 2],
      {const FolderSource('a@example.org', inboxAlias), PortalSource(1)},
      portals: {1},
    );
    expect(store.selection([1, 2]), contains(PortalSource(2)));
    // Angeboten und abgewählt: gemerkt.
    store.setSelection(
      [1, 2],
      {const FolderSource('a@example.org', inboxAlias)},
      portals: {1, 2},
    );
    final sel = store.selection([1, 2]);
    expect(sel, isNot(contains(PortalSource(1))));
    expect(sel, isNot(contains(PortalSource(2))));
  });
}
