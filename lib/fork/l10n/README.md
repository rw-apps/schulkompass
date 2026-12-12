# Texte und Übersetzungen

Alle Texte der Oberfläche stehen an diesen Stellen, jeweils auf Deutsch,
Englisch und Türkisch:

| Ort | Inhalt |
|---|---|
| `lib/fork/l10n/fork_{de,en,tr}.arb` | alle Texte des Forks (Zugriff `context.t`) |
| `lib/l10n/intl_{de,en,tr}.arb` | Texte aus Lanis-Mobile (`AppLocalizations`) |
| `lib/fork/l10n/emergency_text.dart` | Notfallansichten, die ohne geladene Übersetzungen laufen |
| `android/app/src/main/res/values{,-de,-tr}/widget_strings.xml` | Namen und Beschreibungen der Startbildschirm-Widgets |

Neue Texte kommen in `fork_de.arb` und zugleich in `fork_en.arb` und
`fork_tr.arb`; danach `flutter gen-l10n`. Die Lanis-Texte erzeugt
`dart run intl_utils:generate` (Getter aus `intl_en.arb`). Standardknöpfe
wie „OK“ dürfen auch aus `MaterialLocalizations` kommen.

Bewusst nicht übersetzt:

- Schulinhalte (Fächer, Termine, Nachrichten) – sie bleiben wie im Portal.
- Nachrichten an die Schule (`lib/fork/data/message_templates.dart`) –
  immer Deutsch.
- Entwicklerwerkzeuge (Debug-Export) und Berichte für die Entwicklung
  (anonymer Export, Fehlerprotokoll, Begriffsliste) – immer Deutsch.

Anrede: Deutsch „du“, Türkisch „siz“ (Wunsch 12.12.26), Englisch „you“.

Wächter: `test/fork/l10n_guard_test.dart` prüft, dass alle Sprachen dieselben
Texte und Platzhalter haben und dass keine festen Texte direkt im Code der
Oberfläche stehen. Ausnahmen stehen dort mit Begründung.
