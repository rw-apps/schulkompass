import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork_identity.dart';

/// Versionsname je Build (Rückmeldung 30.10.26, Obtainium) – Anzeige und
/// User-Agent ohne doppelte Build-Nummer.
void main() {
  test('neuer Versionsname trägt den Build schon', () {
    expect(appVersionLabel('4.1.0+9452', '11452'), '4.1.0+9452');
    expect(
      forkUserAgent('4.1.0+9452', '11452'),
      'Schulkompass-rw/v4.1.0+9452 (fork of Lanis-Mobile)',
    );
  });
  test('ältere Builds und iOS: Build-Nummer anhängen', () {
    expect(appVersionLabel('4.1.0', '11443'), '4.1.0+11443');
  });

  test('Anzeige „5.1 (9573)“ (Wunsch 12.12.26)', () {
    expect(appVersionDisplay('5.1.0+9573'), '5.1 (9573)');
    expect(appVersionDisplay('v5.13.0+9600'), '5.13 (9600)');
    expect(appVersionDisplay('5.1.2+9573'), '5.1.2 (9573)');
    expect(appVersionDisplay('4.1.0+9571'), '4.1 (9571)');
    expect(appVersionDisplay('dev'), 'dev');
  });
}
