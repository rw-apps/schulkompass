import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/demo/demo_mode.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:liblanis/liblanis.dart' show AccountType;

void main() {
  tearDown(() => demoActive = false);

  test('Elternadresse: nicht für Lehrkräfte', () {
    expect(mailOffered(AccountType.parent), isTrue);
    expect(mailOffered(AccountType.student), isTrue);
    expect(mailOffered(null), isTrue);
    expect(mailOffered(AccountType.teacher), isFalse);
  });

  test(
    'Vorführmodus: Oberfläche bietet nichts an, Hintergrund unverändert',
    () {
      demoActive = true;
      expect(mailShown(AccountType.parent), isFalse);
      expect(mailShown(AccountType.student), isFalse);
      // BackgroundFetch läuft auch im Prozess der offenen App mit den echten
      // Konten (background_service.dart) – die Demo darf sie nicht abschalten.
      expect(mailOffered(AccountType.parent), isTrue);
      demoActive = false;
      expect(mailShown(AccountType.parent), isTrue);
      expect(mailShown(AccountType.teacher), isFalse);
    },
  );
}
