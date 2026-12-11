import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/ui/live/live_data.dart';

/// Zurück in die App (Entscheidung 11.12.26): nach längerer Pause die
/// Anmeldung prüfen, damit eine im Portal abgelaufene Sitzung nicht bis zum
/// Neustart tot bleibt.
void main() {
  final now = DateTime(2026, 12, 11, 16, 0);
  const period = Duration(minutes: 10);

  ResumeAction at({Duration? lastAgo, Duration? awayFor}) => onResume(
    lastLoad: lastAgo == null ? null : now.subtract(lastAgo),
    awaySince: awayFor == null ? null : now.subtract(awayFor),
    now: now,
    period: period,
  );

  test('letzter Abruf älter als 10 Minuten: alles neu', () {
    expect(at(lastAgo: const Duration(minutes: 11)), ResumeAction.reload);
    expect(at(), ResumeAction.reload);
  });

  test('länger als 2 Minuten weg: Anmeldung prüfen', () {
    expect(
      at(
        lastAgo: const Duration(minutes: 5),
        awayFor: const Duration(minutes: 3),
      ),
      ResumeAction.checkSession,
    );
  });

  test('kurz weg oder nie weg: nichts', () {
    expect(
      at(
        lastAgo: const Duration(minutes: 5),
        awayFor: const Duration(minutes: 1),
      ),
      ResumeAction.none,
    );
    expect(at(lastAgo: const Duration(minutes: 5)), ResumeAction.none);
  });
}
