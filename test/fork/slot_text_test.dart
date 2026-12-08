import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/l10n/slot_text.dart';

void main() {
  final de = forkL10nFor('de'), en = forkL10nFor('en'), tr = forkL10nFor('tr');

  test('Stunde und Block, einzeln und als Spanne', () {
    expect(slotText(en, '3. Stunde'), 'Period 3');
    expect(slotText(en, '1.–2. Stunde'), 'Periods 1–2');
    expect(slotText(en, '2. Block'), 'Block 2');
    expect(slotText(en, '1.–2. Block'), 'Blocks 1–2');
    expect(slotText(tr, '3. Stunde'), '3. ders');
    expect(slotText(tr, '1.–2. Block'), '1.–2. blok');
  });

  test('Deutsch unverändert, Fremdes bleibt wie geliefert', () {
    expect(slotText(de, '1.–2. Stunde'), '1.–2. Stunde');
    expect(slotText(de, '0. Stunde'), '0. Stunde');
    expect(slotText(de, '3. Std.'), '3. Std.');
    expect(slotText(en, '3.'), '3.');
    expect(slotText(en, 'Mittagspause'), 'Mittagspause');
    expect(slotText(en, '1. Std'), '1. Std');
  });
}
