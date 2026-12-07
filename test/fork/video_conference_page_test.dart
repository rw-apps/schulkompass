import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/school_apps.dart';
import 'package:lanis/fork/ui/more/video_conference_page.dart';
import 'package:lanis/fork/video_conference.dart';
import 'package:liblanis/liblanis.dart';

class _NoSession implements LanisSession {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

Widget app(Widget w) => MaterialApp(
  locale: const Locale('de'),
  localizationsDelegates: ForkL10n.localizationsDelegates,
  supportedLocales: ForkL10n.supportedLocales,
  home: w,
);

const vk = SchoolApp(
  name: 'Videokonferenz',
  link: 'videokonferenz.php',
  folder: 'Organisation',
);

void main() {
  final de = forkL10nFor('de');
  final rooms = parseVideoRooms(
    File('test/fork/fixtures/video_conference.html').readAsStringSync(),
  )!;

  testWidgets('offener Raum: Betreten folgt dem Link des Raums', (t) async {
    final asked = <String>[];
    final never = Completer<Uri?>();
    await t.pumpWidget(
      app(
        VideoConferencePage(
          app: vk,
          session: _NoSession(),
          load: () async => rooms,
          loadOpen: () async => ['r1'],
          joinTarget: (j) {
            asked.add(j);
            return never.future;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(de.videoRunning), findsOneWidget);
    await t.tap(find.text(de.videoJoin));
    await t.pump();
    expect(asked, ['videokonferenz.php?a=goto&b=join&room=abc123']);
    // Während des Auflösens kein zweites Betreten.
    await t.tap(find.text(de.videoJoin));
    await t.pump();
    expect(asked.length, 1);
  });

  testWidgets('Seite nicht lesbar: Hinweis mit Weg ins Portal', (t) async {
    await t.pumpWidget(
      app(
        VideoConferencePage(
          app: vk,
          session: _NoSession(),
          load: () async => null,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(de.videoUnreadable), findsOneWidget);
    expect(find.text(de.videoInPortal), findsOneWidget);
  });

  testWidgets('Takt: Liste des Portals öffnet einen Raum', (t) async {
    final closed = [for (final r in rooms) r.withOpen(false)];
    var open = <String>[];
    await t.pumpWidget(
      app(
        VideoConferencePage(
          app: vk,
          session: _NoSession(),
          load: () async => closed,
          loadOpen: () async => open,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(de.videoNoneRunning), findsOneWidget);
    open = ['r2'];
    await t.pump(const Duration(seconds: 16));
    await t.pumpAndSettle();
    expect(find.text(de.videoRunning), findsOneWidget);
    expect(find.text(de.videoJoin), findsOneWidget);
  });
}
