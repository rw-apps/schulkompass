import 'package:flutter/material.dart';
import 'package:lanis/fork/ui/kit.dart';

/// Neu laden durch Weiterziehen an der neuesten Nachricht einer umgekehrten
/// Liste (Unterhaltung, reverse: true): Am unteren Ende den Finger weiter
/// nach oben ziehen, dann läuft [onRefresh]; ein Ladekreis steht über
/// [bottomInset] (Eingabefeld).
///
/// Ursache (Nachprüfung 09.12.26): Flutters RefreshIndicator startet bei
/// umgekehrter Liste nur an der ältesten Nachricht (oben, extentAfter == 0),
/// custom_refresh_indicator (leadingEdge) zog unten – das Paket entfiel
/// beim Paketabbau. Grenze: Löst bei Clamping-Physik (Android) über
/// OverscrollNotification aus; bei Bouncing-Physik (iOS) über negative
/// Pixel, beides nur während eines Fingerzugs.
class PullAtNewest extends StatefulWidget {
  const PullAtNewest({
    super.key,
    required this.child,
    required this.onRefresh,
    this.bottomInset = 0,
  });

  final Widget child;
  final Future<void> Function() onRefresh;
  final double bottomInset;

  /// Zugweite bis zum Auslösen.
  static const double trigger = 80;

  @override
  State<PullAtNewest> createState() => _PullAtNewestState();
}

class _PullAtNewestState extends State<PullAtNewest> {
  double _pull = 0;
  bool _busy = false;

  void _add(double d) {
    if (_busy) return;
    _pull += d;
    if (_pull < PullAtNewest.trigger) return;
    _pull = 0;
    setState(() => _busy = true);
    widget.onRefresh().whenComplete(() {
      if (mounted) setState(() => _busy = false);
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll < 0 &&
        n.metrics.extentBefore == 0) {
      _add(-n.overscroll);
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        n.metrics.pixels < n.metrics.minScrollExtent) {
      // Bouncing: Pixel unter dem Anfang statt Overscroll-Meldung.
      final d = n.scrollDelta ?? 0;
      if (d < 0) _add(-d);
    } else if (n is ScrollEndNotification) {
      _pull = 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_busy)
            Positioned(
              left: 0,
              right: 0,
              bottom: widget.bottomInset + Sp.s,
              child: Center(
                child: SizedBox(
                  width: Sz.icon,
                  height: Sz.icon,
                  child: CircularProgressIndicator(
                    strokeWidth: Sz.spinnerStroke,
                    color: k.p.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
