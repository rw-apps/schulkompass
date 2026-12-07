import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lanis/applets/substitutions/background.dart';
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
  more();
}

void more() {
  test('gewählte App-Sprache gewinnt über das Gerät', () {
    EmergencyText.appLanguage = 'tr';
    addTearDown(() => EmergencyText.appLanguage = null);
    expect(EmergencyText.cancel.text(), 'İptal');
  });

  test('Wochentag der Vertretungsmeldung in der App-Sprache', () async {
    await initializeDateFormatting();
    expect(weekDayGer('07.12.2026', 'en'), 'Mon');
    expect(weekDayGer('07.12.2026'), 'Mo');
  });
}
