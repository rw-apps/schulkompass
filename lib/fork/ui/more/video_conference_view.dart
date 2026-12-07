import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../onboarding/onboarding_kit.dart' show OnbButton;
import '../../video_conference.dart';
import '../kit.dart';

/// Videokonferenz als eigene Ansicht (Entwurf 06.12.26, abgenommen
/// 07.12.26): oben, was gerade offen ist, mit „Raum betreten“; darunter
/// alle Lerngruppen mit Lehrkräften und offen/zu.
///
/// Ursache: Die Portalseite ist für große Bildschirme gebaut – im Handy
/// stehen Kopf, Menü und eine vierspaltige Tabelle, Lehrkräfte nur als
/// Kürzel hinter einem Knopf. Grenze: offen/zu wie die Liste des Portals
/// (video_conference.dart, sus_start.js); an einer laufenden Konferenz
/// noch nicht am Gerät gesehen.
class VideoConferenceView extends StatelessWidget {
  const VideoConferenceView({
    super.key,
    required this.rooms,
    required this.colorIndex,
    required this.updated,
    this.onJoin,
  });

  final List<VideoRoom> rooms;
  final int colorIndex;

  /// Zeit des Stands, für „Stand 10:42“.
  final DateTime updated;

  /// Raum betreten; null = Knopf gesperrt (z. B. während des Ladens).
  final void Function(VideoRoom room)? onJoin;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final kid = k.kid(colorIndex);
    final open = [
      for (final r in rooms)
        if (r.open) r,
    ];
    final time =
        '${updated.hour.toString().padLeft(2, '0')}:'
        '${updated.minute.toString().padLeft(2, '0')}';

    Widget openCard(VideoRoom r) => Container(
      decoration: BoxDecoration(
        color: k.p.card,
        borderRadius: BorderRadius.circular(Rad.row),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: Sp.xs, color: kid.accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Sp.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(r.course, style: k.planSubject(k.p.ink)),
                    if (r.teachers.isNotEmpty)
                      Text(r.teachers.join(', '), style: k.planMeta(k.p.muted)),
                    const SizedBox(height: Sp.m),
                    OnbButton(
                      label: t.videoJoin,
                      icon: Icons.videocam_outlined,
                      onPressed: onJoin == null || r.join == null
                          ? null
                          : () => onJoin!(r),
                    ),
                    const SizedBox(height: Sp.xs),
                    Text(
                      t.videoJoinHint,
                      style: k.meta,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    Widget groupRow(VideoRoom r) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.l, vertical: Sp.m),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.course, style: k.rowSubject(k.p.ink)),
                if (r.teachers.isNotEmpty)
                  Text(r.teachers.join(', '), style: k.meta),
              ],
            ),
          ),
          const SizedBox(width: Sp.m),
          Text(
            r.open ? t.videoOpen : t.videoClosed,
            style: k.tileKid(r.open ? kid.label : k.p.faint),
          ),
        ],
      ),
    );

    // Spalte statt Liste: Die Seite (VideoConferencePage) setzt sie in
    // PinnedPage, die scrollt und „zum Aktualisieren ziehen“ kennt.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open.isNotEmpty) ...[
          Text(t.videoRunning, style: k.cardSection),
          const SizedBox(height: Sp.s),
          for (final (i, r) in open.indexed) ...[
            if (i > 0) const SizedBox(height: Sp.s),
            openCard(r),
          ],
        ] else
          Container(
            padding: const EdgeInsets.all(Sp.l),
            decoration: BoxDecoration(
              color: k.p.inset,
              borderRadius: BorderRadius.circular(Rad.panel),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.videocam_off_outlined,
                  color: k.p.muted,
                  size: Sz.navIcon,
                ),
                const SizedBox(width: Sp.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.videoNoneRunning, style: k.body),
                      const SizedBox(height: Sp.xxs),
                      Text(t.videoNoneHint, style: k.meta),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: Sp.xl),
        Text(t.videoGroups, style: k.cardSection),
        const SizedBox(height: Sp.s),
        if (rooms.isEmpty)
          Text(t.videoNoGroups, style: k.meta)
        else
          Container(
            decoration: BoxDecoration(
              color: k.p.card,
              borderRadius: BorderRadius.circular(Rad.row),
            ),
            child: Column(
              children: [
                for (final (i, r) in rooms.indexed) ...[
                  if (i > 0) Container(height: Sz.frame, color: k.p.line),
                  groupRow(r),
                ],
              ],
            ),
          ),
        const SizedBox(height: Sp.m),
        Text(t.videoUpdated(time), style: k.meta, textAlign: TextAlign.center),
      ],
    );
  }
}
