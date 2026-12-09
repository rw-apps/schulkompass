import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';

import 'package:lanis/applets/conversations/chat_pages.dart'
    show ConversationChatPage;

import '../../name_repair.dart' show NameRepairs;
import '../../l10n/l10n.dart';
import '../login_errors.dart';
import '../kit.dart';
import '../nav.dart';
import '../live/family.dart';
import '../../absence/absence_view.dart' show AbsencePage;
import '../live/absence_live.dart';
import '../live/live_data.dart';
import 'compose_model.dart';
import 'combined_messages.dart';
import 'compose_page.dart';
import 'course_links.dart';
import '../courses/live_courses_page.dart' show coursesOfTeacher;
import 'messages_page.dart';

/// „Nachrichten“ mit echten Daten. Lesen und Antworten laufen über die
/// bewährte Unterhaltungsseite der bisherigen Ansicht (ConversationChatPage),
/// neu ist die Liste und das Schreiben in drei Schritten (ComposePage).
class LiveMessagesPage extends ConsumerWidget {
  const LiveMessagesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LiveGate(
      needsTimetable: false,
      builder: (context, s) {
        final k = Kit.of(context);
        final t = context.t;
        final me = FamilyData.of(
          context,
        ).where((m) => identical(m.snapshot, s)).firstOrNull;
        // Ohne Portal-Postfach oder bei Portalfehler: Elternadressen dieses
        // Kindes trotzdem zeigen (combined_messages.dart, Prüfbefund
        // 03.12.26); ohne Adresse bleibt es bei der bisherigen Anzeige.
        Widget orMail(Widget base, MessagesPage page) => me == null
            ? base
            : MailAwareMessages(
                base: base,
                page: page,
                members: [me],
                portal: const [],
                onOpenPortal: (_) async {},
              );
        if (!s.offers('nachrichten.php')) {
          // Ohne Postfach trotzdem die Krankmeldungen zeigen (Prüfung
          // 05.11.26: sie fehlten sonst ganz).
          final reports = absenceReportsOf(s, DateTime.now(), t);
          final page = MessagesPage(
            items: const [],
            reports: reports,
            onOpenReports: () =>
                pushFullScreen<void>(context, (_) => const AbsencePage()),
          );
          if (reports.isNotEmpty) return orMail(page, page);
          return orMail(
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Sp.xl),
                child: Text(t.noMessagesOffered, style: k.meta),
              ),
            ),
            page,
          );
        }
        if (s.conversations.failed) {
          final reason = withReason(t, t.messagesFailed, s.conversations.error);
          return orMail(
            LiveMessage(
              text: reason,
              style: k.meta,
              action: TextButton(
                onPressed: s.refresh,
                child: Text(t.retry, style: k.link),
              ),
            ),
            MessagesPage(
              items: const [],
              notes: [reason],
              onRefresh: s.refresh,
            ),
          );
        }
        // Ohne Familie (me == null) gilt der kontenübergreifende Stand.
        final entries = s.conversations.content ?? const <OverviewEntry>[];
        final items = [
          for (final e in entries)
            if (!e.hidden)
              MessageItem(
                id: e.id,
                subject: e.title,
                sender: NameRepairs.global.apply(
                  e.fullName,
                  account: me?.accountId,
                ),
                date: e.date,
                unread: e.unread,
              ),
        ];
        // Über den gemeinsamen Lader: Fehler landen im Feed („Erneut
        // versuchen“) statt unbehandelt, und kein zweiter Durchgang läuft
        // parallel (Prüfbefund 17.10.26).
        final reload = s.refreshMessages;
        Future<void> open(MessageItem m) async {
          final kz = entries.where((e) => e.id == m.id).firstOrNull?.shortName;
          await pushInTab<void>(
            context,
            (c) => ConversationChatPage(
              id: m.id,
              title: m.subject,
              // Rahmen des Kontos mitgeben (Nachprüfung 09.12.26): Der
              // Routen-Kontext liegt außerhalb von scope(); ohne member
              // öffnete die Kursseite eines nicht aktiven Kontos mit der
              // Sitzung des aktiven (liveCourseDetail liest ref).
              header: CourseLinks(
                courses: coursesOfTeacher(c, s, kz, member: me),
              ),
            ),
          );
          await reload();
        }

        final page = MessagesPage(
          // Krankmeldungen über dem Postfach (Wunsch 05.11.26).
          reports: absenceReportsOf(
            s,
            DateTime.now(),
            t,
            colorIndex: me?.colorIndex ?? 0,
          ),
          onOpenReports: () =>
              pushFullScreen<void>(context, (_) => const AbsencePage()),
          items: items,
          loading: s.conversations.content == null,
          onRefresh: reload,
          onOpen: open,
          // Eingabe-Seite über der ganzen App (nav.dart, pushFullScreen).
          onCompose: () => pushFullScreen<bool>(
            context,
            (_) => ComposePage(
              candidates: candidatesFrom(
                s.lessons.content ?? const [],
                ownNames: s.ownNames,
              ),
              onNameTeacher: s.nameTeacher,
              backend: portalBackend(ref),
            ),
          ),
        );
        // Elternadressen dieses Kindes (combined_messages.dart); ohne
        // Familie (me == null) fehlt das Konto, dann bleibt es beim Portal.
        if (me == null) return page;
        final now = DateTime.now();
        return MailAwareMessages(
          page: page,
          members: [me],
          portal: [
            for (final (n, e) in entries.where((e) => !e.hidden).indexed)
              (time: messageTimeOf(e.date, now), item: items[n], member: me),
          ],
          onOpenPortal: (r) => open(r.item),
        );
      },
    );
  }
}

/// Zeitpunkt aus dem Datum des Portals für die Reihenfolge über mehrere
/// Konten: „14.10.2026 13:27“, „heute 08:12“, „gestern 17:40“; unlesbar =
/// ganz ans Ende. Ursache: Jedes Konto liefert seine Liste schon sortiert,
/// gemischt muss die App selbst ordnen.
DateTime messageTimeOf(String date, DateTime now) {
  final s = date.trim().toLowerCase();
  final hm = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(s);
  final h = hm == null ? 0 : int.parse(hm[1]!);
  final m = hm == null ? 0 : int.parse(hm[2]!);
  final d = RegExp(r'(\d{1,2})\.(\d{1,2})\.(\d{4})').firstMatch(s);
  if (d != null) {
    return DateTime(int.parse(d[3]!), int.parse(d[2]!), int.parse(d[1]!), h, m);
  }
  if (s.startsWith('heute'))
    return DateTime(now.year, now.month, now.day, h, m);
  if (s.startsWith('gestern')) {
    return DateTime(now.year, now.month, now.day - 1, h, m);
  }
  return DateTime(1970);
}

/// „Nachrichten“ für alle Kinder (FamilySwitch, „Alle“): die Unterhaltungen
/// aller Konten in einer Liste, neueste zuerst, jede mit Punkt und Namen
/// ihres Kindes. Öffnen und Schreiben laufen im Rahmen des jeweiligen
/// Kontos (FamilyMember.scope) – die Antwort geht also von dem Konto aus,
/// dem die Unterhaltung gehört.
class LiveAllMessagesPage extends StatelessWidget {
  const LiveAllMessagesPage({super.key, required this.members});

  final List<FamilyMember> members;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final withMessages = [
      for (final m in members)
        if (m.snapshot.offers('nachrichten.php')) m,
    ];
    final owner = <String, FamilyMember>{};
    final rows = <(DateTime, MessageItem, FamilyMember)>[];
    for (final m in withMessages) {
      for (final e
          in m.snapshot.conversations.content ?? const <OverviewEntry>[]) {
        if (e.hidden) continue;
        final key = '${m.accountId}|${e.id}';
        owner[key] = m;
        rows.add((
          messageTimeOf(e.date, now),
          MessageItem(
            id: key,
            subject: e.title,
            sender: NameRepairs.global.apply(e.fullName, account: m.accountId),
            date: e.date,
            unread: e.unread,
            kidName: kidLabel(m.snapshot),
            kidColor: m.colorIndex,
          ),
          m,
        ));
      }
    }
    rows.sort((a, b) => b.$1.compareTo(a.$1));
    Future<void> refreshAll() async {
      for (final m in withMessages) {
        await m.snapshot.refreshMessages();
      }
    }

    Future<void> open(MessageItem item) async {
      final m = owner[item.id];
      if (m == null) return;
      final id = item.id.substring(item.id.indexOf('|') + 1);
      final kz = (m.snapshot.conversations.content ?? const <OverviewEntry>[])
          .where((e) => e.id == id)
          .firstOrNull
          ?.shortName;
      await pushInTab<void>(
        context,
        (c) => m.scope(
          ConversationChatPage(
            id: id,
            title: item.subject,
            header: CourseLinks(
              courses: coursesOfTeacher(c, m.snapshot, kz, member: m),
            ),
          ),
        ),
      );
      await m.snapshot.refreshMessages();
    }

    // Krankmeldungen aller Elternkonten (Wunsch 05.11.26); jede Zeile öffnet
    // die Krankmeldung IHRES Kontos (FamilyMember.scope).
    final page = MessagesPage(
      reports: [
        for (final m in members)
          ...absenceReportsOf(
            m.snapshot,
            now,
            context.t,
            colorIndex: m.colorIndex,
            onTap: () => pushFullScreen<void>(
              context,
              (_) => m.scope(const AbsencePage()),
            ),
          ),
      ],
      items: [for (final r in rows) r.$2],
      loading: withMessages.any(
        (m) => m.snapshot.conversations.content == null,
      ),
      onRefresh: refreshAll,
      onOpen: open,
      onCompose: withMessages.isEmpty
          ? null
          : () async {
              final m = withMessages.length == 1
                  ? withMessages.single
                  : await pickFamilyMember(
                      context,
                      withMessages,
                      title: context.t.writeForWhom,
                    );
              if (m == null || !context.mounted) return;
              await pushFullScreen<bool>(
                context,
                (_) => m.scope(
                  Consumer(
                    builder: (c, ref, _) => ComposePage(
                      candidates: candidatesFrom(
                        m.snapshot.lessons.content ?? const [],
                        ownNames: m.snapshot.ownNames,
                      ),
                      onNameTeacher: m.snapshot.nameTeacher,
                      backend: portalBackend(ref),
                    ),
                  ),
                ),
              );
            },
    );
    // Mit Elternadressen gemischt (combined_messages.dart); alle Kinder,
    // auch ohne Postfach im Portal – die Adresse hängt nicht daran.
    return MailAwareMessages(
      page: page,
      members: members,
      showKids: true,
      portal: [for (final r in rows) (time: r.$1, item: r.$2, member: r.$3)],
      onOpenPortal: (r) => open(r.item),
    );
  }
}
