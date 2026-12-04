import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/background_service.dart' show BackgroundTaskToolkit;
import 'package:liblanis/liblanis.dart' show TypedSettings;

TypedSettings _mem() {
  final m = <String, String?>{};
  return TypedSettings(
    read: (k) => m[k],
    write: (k, v) => m[k] = v,
    delete: m.remove,
  );
}

BackgroundTaskToolkit _tools(List<Future<void> Function()>? d) =>
    BackgroundTaskToolkit(
      accountId: 1,
      username: 'u',
      schoolName: 's',
      settings: _mem(),
      appletId: 'vertretungsplan.php',
      deferred: d,
    );

void main() {
  // Entscheidung 04.12.26: Weniger Dringendes läuft im zweiten Durchgang.
  test('later: mit Durchgang zurückgelegt, ohne sofort', () async {
    var ran = 0;
    final d = <Future<void> Function()>[];
    await _tools(d).later(() async => ran++);
    expect(ran, 0);
    expect(d, hasLength(1));
    await d.single();
    expect(ran, 1);
    await _tools(null).later(() async => ran++);
    expect(ran, 2);
  });
}
