import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/course_seen.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/courses/course_detail_model.dart'
    show presenceIsMissing;
import 'package:lanis/fork/ui/courses/course_detail_page.dart';
import 'package:lanis/fork/ui/link_text.dart';
import 'package:lanis/fork/ui/messages/course_links.dart';
import 'package:liblanis/liblanis.dart';

/// Speicher im Arbeitsspeicher für die Gesehen-Liste.
class _Mem implements TypedSettings {
  final m = <String, Object?>{};
  @override
  String? getString(String key) => m[key] as String?;
  @override
  void setString(String key, String? value) => m[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

CurrentEntry _e(
  String id,
  String topic,
  DateTime date, {
  String? presence,
  String? description,
  List<FileInfo> files = const [],
}) => CurrentEntry(
  entryID: id,
  topicTitle: topic,
  topicDate: date,
  presence: presence,
  description: description,
  files: files,
  uploads: const [],
  schoolHours: '5.–6. Stunde',
);

/// Erfundene Kursmappe (keine echten Daten).
DetailedLesson _lesson() => DetailedLesson(
  courseID: 'c1',
  name: 'Englisch 07 b',
  teachers: [LessonTeacher(teacher: 'Wolf, Tim', teacherKuerzel: 'WOL')],
  history: [
    _e(
      '9',
      'Unit 3: Ads',
      DateTime(2026, 12, 8),
      presence: 'andere schulische Veranstaltung',
      description: 'Video: https://uebung.example/ads ansehen',
      files: [
        FileInfo(
          name: 'arbeitsblatt-texte-beschreiben.pdf',
          size: '(240 KB)',
          url: Uri.parse('https://portal.example/f/1'),
        ),
      ],
    ),
    _e('8', 'Unit 3: Intro', DateTime(2026, 12, 2), presence: 'fehlend'),
  ],
  marks: const [],
  exams: const [],
  attendances: const {},
);

void main() {
  test('Dateiname lesbar, Art und Größe', () {
    expect(
      fileTitle('arbeitsblatt-texte-beschreiben.pdf'),
      'arbeitsblatt texte beschreiben',
    );
    expect(fileTitle('Tafelbild_02-12.jpg'), 'Tafelbild 02-12');
    expect(fileTitle('Übung-Ä.docx'), 'Übung Ä');
    expect(fileTitle(null), '…');
    expect(fileTitle('.pdf'), '.pdf');
    expect(fileMeta(FileInfo(name: 'a.pdf', size: '(240 KB)')), 'PDF · 240 KB');
    expect(fileMeta(FileInfo(name: 'ohne')), '');
    expect(fileMeta(FileInfo(name: 'a.mp3'), lead: 'Neu'), 'Neu · MP3');
    // Ohne echte Endung bleibt der Name ganz (Nachprüfung 09.12.26).
    expect(fileTitle('Kap. 3 Aufgaben'), 'Kap. 3 Aufgaben');
    expect(fileMeta(FileInfo(name: 'Kap. 3 Aufgaben')), '');
    expect(fileExtension('scan.jpeg'), 'jpeg');
    expect(fileExtension('.hidden'), '');
    expect(fileExtension('Aufgabe 2.3'), '');
    expect(fileExtension('lied.mp3'), 'mp3');
    expect(fileExtension('paket.7z'), '7z');
  });

  test('Rot nur bei Fehlen', () {
    expect(presenceIsMissing('fehlend'), isTrue);
    expect(presenceIsMissing('unentschuldigt'), isTrue);
    expect(presenceIsMissing('andere schulische Veranstaltung'), isFalse);
    expect(presenceIsMissing('entschuldigt'), isFalse);
  });

  test('Links: nur http(s), Rest bleibt Text', () {
    final p = linkParts('Siehe https://uebung.example/a und blatt.pdf');
    expect(
      p.where((x) => x.$2 != null).single.$2.toString(),
      'https://uebung.example/a',
    );
    expect(
      p.map((x) => x.$1).join(),
      'Siehe https://uebung.example/a und blatt.pdf',
    );
    expect(linkParts('javascript:alert(1)').every((x) => x.$2 == null), isTrue);
    String? only(String t) =>
        linkParts(t).where((x) => x.$2 != null).singleOrNull?.$2.toString();
    String? shown(String t) =>
        linkParts(t).where((x) => x.$2 != null).singleOrNull?.$1;
    // www. bleibt so angezeigt, öffnet über https.
    expect(shown('Siehe www.example.de/blatt'), 'www.example.de/blatt');
    expect(only('Siehe www.example.de/blatt'), 'https://www.example.de/blatt');
    // Klammer, Komma, Punkt, Anführungszeichen gehören nicht dazu.
    expect(only('(Material: https://x.example/a)'), 'https://x.example/a');
    expect(only('https://x.example/x, dann'), 'https://x.example/x');
    expect(only('Hier: https://x.example/x.'), 'https://x.example/x');
    expect(only('„https://x.example/x"'), 'https://x.example/x');
    // Typografische Zeichen am Ende gehören nicht dazu.
    expect(only('„https://x.example/a“'), 'https://x.example/a');
    expect(only('»https://x.example/a«'), 'https://x.example/a');
    expect(only('[https://x.example/a]'), 'https://x.example/a');
    expect(only('siehe https://x.example/a…'), 'https://x.example/a');
    // Klammer innerhalb der Adresse bleibt.
    expect(
      only('https://de.example.org/wiki/A_(B)'),
      'https://de.example.org/wiki/A_(B)',
    );
    // Text bleibt vollständig erhalten.
    const t = '(Material: https://x.example/a), danach';
    expect(linkParts(t).map((x) => x.$1).join(), t);
    expect(
      linkParts('lehrer@schule.example').every((x) => x.$2 == null),
      isTrue,
    );
  });

  test('Gesehen: erster Besuch nichts neu, danach nur Neues', () {
    final s = _Mem();
    expect(takeNewEntries(s, '1:c1', ['a', 'b']), isEmpty);
    expect(takeNewEntries(s, '1:c1', ['a', 'b', 'c']), {'c'});
    expect(takeNewEntries(s, '1:c1', ['a', 'b', 'c']), isEmpty);
    // Kurzzeitig fehlender Eintrag kommt nicht als neu zurück.
    expect(takeNewEntries(s, '1:c1', ['a', 'c']), isEmpty);
    expect(takeNewEntries(s, '1:c1', ['a', 'b', 'c']), isEmpty);
    // Anderes Konto, gleicher Kurs: eigener Stand.
    expect(takeNewEntries(s, '2:c1', ['a', 'x']), isEmpty);
    // Begrenzt.
    // Lange Kurse: alle aktuellen bleiben, nur Altes fällt weg – die
    // neuesten (vorne geliefert) werden nicht wieder „neu“.
    final many = [for (var i = 0; i < 500; i++) 'n$i'];
    takeNewEntries(s, '1:c1', many);
    final all = jsonDecode(s.getString(courseSeenKey)!) as Map;
    expect((all['1:c1'] as List).length, 500);
    expect(takeNewEntries(s, '1:c1', many), isEmpty);
    // Nachträglich angehängte Datei an altem Eintrag ist neu.
    expect(
      takeNewEntries(s, '3:k', ['e1', fileSeenId('e1', 'a.pdf')]),
      isEmpty,
    );
    expect(
      takeNewEntries(s, '3:k', [
        'e1',
        fileSeenId('e1', 'a.pdf'),
        fileSeenId('e1', 'b.pdf'),
      ]),
      {fileSeenId('e1', 'b.pdf')},
    );
    // Abmelden löscht nur das eigene Konto („3:“, nicht „31:“).
    takeNewEntries(s, '31:k', ['x']);
    forgetCourseSeen(s, 3);
    final left = (jsonDecode(s.getString(courseSeenKey)!) as Map).keys;
    expect(left.where((k) => k.startsWith('3:')), isEmpty);
    expect(left, contains('31:k'));
    // Höchstens 80 Kurse, zuletzt geöffnete bleiben.
    for (var i = 0; i < 90; i++) {
      takeNewEntries(s, '9:c$i', ['a']);
    }
    final kept = (jsonDecode(s.getString(courseSeenKey)!) as Map).keys;
    expect(kept.length, 80);
    expect(kept, contains('9:c89'));
    expect(kept, isNot(contains('9:c0')));
    // Kaputter Speicher: wie leer.
    s.setString(courseSeenKey, '{kaputt');
    expect(takeNewEntries(s, '1:c1', ['a']), isEmpty);
  });

  testWidgets('Eintrag: Neu, Statuszeile, Datei-Zeile, Menü, Link', (t) async {
    t.view.physicalSize = const Size(1080, 2424);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final opened = <String>[];
    Uri? link;
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: CourseDetailPage(
          course: const CourseContext(
            title: 'Englisch',
            fullName: 'Englisch 07 b',
            teachers: [('WOL', 'Tim Wolf')],
          ),
          load: ({required bool firstHalf}) async => _lesson(),
          onOpenFile: (f) => opened.add('open ${f.name}'),
          onShareFile: (f) => opened.add('share ${f.name}'),
          onSaveFile: (f) => opened.add('save ${f.name}'),
          onOpenLink: (u) => link = u,
          takeNew: (ids) {
            calls++;
            return {'9'};
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(calls, 1);
    final list = find.byType(Scrollable).first;
    // Thema mit Neuem ist aufgeklappt; Eintrag trägt „NEU“.
    await t.scrollUntilVisible(
      find.text('Nicht da: andere schulische Veranstaltung'),
      300,
      scrollable: list,
    );
    expect(find.text('NEU'), findsWidgets);
    expect(find.text('Neu · PDF · 240 KB'), findsOneWidget);
    // Zeile öffnet, Menü teilt und speichert.
    await t.tap(find.text('arbeitsblatt texte beschreiben').first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Mehr: arbeitsblatt texte beschreiben').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Teilen'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Mehr: arbeitsblatt texte beschreiben').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Speichern'));
    await t.pumpAndSettle();
    expect(opened, [
      'open arbeitsblatt-texte-beschreiben.pdf',
      'share arbeitsblatt-texte-beschreiben.pdf',
      'save arbeitsblatt-texte-beschreiben.pdf',
    ]);
    // Link im Text.
    final rich = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains('uebung.example'),
    );
    expect(rich, findsOneWidget);
    expect(t.takeException(), isNull);
    final span = (t.widget<RichText>(rich).text as TextSpan);
    void tapLink(InlineSpan s) {
      if (s is TextSpan) {
        if (s.recognizer != null && (s.text ?? '').contains('uebung')) {
          (s.recognizer as dynamic).onTap();
        }
        s.children?.forEach(tapLink);
      }
    }

    tapLink(span);
    expect(link.toString(), 'https://uebung.example/ads');
    // Neuladen fragt „neu“ nicht erneut ab.
    await t.drag(list, const Offset(0, 2000));
    await t.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('Unterhaltung: je Kurs eine Zeile, leer = nichts', (t) async {
    final opened = <String>[];
    Future<void> pump(List<(String, VoidCallback)> c) => t.pumpWidget(
      MaterialApp(
        localizationsDelegates: ForkL10n.localizationsDelegates,
        supportedLocales: ForkL10n.supportedLocales,
        locale: const Locale('de'),
        home: Scaffold(body: CourseLinks(courses: c)),
      ),
    );
    await pump([
      ('Englisch', () => opened.add('E')),
      ('Deutsch', () => opened.add('D')),
    ]);
    expect(find.text('Zum Kurs Englisch'), findsOneWidget);
    await t.tap(find.text('Zum Kurs Deutsch'));
    expect(opened, ['D']);
    await pump(const []);
    expect(find.textContaining('Zum Kurs'), findsNothing);
  });
}
