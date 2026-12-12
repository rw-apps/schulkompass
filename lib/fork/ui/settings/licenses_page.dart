import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:lanis/fork_identity.dart';
import 'package:lanis/utils/safe_launch.dart';

import '../../l10n/l10n.dart';
import '../kit.dart';
import 'settings_widgets.dart';

/// „Lizenzen“ (Über die App): Hinweis zur GPL, Quellcode, Lizenztext und die
/// Lizenzen der verwendeten Bibliotheken auf einer Seite.
///
/// Ursache (Wunsch 09.12.26): „Quellcode und Lizenz“ und „Verwendete
/// Bibliotheken“ waren zwei Zeilen in „Über die App“; ganz entfernen geht
/// nicht. Grenze, rechtlich: Die GPL-3.0 (§ 5 d) verlangt, dass eine
/// Bedienoberfläche selbst anzeigt, dass das Programm freie Software unter
/// dieser Lizenz ist, ohne Gewähr, und wie man Lizenz und Quellcode
/// bekommt; die Bibliotheken (MIT, BSD, Apache) verlangen ihre Lizenztexte
/// in der ausgelieferten App (showLicensePage).
class LicensesPage extends StatelessWidget {
  const LicensesPage({super.key, this.version});

  /// Für die Bibliotheksliste (showLicensePage).
  final String? version;

  Future<void> _open(BuildContext context, String url) => safeLaunchUrl(
    Uri.parse(url),
    context: context,
    mode: LaunchMode.externalApplication,
  );

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return SettingsScaffold(
      title: t.licenses,
      children: [
        const SizedBox(height: Sp.s),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
          child: Text(
            // Hinweise nach GPL-3.0 § 0/§ 5 d: Lizenz, Recht zum Weitergeben
            // und Ändern, keine Gewähr, Urheber (Nachprüfung 09.12.26).
            // Inhaber der Änderungen: die GitHub-Organisation des Forks.
            t.licensesIntro(
              forkAppName,
              upstreamName,
              forkRepo.split('/').first,
            ),
            style: k.body,
          ),
        ),
        const SizedBox(height: Sp.l),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.code,
              label: t.sourceCode,
              detail: forkRepoUrl.replaceFirst('https://', ''),
              onTap: () => _open(context, forkRepoUrl),
            ),
            SettingsRow(
              icon: Icons.gavel_outlined,
              label: t.licenseText,
              detail: 'GNU General Public License 3.0',
              onTap: () => _open(context, '$forkRepoUrl/blob/main/LICENSE'),
            ),
            SettingsRow(
              icon: Icons.article_outlined,
              label: t.libraries,
              onTap: () => showLicensePage(
                context: context,
                applicationName: forkAppName,
                applicationVersion: version == null
                    ? null
                    : appVersionDisplay(version!),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
