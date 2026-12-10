import 'package:flutter/material.dart';

import 'fork/ui/kit.dart' show KitPalette;

enum AmoledColor { background, secondary, third }

// Only a collection of themes
// Used for ColorModeNotifier to set the app theme dynamically
class Themes {
  final ThemeData? lightTheme;
  final ThemeData? darkTheme;

  Themes(this.lightTheme, this.darkTheme);

  static Themes getNewTheme(Color seedColor) {
    // The basic theme, global theme data changes should be put here.
    ThemeData basicTheme(Brightness brightness) {
      final kit = brightness == Brightness.dark
          ? KitPalette.dark
          : KitPalette.light;
      return ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: brightness,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        // Fork: Knöpfe ohne eigenen Stil in den Farben des Design-Kits
        // (fork/ui/kit.dart) statt der Themenfarbe. Ursache (Sichtprüfung
        // 10.12.26): „Antworten“, „Als bezahlt markieren“, „Anzeigen“ und
        // Häkchen waren violett, die Hauptknöpfe sonst schwarz (Kit strong).
        // Grenze: Knöpfe mit eigenem style bleiben, wie sie sind.
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: kit.strong,
            foregroundColor: kit.onStrong,
            disabledBackgroundColor: kit.line,
            disabledForegroundColor: kit.faint,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: kit.ink,
            side: BorderSide(color: kit.faint),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: kit.onNavSelected),
        ),
        checkboxTheme: CheckboxThemeData(
          // Gesperrt zuerst: sonst sähe ein gesperrtes, angehaktes Kästchen
          // aktiv aus (Nachprüfung 9562).
          fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled)
                ? (s.contains(WidgetState.selected) ? kit.faint : null)
                : s.contains(WidgetState.selected)
                ? kit.strong
                : null,
          ),
          checkColor: WidgetStatePropertyAll(kit.onStrong),
        ),
      );
    }

    return Themes(basicTheme(Brightness.light), basicTheme(Brightness.dark));
  }

  static final Map<String, Themes> flutterColorThemes = {
    "pink": getNewTheme(Colors.pink),
    "red": getNewTheme(Colors.red),
    "orange": getNewTheme(Colors.orange),
    "yellow": getNewTheme(Colors.yellow),
    "lime": getNewTheme(Colors.lime),
    "light_green": getNewTheme(Colors.lightGreen),
    "green": getNewTheme(Colors.green),
    "teal": getNewTheme(Colors.teal),
    "cyan": getNewTheme(Colors.cyan),
    "blue": getNewTheme(Colors.blue),
    "indigo": getNewTheme(Colors.indigo),
    "purple": getNewTheme(Colors.purple),
  };

  static Themes standardTheme = getNewTheme(Colors.deepPurple);

  static Themes getAmoledThemes(Themes themes) {
    // Colors for Amoled Mode
    final Map<AmoledColor, Color> amoledColors = {
      AmoledColor.background: Colors.black,
      AmoledColor.secondary: const Color(0xFF0f0f0f),
      AmoledColor.third: const Color(0xFF0a0a0a),
    };

    return Themes(
      themes.lightTheme,
      themes.darkTheme?.copyWith(
        // Amoled Background & Themes for required Components
        scaffoldBackgroundColor: amoledColors[AmoledColor.background],
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: amoledColors[AmoledColor.background],
        ),
        navigationDrawerTheme: NavigationDrawerThemeData(
          backgroundColor: amoledColors[AmoledColor.background],
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: amoledColors[AmoledColor.background],
          surfaceTintColor: amoledColors[AmoledColor.background],
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: amoledColors[AmoledColor.secondary],
          surfaceTintColor: amoledColors[AmoledColor.secondary],
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: amoledColors[AmoledColor.third],
          surfaceTintColor: amoledColors[AmoledColor.third],
        ),
        colorScheme: themes.darkTheme?.colorScheme.copyWith(
          surfaceContainer: amoledColors[AmoledColor.background],
          surfaceContainerHighest: themes.darkTheme?.cardColor,
          surfaceContainerHigh: amoledColors[AmoledColor.third],
          surfaceContainerLow: amoledColors[AmoledColor.secondary],
          surfaceContainerLowest: amoledColors[AmoledColor.third],
        ),
      ),
    );
  }
}
