import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/courses/live_courses_page.dart';
import 'package:lanis/utils/file_operations.dart';

/// Kursseite überlebt den Abbau der öffnenden Liste (pushCourseDetail,
/// Fehlerbericht 23): Aktionen der Seite nutzen den Context ihrer Route.
void main() {
  testWidgets('Dialog aus der Kursseite nach Abbau der Liste', (t) async {
    var showList = true;
    late StateSetter rebuild;
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: ForkL10n.localizationsDelegates,
          supportedLocales: ForkL10n.supportedLocales,
          locale: const Locale('de'),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, set) {
                rebuild = set;
                // Erfundene Liste; danach ein anderer Baum an derselben
                // Stelle (wie ein Neuaufbau des Reiters).
                return showList
                    ? Builder(
                        builder: (list) => TextButton(
                          onPressed: () => pushCourseDetail(
                            list,
                            (c, r) => TextButton(
                              onPressed: () => showDialog<void>(
                                context: c,
                                builder: (_) =>
                                    const AlertDialog(title: Text('Datei')),
                              ),
                              child: const Text('Öffnen'),
                            ),
                          ),
                          child: const Text('Kurs Erdkunde'),
                        ),
                      )
                    : const Text('neu gebaut');
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Kurs Erdkunde'));
    await t.pumpAndSettle();
    expect(find.text('Öffnen'), findsOneWidget);

    rebuild(() => showList = false);
    await t.pumpAndSettle();
    // Liste abgehängt, Kursseite weiter oben auf dem Stapel.
    expect(find.text('Öffnen'), findsOneWidget);

    await t.tap(find.text('Öffnen'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Datei'), findsOneWidget);
  });

  testWidgets('Datei-Aktionen mit abgehängtem Context: kein Absturz '
      '(Sicherheitsnetz, Prüfung 12.12.26)', (t) async {
    late BuildContext gone;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            gone = c;
            return const SizedBox();
          },
        ),
      ),
    );
    await t.pumpWidget(const SizedBox());
    expect(gone.mounted, isFalse);
    final file = DownloadableFile(
      name: 'a.jpg',
      size: '1 KB',
      url: Uri.parse('https://example.org/a.jpg'),
    );
    var called = false;
    launchFile(gone, file, () => called = true);
    saveFile(gone, file, () => called = true);
    shareFile(gone, file, () => called = true);
    await t.pump();
    expect(t.takeException(), isNull);
    expect(called, isFalse);
  });
}
