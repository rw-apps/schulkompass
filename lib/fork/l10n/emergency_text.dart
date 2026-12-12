import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/widgets.dart' show WidgetsBinding;

/// Texte der Notfallansichten (Startfehler, ErrorWidget) in der Sprache des
/// Geräts. Ursache: Diese Ansichten laufen, bevor oder ohne dass die
/// Übersetzungen der App geladen sind (main.dart errorWidget,
/// startup_error_view.dart) – bis 9539 standen sie nur auf Deutsch, auch auf
/// englisch- und türkischsprachigen Geräten (Prüfung 07.12.26). Grenze: nur
/// Deutsch, Englisch, Türkisch wie die App; sonst Englisch.
enum EmergencyText {
  errorOccurred(
    'Ein Fehler ist aufgetreten.',
    'An error occurred.',
    'Bir hata oluştu.',
  ),
  problem('Problem', 'Problem', 'Sorun'),
  copyError(
    'Fehler in die Zwischenablage kopieren',
    'Copy error details to clipboard',
    'Hata ayrıntılarını panoya kopyala',
  ),
  criticalTitle('Kritischer Fehler', 'Critical error', 'Kritik hata'),
  startFailed(
    'Beim Starten der App ist ein Fehler aufgetreten. Bitte sende den '
        'folgenden Fehlerbericht an die Entwickler, damit sie das Problem '
        'beheben können.',
    'An error occurred while starting the app. Please send the following '
        'error report to the developers so they can fix the problem.',
    'Uygulama başlatılırken bir hata oluştu. Sorunu giderebilmeleri için '
        'lütfen aşağıdaki hata raporunu geliştiricilere gönderin.',
  ),
  copyReport(
    'Fehlerbericht kopieren',
    'Copy error report',
    'Hata raporunu kopyala',
  ),
  email('E-Mail', 'Email', 'E-posta'),
  resetQuestion('App zurücksetzen?', 'Reset app?', 'Uygulama sıfırlansın mı?'),
  resetBody(
    'Möchtest du wirklich alle Daten der App löschen und die App '
        'zurücksetzen? Diese Aktion kann nicht rückgängig gemacht werden.',
    'Do you really want to delete all app data and reset the app? This '
        'cannot be undone.',
    'Uygulamanın tüm verilerini silip uygulamayı sıfırlamak istediğinizden '
        'emin misiniz? Bu işlem geri alınamaz.',
  ),
  cancel('Abbrechen', 'Cancel', 'İptal'),
  reset('Zurücksetzen', 'Reset', 'Sıfırla'),
  resetApp('App zurücksetzen', 'Reset app', 'Uygulamayı sıfırla'),
  // Bericht-Ansicht (mono_text_viewer.dart, error_view.dart): vorher fest
  // Englisch („Stack Trace“, „Export Report File“; Wächter
  // l10n_guard_test.dart, 12.12.26). Hier statt in den arb-Dateien, weil
  // main.dart errorWidget dieselben Titel nutzt. Grenze: Aufgerufen wird die
  // Ansicht heute nur unter geladenen Übersetzungen (error_view,
  // debug_export) – showFileModal danach braucht sie ohnehin.
  technicalDetails(
    'Technische Details',
    'Technical details',
    'Teknik ayrıntılar',
  ),
  saveReport('Bericht speichern', 'Save report', 'Raporu kaydet'),
  saveFailed(
    'Bericht konnte nicht gespeichert werden',
    'Could not save the report',
    'Rapor kaydedilemedi',
  ),
  savedTo('Gespeichert', 'Saved', 'Kaydedildi');

  const EmergencyText(this.de, this.en, this.tr);
  final String de;
  final String en;
  final String tr;

  /// Text in der Gerätesprache ([lang] für Tests).
  String text([String? lang]) => switch (lang ?? _deviceLanguage()) {
    'de' => de,
    'tr' => tr,
    _ => en,
  };

  /// In der App gewählte Sprache ('de', 'en', 'tr'); null = wie das Gerät.
  static String? appLanguage;

  /// Gewählte Sprache, sonst erste unterstützte Gerätesprache – über die
  /// Bindung (in Tests deren Testwerte), vor ihrer Einrichtung direkt vom
  /// System.
  static String _deviceLanguage() {
    if (appLanguage case final a?) return a;
    List<Locale> all;
    try {
      all = WidgetsBinding.instance.platformDispatcher.locales;
    } catch (_) {
      all = PlatformDispatcher.instance.locales;
    }
    for (final l in all) {
      if (const {'de', 'en', 'tr'}.contains(l.languageCode)) {
        return l.languageCode;
      }
    }
    return 'en';
  }
}
