import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/gen/fork_l10n.dart';
import 'package:lanis/fork/ui/today/kid_hints.dart';
import 'package:lanis/fork/ui/today/today_from_lanis.dart';
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:liblanis/liblanis.dart';

/// Nachrichten der Schule aus dem Vertretungsplan (Wunsch 12.12.26).
void main() {
  final t = lookupForkL10n(const Locale('de'));

  test('Infotabelle als Text je Tag, ohne Dubletten und Leeres', () {
    final days = [
      SubstitutionDay(
        parsedDate: '14.12.2026',
        infos: [
          SubstitutionInfo(
            header: 'Allgemein',
            values: [
              '<b>Unterrichtsschluss</b> nach der 4. Stunde',
              ' ',
              '<b>Unterrichtsschluss</b> nach der 4. Stunde',
            ],
          ),
        ],
      ),
      SubstitutionDay(parsedDate: '15.12.2026'),
    ];
    expect(schoolInfosOf(days), [
      (
        day: DateTime(2026, 12, 14),
        text: 'Unterrichtsschluss nach der 4. Stunde',
      ),
    ]);
    expect(schoolInfosByDay(days), {
      DateTime(2026, 12, 14): ['Unterrichtsschluss nach der 4. Stunde'],
    });
  });

  test('liest einmal je Infoliste (Kalender-Neuaufbau)', () {
    final days = [
      SubstitutionDay(
        parsedDate: '14.12.2026',
        infos: [
          SubstitutionInfo(header: 'Allgemein', values: ['<i>Wandertag</i>']),
        ],
      ),
    ];
    final before = schoolInfoParses;
    for (var i = 0; i < 5; i++) {
      expect(schoolInfosByDay(days), {
        DateTime(2026, 12, 14): ['Wandertag'],
      });
    }
    expect(schoolInfoParses - before, 1);
    // Neuer Abruf = neue Liste = neu gelesen.
    final fresh = [
      SubstitutionDay(
        parsedDate: '14.12.2026',
        infos: [
          SubstitutionInfo(header: 'Allgemein', values: ['Kiosk zu']),
        ],
      ),
    ];
    expect(schoolInfosOf(fresh).single.text, 'Kiosk zu');
    expect(schoolInfoParses - before, 2);
  });

  test('Hinweis heute und am nächsten Schultag', () {
    final kid = ChildToday(
      firstName: 'Lena',
      school: 'Muster-Gymnasium',
      className: '7b',
      colorIndex: 0,
      schoolInfos: [
        (day: DateTime(2026, 12, 14), text: 'Kiosk geschlossen'),
        (day: DateTime(2026, 12, 15), text: 'Wandertag'),
        (day: DateTime(2026, 12, 18), text: 'Später'),
      ],
    );
    final hints = kidHints(
      kid,
      DateTime(2026, 12, 14, 7),
      t,
    ).where((h) => h.kind == HintKind.schoolInfo).toList();
    expect(hints.map((h) => h.what), ['Kiosk geschlossen', 'Wandertag']);
    expect(hints.first.when, isNull);
    expect(hints.last.when, isNotNull);
  });
}
