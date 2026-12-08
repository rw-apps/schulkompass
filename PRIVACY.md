# Datenschutzhinweis – App „Schulkompass“

Stand: 08.12.2026

## 1. Wer verantwortlich ist

Reinhard Wedhorn  
E-Mail: reinhard.wedhorn@gmx.de

„Schulkompass“ (bis Version 4.1.0+9472 „Schulportal“) ist eine inoffizielle, private und nicht kommerzielle Abwandlung der quelloffenen App [Lanis-Mobile](https://github.com/lanis-mobile/lanis). Mit dem Land Hessen, dem Schulportal Hessen und den Entwicklern von Lanis-Mobile besteht keine Verbindung.

Für die Daten **im Schulportal selbst** (Noten, Nachrichten, Stundenpläne usw.) sind deine Schule und das Land Hessen verantwortlich. Die App ist nur ein anderes Fenster auf diese Daten – wie ein Browser.

## 2. Der Grundsatz: Alles bleibt auf deinem Gerät

Die App hat **keinen eigenen Server für deine Inhalte**. Sie verbindet sich direkt mit dem Schulportal, mit der Bestellseite deines Caterers (wenn du sie einrichtest), mit Microsoft (wenn du eine Elternadresse der Schule verbindest) und etwa einmal am Tag mit GitHub, um nach einer neuen Version zu fragen (Abschnitt 4). Einzige Ausnahme ist ein kleiner Statusdienst, der je Schule festhält, ob die Elternadresse dort funktioniert; er kennt keine Namen und keine Adressen (Abschnitt 4). Angaben zu dir oder deinen Inhalten erhält der Verantwortliche nur, wenn du einem Fehlerbericht zugestimmt hast (Abschnitt 5); vom Statusdienst sieht er nur Angaben je Schule, nicht je Person (Abschnitt 4).

## 3. Was auf deinem Gerät gespeichert wird

| Was | Wozu | Wie lange |
|---|---|---|
| Schulnummer, Benutzername, Passwort fürs Schulportal | Anmeldung | bis du das Konto entfernst oder die App deinstallierst |
| Inhalte aus dem Portal (Stundenplan, Vertretungen, Termine, Nachrichten, Kurse …) | Anzeige, auch ohne Netz | wird laufend ersetzt; gelöscht mit dem Konto |
| Deine Eingaben (Klasse, Gruppenwahl, Stundenzeiten, Lehrernamen, abgehakte Hausaufgaben, gesendete Entschuldigungen, Farben, Einstellungen) | damit die App so aussieht, wie du sie eingerichtet hast | bis du sie änderst oder das Konto entfernst |
| Adresse der Bestellseite des Caterers, gelesene Gerichte und Guthaben | „Essen und Caterer“, Hinweise auf „Heute“ | bis du die Adresse löschst |
| Benutzername und Passwort beim Caterer – **nur wenn du sie hinterlegst** | automatische Anmeldung nur auf dieser Bestellseite | bis du sie löschst oder die Adresse änderst |
| Elternadresse der Schule, das Kind, dem sie zugeordnet ist, deine Auswahl der angezeigten Ordner und ein Anmeldeschlüssel von Microsoft – **nur wenn du die Adresse verbindest**; dein Passwort sieht und speichert die App nicht | Mails dieser Adresse unter „Nachrichten“ zeigen, ohne jedes Mal neu anzumelden | bis du die Adresse trennst oder das Konto entfernst |
| Absender und Betreff neuer Mails der Elternadresse | Sammel-Benachrichtigung | bis die Mail gelesen, älter als 7 Tage oder die Adresse getrennt ist |
| In der App geöffnete Anhänge von Mails und weitergegebene GiroCodes | Öffnen mit einer passenden App, Weitergabe an die Banking-App | im Zwischenspeicher; gelöscht beim Trennen der Adresse oder vom System |
| Welche Zahlungsaufforderungen du als bezahlt markiert hast (Kennung der Mail und Tag) | Anzeige „Als bezahlt markiert“; die App überweist nie selbst | bis du die Markierung zurücknimmst oder die Adresse trennst |
| Erkannte Zahlungsaufforderungen: erster Posten, Anzahl der Posten, Betrag, Frist, Eingangstag (kein Konto, kein Verwendungszweck) | Übersicht „Zahlungen“, Zeile auf „Heute“ und Hinweis bei Erinnerungen der Schule | bis die Mail in den Papierkorb verschoben oder gelöscht ist (bemerkt beim nächsten Abgleich; eine endgültig gelöschte Mail erst, wenn du sie öffnen willst; war sie als bezahlt markiert, bleibt der Eintrag ausgeblendet für den Erinnerungs-Hinweis, bis du die Markierung zurücknimmst), die Frist (ohne Frist der Eingang) über 400 Tage zurückliegt oder du die Adresse trennst |
| Erkannte Eingangsbestätigungen der Schule („Überweisung eingegangen“): Betrag, Eingangstag, die Kennung der Mail bei Microsoft und ein nicht umkehrbares Kürzel ihrer Internet-Kennung (Message-ID), damit eine kopierte Mail nicht doppelt zählt | Anzeige „Eingang bestätigt“ in Post und Übersicht, Zeile „Zahlung eingegangen“ in der Benachrichtigung; die App ordnet sie nur über Adresse, Betrag und Reihenfolge zu | bis der Eingangstag über 400 Tage zurückliegt oder du die Adresse trennst (auch wenn die Mail gelöscht wird) |
| Zustand der Elternadresse je Schulnummer (freigegeben oder nicht, seit wann) | Hinweis „Verbinden“ und einmalige Meldung, wenn die Schule freigegeben hat | bis du die App deinstallierst |
| Fehlerprotokoll **ohne Inhalte** (App-Version, Bereich, Fehlerart, Stelle im Code) | Fehlersuche | die letzten Einträge; gelöscht mit der App |
| Fachbegriffe, die die App nicht kennt, und Kontext ohne Namen (Abschnitt 5) | Fehlersuche | höchstens 40 Begriffe; löschbar unter „Erkannte Probleme“, sonst mit der App |

Passwörter und der Anmeldeschlüssel von Microsoft liegen im geschützten Schlüsselspeicher von Android (Keystore). Die Mails selbst speichert die App nicht dauerhaft; sie lädt sie beim Anzeigen von Microsoft. Beim Umzug auf ein neues Gerät (Geräteumzug) wird die Elternadresse nicht mitgenommen; dort verbindest du sie neu. Benachrichtigungen und das Startbildschirm-Widget entstehen auf dem Gerät; es gibt keinen Push-Dienst.

## 4. Mit wem die App Verbindung aufnimmt

- **Schulportal Hessen** (`*.schulportal.hessen.de`, auch das Moodle deiner Schule): Anmeldung und Inhalte. Vor der Anmeldung lädt die App die öffentliche Schulliste (`startcache.schulportal.hessen.de`).
- **Bestellseite deines Caterers** – nur wenn du unter „Essen und Caterer“ eine Adresse eingetragen hast. Die Seite läuft in einer eingebetteten Ansicht; dabei gelten die Datenschutzbestimmungen des Caterers.
- **GitHub** (GitHub Inc., USA): Etwa einmal am Tag, wenn du die App öffnest, fragt sie bei GitHub nach, ob es eine neue Version gibt, und zeigt dann einen Hinweis. Gesendet wird dabei nichts außer der Anfrage selbst; GitHub erfährt technisch bedingt deine IP-Adresse. Rechtsgrundlage ist das berechtigte Interesse des Verantwortlichen, dass du Fehlerbehebungen und Sicherheitskorrekturen erhältst (Art. 6 Abs. 1 lit. f DSGVO). Widersprechen kannst du jederzeit, indem du unter „Über die App“ → „Nach neuen Versionen suchen“ abschaltest. Außerdem öffnen sich Links, die du in der App selbst antippst (Neuigkeiten, Quellcode, Fehler melden als Issue, neue Version herunterladen, dieser Hinweis), im Browser.
- **Microsoft** (Microsoft 365 der Schule; `login.microsoftonline.com`, `graph.microsoft.com`) – nur wenn du eine Elternadresse der Schule verbindest. Die Anmeldung läuft auf der Seite von Microsoft; dein Passwort geht nur dorthin. Danach ruft die App im Auftrag der angemeldeten Person die Mails und Ordner dieses Postfachs ab, auch im Hintergrund für Benachrichtigungen, markiert geöffnete Mails als gelesen und sendet E-Mails, die du selbst in der App schreibst und abschickst. Bei der Anmeldung fragt Microsoft nach diesen Berechtigungen: dein Profil mit Name und Adresse lesen (User.Read), Mails lesen und bearbeiten (Mail.ReadWrite), Mails senden (Mail.Send) und angemeldet bleiben (offline_access). „Bearbeiten“ erlaubt auch Ändern, Verschieben und Löschen; die App nutzt davon nur „als gelesen markieren“. Die Berechtigung zum Senden wird schon bei der Anmeldung erteilt, damit die Schule die App nur einmal freigeben muss; gesendet wird nur, was du abschickst. Das Postfach betreibt die Schule bei Microsoft 365; Microsoft (für Schulen in der EU meist Microsoft Ireland Operations Ltd.) arbeitet dabei im Auftrag der Schule, und für die Daten dort gelten deren Regeln. Der Verantwortliche dieser App erhält davon nichts. Die Verbindung beendest du in der App mit „Trennen“; die Anmeldung bei Microsoft bleibt dabei im Browser gespeichert, bis du dich dort abmeldest. Die Schule kann den Zugriff jederzeit zentral sperren.
- **Prüfen der Elternadresse:** Tippst du unter „Elternadresse von der Schule? · Prüfen“ eine Adresse ein, fragt die App bei Microsoft (`login.microsoftonline.com`) nur nach dem Teil hinter dem @, ob er zu einem Microsoft-Schulkonto gehört. Die vollständige Adresse geht erst mit deiner Anmeldung an Microsoft.
- **Statusdienst „Elternadresse je Schule“** (Cloudflare Inc., USA; betrieben vom Verantwortlichen): Die App fragt, ob die Elternadresse an der Schule deines Kindes funktioniert, und meldet nach dem Prüfen oder Anmelden das Ergebnis. Übermittelt werden nur die Schulnummer, die Microsoft-Kennung der Schule und das Ergebnis („Freigabe fehlt“ oder „angemeldet“) – keine Namen, keine Mailadressen, kein Inhalt. Gespeichert wird je Schule nur der Zustand (gemeldet oder vom Verantwortlichen von Hand gesetzt) und seit wann er gilt, die Microsoft-Kennung der Schule, die Zahl und der Zeitraum der Meldungen (auch, wie viele eine abweichende Microsoft-Kennung nannten) und, wann der Verantwortliche die Schule um die Freigabe gebeten hat; IP-Adressen werden nicht gespeichert; Cloudflare verarbeitet sie technisch bedingt beim Abruf und bei Meldungen und zählt die Meldungen je IP-Adresse kurzzeitig (je Minute), damit ein Absender nicht mehr als etwa zehn Meldungen in der Minute schicken kann. Zweck: Die Freigabe wird einmal gesammelt bei der Schule angefragt, statt dass jede Familie die Schule anschreibt. Rechtsgrundlage ist das berechtigte Interesse an diesem Ablauf (Art. 6 Abs. 1 lit. f DSGVO). Abgefragt wird beim ersten Einrichten eines Kontos (bei jeder Kontoart) und im Hintergrund, solange für ein Eltern- oder Schülerkonto keine Adresse verbunden ist (gesendet wird dabei nur die Schulnummer); gemeldet wird nur nach dem Prüfen oder Anmelden. Hat der Verantwortliche das eingerichtet, schickt der Dienst ihm einmal in der Woche eine Übersicht per E-Mail: zu Schulen, deren Freigabe noch fehlt, Schulnummer, Zahl und Beginn der Meldungen, Freigabe-Link mit der Microsoft-Kennung der Schule und Tag der Anfrage; zu Schulen mit Meldungen abweichender Kennung deren Zahl und die der passenden.
- **Cloudflare** (Cloudflare Inc., USA; `*.workers.dev`): für Fehlerberichte mit deiner Zustimmung (Abschnitt 5) und für den Statusdienst oben.
- **Termine abonnieren:** Die Abo-Adresse stellt das Schulportal bereit. Dein Kalenderdienst (z. B. Google Kalender) ruft die Termine dann selbst beim Portal ab; die App ist daran nicht beteiligt.

GitHub und Cloudflare sitzen in den USA, Microsoft hat dort seinen Hauptsitz. Alle drei nehmen am EU-US-Datenschutzrahmen (Data Privacy Framework) teil; die Übermittlung stützt sich auf den Angemessenheitsbeschluss der EU-Kommission (Art. 45 DSGVO).

## 5. Fehlerberichte – nur mit deiner Einwilligung

- **Automatisch melden:** Nur wenn du zustimmst (Frage auf „Heute“ oder Einstellungen → Über die App → Fehlersuche). Ein Bericht enthält:
  - App-Version, Bereich, Fehlerart und Stellen im Code;
  - **Kontext ohne Namen:** Kontoart (Eltern, Schüler oder Lehrkraft), Zahl der Kinder im Konto, welche Module deine Schule anbietet (Dateinamen wie „kalender“), Sprache des Geräts;
  - **Fachbegriffe, die die App noch nicht kennt**, aus Spalten, die die Schule mit eigenen Wörtern füllt: die Art einer Vertretung (z. B. „Freisetzung“), die Spaltenköpfe der Anwesenheit in einer Kursmappe und die Kategorien des Kalenders. Gemeldet wird nur das einzelne Wort mit dem Bereich, in dem es stand – höchstens drei Wörter, nur Buchstaben und einfache Satzzeichen, keine Ziffern.

  Die App filtert Namen in üblicher Form (mit Anrede oder „Nachname, Vorname“), Lehrerkürzel, Klassen und Räume heraus und meldet nie Noten, Nachrichten, Hinweistexte, Vermerke zu einzelnen Stunden deines Kindes, Zugangsdaten, Schulname, Namen eigener Angebote der Schule oder Schulnummer. Die Angaben sind damit pseudonym: Aus der Liste der Module lässt sich unter Umständen auf die Schule schließen, nicht aber auf eine Person. Alles Erfasste siehst du unter „Erkannte Probleme“ und kannst es dort löschen. Wer vor dem 8.11.2026 zugestimmt hat, wird auf „Heute“ einmal gefragt, ob Kontext und Fachbegriffe dazukommen dürfen; ohne diese Zustimmung bleibt es beim Fehlerprotokoll.
- **Anonym senden:** Kann die App eine Portalseite nicht lesen, kannst du deren Aufbau senden. Alle Wörter außer festen Beschriftungen werden durch Zufallsbuchstaben ersetzt, Noten zufällig neu vergeben, Schulnummer, Bilder und Anmeldedaten entfernt. Gesendet wird erst, nachdem du die unverändert gebliebenen Wörter gesehen und auf „Senden“ getippt hast.
- **Weg:** Ein Weiterleitungsdienst bei Cloudflare legt den Bericht als Eintrag in einem **privaten** GitHub-Repository ab, das nur der Verantwortliche sehen kann. Cloudflare und GitHub erfahren dabei technisch bedingt deine IP-Adresse. Der Dienst selbst speichert sie nicht; er merkt sich nur zwei Tage lang einen nicht umkehrbaren, verschlüsselten Wert aus Tag und Adresse, um höchstens fünf Berichte je Absender und Tag anzunehmen.
- **Speicherdauer:** Berichte werden gelöscht, sobald der Fehler behoben ist, spätestens nach 12 Monaten.
- **Rechtsgrundlage:** deine Einwilligung (Art. 6 Abs. 1 lit. a DSGVO). Du kannst sie jederzeit unter Einstellungen → Über die App → Fehlersuche widerrufen; bereits gesendete Berichte bleiben davon unberührt, bis sie nach den Regeln oben gelöscht werden.

## 6. Übertragen zwischen Geräten

- **Per QR-Code:** Zugangsdaten und Eingaben gehen verschlüsselt direkt von einem Gerät zum anderen, mit einem Schlüssel, den nur das neue Gerät kennt. Es läuft nichts über das Internet.
- **Per Datei („Nur Eingaben per Datei“, „Sicherungsdatei“):** Die Datei enthält Schulnummer, Benutzername, Schulname und deine Eingaben je Konto, **keine** Passwörter. Sie ist nicht verschlüsselt; wohin du sie schickst (Mail, Messenger, Cloud), entscheidest du. Lösche sie, wenn du sie nicht mehr brauchst.

## 7. Kinder und Jugendliche

Die App wird auch mit Schülerkonten genutzt. Sie sammelt von niemandem Daten für den Verantwortlichen, außer über die freiwilligen Fehlerberichte, die keine Personendaten enthalten (Abschnitt 5), und die Meldungen an den Statusdienst, die nur die Schule betreffen (Abschnitt 4). Bei Kindern unter 16 Jahren sollten die Eltern über die Zustimmung zu Fehlerberichten entscheiden.

## 8. Was die App nicht tut

Keine Werbung, kein Tracking, keine Nutzungs- oder Login-Statistik (der Statusdienst zählt nur Meldungen je Schule, nicht je Person), keine automatisierten Entscheidungen. Die Fehlererfassung des Originals (Sentry) ist entfernt.

## 9. Deine Rechte

Du hast das Recht auf Auskunft (Art. 15 DSGVO), Berichtigung (Art. 16), Löschung (Art. 17), Einschränkung (Art. 18), Datenübertragbarkeit (Art. 20) und Widerspruch (Art. 21) sowie auf Widerruf einer Einwilligung (Art. 7 Abs. 3). Da die App fast alles nur auf deinem Gerät speichert, kannst du die meisten dieser Rechte selbst ausüben: Konto entfernen löscht die Daten dieses Kontos auf dem Gerät, App deinstallieren löscht alles (auch den Zustand der Elternadresse je Schule). Für gesendete Fehlerberichte genügt eine E-Mail an die Adresse oben.

Du kannst dich bei einer Datenschutz-Aufsichtsbehörde beschweren, zum Beispiel beim
Hessischen Beauftragten für Datenschutz und Informationsfreiheit, Postfach 31 63, 65021 Wiesbaden, https://datenschutz.hessen.de

## 10. Änderungen

Ändert sich, was die App mit Daten tut, wird dieser Hinweis angepasst; die App fragt dann erneut nach deiner Zustimmung.
