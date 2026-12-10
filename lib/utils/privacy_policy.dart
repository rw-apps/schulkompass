import 'package:liblanis/liblanis.dart';
import 'package:lanis/fork_identity.dart';

/// ISO date of the latest published privacy policy.
///
/// Bump this string when the policy is republished so users are prompted again.
// Fork: 26.10.26 neu wegen der Fehlerberichte (report_relay.dart) – alle
// werden einmal neu gefragt, weil ein neuer Empfänger dazukommt.
// 04.11.26: Datenschutzhinweis vollständig neu (Verantwortlicher,
// Rechtsgrundlagen, Speicherdauer, Rechte) – Nutzer stimmen einmal neu zu.
// 19.11.26: Die App fragt selbst einmal am Tag bei GitHub nach neuen
// Versionen (fork/update_check.dart) – neuer Empfänger, daher wie in
// PRIVACY.md Abschnitt 10 zugesagt einmal neu fragen. Merkpunkt: Bei
// Verteilung über Google Play Hinweis erneut prüfen und neu datieren.
// 08.12.26 (Freischaltung, Schule hat zugestimmt): Elternadressen der Schule
// über Microsoft (fork/mail) – neuer Empfänger, daher einmal neu fragen;
// gemeinsam mit mailPublic (fork/mail/mail_access.dart). Am selben Tag
// (9546) entfiel der Statusdienst wieder und die Schüleradresse kam dazu;
// weniger Empfänger, kein neues Datum (9544/9545 lief nur auf einem
// Testgerät). 09.12.26 (9548): eine Zeile mehr in der Tabelle (Tag des
// Verbindens, nur auf dem Gerät) – kein neuer Empfänger, kein neues Datum.
// 09.12.26 (9549): Angebote der Schule in der App statt im Browser –
// dieselben Anbieter wie bisher, nur ein anderes Fenster; kein neues Datum.
// 09.12.26 (9555, Reinhard): doch neues Datum – die App speichert seit 9549
// Cookies, Seitendaten und Downloads fremder Anbieter selbst; das ist eine
// neue Verarbeitung, und Abschnitt 10 sagt dafür eine neue Zustimmung zu
// (Nachprüfung 09.12.26). Alle stimmen einmal neu zu.
// 09.12.26 (9556): Absenderprüfung der Zahlungsmails – liest Kopfzeilen
// derselben Mails beim selben Empfänger (Microsoft), speichert nur „geprüft“
// je Eintrag; kein neuer Empfänger, kein neues Datum.
// 10.12.26 (9560): Dokumentenscanner für Abgaben (Google-Play-Dienste
// unter Android, Apple VisionKit) – neuer Anbieter-Dienst auf dem Gerät,
// daher wie in Abschnitt 10 zugesagt neues Datum und neu fragen.
// Datum hier und in PRIVACY.md („Stand“) gleich halten.
const privacyPolicyPublishedAt = '2026-12-10';

/// Canonical privacy policy URL (About + login + gate screen).
const privacyPolicyUrl = forkPrivacyPolicyUrl;

/// [shared_settings] key for the last accepted [privacyPolicyPublishedAt].
const privacyPolicyAcceptedVersionKey = 'privacy-policy-accepted-version';

bool isPrivacyPolicyAccepted(TypedSettings shared) {
  return shared.getString(privacyPolicyAcceptedVersionKey) ==
      privacyPolicyPublishedAt;
}

void acceptPrivacyPolicy(TypedSettings shared) {
  shared.setString(privacyPolicyAcceptedVersionKey, privacyPolicyPublishedAt);
}

/// Whether background fetch may authenticate (same gate as cold-start auth).
bool shouldRunBackgroundFetch(TypedSettings shared) {
  return isPrivacyPolicyAccepted(shared);
}
