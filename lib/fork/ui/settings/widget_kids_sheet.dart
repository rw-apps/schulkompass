import 'package:flutter/material.dart';

import 'package:lanis/fork_identity.dart' show forkAppName;

import '../../l10n/l10n.dart';
import '../../widget/widget_legend.dart';
import '../kit.dart';
import 'settings_widgets.dart';

/// Ein Kind in [WidgetKidsSheet].
typedef WidgetKid = ({int id, String name, Widget avatar});

/// Inhalt des Blatts „Startbildschirm-Widget“ (Einstellungen →
/// Darstellung): je Kind ein Schalter, darunter kurz, was das Widget zeigt
/// und wie man es hinzufügt, dann die Legende.
///
/// Ursache (Rückmeldung 09.12.26): Die Kinder standen als Auswahlzeilen mit
/// Haken da, anders als überall sonst, wo man je Kind etwas an- oder
/// ausschaltet (Benachrichtigungen: Schalter); die Texte waren lang. Jetzt
/// dieselbe Zeile wie in den Einstellungen – Bild, Name, Schalter.
/// Mindestens ein Kind bleibt an: Den letzten Schalter kann man nicht
/// ausschalten ([onChanged] wird dann nicht gerufen, der Schalter ist
/// gesperrt). Mit nur einem Kind entfallen die Schalter.
class WidgetKidsSheet extends StatelessWidget {
  const WidgetKidsSheet({
    super.key,
    required this.kids,
    required this.shown,
    required this.onChanged,
  });

  final List<WidgetKid> kids;
  final Set<int> shown;

  /// Neue Auswahl (nie leer).
  final ValueChanged<Set<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.l, 0, Sp.l, Sp.xs),
              child: Text(t.widgetSetting, style: k.sheetTitle),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.l, 0, Sp.l, Sp.s),
              child: Text(t.widgetSettingWhat, style: k.planMeta(k.p.muted)),
            ),
            if (kids.length > 1)
              for (final kid in kids)
                SettingsSwitchRow(
                  lead: kid.avatar,
                  label: kid.name,
                  value: shown.contains(kid.id),
                  // Das letzte gezeigte Kind bleibt an.
                  onChanged: shown.contains(kid.id) && shown.length == 1
                      ? null
                      : (on) => onChanged(
                          on
                              ? {...shown, kid.id}
                              : ({...shown}..remove(kid.id)),
                        ),
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.l, Sp.s, Sp.l, 0),
              child: Text(
                t.widgetSettingHowTo(forkAppName),
                style: k.planMeta(k.p.muted),
              ),
            ),
            const WidgetLegend(),
          ],
        ),
      ),
    );
  }
}
