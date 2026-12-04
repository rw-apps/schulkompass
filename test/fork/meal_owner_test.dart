import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/notify/notify_task.dart' show mealOwnerFor;

void main() {
  // Gesamtprüfung Bereich 3 (04.12.26): Hintergrund meldet nur das Kind,
  // dessen Essen auch die App zeigt.
  test('Essen im Hintergrund: nur das Kind der App', () {
    const keys = ['3:k1', '3:k2', '4:'];
    expect(mealOwnerFor(keys, 3, 'k2'), '3:k2');
    expect(mealOwnerFor(keys, 3, 'k9'), isNull); // Woche fehlt
    // Ohne gemerktes Kind: nur eindeutig.
    expect(mealOwnerFor(keys, 3, null), isNull);
    expect(mealOwnerFor(keys, 4, null), '4:');
    expect(mealOwnerFor(keys, 4, ''), '4:'); // Schülerkonto
    expect(mealOwnerFor(keys, 5, null), isNull);
  });
}
