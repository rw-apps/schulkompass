import 'package:flutter/material.dart';
import 'package:liblanis/liblanis.dart';

import '../../courses_scan.dart' show examsOfPage;
import '../../exams.dart';
import '../../l10n/l10n.dart';
import '../../course_seen.dart' show fileSeenId;
import '../kid_chips.dart';
import '../kit.dart';
import '../link_text.dart';
import '../pinned_page.dart';
import '../segments.dart';
import '../today/today_model.dart' show WeekItem;
import '../today/today_page.dart' show dayDiff, relativeDay;
import 'course_detail_model.dart';
import '../../l10n/slot_text.dart';

/// Was die Kursseite außer der Kursmappe braucht – aus „Heute“/„Kalender“
/// schon geladen (LiveSnapshot), damit die Seite nichts doppelt abfragt.
class CourseContext {
  const CourseContext({
    required this.title,
    required this.fullName,
    required this.teachers,
    this.kidColor = 0,
    this.nextLesson,
    this.calendarExams = const [],
    this.openHomework,
    this.lastMessages = const {},
    this.extraOffer = false,
  });

  /// „Englisch“ und „Englisch 07 b“.
  final String title;
  final String fullName;

  /// Kürzel → ausgeschriebener Name, in der Reihenfolge des Portals.
  final List<(String kuerzel, String name)> teachers;

  /// Farbe des Kindes (kid_colors.dart) für „Als Nächstes“ und die
  /// Anwesenheit. Ursache (Prüfung 20.10.26): Fest k.kid(0) – die Seite
  /// eines zweiten Kindes trug die Farbe des ersten.
  final int kidColor;
  final ({DateTime day, String slot, String start, String end, String? room})?
  nextLesson;

  /// Arbeiten aus dem Schulkalender (weekItemsFromCalendar); welche zu
  /// diesem Fach gehören, entscheidet nextExamOfSubject (exams.dart).
  final List<WeekItem> calendarExams;

  /// Einträge (CurrentEntry.entryID) mit offener Hausaufgabe nach
  /// homeworkLists (homework_ledger.dart) – dieselbe Einteilung wie die
  /// Hausaufgabenliste, das Zeichen am Reiter und Heute. Null (Tests,
  /// Vorschau): nur die Marke des Portals.
  ///
  /// Ursache (Prüfung 20.10.26): Die Kursseite las nur die Marke des
  /// Portals. In der App Abgehaktes (bei Elternkonten immer so) blieb hier
  /// offen, und ältere Einträge zählten als offen, obwohl die Liste nur den
  /// neuesten je Kurs führt.
  final Set<String>? openHomework;

  bool homeworkOpen(CurrentEntry e) {
    final h = e.homework;
    if (h == null) return false;
    return openHomework?.contains(e.entryID) ?? !h.homeWorkDone;
  }

  /// Kürzel → neueste Unterhaltung mit dieser Lehrkraft (Datum wie im
  /// Portal, Öffnen).
  final Map<String, (String date, VoidCallback open)> lastMessages;
  final bool extraOffer;
}

/// Kursseite der neuen Oberfläche (Entwurf 3, abgenommen 17.10.26).
///
/// Ursache: Die übernommene Lanis-Seite (CourseOverviewAnsicht) war für
/// Eltern unübersichtlich – drei Reiter, alle Stunden offen untereinander.
/// Jetzt: getrennte Bereiche mit eigenem Kopf, Verlauf zugeklappt und nach
/// Themen gegliedert (groupHistory), dazu „Als Nächstes“ aus Plan und
/// Kalender. Grenze: Hausaufgaben abhaken und Abgaben hochladen bleiben
/// Schülerkonten vorbehalten und laufen über die bisherigen Seiten
/// ([onOpenUpload]); Elternkonten sehen nur den Stand.
class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({
    super.key,
    required this.course,
    required this.load,
    this.onWrite,
    this.onOpenFile,
    this.onShareFile,
    this.onSaveFile,
    this.onOpenLink,
    this.takeNew,
    this.onOpenUpload,
    this.onOpenAbsences,
  });

  /// Seite „Abwesenheiten“ für dieses Fach (Entschuldigen); null = ohne.
  final VoidCallback? onOpenAbsences;

  final CourseContext course;

  /// Lädt die Kursmappe; [firstHalf] = 1. Halbjahr (Portal „&halb=1“).
  final Future<DetailedLesson> Function({required bool firstHalf}) load;
  final void Function(String kuerzel)? onWrite;
  final void Function(FileInfo file)? onOpenFile;

  /// Menü an der Datei (Wunsch 09.12.26): Teilen und Speichern gab es nur
  /// in der alten Ansicht (file_operations.dart showFileModal). null = der
  /// Punkt fehlt im Menü.
  final void Function(FileInfo file)? onShareFile;
  final void Function(FileInfo file)? onSaveFile;

  /// Webadresse aus Eintrag oder Hausaufgabe öffnen (safeLaunchUrl).
  final void Function(Uri url)? onOpenLink;

  /// Einmal je Seite mit den Einträgen des laufenden Halbjahrs: liefert die
  /// noch nicht gesehenen und merkt alle als gesehen (course_seen.dart).
  final Set<String> Function(List<String> entryIds)? takeNew;
  final void Function(LessonUpload upload)? onOpenUpload;

  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  DetailedLesson? _data;
  bool _failed = false;
  bool _firstHalf = false;

  /// Halbjahr-Umschalter nur, wenn das Portal ein 1. Halbjahr anbietet
  /// (semester1URL beim Laden des laufenden Halbjahrs).
  bool _hasFirstHalf = false;

  /// Aufgeklappte Themen, je topicGroupKey (Titel + erster Tag).
  final _open = <String>{};

  /// Neue Einträge und Dateien dieses Besuchs ([CourseDetailPage.takeNew],
  /// IDs wie course_seen.dart). Bleiben markiert, solange die Seite offen
  /// ist – auch nach Neuladen.
  Set<String> _new = const {};
  bool _tookNew = false;

  /// Nummer der jüngsten Anfrage. Ursache (Prüfbefund 17.10.26): Wechselte
  /// man schnell zwischen den Halbjahren, konnte die langsamere, ältere
  /// Antwort zuletzt eintreffen und unter dem falschen Halbjahr stehen.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _fetch(clear: true);
  }

  /// [clear]: Inhalt sofort leeren (Halbjahr gewechselt). Beim Ziehen zum
  /// Aktualisieren bleibt der alte Stand stehen, bis der neue da ist – und
  /// auch, wenn das Laden scheitert.
  Future<void> _fetch({bool clear = false}) async {
    final id = ++_request;
    final firstHalf = _firstHalf;
    setState(() {
      _failed = false;
      if (clear) _data = null;
    });
    try {
      final d = await widget.load(firstHalf: firstHalf);
      if (!mounted || id != _request) return;
      setState(() {
        _data = d;
        if (clear) _open.clear();
        if (!firstHalf) _hasFirstHalf = d.semester1URL != null;
        // Bei jedem Laden des laufenden Halbjahrs: Neues dazunehmen und
        // als gesehen merken; die Marken bleiben für den ganzen Besuch.
        // Ursache (Nachprüfung 09.12.26): Nur beim ersten Laden gefragt,
        // galt per Ziehen Nachgeladenes beim nächsten Besuch als neu.
        if (!firstHalf && widget.takeNew != null) {
          _new = {
            ..._new,
            ...widget.takeNew!([
              for (final e in d.history) ...[
                e.entryID,
                for (final f in e.files) fileSeenId(e.entryID, f.name),
              ],
            ]),
          };
          // Themen mit Neuem beim ersten Laden aufklappen, sonst sähe man
          // es nicht.
          if (!_tookNew) {
            _tookNew = true;
            for (final g in groupHistory(
              d.history,
              noTopic: context.t.noTopic,
            )) {
              if (g.entries.any(_actions.isNew)) _open.add(topicGroupKey(g));
            }
          }
        }
      });
    } catch (_) {
      if (!mounted || id != _request) return;
      setState(() => _failed = _data == null);
    }
  }

  EntryActions get _actions => EntryActions(
    open: widget.onOpenFile,
    share: widget.onShareFile,
    save: widget.onSaveFile,
    link: widget.onOpenLink,
    fresh: _new,
  );

  void _half(bool first) {
    if (first == _firstHalf) return;
    _firstHalf = first;
    _fetch(clear: true);
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final c = widget.course;
    final f = k.plainTone;
    final d = _data;

    // Zurück, Fach und Halbjahr fest (PinnedPage, Rückmeldung 21.10.26).
    // Ohne Pillen eigener Pfeil (PinnedPage.leading: hoch darüber, quer
    // links neben dem Fach); mit Pillen steht er dort (BackInChips).
    final back = BackInChips.of(context)
        ? null
        : IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back, color: k.p.ink),
            tooltip: t.back,
          );
    final header = <Widget>[
      _Header(course: c, tone: f),
      if (_hasFirstHalf) ...[
        const SizedBox(height: Sp.m),
        PillSegments(
          labels: [t.semester1, t.semester2],
          selected: _firstHalf ? 0 : 1,
          onChanged: (i) => _half(i == 0),
          bg: f.bg,
          ink: f.ink,
        ),
      ],
    ];
    final children = <Widget>[];

    if (d == null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: Sp.xl),
          child: _failed
              ? Column(
                  children: [
                    Text(t.courseLoadFailed, style: k.meta),
                    TextButton(
                      onPressed: () => _fetch(clear: true),
                      child: Text(t.retry, style: k.link),
                    ),
                  ],
                )
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    } else {
      children.addAll(_blocks(context, k, t, d, f));
    }

    return Scaffold(
      backgroundColor: k.p.bg,
      body: PinnedPage(
        headerPadding: const EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, Sp.xs),
        bodyPadding: const EdgeInsets.fromLTRB(Sp.page, 0, Sp.page, Sp.xl),
        onRefresh: _fetch,
        leading: back,
        header: header,
        children: children,
      ),
    );
  }

  List<Widget> _blocks(
    BuildContext context,
    Kit k,
    ForkL10n t,
    DetailedLesson d,
    PlainTone f,
  ) {
    final c = widget.course;
    final now = DateTime.now();
    final out = <Widget>[];

    // ---- Als Nächstes (nur im laufenden Halbjahr) -----------------------
    if (!_firstHalf && !c.extraOffer) {
      final lines = <Widget>[];
      final n = c.nextLesson;
      if (n != null) {
        lines.add(
          _Line(
            icon: Icons.schedule,
            color: k.kid(c.kidColor).accent,
            title: '${relativeDay(t, n.day, now)} · ${slotText(t, n.slot)}',
            meta: [
              if (n.start.isNotEmpty) '${n.start}–${n.end}',
              if (n.room != null) n.room!,
            ].join(' · '),
          ),
        );
      }
      // Nächste Arbeit nach der gemeinsamen Regel (exams.dart): Kursmappe
      // dieser Seite zuerst, sonst der Schulkalender.
      final e = nextExamOfSubject(
        subject: c.title,
        folder: examsOfPage('', c.title, d, now),
        calendar: c.calendarExams,
        now: now,
      );
      if (e != null) {
        lines.add(
          _Line(
            icon: Icons.edit_note,
            color: k.p.cancel.ink,
            title: e.title,
            titleColor: k.p.cancel.ink,
            meta: [
              formatDate(t, t.dateShort, e.day),
              t.inDays(dayDiff(now, e.day)),
              ?e.detail,
              e.fromCalendar ? t.fromSchoolCalendar : t.fromCourseFolder,
            ].join(' · '),
          ),
        );
      }
      for (final u in openUploads(d.history)) {
        lines.add(
          _Line(
            icon: Icons.upload_file,
            color: k.p.todo.strong,
            title: t.uploadTitle(u.name),
            meta: [
              if (u.date != null && u.date!.isNotEmpty) t.uploadUntil(u.date!),
              u.uploaded == null || u.uploaded!.isEmpty
                  ? t.uploadNotYet
                  : t.uploadDone(u.uploaded!),
            ].join(' · '),
            metaColor: k.p.todo.strong,
            onTap: widget.onOpenUpload == null
                ? null
                : () => widget.onOpenUpload!(u),
          ),
        );
      }
      out.add(
        _Block(
          icon: Icons.upcoming_outlined,
          tint: k.kid(c.kidColor).tint,
          ink: k.kid(c.kidColor).onTint,
          title: t.blockNext,
          children: lines.isEmpty
              ? [Text(t.nothingNext, style: k.meta)]
              : _divided(k, lines),
        ),
      );
    }

    // ---- Lehrkraft ------------------------------------------------------
    if (c.teachers.isNotEmpty) {
      final shown = c.teachers.take(3).toList();
      final teach = k.plainTone;
      out.add(
        _Block(
          icon: Icons.person_outline,
          tint: teach.bg,
          ink: teach.ink,
          title: c.teachers.length == 1 ? t.blockTeacher : t.blockTeachers,
          children: [
            for (final (i, (kz, name)) in shown.indexed) ...[
              if (i > 0) const SizedBox(height: Sp.m),
              _TeacherRow(
                name: name,
                tone: teach,
                last: c.lastMessages[kz],
                onWrite: widget.onWrite == null
                    ? null
                    : () => widget.onWrite!(kz),
              ),
            ],
            if (c.teachers.length > shown.length) ...[
              const SizedBox(height: Sp.s),
              Text(
                t.moreTeachers(c.teachers.length - shown.length),
                style: k.planMeta(k.p.muted),
              ),
            ],
          ],
        ),
      );
    }

    // ---- Anwesenheit ----------------------------------------------------
    final counts = attendanceCounts(d.attendances);
    final absent = absentEntries(d.history);
    if (counts != null || absent.isNotEmpty) {
      final pres = k.plainTone;
      out.add(
        _Block(
          icon: Icons.fact_check_outlined,
          tint: pres.bg,
          ink: pres.ink,
          title: t.blockAttendance,
          trailing: counts != null && counts.missing > 0
              ? t.missingShort(counts.missing)
              : null,
          children: [
            if (counts != null) ...[
              _AttendanceBar(counts: counts, kidColor: c.kidColor),
              const SizedBox(height: Sp.s),
              Text(
                t.attendanceLine(
                  counts.present,
                  counts.excused,
                  counts.missing,
                ),
                style: k.planMeta(k.p.ink),
              ),
            ],
            if (absent.isNotEmpty)
              Text(
                t.absentOn(
                  [
                    for (final e in absent.take(6))
                      [
                        if (e.topicDate != null)
                          formatDate(t, t.dateShort, e.topicDate!),
                        if (e.presence != null) e.presence!.trim(),
                      ].join(' '),
                  ].join(', '),
                ),
                // Rot nur bei echtem Fehlen (wie _AbsentLine, 09.12.26).
                style: k.planMeta(
                  absent.any((e) => presenceIsMissing(e.presence ?? ''))
                      ? k.p.cancel.ink
                      : k.p.muted,
                ),
              ),
            if (absent.isNotEmpty && widget.onOpenAbsences != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: widget.onOpenAbsences,
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: Icon(
                    Icons.chevron_right,
                    size: Sz.icon,
                    color: k.p.onNavSelected,
                  ),
                  label: Text(t.absenceOpenLink, style: k.link),
                ),
              ),
          ],
        ),
      );
    }

    // ---- Verlauf --------------------------------------------------------
    final groups = groupHistory(d.history, noTopic: t.noTopic);
    out.add(
      _Block(
        icon: Icons.timeline,
        tint: f.bg,
        ink: f.ink,
        title: t.blockHistory,
        trailing: d.history.isEmpty
            ? null
            : '${t.lessonsCount(d.history.length)} · '
                  '${t.topicsCount(groups.length)}',
        children: d.history.isEmpty
            ? [_Empty(text: t.historyEmptyText, title: t.historyEmptyTitle)]
            : [
                for (final (i, g) in groups.indexed)
                  _TopicGroupView(
                    group: g,
                    isOpen: widget.course.homeworkOpen,
                    tone: f,
                    first: i == 0,
                    open: _open.contains(topicGroupKey(g)),
                    onToggle: () => setState(() {
                      final key = topicGroupKey(g);
                      if (!_open.remove(key)) _open.add(key);
                    }),
                    actions: _actions,
                  ),
              ],
      ),
    );

    // ---- Material -------------------------------------------------------
    final files = allFiles(d.history);
    if (files.isNotEmpty) {
      final mat = k.plainTone;
      out.add(
        _Block(
          icon: Icons.folder_open_outlined,
          tint: mat.bg,
          ink: mat.ink,
          title: t.blockMaterial,
          trailing: t.filesCount(files.length),
          children: [
            // Gleiche Zeilen wie im Eintrag (Entwurf 09.12.26), mit dem Tag
            // der Stunde vor Art und Größe.
            for (final (file, day) in files)
              FileRow(
                file: file,
                actions: _actions,
                lead: day == null ? null : formatDate(t, t.dateShort, day),
              ),
          ],
        ),
      );
    }

    // ---- Leistungen / Leistungskontrollen -------------------------------
    final marks = k.plainTone;
    if (d.marks.isNotEmpty) {
      out.add(
        _Block(
          icon: Icons.grading_outlined,
          tint: marks.bg,
          ink: marks.ink,
          title: t.blockMarks,
          children: [
            for (final m in d.marks)
              ValueRow(
                name: m.name,
                note: [
                  m.date,
                  ?m.comment,
                ].where((s) => s.isNotEmpty).join(' · '),
                value: m.mark,
              ),
          ],
        ),
      );
    }
    if (examSections(d.exams).isNotEmpty) {
      out.add(
        _Block(
          icon: Icons.event_note_outlined,
          tint: marks.bg,
          ink: marks.ink,
          title: t.blockExams,
          children: [
            for (final (i, s) in examSections(d.exams).indexed) ...[
              if (s.title.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(
                    top: i == 0 ? 0 : Sp.m,
                    bottom: Sp.xs,
                  ),
                  child: Text(upperFor(t, s.title), style: k.dateCaps),
                ),
              for (final l in s.lines)
                _ExamRow(
                  // Ohne Wochentag, mit kurzem Jahr, wenn es nicht das laufende
                  // ist („2.11.“, „8.3.27“) – passt in die schmale Spalte.
                  date: l.date == null
                      ? null
                      : formatDate(t, t.dateDayMonth, l.date!) +
                            (l.date!.year == now.year
                                ? ''
                                : (l.date!.year % 100).toString().padLeft(
                                    2,
                                    '0',
                                  )),
                  text: l.text,
                  past: l.date != null && dayDiff(now, l.date!) < 0,
                ),
            ],
          ],
        ),
      );
    }
    return out;
  }

  List<Widget> _divided(Kit k, List<Widget> lines) => [
    for (final (i, l) in lines.indexed) ...[
      if (i > 0) Divider(color: k.p.line, height: Sp.xl),
      l,
    ],
  ];
}

/// Symbol nach Dateiendung.
IconData fileIcon(String? name) {
  final ext = (name ?? '').split('.').last.toLowerCase();
  return switch (ext) {
    'pdf' => Icons.picture_as_pdf_outlined,
    'jpg' ||
    'jpeg' ||
    'png' ||
    'gif' ||
    'heic' ||
    'webp' => Icons.image_outlined,
    'mp3' || 'm4a' || 'wav' => Icons.audio_file_outlined,
    'mp4' || 'mov' => Icons.video_file_outlined,
    _ => Icons.description_outlined,
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.course, required this.tone});

  final CourseContext course;
  final PlainTone tone;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final c = course;
    final sub = [c.fullName, if (c.extraOffer) t.withoutGrades].join(' · ');
    return Container(
      padding: const EdgeInsets.all(Sp.lx),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(Rad.card),
      ),
      child: Row(
        children: [
          Container(
            width: Sz.avatar + Sp.xs,
            height: Sz.avatar + Sp.xs,
            decoration: BoxDecoration(
              color: k.p.card,
              borderRadius: BorderRadius.circular(Rad.row + Sp.xs),
            ),
            child: Icon(subjectIconFor(c.title), color: tone.ink),
          ),
          const SizedBox(width: Sp.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    c.title,
                    maxLines: 1,
                    style: k.pageTitle.copyWith(color: tone.ink),
                  ),
                ),
                Text(sub, style: k.planMeta(tone.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bereich als eigene Karte mit Schatten und farbigem Kopf (Entwurf 3).
class _Block extends StatelessWidget {
  const _Block({
    required this.icon,
    required this.tint,
    required this.ink,
    required this.title,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final Color tint;
  final Color ink;
  final String title;
  final String? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Container(
      margin: const EdgeInsets.only(top: Sp.l),
      decoration: BoxDecoration(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.box),
        boxShadow: k.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.l,
              vertical: Sp.m,
            ),
            color: tint,
            child: Row(
              children: [
                Icon(icon, size: Sz.navIcon, color: ink),
                const SizedBox(width: Sp.s),
                Expanded(child: Text(title, style: k.planSubject(ink))),
                // Einzeilig, notfalls verkleinert („5 Stunden · 3 Themen“
                // brach sonst unter den Titel, Bildschirmfoto 17.10.26).
                if (trailing != null)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        trailing!,
                        maxLines: 1,
                        style: k.planMeta(ink),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.l, Sp.m, Sp.l, Sp.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.color,
    required this.title,
    required this.meta,
    this.titleColor,
    this.metaColor,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String meta;
  final Color? titleColor;
  final Color? metaColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return InkWell(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: Sz.navIcon, color: color),
          const SizedBox(width: Sp.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: k.planSubject(titleColor ?? k.p.ink)),
                if (meta.isNotEmpty)
                  Text(meta, style: k.planMeta(metaColor ?? k.p.muted)),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right, size: Sz.icon, color: k.p.muted),
        ],
      ),
    );
  }
}

class _TeacherRow extends StatelessWidget {
  const _TeacherRow({
    required this.name,
    required this.tone,
    this.last,
    this.onWrite,
  });

  final String name;
  final PlainTone tone;
  final (String, VoidCallback)? last;
  final VoidCallback? onWrite;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w.characters.first.toUpperCase())
        .take(2)
        .join();
    return Row(
      children: [
        Container(
          width: Sz.avatar - Sp.xs,
          height: Sz.avatar - Sp.xs,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: tone.bg, shape: BoxShape.circle),
          child: Text(initials, style: k.planTeacher(tone.ink)),
        ),
        const SizedBox(width: Sp.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: k.planSubject(k.p.ink),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (last != null)
                InkWell(
                  onTap: last!.$2,
                  child: Text(t.lastMessageOn(last!.$1), style: k.link),
                ),
            ],
          ),
        ),
        // Abstand zum Namen: Bei großer Schrift (Rundgang 04.12.26, 130 %)
        // stieß der Name sonst an den Knopf.
        if (onWrite != null) const SizedBox(width: Sp.s),
        if (onWrite != null)
          Material(
            color: k.p.strong,
            borderRadius: BorderRadius.circular(Rad.pill),
            child: InkWell(
              borderRadius: BorderRadius.circular(Rad.pill),
              onTap: onWrite,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Sp.m,
                  vertical: Sp.s,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.mail_outline,
                      size: Sz.icon,
                      color: k.p.onStrong,
                    ),
                    const SizedBox(width: Sp.xs),
                    Text(t.write, style: k.button(k.p.onStrong)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _AttendanceBar extends StatelessWidget {
  const _AttendanceBar({required this.counts, required this.kidColor});

  final AttendanceCounts counts;
  final int kidColor;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final parts = [
      (counts.present, k.kid(kidColor).accent),
      (counts.excused, k.p.change.dot),
      (counts.missing, k.p.cancel.dot),
    ].where((p) => p.$1 > 0).toList();
    if (parts.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(Rad.bar),
      child: SizedBox(
        height: Sz.dayBar,
        child: Row(
          children: [
            for (final (i, (n, color)) in parts.indexed) ...[
              if (i > 0) const SizedBox(width: Sp.xxs),
              // Container statt ColoredBox: ohne Kind wäre ColoredBox 0 breit.
              Expanded(
                flex: n,
                child: Container(color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TopicGroupView extends StatelessWidget {
  const _TopicGroupView({
    required this.group,
    required this.isOpen,
    required this.tone,
    required this.first,
    required this.open,
    required this.onToggle,
    required this.actions,
  });

  final TopicGroup group;
  final bool Function(CurrentEntry e) isOpen;
  final PlainTone tone;
  final bool first;
  final bool open;
  final VoidCallback onToggle;
  final EntryActions actions;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final from = group.from;
    final anyNew = group.entries.any(actions.isNew);
    final to = group.to;
    final openCount = group.entries.where(isOpen).length;
    // Zeitraum kurz ohne Wochentag („13.10.–15.10.“), sonst brach die Zeile.
    final range = from == null
        ? null
        : (to == null || dayDiff(from, to) == 0
              ? formatDate(t, t.dateShort, from)
              : '${formatDate(t, t.dateDayMonth, from)}–'
                    '${formatDate(t, t.dateDayMonth, to)}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!first) Divider(color: k.p.line, height: Sp.l),
        InkWell(
          onTap: onToggle,
          child: Row(
            children: [
              Container(
                width: Sp.xs,
                height: Sz.buttonSmall - Sp.s,
                decoration: BoxDecoration(
                  color: tone.ink,
                  borderRadius: BorderRadius.circular(Rad.bar),
                ),
              ),
              const SizedBox(width: Sp.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group.title, style: k.planSubject(k.p.ink)),
                    Text(
                      [
                        ?range,
                        t.lessonsCount(group.entries.length),
                      ].join(' · '),
                      style: k.planMeta(k.p.muted),
                    ),
                  ],
                ),
              ),
              if (anyNew) ...[
                NewMark(text: t.newMark),
                const SizedBox(width: Sp.xs),
              ],
              if (openCount > 0) ...[
                _Chip(
                  icon: Icons.menu_book_outlined,
                  text: t.openCount(openCount),
                  tone: k.p.todo,
                ),
                const SizedBox(width: Sp.xs),
              ],
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                size: Sz.navIcon,
                color: k.p.muted,
              ),
            ],
          ),
        ),
        if (open) ...[
          const SizedBox(height: Sp.m),
          for (final e in group.entries)
            _EntryCard(entry: e, homeworkOpen: isOpen(e), actions: actions),
        ],
      ],
    );
  }
}

/// Was ein Eintrag mit Dateien und Links tun kann, und welche Einträge neu
/// sind – gebündelt, damit Verlauf und Themen nicht fünf Parameter
/// durchreichen.
class EntryActions {
  const EntryActions({
    this.open,
    this.share,
    this.save,
    this.link,
    this.fresh = const {},
  });

  final void Function(FileInfo)? open;
  final void Function(FileInfo)? share;
  final void Function(FileInfo)? save;
  final void Function(Uri)? link;

  /// IDs (Eintrag oder fileSeenId), die bei diesem Besuch neu sind.
  final Set<String> fresh;

  bool get hasMenu => share != null || save != null;

  bool fileIsNew(CurrentEntry e, FileInfo f) =>
      fresh.contains(e.entryID) ||
      fresh.contains(fileSeenId(e.entryID, f.name));

  /// Eintrag neu – oder eine nachträglich angehängte Datei daran.
  bool isNew(CurrentEntry e) =>
      fresh.contains(e.entryID) || e.files.any((f) => fileIsNew(e, f));
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.homeworkOpen,
    required this.actions,
  });

  final CurrentEntry entry;

  /// Offen nach CourseContext.homeworkOpen; sonst als erledigt gezeigt.
  final bool homeworkOpen;
  final EntryActions actions;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final e = entry;
    final when = [
      if (e.topicDate != null) formatDate(t, t.dateShort, e.topicDate!),
      if (e.schoolHours != null && e.schoolHours!.trim().isNotEmpty)
        e.schoolHours!.trim(),
    ].join(' · ');
    final title = topicRest(e.topicTitle);
    final hw = e.homework;
    final presence = (e.presence ?? '').trim();
    final absent = absentEntries([e]).isNotEmpty;
    final isNew = actions.isNew(e);
    return Container(
      margin: const EdgeInsets.only(bottom: Sp.s, left: Sp.l),
      padding: const EdgeInsets.all(Sp.m),
      decoration: BoxDecoration(
        color: k.p.inset,
        borderRadius: BorderRadius.circular(Rad.row),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (when.isNotEmpty || isNew)
            Row(
              children: [
                Expanded(child: Text(upperFor(t, when), style: k.dateCaps)),
                if (isNew) NewMark(text: t.newMark),
              ],
            ),
          // Anwesenheit als Zeile, nicht als Pille neben den Dateien
          // (Rückmeldung 09.12.26: sah antippbar aus, Rot klang nach
          // „gefehlt“ auch bei einer Schulveranstaltung). Rot nur, was
          // CourseRules.missing als Fehlen zählt.
          if (absent) _AbsentLine(presence: presence),
          if (title != null)
            Text(title, style: k.rowSubject(k.p.ink, strong: true)),
          if (e.description != null && e.description!.trim().isNotEmpty)
            LinkText(
              e.description!.trim(),
              style: k.planMeta(k.p.muted),
              linkStyle: k.planMeta(k.p.onNavSelected),
              onOpen: actions.link,
            ),
          if (hw != null) ...[
            const SizedBox(height: Sp.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  homeworkOpen ? Icons.menu_book_outlined : Icons.check_circle,
                  size: Sz.icon,
                  color: homeworkOpen ? k.p.todo.strong : k.p.faint,
                ),
                const SizedBox(width: Sp.s),
                Expanded(
                  child: hw.description.trim().isEmpty
                      ? Text(
                          t.homeworkEntered,
                          style: homeworkOpen
                              ? k.boxStrong(k.p.todo)
                              : k.planMeta(k.p.faint),
                        )
                      : LinkText(
                          hw.description.trim(),
                          style: homeworkOpen
                              ? k.boxStrong(k.p.todo)
                              : k.planMeta(k.p.faint),
                          linkStyle: homeworkOpen
                              ? k.link
                              : k.planMeta(k.p.onNavSelected),
                          onOpen: actions.link,
                        ),
                ),
              ],
            ),
          ],
          for (final f in e.files)
            FileRow(file: f, actions: actions, isNew: actions.fileIsNew(e, f)),
        ],
      ),
    );
  }
}

/// „Nicht da: …“ unter dem Datum; rot nur bei Fehlen.
class _AbsentLine extends StatelessWidget {
  const _AbsentLine({required this.presence});
  final String presence;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final missing = presenceIsMissing(presence);
    final c = missing ? k.p.cancel.ink : k.p.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xxs),
      child: Row(
        children: [
          Icon(Icons.event_busy, size: Sz.iconSmall, color: c),
          const SizedBox(width: Sp.xs),
          Expanded(
            child: Text(context.t.absentStatus(presence), style: k.planMeta(c)),
          ),
        ],
      ),
    );
  }
}

/// Lesbarer Dateiname: ohne Endung, „_“ als Leerzeichen, „-“ nur zwischen
/// Buchstaben („arbeitsblatt-texte“ → „arbeitsblatt texte“, „02-12“
/// bleibt). Ursache (Rückmeldung 09.12.26): Lange Namen mit Bindestrichen
/// waren nach einer Zeile abgeschnitten und schwer zu lesen.
String fileTitle(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty) return '…';
  final ext = fileExtension(n);
  final base = ext.isEmpty ? n : n.substring(0, n.length - ext.length - 1);
  final out = base
      .replaceAll(RegExp(r'_+'), ' ')
      .replaceAll(RegExp(r'(?<=\p{L})-+(?=\p{L})', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out.isEmpty ? n : out;
}

/// Endung, wenn es eine ist: 1–5 Buchstaben/Ziffern nach dem letzten
/// Punkt, mit mindestens einem Buchstaben („mp3“, „7z“, nicht „2.3“),
/// nicht am Anfang. Ursache (Nachprüfung 09.12.26): „Kap. 3
/// Aufgaben“ ohne Endung wurde sonst zu „Kap“ mit Art „ 3 AUFGABEN“.
String fileExtension(String name) {
  final m = RegExp(
    r'(?<=.)\.((?=[0-9]*[A-Za-z])[A-Za-z0-9]{1,5})$',
  ).firstMatch(name);
  return m?.group(1) ?? '';
}

/// „PDF · 240 KB“ aus Endung und Größe des Portals („(240 KB)“).
String fileMeta(FileInfo f, {String? lead}) {
  final ext = fileExtension(f.name ?? '').toUpperCase();
  final size = (f.size ?? '').replaceAll(RegExp(r'[()]'), '').trim();
  return [?lead, ext, size].where((x) => x.isNotEmpty).join(' · ');
}

/// Datei als ganze Zeile (Entwurf 09.12.26, abgenommen): Art-Symbol,
/// lesbarer Name in bis zu zwei Zeilen, Art und Größe, rechts das Menü.
class FileRow extends StatelessWidget {
  const FileRow({
    super.key,
    required this.file,
    required this.actions,
    this.isNew = false,
    this.lead,
  });

  final FileInfo file;
  final EntryActions actions;
  final bool isNew;

  /// Zusatz vor der Art (Materialliste: Tag der Stunde).
  final String? lead;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final open = actions.open;
    return Padding(
      padding: const EdgeInsets.only(top: Sp.xs),
      child: Material(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.row),
        child: InkWell(
          borderRadius: BorderRadius.circular(Rad.row),
          onTap: open == null ? null : () => open(file),
          child: Padding(
            padding: EdgeInsets.only(
              left: Sp.s,
              top: Sp.s,
              bottom: Sp.s,
              right: actions.hasMenu ? 0 : Sp.s,
            ),
            child: Row(
              children: [
                Container(
                  width: Sz.avatar,
                  height: Sz.avatar,
                  decoration: BoxDecoration(
                    color: k.p.inset,
                    borderRadius: BorderRadius.circular(Rad.row),
                  ),
                  child: Icon(
                    fileIcon(file.name),
                    size: Sz.navIcon,
                    color: k.p.muted,
                  ),
                ),
                const SizedBox(width: Sp.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileTitle(file.name),
                        style: k.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        fileMeta(
                          file,
                          lead: [if (isNew) t.newFile, ?lead].join(' · '),
                        ),
                        style: k.planMeta(k.p.muted),
                      ),
                    ],
                  ),
                ),
                if (actions.hasMenu)
                  IconButton(
                    // Dateiname im Hinweis: Mehrere „Mehr“ wären für
                    // Vorleseprogramme nicht zu unterscheiden.
                    tooltip: '${t.fileMenu}: ${fileTitle(file.name)}',
                    onPressed: () => _menu(context),
                    icon: Icon(Icons.more_vert, color: k.p.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _menu(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    Widget item(BuildContext c, IconData i, String label, VoidCallback f) =>
        ListTile(
          leading: Icon(i, color: k.p.ink),
          title: Text(label, style: k.body),
          onTap: () {
            Navigator.pop(c);
            f();
          },
        );
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: k.p.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: Sp.m),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.l),
                child: Text(
                  fileTitle(file.name),
                  style: k.sheetTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Sp.l, 0, Sp.l, Sp.s),
                child: Text(fileMeta(file), style: k.meta),
              ),
              if (actions.open != null)
                item(
                  c,
                  Icons.open_in_new,
                  t.fileOpen,
                  () => actions.open!(file),
                ),
              if (actions.share != null)
                item(
                  c,
                  Icons.share_outlined,
                  t.fileShare,
                  () => actions.share!(file),
                ),
              if (actions.save != null)
                item(
                  c,
                  Icons.download_outlined,
                  t.fileSave,
                  () => actions.save!(file),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kleine Marke „NEU“ (Kursseite: Eintrag, Thema).
class NewMark extends StatelessWidget {
  const NewMark({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.s, vertical: Sp.xxs),
      decoration: BoxDecoration(
        color: k.p.strong,
        borderRadius: BorderRadius.circular(Rad.pill),
      ),
      child: Text(text, style: k.buttonTiny(k.p.onStrong)),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, this.tone});

  final IconData icon;
  final String text;
  final SignalTone? tone;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final ink = tone?.ink ?? k.p.muted;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone?.bg ?? k.p.card,
        borderRadius: BorderRadius.circular(Rad.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Sp.s,
          vertical: Sp.xxs + 1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: Sz.icon - Sp.xs, color: ink),
            const SizedBox(width: Sp.xs),
            Flexible(
              child: Text(
                text,
                style: k.planMeta(ink),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Zeile „Name / Notiz … Wert“ (Leistungen, Leistungskontrollen); auch in
/// der Notenübersicht (grades_view.dart), damit beide gleich aussehen.
class ValueRow extends StatelessWidget {
  const ValueRow({
    super.key,
    required this.name,
    required this.note,
    required this.value,
  });

  final String name;
  final String note;
  final String value;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: k.body),
                if (note.isNotEmpty) Text(note, style: k.planMeta(k.p.muted)),
              ],
            ),
          ),
          const SizedBox(width: Sp.m),
          // Begrenzt, damit ein langer Wert den Namen nicht auf eine Spalte
          // zusammendrückt (Bildschirmfoto 17.10.26, Leistungskontrollen).
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Sz.tileWidth),
            child: Text(
              value,
              style: k.planSubject(k.p.ink),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.m),
      child: Column(
        children: [
          Icon(
            Icons.auto_stories_outlined,
            size: Sz.avatar - Sp.xs,
            color: k.p.faint,
          ),
          const SizedBox(height: Sp.s),
          Text(title, style: k.planSubject(k.p.ink)),
          const SizedBox(height: Sp.xs),
          Text(text, style: k.meta, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Eine Leistungskontrolle: Datum vorn, Text daneben (umbrechend).
class _ExamRow extends StatelessWidget {
  const _ExamRow({required this.text, this.date, this.past = false});

  final String? date;
  final String text;
  final bool past;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final ink = past ? k.p.faint : k.p.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (date != null) ...[
            SizedBox(
              width: Sz.slotColumn + Sp.xl,
              child: Text(date!, style: k.planSubject(ink)),
            ),
            const SizedBox(width: Sp.s),
          ],
          Expanded(
            child: Text(text, style: k.body.copyWith(color: ink)),
          ),
        ],
      ),
    );
  }
}
