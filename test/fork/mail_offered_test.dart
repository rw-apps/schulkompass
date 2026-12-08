import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/demo/demo_mode.dart';
import 'package:lanis/fork/mail/mail_access.dart';
import 'package:liblanis/liblanis.dart' show AccountType;

void main() {
  tearDown(() => demoActive = false);

  test('Elternadresse: nicht für Lehrkräfte, nie im Vorführmodus', () {
    expect(mailOffered(AccountType.parent), isTrue);
    expect(mailOffered(AccountType.student), isTrue);
    expect(mailOffered(null), isTrue);
    expect(mailOffered(AccountType.teacher), isFalse);
    demoActive = true;
    expect(mailOffered(AccountType.parent), isFalse);
    expect(mailOffered(AccountType.student), isFalse);
  });
}
