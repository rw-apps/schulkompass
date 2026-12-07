import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/emergency_text.dart';

void main() {
  test('Notfalltexte in allen drei Sprachen, sonst Englisch', () {
    for (final e in EmergencyText.values) {
      expect(e.text('de'), isNotEmpty);
      expect(e.text('tr'), isNotEmpty);
      expect(e.text('fr'), e.en);
    }
    expect(EmergencyText.cancel.text('tr'), 'İptal');
  });
}
