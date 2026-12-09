import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../kit.dart';
import '../nav.dart' show pushInTab;
import '../kid_chips.dart' show BackInChips;
import '../pinned_page.dart';

/// Ein Eintrag unter „Mehr“: Dienste und Aktionen, die keinen eigenen
/// Bereich brauchen (Konzept 17.10.26).
class MoreEntry {
  const MoreEntry({
    required this.icon,
    required this.label,
    required this.onTap,
    this.detail,
    this.external = false,
    this.open,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final VoidCallback onTap;

  /// Fremdes Angebot (Weiterleitung des Portals): Symbol „öffnet extern“
  /// statt des Pfeils.
  final bool external;

  /// Öffnen mit dem Kontext der Zeile (statt [onTap]). Ursache (Prüfbefund
  /// 14.11.26): Auf der Rubrik-Unterseite hing [onTap] am Kontext von
  /// „Mehr“, den FamilySwitch beim Kindwechsel neu aufbaut – der Tipp lief
  /// dann ins Leere. Der Kontext der Zeile liegt im Rahmen des Kindes
  /// (pushInTab), pushInTab von dort bindet die nächste Seite an dasselbe.
  final void Function(BuildContext context)? open;
}

/// Rubrik der Angebote der Schule (Ordner des Portals, school_apps.dart).
class MoreSection {
  const MoreSection(this.title, this.icon, this.entries);

  final String title;
  final IconData icon;
  final List<MoreEntry> entries;
}

/// Bereich „Mehr“: Dienste und Aktionen; Schulportal und Einstellungen als
/// Knöpfe in der Kopfzeile.
class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    this.entries = const [],
    this.sections = const [],
    this.onPortal,
    this.onSettings,
  });

  final List<MoreEntry> entries;

  /// Schulportal im Browser und Einstellungen in der Kopfzeile neben „Mehr“
  /// statt als Zeilen in der Liste (Wunsch 09.12.26): Die Liste rückt nach
  /// oben, das Zahnrad oben rechts kennt man aus anderen Apps. null = kein
  /// Knopf (Demo, Vorschau).
  final VoidCallback? onPortal;
  final VoidCallback? onSettings;

  /// Angebote der Schule je Rubrik: eine Zeile je Rubrik, die Angebote auf
  /// einer Unterseite. Ursache (Rückmeldung 14.11.26 zum Entwurf als Liste
  /// und als Kacheln: „möglichst wenig scrollen“, „Unterseite je Rubrik“):
  /// Alle Angebote untereinander füllten fast drei Bildschirme.
  final List<MoreSection> sections;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    // Überschrift fest (PinnedPage).
    final t = context.t;
    return PinnedPage(
      header: [
        Row(
          children: [
            // Eine Zeile, notfalls kleiner (Nachprüfung 09.12.26: bei
            // großer Schrift brach „Mehr“ neben den Knöpfen mitten im Wort).
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(t.navMore, style: k.pageTitle, maxLines: 1),
              ),
            ),
            // Schulportal mit Wort, nicht nur Symbol (Entwurf A, Abnahme
            // 09.12.26): Das Symbol allein erklärt sich nicht, das Zahnrad
            // schon. Ab großer Schrift (über ×1,3) nur das Symbol – sonst
            // reicht die Zeile auf schmalen Geräten nicht (Nachprüfung
            // 09.12.26: Überlauf bei ×1,8 auf 360 dp); der Name steht dann
            // im Tooltip und in der Bedienungshilfe.
            if (onPortal case final portal?)
              MediaQuery.textScalerOf(context).scale(1) > 1.3
                  ? _HeaderRound(
                      icon: Icons.open_in_browser,
                      label: t.portalShort,
                      hint: t.portalInBrowser,
                      onTap: portal,
                    )
                  : _HeaderPill(
                      icon: Icons.open_in_browser,
                      label: t.portalShort,
                      hint: t.portalInBrowser,
                      onTap: portal,
                    ),
            if (onSettings case final settings?) ...[
              const SizedBox(width: Sp.s),
              _HeaderRound(
                icon: Icons.settings_outlined,
                label: t.settings,
                onTap: settings,
              ),
            ],
          ],
        ),
      ],
      bodyPadding: const EdgeInsets.fromLTRB(Sp.page, Sp.xs, Sp.page, Sp.xl),
      children: [
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: Sp.s),
            child: _EntryTile(entry: e),
          ),
        if (sections.any((s) => s.entries.isNotEmpty))
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.l, Sp.xs, Sp.s),
            child: Text(context.t.schoolOffers, style: k.section),
          ),
        for (final sec in sections)
          if (sec.entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s),
              child: _EntryTile(
                entry: MoreEntry(
                  icon: sec.icon,
                  label: sec.title,
                  // Vorschau der Namen, damit man ohne Öffnen sieht, wo ein
                  // Angebot steckt.
                  detail: sec.entries.map((e) => e.label).join(', '),
                  // Über pushInTab mit Kind-Pillen: Die Rubrik gehört einem
                  // Kind (Angebote seiner Schule) und zeigt, welchem; ein
                  // anderes Kind führt zurück zu „Mehr“ (SubpageKidChips).
                  // Ursache (Nachprüfung 14.11.26): Mit einfachem push fehlte
                  // jede Kindbindung.
                  onTap: () => pushInTab<void>(
                    context,
                    (_) => MoreSectionPage(section: sec),
                    kidChips: true,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

/// Runder Knopf in der Kopfzeile, Größe und Form wie „Neue Nachricht“ in
/// Post (messages_page.dart), aber zurückhaltend (Kartenfarbe): Er ist eine
/// Abzweigung, keine Hauptaktion. Text nur im Tooltip und für die
/// Bedienungshilfe.
class _HeaderRound extends StatelessWidget {
  const _HeaderRound({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final IconData icon;

  /// Name für Tooltip und Bedienungshilfe; [hint] ergänzt ihn dort.
  final String label;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    // Tooltip ohne eigene Ansage: Sonst läse TalkBack den Namen zweimal
    // (Nachprüfung 09.12.26). onTap an Semantics: excludeSemantics verwirft
    // die Tipp-Aktion der InkWell, Schalterbedienung und Voice Access
    // erreichten den Knopf sonst nicht (zweite Nachprüfung 09.12.26).
    return Tooltip(
      message: hint ?? label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: k.p.card,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(
              dimension: Sz.buttonSmall,
              child: Icon(icon, size: Sz.navIcon, color: k.p.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// Knopf mit Symbol und kurzem Wort in der Kopfzeile (gleiche Höhe wie
/// [_HeaderRound]).
class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final IconData icon;

  /// Sichtbares Wort, zugleich Name für die Bedienungshilfe (Sprachsteuerung
  /// tippt, was sichtbar ist); [hint] als Tooltip und Hinweis.
  final String label;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    // Tooltip ohne eigene Ansage: Sonst läse TalkBack den Namen zweimal
    // (Nachprüfung 09.12.26). onTap an Semantics: excludeSemantics verwirft
    // die Tipp-Aktion der InkWell, Schalterbedienung und Voice Access
    // erreichten den Knopf sonst nicht (zweite Nachprüfung 09.12.26).
    return Tooltip(
      message: hint ?? label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: k.p.card,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              height: Sz.buttonSmall,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.m),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: Sz.icon, color: k.p.ink),
                    const SizedBox(width: Sp.s),
                    Text(label, style: k.tileTitle),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});

  final MoreEntry entry;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Material(
      color: k.p.card,
      borderRadius: BorderRadius.circular(Rad.signal),
      child: InkWell(
        borderRadius: BorderRadius.circular(Rad.signal),
        onTap: entry.open == null ? entry.onTap : () => entry.open!(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.l, vertical: Sp.m),
          child: Row(
            children: [
              Icon(entry.icon, size: Sz.navIcon, color: k.p.ink),
              const SizedBox(width: Sp.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.label, style: k.planSubject(k.p.ink)),
                    if (entry.detail != null)
                      Text(
                        entry.detail!,
                        style: k.planMeta(k.p.muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Icon(
                entry.external ? Icons.open_in_new : Icons.chevron_right,
                size: Sz.icon,
                color: k.p.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unterseite einer Rubrik: die Angebote der Schule als Liste. Fremde
/// Angebote (Weiterleitung des Portals) zeigen statt des Pfeils das Symbol
/// „öffnet extern“.
class MoreSectionPage extends StatelessWidget {
  const MoreSectionPage({super.key, required this.section});

  final MoreSection section;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    return Scaffold(
      backgroundColor: k.p.bg,
      body: PinnedPage(
        // Mit Kind-Pillen steht Zurück dort (BackInChips).
        leading: BackInChips.of(context)
            ? null
            : IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.arrow_back, color: k.p.ink),
                tooltip: context.t.back,
              ),
        header: [Text(section.title, style: k.pageTitle)],
        bodyPadding: const EdgeInsets.fromLTRB(Sp.page, Sp.xs, Sp.page, Sp.xl),
        children: [
          for (final e in section.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s),
              child: _EntryTile(entry: e),
            ),
        ],
      ),
    );
  }
}
