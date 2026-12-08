import 'gen/fork_l10n.dart';

/// Stundenbezeichnung des Portals in der Sprache der App: „3. Stunde“ →
/// „Lesson 3“ / „3. ders“, „1.–2. Block“ → „Blocks 1–2“ / „1.–2. blok“.
///
/// Nur für die Anzeige. Ursache (Prüfung 07.12.26): Die Bezeichnung kommt
/// deutsch aus dem Portal (plan_from_lanis.dart, auch selbst gebildet für
/// Pläne ohne Uhrzeiten), und die App rechnet intern damit – slotNumber liest
/// die Zahl, „Block“ schaltet die Blockansicht (today_from_lanis.dart). Die
/// Daten bleiben deshalb deutsch, übersetzt wird erst hier. Grenze: Andere
/// Schreibweisen des Portals (etwa „1. Std“ ohne Punkt danach oder eigene
/// Namen) bleiben wie geliefert.
String slotText(ForkL10n t, String slot) {
  // Deutsch: wie geliefert (auch „3. Std.“ bleibt kurz – widgetSlotShort).
  if (t.localeName.startsWith('de')) return slot;
  final m = RegExp(
    r'^\s*(\d+)\.(?:\s*[–-]\s*(\d+)\.)?\s+(Stunde|Std\.|Block)\s*$',
  ).firstMatch(slot);
  if (m == null) return slot;
  final a = int.parse(m.group(1)!);
  final b = m.group(2) == null ? null : int.parse(m.group(2)!);
  final block = m.group(3) == 'Block';
  if (b == null) return block ? t.slotBlock(a) : t.slotLesson(a);
  return block ? t.slotBlocks(a, b) : t.slotLessons(a, b);
}
