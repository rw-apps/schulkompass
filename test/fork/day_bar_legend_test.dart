import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/today/today_model.dart';
import 'package:lanis/fork/ui/today/today_page.dart';

/// (i) neben „Stundenplan“ erklärt die Tagesleiste (Wunsch 12.12.26).
/// Erfundene Daten.
void main() {
  testWidgets('(i) öffnet die Erklärung der Tagesleiste', (t) async {
    // Hochformat wie ein Telefon, damit „Verstanden“ im Blatt sichtbar ist.
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: TodayPage(
            data: FamilyToday(
              now: DateTime(2026, 12, 14, 7, 30),
              week: const [],
              kids: [
                ChildToday(
                  firstName: 'Lena',
                  school: 'Muster-Gymnasium',
                  className: '7b',
                  colorIndex: 0,
                  lessons: const [
                    DayLesson(
                      slot: '1.',
                      subject: 'Mathematik',
                      start: '08:00',
                      end: '08:45',
                    ),
                    DayLesson(
                      slot: '2.',
                      subject: 'Deutsch',
                      start: '08:50',
                      end: '09:35',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Tagesleiste'), findsNothing);
    await t.tap(find.byTooltip('Tagesleiste erklären').first);
    await t.pumpAndSettle();
    expect(find.text('Tagesleiste'), findsOneWidget);
    expect(find.text('Geändert: Vertretung, Raum oder unklar'), findsOneWidget);
    await t.tap(find.text('Verstanden'));
    await t.pumpAndSettle();
    expect(find.text('Tagesleiste'), findsNothing);
  });

  testWidgets('ohne stattfindende Stunde kein (i)', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(
          body: TodayPage(
            data: FamilyToday(
              now: DateTime(2026, 12, 14, 7, 30),
              week: const [],
              kids: [
                ChildToday(
                  firstName: 'Lena',
                  school: 'Muster-Gymnasium',
                  className: '7b',
                  colorIndex: 0,
                  lessons: const [
                    DayLesson(
                      slot: '1.',
                      subject: 'Mathematik',
                      start: '08:00',
                      end: '08:45',
                      change: ChangeKind.cancelled,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('Tagesleiste erklären'), findsNothing);
  });
}
