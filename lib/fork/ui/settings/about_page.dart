import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart'
    show TypedSettings, sharedOverAccountSettingsProvider;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:lanis/fork_identity.dart';
import 'package:lanis/utils/safe_launch.dart';
import 'package:lanis/view/settings/subsettings/debug_export.dart';

import '../../error_log.dart';
import '../../l10n/l10n.dart';
import '../../report_relay.dart';
import '../../update_check.dart';
import '../../demo/demo_mode.dart' show demoActive;
import '../../report_terms.dart' show TermLog;
import '../today/auto_report_prompt.dart' show reportOs;
import '../kit.dart';
import 'anon_export_page.dart';
import 'error_report_page.dart';
import 'mail_test_page.dart';
import 'settings_widgets.dart';
import 'share_app_page.dart';

/// „Über die App“ als eigene Seite (Entwurf 20.10.26 „verdichtet“):
/// Version, Neuigkeiten, Datenschutz, Quellcode und Lizenz, Bibliotheken,
/// Fehlersuche.
///
/// Ursache für die Unterseite statt fünf Zeilen auf der Hauptseite: Das
/// braucht man selten. Quellcode und Lizenz bleiben aber erreichbar –
/// GPL-3.0 (Grundlage: die Vorlage) verlangt in Programmen mit Oberfläche
/// einen Hinweis auf Lizenz, Gewährleistungsausschluss und Quellcode; die
/// Bibliotheken (MIT, BSD, Apache) verlangen, ihre Lizenztexte mitzuliefern
/// (showLicensePage).
class AboutSettingsPage extends StatefulWidget {
  const AboutSettingsPage({super.key});

  @override
  State<AboutSettingsPage> createState() => _AboutSettingsPageState();
}

class _AboutSettingsPageState extends State<AboutSettingsPage> {
  TypedSettings? get _settings {
    try {
      return ProviderScope.containerOf(
        context,
      ).read(sharedOverAccountSettingsProvider);
    } catch (_) {
      return null;
    }
  }

  String? _version;

  /// Debug-Export erst nach 7× Antippen der Version (Entscheidung 17.10.26):
  /// Er enthält echte Portalseiten und ist ein Werkzeug für Rückfragen.
  /// Grenze: gilt bis zum Verlassen der Seite.
  int _versionTaps = 0;
  bool get _debugUnlocked => _versionTaps >= 7;

  @override
  void initState() {
    super.initState();
    // Ohne Plattform (Tests) wirft das; dann eben ohne Version.
    PackageInfo.fromPlatform()
        .then((i) {
          if (mounted) {
            setState(
              () => _version = appVersionLabel(i.version, i.buildNumber),
            );
          }
        })
        .catchError((Object _) {});
  }

  void _tapVersion() {
    if (_debugUnlocked) return;
    setState(() => _versionTaps++);
    if (_debugUnlocked) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t.debugUnlocked)));
    }
  }

  Future<void> _open(String url) => safeLaunchUrl(
    Uri.parse(url),
    context: context,
    mode: LaunchMode.externalApplication,
  );

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final errors = ErrorLog.instance.records.length;
    return SettingsScaffold(
      title: t.sectionAbout,
      children: [
        SettingsSection(
          title: forkAppName,
          children: [
            SettingsRow(
              icon: Icons.info_outline,
              label: forkAppName,
              detail: [
                if (_version != null) t.versionValue(_version!),
                t.unofficial,
              ].join(' · '),
              onTap: _tapVersion,
              chevron: false,
            ),
            SettingsRow(
              icon: Icons.new_releases_outlined,
              label: t.whatsNew,
              onTap: () => _open(forkLatestReleaseUrl),
            ),
            SettingsRow(
              icon: Icons.qr_code_2,
              label: t.shareAppTitle,
              detail: t.shareAppDetail,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ShareAppPage()),
              ),
            ),
            SettingsRow(
              icon: Icons.privacy_tip_outlined,
              label: t.privacy,
              detail: t.privacyDetail,
              onTap: () => _open(forkPrivacyPolicyUrl),
            ),
            SettingsRow(
              icon: Icons.code,
              label: t.sourceLicense,
              detail: t.sourceLicenseDetail(upstreamName),
              onTap: () => _open(forkRepoUrl),
            ),
            SettingsRow(
              icon: Icons.article_outlined,
              label: t.libraries,
              onTap: () => showLicensePage(
                context: context,
                applicationName: forkAppName,
                applicationVersion: _version,
              ),
            ),
          ],
        ),
        SettingsSection(
          title: t.sectionDebug,
          children: [
            // Auch ohne Fehler, wenn Begriffe gesammelt sind – dort lassen
            // sie sich ansehen und löschen (report_terms.dart).
            if (errors > 0 || TermLog.instance.entries.isNotEmpty)
              SettingsRow(
                icon: Icons.error_outline,
                label: errors > 0 ? t.errorsFound(errors) : t.reportDataTitle,
                detail: t.errorsFoundDetail,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ErrorReportPage(),
                    ),
                  );
                  if (mounted) setState(() {});
                },
              )
            else
              SettingsRow(
                icon: Icons.check_circle_outline,
                label: t.noErrors,
                detail: t.noErrorsDetail,
              ),
            // Fork (26.10.26): automatisches Melden, nur mit eingerichtetem
            // Dienst (report_relay.dart). Zustimmung auch hier änderbar.
            if (relayConfigured)
              SettingsRow(
                icon: Icons.outgoing_mail,
                label: t.autoReportSetting,
                // Alte Zustimmung (nur Fehler): sagen, und ein Tipp erweitert
                // (Prüfung 08.11.26: vorher stand dort „Fachbegriffe“, obwohl
                // keine gesendet wurden).
                detail:
                    _settings?.getBool(autoReportKey) == true &&
                        !autoReportTermsAllowed(_settings!)
                    ? t.autoReportSettingOld
                    : t.autoReportSettingDetail,
                onTap:
                    _settings?.getBool(autoReportKey) == true &&
                        !autoReportTermsAllowed(_settings!)
                    ? () => setState(() {
                        setAutoReport(_settings!, true);
                        flushErrorReports(_settings!, os: reportOs());
                      })
                    : null,
                chevron: false,
                trailing: Switch(
                  // Einschalten = erweiterte Zustimmung (Begriffe und
                  // Kontext, report_terms.dart). Eine alte Zustimmung ohne
                  // sie bleibt „an“ (es wird ja gemeldet); Heute fragt dann
                  // einmal nach der Erweiterung (autoReportPromptDue).
                  value: _settings?.getBool(autoReportKey) == true,
                  onChanged: (v) => setState(() {
                    if (_settings != null) setAutoReport(_settings!, v);
                    if (v && _settings != null) {
                      flushErrorReports(_settings!, os: reportOs());
                    }
                  }),
                ),
              ),
            // Fork (19.11.26): Hinweis auf neue Versionen (update_check.dart)
            // – abschaltbar, weil die App dafür selbst GitHub fragt.
            if (_settings != null)
              SettingsRow(
                icon: Icons.system_update_outlined,
                label: t.updateCheckSetting,
                detail: t.updateCheckSettingHint,
                chevron: false,
                trailing: Switch(
                  value: updateCheckEnabled(_settings!),
                  onChanged: (v) => setState(
                    () => UpdateCheck.instance.setEnabled(
                      _settings!,
                      v,
                      fetch: !demoActive,
                    ),
                  ),
                ),
              ),
            // Fork (26.10.26): Seitenaufbau ohne Namen und Noten – damit die
            // App Lehrerkonten und weitere Schulen lesen lernt. Sichtbar für
            // alle, nicht hinter den sieben Tipps des Debug-Exports: Wer
            // exportieren soll, muss den Weg ohne Anleitung finden.
            SettingsRow(
              icon: Icons.shield_outlined,
              label: t.anonExportTitle,
              detail: t.anonExportDetail,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AnonExportPage(version: _version ?? ''),
                ),
              ),
            ),
            if (_debugUnlocked)
              SettingsRow(
                icon: Icons.bug_report_outlined,
                label: t.debugExport,
                detail: t.debugExportWarning,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const DebugExport()),
                ),
              ),
            // Fork (03.12.26): Anmeldetest Eltern-E-Mail (Microsoft 365,
            // ms_mail.dart) – nur für die Entwicklung, daher hinter der
            // Freischaltung; im Demo-Modus nicht, dort verlässt nichts das
            // Gerät.
            if (_debugUnlocked && !demoActive)
              SettingsRow(
                icon: Icons.mark_email_unread_outlined,
                label: t.mailTestTitle,
                detail: t.mailTestDetail,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MailTestPage()),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Kleiner Baustein für den Hinweis auf Fehler auf der Hauptseite.
Widget errorsRow(BuildContext context, int errors, VoidCallback onBack) {
  final k = Kit.of(context);
  final t = context.t;
  return SettingsRow(
    icon: Icons.error_outline,
    ink: k.p.cancel.ink,
    label: t.errorsFound(errors),
    detail: t.errorsFoundDetail,
    onTap: () async {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ErrorReportPage()));
      onBack();
    },
  );
}
