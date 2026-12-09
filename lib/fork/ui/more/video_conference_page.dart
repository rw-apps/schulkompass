import 'dart:async';

import 'package:dio/dio.dart' show DioException, DioExceptionType;
import 'package:flutter/material.dart';
import 'package:liblanis/liblanis.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:lanis/utils/safe_launch.dart';

import '../../error_log.dart';
import '../../l10n/l10n.dart';
import '../../school_apps.dart';
import '../../video_conference.dart';
import '../kid_chips.dart';
import '../kit.dart';
import '../live/family.dart';
import '../nav.dart';
import '../pinned_page.dart';
import 'portal_app_page.dart';
import 'video_conference_view.dart';

/// Seite „Videokonferenz“ (Entwurf abgenommen 07.12.26): lädt die
/// Portalseite, zeigt sie als [VideoConferenceView] und fragt alle 15 s die
/// Liste der offenen Räume ab – wie das Portal selbst (sus_start.js, alle
/// 10 s; video_conference.dart). Fehlt ein offener Raum in der Tabelle,
/// lädt sie die ganze Seite neu.
///
/// Grenzen: Abgefragt wird nur, solange die Seite sichtbar ist (vorderste
/// Route, Reiter nicht verdeckt, App im Vordergrund). Ohne lesbare Tabelle
/// (Aufbau geändert, abgemeldet) bietet sie das Portal in der App an
/// ([app], PortalAppPage); eine abgelaufene Sitzung erneuert sie nicht
/// selbst.
class VideoConferencePage extends StatefulWidget {
  const VideoConferencePage({
    super.key,
    required this.app,
    required this.session,
    @visibleForTesting this.load,
    @visibleForTesting this.loadOpen,
    @visibleForTesting this.joinTarget,
  });

  /// Eintrag aus dem Portalmenü (Name wie dort, Ausweg ins Portal).
  final SchoolApp app;
  final LanisSession session;

  /// Tests: statt der Sitzung.
  final Future<List<VideoRoom>?> Function()? load;
  final Future<List<String>?> Function()? loadOpen;
  final Future<Uri?> Function(String join)? joinTarget;

  @override
  State<VideoConferencePage> createState() => _VideoConferencePageState();
}

class _VideoConferencePageState extends State<VideoConferencePage>
    with WidgetsBindingObserver {
  static const _every = Duration(seconds: 15);

  List<VideoRoom>? _rooms;
  DateTime? _at;
  bool _failed = false;
  bool _joining = false;
  Timer? _timer;

  /// Laufende Abfragen zählen: Nur die jüngste darf den Stand setzen
  /// (Zeitgeber, Ziehen und Rückkehr können sich überholen).
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(_every, (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _timer ??= Timer.periodic(_every, (_) => _tick());
      _tick();
    } else if (s == AppLifecycleState.paused) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Sichtbar? Vorderste Route und Reiter nicht verdeckt. Visibility.of
  /// statt TickerMode (Nachprüfung 07.12.26): IndexedStack (preview_shell)
  /// meldet verdeckte Reiter nur über die Sichtbarkeit. Grenze: Eine Seite
  /// über der ganzen App (Wurzel-Navigator) lässt isCurrent stehen.
  bool get _visible =>
      mounted &&
      Visibility.of(context) &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  bool? _wasVisible;

  /// Reiter wieder sichtbar: gleich abfragen statt bis zum nächsten Takt.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = Visibility.of(context);
    if (_wasVisible == false && v) _tick();
    _wasVisible = v;
  }

  /// Abfrage im Takt: nur die Liste der offenen Räume; ohne Räume oder bei
  /// fehlendem Raum die ganze Seite.
  Future<void> _tick() async {
    if (!_visible) return;
    final rooms = _rooms;
    if (rooms == null) return _load();
    final seq = ++_seq;
    List<String>? open;
    try {
      open = await (widget.loadOpen?.call() ?? loadVideoOpen(widget.session));
    } catch (e) {
      open = null;
      if (!_offline(e)) {
        ErrorLog.instance.notice(videoModule, 'VideoOpenUnreadable', const {});
      }
    }
    if (!mounted || seq != _seq) return;
    final next = open == null ? null : applyVideoOpen(rooms, open);
    if (open != null && next == null) return _load();
    setState(() {
      if (next != null) {
        _rooms = next;
        _at = DateTime.now();
      }
      _failed = next == null;
    });
  }

  /// Kein Netz: kein Eintrag im Fehlerprotokoll, nur der Hinweis.
  static bool _offline(Object e) =>
      e is DioException &&
      (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout);

  Future<void> _load() async {
    final seq = ++_seq;
    List<VideoRoom>? rooms;
    var offline = false;
    try {
      rooms = await (widget.load?.call() ?? loadVideoRooms(widget.session));
    } catch (e) {
      rooms = null;
      offline = _offline(e);
    }
    if (!mounted || seq != _seq) return;
    if (rooms == null && !offline) {
      // Nur Kennung und Art – kein Name, keine Schule (Fehlerberichte).
      ErrorLog.instance.notice(videoModule, 'VideoUnreadable', const {});
    }
    setState(() {
      // Ein gescheitertes Nachladen lässt den letzten Stand stehen; „Stand
      // hh:mm“ zeigt, wie alt er ist.
      if (rooms != null) {
        _rooms = rooms;
        _at = DateTime.now();
      }
      _failed = rooms == null;
    });
  }

  void _portal() => pushInTab<void>(
    context,
    // Konferenzen aus der Portalseite auch im Browser (Kamera, Mikrofon).
    (_) => PortalAppPage(
      app: widget.app,
      session: widget.session,
      foreignInBrowser: true,
    ),
    kidChips: true,
  );

  Future<void> _join(VideoRoom r) async {
    final join = r.join;
    if (join == null || _joining) return;
    setState(() => _joining = true);
    Uri? target;
    try {
      target =
          await (widget.joinTarget?.call(join) ??
              videoJoinTarget(widget.session, join));
    } catch (_) {
      target = null;
    }
    if (!mounted) return;
    setState(() => _joining = false);
    if (target != null) {
      final opened = await safeLaunchUrl(
        target,
        context: context,
        mode: LaunchMode.externalApplication,
      );
      if (opened || !mounted) return;
    }
    // Weiterleitung nicht erkannt (videoJoinTarget): das Portal in der App
    // betreten lassen; verlässt es das Portal, übernimmt der Browser
    // (PortalAppPage.foreignInBrowser).
    ErrorLog.instance.notice(videoModule, 'VideoJoinFallback', const {});
    pushInTab<void>(
      context,
      (_) => PortalAppPage(
        app: SchoolApp(name: widget.app.name, link: join, folder: ''),
        session: widget.session,
        foreignInBrowser: true,
      ),
      kidChips: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final rooms = _rooms;
    final colorIndex = FamilyMember.around(context)?.colorIndex ?? 0;
    return Scaffold(
      backgroundColor: k.p.bg,
      body: PinnedPage(
        onRefresh: _load,
        leading: BackInChips.of(context)
            ? null
            : IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.arrow_back, color: k.p.ink),
                tooltip: t.back,
              ),
        header: [
          Text(
            widget.app.name,
            style: k.pageTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        children: [
          if (rooms == null && !_failed)
            Padding(
              padding: const EdgeInsets.only(top: Sp.xl),
              child: Center(child: Text(t.loading, style: k.meta)),
            )
          else if (rooms == null)
            _unreadable(k, t)
          else ...[
            if (_failed) ...[_unreadable(k, t), const SizedBox(height: Sp.m)],
            VideoConferenceView(
              rooms: rooms,
              colorIndex: colorIndex,
              updated: _at ?? DateTime.now(),
              onJoin: _joining ? null : _join,
            ),
          ],
        ],
      ),
    );
  }

  /// Seite nicht lesbar: Hinweis mit Ausweg ins Portal.
  Widget _unreadable(Kit k, ForkL10n t) => Container(
    padding: const EdgeInsets.all(Sp.l),
    decoration: BoxDecoration(
      color: k.p.inset,
      borderRadius: BorderRadius.circular(Rad.panel),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t.videoUnreadable, style: k.body),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(onPressed: _portal, child: Text(t.videoInPortal)),
        ),
      ],
    ),
  );
}
