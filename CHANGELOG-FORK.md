## Schulkompass (rw-apps, bis 9472 „Schulportal“) – Änderungen gegenüber Lanis-Mobile

**5.8 (9580)** – Hinweis „Neuer Stundenplan“, Widget in den Ferien

- Heute: Weicht der Stundenplan an einem Schultag von dem des letzten Schultags ab, steht sieben Tage lang über dem Plan „Neuer Stundenplan seit …“ – das ganze Jahr, also auch zum Halbjahr. Nennt das Portal ein „gültig ab“, gilt dieses Datum („ab Mo 1.2.“, wenn es noch kommt). Jede Änderung zählt, auch ein einzelner Raum; was sich geändert hat, steht nicht da. Ein in Ferien eingestellter Plan fällt am ersten Schultag danach auf.
- Widget, alle Größen: Sind alle gezeigten Kinder gleich frei und leuchtet kein Symbol, steht eine gemeinsame Zeile „Ferien bis Di. 12.1.“ mit den Namen darunter. Vorher stand der Text je Kind, in der Leiste abgeschnitten neben fünf blassen Symbolen.
- Widget: Sonst zeigen freie Tage je Kind nur noch leuchtende Symbole (z. B. knappes Guthaben); im Raster ab drei Kindern steht die Kurzform „bis 12.1.“.

**5.7 (9579)** – Neuer Stundenplan nach den Sommerferien, Widget an freien Tagen

- Sommerferien: Solange im Portal noch der Plan des alten Schuljahres steht, zeigen „Heute“ und Widget für den ersten Schultag „Stundenplan folgt“ statt Stunden und Uhrzeiten. Als neu gilt der Plan, sobald „gültig ab“ nach dem letzten Schultag liegt oder sein Inhalt sich geändert hat. Fürs Halbjahr gilt das nicht (dort bleibt der Plan oft gleich).
- Widget: An freien Tagen steht einheitlich „Heute“ mit „Ferien bis …“, auch am Wochenende in den Ferien. Vorher wechselte die Marke in den letzten sechs Ferientagen auf den Wochentag des ersten Schultags.
- Widget: Am letzten freien Tag steht ab 17 Uhr der nächste Schultag mit Uhrzeiten, wie sonntagabends der Montag. Arbeiten und Vertretungen des ersten Schultags leuchten erst dann, nicht mehr unter „Heute“.

**5.6 (9578)** – Ferien einheitlich, Widget in den Ferien

- „Heute“ und Widget schreiben bei allen Kindern „Ferien bis …“. Vorher stand dort der Titel aus dem Kalender der Schule, z. B. „Schöne Ferien bis …“.
- Widget: In den Ferien steht tagsüber kein normaler Schultag mehr. Vorher lud die Hintergrundprüfung den Schulkalender erst ab 19 Uhr und überschrieb bis dahin den richtigen Stand. Jetzt lädt sie ihn einmal am Tag und merkt sich die freien Tage.
- Widget: Ferien zeigen ihr echtes Ende (vorher endeten sie nach drei Tagen, „Ferien bis Fr. 25.12.“ statt 12.1.). Freie Tage kennt es jetzt sieben statt drei Tage voraus. Liegt der nächste Schultag eine Woche oder länger entfernt, steht dort der Ferientag statt des Plans in drei Wochen; am Wochenende in den Ferien steht „Ferien bis …“ statt der Uhrzeiten des ersten Schultags.
- Heute: An einem Schultag ohne Unterricht direkt vor den Ferien steht „Ab morgen – Ferien bis …“ statt „Heute“.
- Hintergrundprüfung: Die Kontoart eines Kontos ohne gespeicherte Art wird nur noch ermittelt, wenn in dem Lauf eine Meldung ansteht – nicht mehr nachts und nicht bei ausgeschalteten Meldungen.
- Neuer Test: ein Schuljahr Tag für Tag (Ferien, Brückentage, Feiertage, Sommerferien) für „Heute“ und die Widget-Datei (test/fork/calendar_year_test.dart).

**5.5 (9577)** – Ferien auf „Heute“

- Vor und in den Ferien steht groß „Ferien bis Dienstag, 12. Januar“ statt „Nächster Schultag“. Der erste Schultag folgt als kleiner Kasten mit Datum, Beginn und erstem Fach; Antippen öffnet ihn im Kalender. Am letzten Ferientag steht wieder der ganze Plan.
- An den Ferientagen selbst fehlte das Ende der Ferien bisher.

**5.4 (9576)** – Konten ohne bekannte Kontoart

- Hintergrundprüfung: Ein Konto, dessen Art (Schüler, Eltern, Lehrkraft) noch nicht gespeichert ist – etwa nach einem älteren Geräteumzug –, gilt nicht mehr als Schülerkonto. Die App fragt die Art beim nächsten Lauf einmal beim Portal ab und merkt sie sich. Ist sie danach noch unbekannt, kommen für dieses Konto keine Meldungen, bis es einmal in der App geöffnet wurde. Vorher hätte ein Lehrerkonto so den Vertretungsplan der ganzen Schule gemeldet.

**5.3 (9575)** – „Alle“ mit Lehrerkonto

- „Heute → Alle“ und der Kalender zeigen die Pläne der anderen Konten auch dann, wenn das aktive Konto keinen Plan hat (z. B. ein Lehrerkonto). Vorher stand dort nur ein Hinweis.

**5.2 (9574)** – Lehrerkonten

- Lehrerkonten: „Mein Unterricht“ und der Vertretungsplan werden nicht mehr mit der Schüleransicht gelesen. Vorher gab es bei jedem Abruf einen Fehler mit erneuter Anmeldung; der Vertretungsplan der ganzen Schule wäre einzeln gemeldet worden.
- Für Lehrkräfte stehen „Mein Unterricht“, Stundenplan und Vertretungsplan unter „Mehr“ und öffnen im Portal. „Unterricht“, „Heute“ und „Kalender“ sagen klar, dass es die Lehreransicht in der App noch nicht gibt.
- Anonymer Export im Lehrerkonto: liest zusätzlich den eigenen Stundenplan, die Aufsichten, die freien Räume, „Mein Tag“ und die eigenen Vertretungen – nur lesend, als Grundlage für eine spätere Lehreransicht.

**5.1 (9573)** – Übersetzungen vollständig, Erklärung der Tagesleiste

- Heute: Ein (i) neben „Stundenplan“ erklärt die Farben der Tagesleiste, den Punkt und das Antippen der Abschnitte.
- Restliche feste Texte übersetzt: „OK“, „Abbrechen“/„Öffnen“ beim Link-Fenster, Download-Fenster, „Technische Details“ bei Fehlern, Moodle-Fehlermeldung und die Beschreibung des Benachrichtigungskanals (vorher teils Englisch).
- Ein Wächter-Test stellt sicher, dass alle Texte zentral in den Übersetzungsdateien stehen und Deutsch, Englisch und Türkisch vollständig sind (lib/fork/l10n/README.md).

**5.0 (9572)** – Eigene Versionsnummer

- Schulkompass zählt jetzt eigene Versionen: 5.0, 5.1, 5.2 … Die Zahl in Klammern ist die Build-Nummer wie bisher. „Über die App“, Startbild und der Update-Hinweis zeigen „5.0 (9572)“.
- Türkisch: einheitlich „Sie“ (siz) statt gemischter Anrede.
- Übersetzungen korrigiert: E-Mails stehen unter „Nachrichten“ (en/tr), „Meldung abgelehnt“ (en), türkische Anführungszeichen.

**4.1.0+9571** – Geräteumzug mit mehreren Konten

- Geräteumzug und Datei-Import: Bekommen mehrere Konten eine neue Essensseite, fragt die App in einem Fenster mit Häkchen statt einmal je Konto. Seiten bekannter Caterer sind vorab angehakt, unbekannte nicht.
- Kalender: Die Nachrichten der Schule werden nur noch einmal je Abruf ausgelesen, nicht bei jedem Neuaufbau.

**4.1.0+9570** – Gründliche Prüfung: falsche Anzeigen und Abläufe

- Neu: Nachrichten der Schule aus dem Vertretungsplan (z. B. „Unterrichtsschluss nach der 4. Stunde“) stehen auf „Heute“ bei den Hinweisen und im Kalender über den Stunden des Tages.
- Geräteumzug per QR-Code und Wiederherstellung aus einer Sicherung: Neue Essensseiten müssen einzeln bestätigt werden (wie beim Datei-Import).
- Stundenplan: Eine unlesbare Zeitangabe des Portals verschiebt nicht mehr die Zeiten aller folgenden Stunden.
- Fehlstunden landen nicht mehr beim falschen Kurs (Kurs-Nummern wie 12 und 123).
- Dateispeicher und Vertretungsplan zeigen bei abgelaufener Anmeldung oder einer fremden Portalseite einen Fehler statt „keine Einträge“; der Dateispeicher meldet sich dann neu an.
- Nachrichten und Kursmappen: Eine ungewöhnliche Zeile fehlt nur einzeln, statt die ganze Ansicht scheitern zu lassen. Datumsangaben wie „6.10.2026“ werden richtig gelesen.
- Speichern einer Datei meldet Fehler; eine leere Datei bleibt nicht mehr zurück.
- Zurück während des Ladens (Anmeldung, Teilen, Speichern) schließt keine fremde Seite mehr.
- Gruppenwahl und Lehrernamen im Kalender gehen nicht mehr verloren, wenn die Seite gerade neu lädt.
- Wird ein Kinderkonto entfernt, schließen sich seine offenen Unterseiten in den anderen Reitern.
- Moodle-Anmeldung: verständliche Fehlermeldung statt „Bad state“.
- Neue Wächter-Tests verhindern die gefundenen Muster künftig.

**4.1.0+9569** – Kursdateien ohne Absturz

- Kursseite: Datei öffnen, teilen oder speichern stürzte ab, wenn die Liste „Unterricht“ darunter inzwischen neu aufgebaut wurde (z. B. nach einem Kontowechsel). Die Kursseite nutzt jetzt immer ihre eigene Route (Fehlerbericht 23).
- Gleicher Fehler beim Zahnrad im Wochenplan „Essen“ behoben. Ein Wächter-Test verhindert das Muster künftig; Datei-Aktionen stürzen in so einem Fall nicht mehr ab, sondern vermerken ihn im Fehlerbericht.

**4.1.0+9568** – Anmeldung bleibt frisch

- Zurück in die App nach mehr als 2 Minuten: Die App prüft die Anmeldung und meldet sich bei Bedarf still neu an. Bisher merkte sie eine im Portal abgelaufene Sitzung erst, wenn ein Abruf scheiterte.
- Konto entfernen und „Abmelden“ melden nicht mehr beim Schulportal ab (wie Kontowechsel seit 9567); das Konto wird vom Gerät entfernt.
- Wurde das Passwort anderswo geändert, versucht die App die Neuanmeldung je Abruf nur noch einmal statt für jede Quelle – sonst drohte eine Sperre des Portals.
- Kalender, Woche: Stunden mit Ausfall, Vertretung oder Raumänderung öffnen wieder den Tag mit der Änderung, nicht den Kurs.
- Kalender, Tag: Info-Knopf an jeder Stunde mit Kurs öffnet Lehrkraft und Details.
- Gerätewechsel: Das neue Gerät erinnert daran, die Schul-E-Mail neu zu verbinden (sie wird nicht übertragen).

**4.1.0+9567** – Hintergrundabruf meldet nicht mehr ab

- Der Abruf im Hintergrund (App geschlossen) meldet sich am Ende nicht mehr beim Schulportal ab. Bisher beendete er womöglich auch die Anmeldung auf anderen Handys mit demselben Konto (z. B. Eltern mit denselben Schülerkonten); dort öffneten sich dann Dateien erst nach einem Neustart. Die Sitzung des Abrufs läuft im Portal von selbst ab.
- Ebenso ohne Abmelden: Konto wechseln und der Neuaufbau der Familie. Abmelden auf Wunsch und Konto entfernen melden weiterhin ab.
- Wirkt vollständig, sobald alle Handys mit denselben Konten diese Version haben.

**4.1.0+9566** – Dateien öffnen nach abgelaufener Sitzung

- Kursdateien (z. B. Bilder der Lehrkraft) öffnen sich jetzt auch dann, wenn das Portal die Anmeldung inzwischen beendet hat: Die App meldet sich einmal neu an und lädt die Datei. Bisher kam nur „Fehler“, erst ein Neustart half.
- Scheitert das Öffnen selbst, erscheint jetzt eine Fehlermeldung, statt dass die Kursseite zugeht.

**4.1.0+9565** – Vom Kalender direkt zum Fach

- Heute: Arbeiten unter „Demnächst“ öffnen jetzt zuverlässig die Kursseite. Ursache: Gab es zwei Kurse mit gleichem Namen, fand die App für das ganze Konto keinen Kurs; Arbeiten mit Stufe oder Kursart im Titel („Q2 Deutsch LK“) passten ebenfalls nicht. Arbeiten aus der Kursmappe kennen ihren Kurs jetzt direkt.
- Kalender, Tag: Eine Stunde antippen öffnet die Kursseite. Lehrkraft und „Name eintragen“ gibt es weiterhin über langes Drücken.
- Kalender, Woche: Eine Stunde antippen öffnet die Kursseite; der Tag öffnet sich über den Wochentag oben.
- Kalender, Termine: Arbeiten lassen sich antippen und öffnen das Fach.
- Ohne passenden Kurs (etwa eine AG) bleibt alles wie bisher.

**4.1.0+9564** – Vom Hinweis direkt zum Fach

- Heute: Ein Hinweis zu einem Fach (Arbeit, Ausfall, Vertretung, Raum) öffnet die Kursseite dieses Fachs. Gibt es keinen passenden Kurs (etwa eine AG), öffnet er wie bisher den Tag bzw. „Arbeiten & Noten“.
- Heute: Arbeiten unter „Demnächst“ lassen sich antippen und öffnen ebenfalls das Fach.
- Die verbundene Adresse heißt in der App überall „Schul-E-Mail“ statt „Elternadresse“ oder „Schüleradresse“.

**4.1.0+9563** – Zahlungen auch an Schülerkonten

- Zahlungen: Die App wertet Zahlungsaufforderungen aus jeder verbundenen Adresse aus, auch wenn sie an einem Schülerkonto hängt. Ursache: Manche Schulen haben schon Elternadressen, aber noch keine Elternkonten im Schulportal – dann fehlte die Übersicht „Zahlungen“.
- Je Konto gibt es weiterhin nur eine Adresse. Grenze: Ist dasselbe Kind mit Schüler- und Elternkonto eingerichtet und schickt die Schule an beide Adressen, kann eine Zahlung doppelt erscheinen.
- Auf einem neuen Gerät erscheinen bestätigte Zahlungen gleich: Die Prüfung des Absenders läuft weiter, bis alle Zahlungsmails geprüft sind, und prüft Aufforderungen und Bestätigungen abwechselnd.
- Datenschutzhinweis entsprechend angepasst (Abschnitt 4).

**4.1.0+9562** – Kleinigkeiten aus der Durchsicht

- Heute: Das Guthaben steht unter „Essen“ statt unter „Heute“ – es gilt ja nicht nur heute.
- Tagesleiste: Ein Abschnitt lässt sich antippen; darunter steht dann diese Stunde. Ein Punkt zeigt, welche Stunde „Danach“ meint.
- Zahlungen: „Eingang bestätigt“ steht als Fläche wie die Frist und fällt so mehr auf.
- Knöpfe und Häkchen überall in denselben Farben.
- Abgabe: Der Satz zur Löschung nennt das Schulportal.
- Gründliche Prüfung aller Änderungen seit 9557:
  - Fotografierte Seiten und angefangene Chat-Nachrichten bleiben, wenn man auf eine Benachrichtigung oder das Widget tippt.
  - Angebote der Schule: Knöpfe, die per „#“ oder „javascript:“ ein Fenster öffnen, funktionieren; neue Fenster gehen auf langsamen Handys nicht mehr verloren.
  - Chat quer mit Tastatur läuft nicht mehr über; Fehlerberichte lassen sich wieder öffnen und sind überall geschwärzt.

**4.1.0+9561** – Abgabe: Datei vor dem Abgeben ansehen

- Abgabe: Ein Tipp auf eine gewählte Datei öffnet sie, etwa das PDF aus „Fotografieren“, bevor es abgegeben wird.

**4.1.0+9560** – Abgabe: mehrere Seiten als PDF

- Abgabe: „Fotografieren“ nimmt Seite für Seite mit der Kamera auf („Seite dazu“). In der Vorschau lassen sich Seiten drehen, löschen und durch Halten und Ziehen sortieren.
- „Übernehmen“ macht daraus ein PDF, jede Seite hoch oder quer wie das Foto. Es wird verkleinert, bis es unter die Grenze der Abgabe passt. Nimmt die Abgabe kein PDF, gehen die Seiten als einzelne Bilder.
- Name aus Fach und Datum, änderbar. Gleiche Namen bekommen „(2)“.
- Ort und Kameradaten werden aus den Fotos entfernt. Die Fotos bleiben nicht im Speicher liegen.
- Ab 2 Seiten fragt „Zurück“, ob die Seiten verworfen werden sollen.
- Ohne Google-Dienste; der Datenschutzhinweis bleibt unverändert.

**4.1.0+9559** – Offene Punkte aus den Prüfungen

- Angebote der Schule: Knöpfe, die ein neues Fenster öffnen, funktionieren jetzt auch auf Android. „Zurück“ hängt nicht mehr an Weiterleitungen fest. Abmelde-Links sind auch in eingebetteten Rahmen gesperrt.
- Hochladen in Angeboten: Die App fragt bei Foto-Feldern vorher nach der Kamera-Erlaubnis, sonst fehlte die Kamera in der Auswahl.
- Foto je Kind: Die Wahl hängt am Konto und geht beim Umzug auf ein neues Gerät mit.
- Absturzbericht: Adressen, Mailadressen, Cookies und Schlüssel werden vor dem Kopieren oder Mailen geschwärzt.
- Dateien öffnen: Andere Apps sehen nur noch den Zwischenspeicher der App.
- Microsoft trennen: Danach kommt ein Hinweis, wie man den Zugriff bei Microsoft ganz entzieht.

**4.1.0+9558** – Dateien im Unterricht, Neues, schlankere App

- Unterricht: Dateien stehen als ganze Zeile mit lesbarem Namen, Art und Größe. Über die drei Punkte lassen sie sich öffnen, teilen oder speichern.
- Anwesenheit steht als Zeile „Nicht da: …“ unter dem Datum statt als rote Pille. Rot ist sie nur bei echtem Fehlen, bei einer Schulveranstaltung grau.
- „NEU“ markiert Einträge, Themen und Dateien seit dem letzten Besuch. Das gilt auch für Dateien, die nachträglich an alte Einträge kommen.
- Webadressen in Einträgen und Hausaufgaben lassen sich antippen.
- Nachrichten: Oben steht „Zum Kurs …“, wenn die Lehrkraft das Kind unterrichtet.
- Chat: schlichtes Eingabefeld statt Formatierleiste.
- 29 Pakete weniger in der App, die Lizenzliste wird kürzer.

**4.1.0+9557** – Nachprüfung: ältere Fehler

- Nachrichten: Antwortet das Portal nach dem Absenden nicht mehr, meldet die App „unklar“ statt „fehlgeschlagen“ und bittet, erst nachzusehen – so geht eine Nachricht nicht versehentlich doppelt raus. Im Verlauf lädt sie dazu gleich neu. Eine Fehlzeit gilt dann nicht als entschuldigt.
- Essen: Nach einem Wechsel des Kontos in den Angeboten der Schule oder in Moodle bestellt die App für ein anderes Kind erst wieder, wenn sie es selbst beim Caterer angemeldet hat. Fragt der Caterer nach dem Bestellen ein zweites Mal nach, bestätigt die App das nicht mehr selbst; das Ergebnis heißt dann „unklar“ mit dem Text des Caterers.
- Krankmeldungen: Eine Meldung zählt nur für das Kind mit diesem ersten Vornamen – „Anna Lena“ gilt nicht mehr auch für eine Schwester „Lena“.
- Neues Passwort: Das Eingabefeld schließt sauber; das geprüfte Passwort wird auch gespeichert, wenn die Seite inzwischen zu ist.
- Fehlerberichte: Ein Fehler, der während des Sendens auftritt, geht beim nächsten Bericht mit.

**4.1.0+9556** – Absenderprüfung für Zahlungen, mehr Schutz

- Zahlungsmails: Zahlungskarte, Kopierknöpfe, GiroCode, die Zeile auf „Heute“ und die Meldung „Zahlung“ gibt es nur noch für Mails, die nachweislich vom Schulmanager kommen (Microsoft hat Absender und Unterschrift des Schulmanagers geprüft). Sieht eine Mail nur so aus, zeigt die App eine Warnung statt der Karte. Eingangsbestätigungen zählen ebenso nur mit geprüftem Absender. Unter dem Namen steht in jeder Mail die Absenderadresse.
- Antworten: Geht die Antwort an eine andere Domain als die des Absenders und nicht an die eigene Schule, weist die App darauf hin; bei einem Empfänger steht seine Adresse da.
- Essen: Über der Bestellseite steht eine Leiste wie bei den Angeboten der Schule – zurück, vor, Adresse mit Schloss, neu laden.
- Eingaben per Datei: Setzt die Datei eine andere Bestellseite für „Essen“, fragt die App einzeln nach und kann die bisherige behalten.
- Neuer Schalter „Im App-Wechsler verbergen“ unter Darstellung (Android): leere Vorschau, keine Bildschirmfotos.
- Geräteübertragung: Der Prüfcode hat 8 statt 6 Ziffern. Beide Geräte brauchen dafür diese Version.
- Kürzerer Hinweis in der Zahlungskarte.

**4.1.0+9555** – Nachprüfung: Zahlungen, Angebote, Bedienungshilfen

- Zahlungen: Eine Erinnerung der Schule, die nach der Frist mit einer ganz neuen Frist kommt, zählt jetzt als dieselbe Zahlung, sofern die Schule dazwischen keinen Eingang bestätigt hat (vorher zwei Zahlungen und nach der Überweisung „1 von 2“). Dieselbe Mail an zwei Adressen eines Kindes zählt einmal, auch wenn bei einer Kopie die Frist noch fehlt. „Heute“ und die Übersicht zählen bei gemeinsamer und eigener Adresse gleich. Scheitert die Suche, versucht es die App bei der Rückkehr erneut; das Trennen einer Adresse verschiebt den Tag des Verbindens nicht mehr. Alte Zahlungen von vor dem Verbinden gelten auch in einer Gruppe gleich hoher Zahlungen als erledigt und stehen im Archiv; eine Bestätigung zählt dann für die neue Zahlung – auf „Heute“, in der Übersicht und in der Fristmeldung gleich.
- Angebote der Schule: Beim Wechsel des Kindes leert die App jetzt auch den Seitenspeicher der Anbieter, nicht nur die Cookies. Seiten können Telefon, Mail oder Browser nicht mehr wiederholt ohne Antippen öffnen. Fotos aus der Kamera lassen sich hochladen, sofern die App die Kamera benutzen darf (etwa nach dem QR-Code unter „Anderes Gerät“). Downloads: Dateinamen mit Umlauten bleiben erhalten, Cookies gehen nur an passende Adressen, Weiterleitungen nur verschlüsselt, ein Download bricht beim Verlassen ab.
- Datenschutzhinweis ergänzt (Stand 09.12.2026): Die eingebetteten Angebote der Schule stehen jetzt auch im Grundsatz, und was die App dabei speichert, ist genauer beschrieben. Die App bittet deshalb einmal neu um Zustimmung.
- Einstellungen: Das Blatt eines Kindes lässt sich bei großer Schrift scrollen. Wegbeschreibungen nennen „Anderes Gerät“ statt „Daten“. Kürzere Seitentitel.
- Bedienungshilfen: Schulportal und Einstellungen oben in „Mehr“, die untere Leiste, die Hinweise auf „Heute“ und die Knöpfe der Ersteinrichtung lassen sich mit Schalterbedienung und Voice Access auslösen; Schalter werden mit ihrer Bezeichnung angesagt.
- Sicherheit: Das Widget-Einstellungsfenster öffnet nur für Widgets dieser App. Von einem abgelehnten Passwort merkt sich die App nur noch eine kurze, gesalzene Kennung; die alte Form wird bei der nächsten Prüfung ersetzt.

**4.1.0+9554** – Einstellungen: anderes Gerät, Lizenzen

- Neuer Abschnitt „Anderes Gerät“ direkt in den Einstellungen: App auf ein anderes Handy bringen (QR-Code oder Link, auch für andere Eltern), Konten von einem anderen Gerät holen oder an eines senden, Eingaben per Datei. Die Unterseite „Zwischen Geräten übertragen“ und „App weitergeben“ in „Über die App“ entfallen.
- „Quellcode und Lizenz“ und „Verwendete Bibliotheken“ sind zu einer Zeile „Lizenzen“ zusammengefasst; die Seite nennt Lizenz, Quellcode, Lizenztext und die Bibliotheken.

**4.1.0+9553** – „Mehr“: Schulportal und Einstellungen oben

- „Schulportal“ (im Browser öffnen) und das Zahnrad für die Einstellungen stehen jetzt in der Kopfzeile neben „Mehr“ statt als Zeilen in der Liste – die Liste rückt nach oben.

**4.1.0+9552** – Einstellungen aufgeräumt

- Der Abschnitt „Daten“ entfällt: „Zwischen Geräten übertragen“ steht jetzt bei den Kindern unter „Konto wechseln oder hinzufügen“, „Termine abonnieren“ bei den Benachrichtigungen.
- „Foto aus dem Portal“ lässt sich je Kind einstellen (im Blatt des Kindes, nur Schülerkonten) statt einmal für alle.
- Startbildschirm-Widget: Kinder wählt man wie sonst mit Schaltern; Texte und Legende sind kürzer.

**4.1.0+9551** – Angebote: Zurück in die App, Leiste zum Blättern

- In Angeboten der Schule (bettermarks u. Ä.) führt der Pfeil oben jetzt mit einem Tipp zurück in die App. Zum Blättern innerhalb des Angebots gibt es eine schmale Leiste über der Seite: zurück, vor, die Adresse der angezeigten Seite und neu laden. Anmelde- und Weiterleitungsseiten stehen nicht mehr im Verlauf.
- „Heute“ sucht die Zahlungsmails beim ersten Öffnen nach dem Start neu – eine schon bestätigte Zahlung verschwindet dort, ohne dass man erst die Übersicht öffnen muss.

**4.1.0+9550** – Zahlungen: Kopien zählen einmal, Daten in der Übersicht

- Liegt dieselbe Zahlungsaufforderung in zwei Ordnern (etwa Posteingang und Archiv), zählt sie jetzt als eine Zahlung. Vorher stand dann „1 von 2 Eingängen bestätigt“, obwohl es nur eine Aufforderung gab. Die App sucht die Zahlungen beim Öffnen der Übersicht einmal neu, damit das auch für schon gespeicherte Zahlungen gilt.
- Die Übersicht „Zahlungen“ zeigt je Zahlung, wann die Mail kam und wann die Schule den Eingang bestätigt hat („Mail vom 12.10. · bestätigt am 26.10.“).

**4.1.0+9549** – Angebote der Schule mit dem richtigen Kind

- Angebote unter „Mehr“ wie bettermarks oder Matheretter öffnen sich jetzt in der App statt in Chrome. Die Anmeldung beim Anbieter läuft so über das gewählte Kind; vorher landete man in Chrome oft auf der Anmeldeseite der Schule eines Geschwisters.
- Downloads aus solchen Angeboten lädt die App selbst; „Öffnen“ zeigt sie mit einer passenden App (sonst Teilen). Installationsdateien lädt sie nie. „Datei auswählen“ und neue Fenster funktionieren in der Ansicht.
- Öffnest du ein Angebot oder Moodle für ein anderes Kind, meldet die App die Angebote vorher ab, damit niemand im Konto des Geschwisters landet. Die Anmeldung beim Caterer erneuert die Essensseite dann selbst, wenn der Zugang hinterlegt ist.
- Google-Anmeldungen öffnen sich weiter im Browser (Google erlaubt sie nicht in Apps); „Im Browser öffnen“ sagt jetzt dazu, dass man sich dort selbst anmelden muss.

**4.1.0+9548** – Alte Zahlungen beim Verbinden gleich ins Archiv

- Beim ersten Verbinden einer Elternadresse holt die App auch frühere Zahlungsaufforderungen. Was damals schon bestätigt war oder dessen Frist mehr als 4 Wochen zurückliegt (ohne Frist: der Eingang), steht jetzt gleich im Archiv mit „vor dem Verbinden eingegangen“ – nicht auf „Heute“ und nicht unter „Ohne Bestätigung“. Erinnert die Schule danach an eine solche Zahlung, steht sie wieder auf „Heute“.
- Für schon verbundene Adressen gilt der erste Start mit dieser Version als Verbinden.

**4.1.0+9547** – Zahlungen leichter finden

- „Zahlungen“ steht ganz oben unter „Mehr“, sobald eine Elternadresse verbunden ist, mit dem Stand in einer Zeile („2 ohne Bestätigung · 3 bestätigt“). Die Übersicht zeigt oben alle Zahlungen ohne Eingangsbestätigung der Schule, überfällige zuerst, darunter bestätigte und selbst markierte; ältere stehen im Archiv.
- Auf „Heute“ steht eine Zahlung jetzt vom Eingang der Aufforderung an, bis die Schule den Eingang bestätigt oder du sie als bezahlt markierst – auch nach der Frist („Frist war Di 1.12.“). Sie steht als eigener Kasten „Zahlung“ über „Heute“, damit sie nicht wie heute fällig aussieht.
- „Als bezahlt markieren“ fragt nach, solange die Schule den Eingang nicht bestätigt hat.
- Der Reiter „Zahlungen“ in „Post“ entfällt; ein Tipp auf eine Meldung nur mit Zahlungen öffnet die Übersicht direkt.

**4.1.0+9546** – E-Mail der Schule: einfacher, ohne eigenen Server

- „Elternadresse verbinden“ steht jetzt bei jedem Eltern- und Schülerkonto. Nach der Anmeldung bei Microsoft zeigt die App nur noch: Anmeldung möglich, Freigabe fehlt oder Adresse nicht nutzbar. Fehlt die Freigabe, lassen sich die Infos für die Schule mit einem Tipp weitergeben.
- Kein Statusdienst mehr: Die App fragt keinen eigenen Server, ob eine Schule freigegeben ist – das sagt Microsoft bei der Anmeldung. Schulen geben Schulkompass selbst über eine eigene Seite frei.
- Eine Elternadresse gilt gleich für Geschwister an derselben Schule; danach fragt die App, ob es noch eine weitere Elternadresse gibt, und ordnet sie dem gewählten Kind zu.
- Im Schülerkonto heißt es „Schuladresse verbinden“; deren Mails stehen als „Schüleradresse“ unter Post. Zahlungsaufforderungen wertet die App nur aus Elternadressen aus.
- Datenschutzhinweis entsprechend gekürzt.

**4.1.0+9545** – Post: mehr Platz für die Liste

- Über der Liste in „Post“ ist es kompakter: „Neue Nachricht“ ist ein runder Stift-Knopf neben der Überschrift, Suche und Auswahl der Postfächer teilen sich eine Zeile. Das Suchfeld nennt die gewählten Postfächer („Schulportal + Elternadresse durchsuchen“), der Knopf daneben öffnet die Auswahl. So sind etwa zwei Nachrichten mehr zu sehen.

**4.1.0+9544** – Elternadresse der Schule in der App

- Eltern können die E-Mail-Adresse, die ihnen die Schule bei Microsoft 365 eingerichtet hat, mit dem Kind verbinden: im Blatt des Kindes, bei der Einrichtung eines Kontos oder unter „Nachrichten“. Ihre Mails erscheinen dann unter „Nachrichten“, neue Mails in der Sammelbenachrichtigung; Zahlungsaufforderungen und Eingangsbestätigungen der Schule fasst die Liste „Zahlungen“ zusammen.
- Ob eine Schule die App bei Microsoft freigegeben hat, erfährt die App über einen kleinen Statusdienst je Schule (nur Schulnummer, Microsoft-Kennung der Schule und Ergebnis, keine Namen, keine Adressen). Ohne Freigabe bleibt „Verbinden“ aus, und die App zeigt „in Vorbereitung“. Im Vorführmodus bietet die App die Elternadresse nicht an.
- Neuer Datenschutzhinweis (Stand 08.12.2026): Er nennt Microsoft und den Statusdienst; die App fragt einmal neu nach der Zustimmung.

**4.1.0+9543** – Weitere Meldungen führen an ihre Seite

- „Wahl offen“: Ein Tipp öffnet gleich das Wahltool des Kindes (unter „Mehr“), statt „Heute“.
- Sammelmeldung nur mit nicht bestelltem Essen eines Kindes: Ein Tipp öffnet „Essen“ dieses Kindes.
- Sammelmeldung nur mit Zahlungsfristen der Elternadresse: Ein Tipp öffnet „Nachrichten“ mit der Liste „Zahlungen“; zusammen mit neuen Nachrichten die Liste „Nachrichten“.

**4.1.0+9542** – Tipp auf eine Nachrichten-Meldung öffnet die Nachrichten

- Meldet die Sammelbenachrichtigung nur neue Nachrichten (Lehrkraft, Elternadresse), öffnet ein Tipp darauf jetzt den Reiter „Nachrichten“ statt „Heute“ – mit allen Kindern und der Liste „Nachrichten“ ohne Suchfilter, auch wenn die Meldung später still aktualisiert wurde. Ist auch Ausfall, Vertretung oder eine Zahlungsfrist neu dabei, bleibt es bei „Heute“, wo alles steht.

**4.1.0+9541** – Stundenbezeichnungen übersetzt

- „3. Stunde“, „1.–2. Stunde“ und „2. Block“ erscheinen in der englischen und türkischen App übersetzt („Period 3“, „Periods 1–2“, „Block 2“ bzw. „3. ders“) – im Stundenplan ohne Uhrzeiten, in „Heute“, in den Kursdetails, in der Sammelmeldung und im Formular der Krankmeldung. Intern bleibt die Bezeichnung des Portals unverändert.

**4.1.0+9540** – Übersetzungen vervollständigt

- Die Notfallansichten (Fehler beim Start, „Ein Fehler ist aufgetreten“) standen nur auf Deutsch; sie folgen jetzt der in der App gewählten Sprache (Deutsch, Englisch, Türkisch).
- Der Hinweis, die Benachrichtigungen in den Systemeinstellungen freizugeben, erschien in der deutschen App auf Englisch.
- Die Vertretungsmeldung für Schulen ohne Stundenplan und ein Fehlertext der Krankmeldung standen fest auf Deutsch; sie folgen jetzt der eingestellten Sprache.

**4.1.0+9539** – Videokonferenz als eigene Ansicht

- „Videokonferenz“ unter „Mehr“ zeigt jetzt eine eigene Ansicht statt der Portalseite: oben, was gerade offen ist, mit „Raum betreten“; darunter alle Lerngruppen mit den Namen der Lehrkräfte und offen oder zu. Die Seite lädt sich jede Minute neu, solange sie offen ist.
- „Raum betreten“ öffnet die Konferenz im Browser. Lässt sich die Weiterleitung des Portals nicht erkennen, öffnet die App das Portal wie bisher; ist die Seite nicht lesbar, führt „Im Portal öffnen“ dorthin.

**4.1.0+9538** – Widget und Benachrichtigungen springen auch über offene Seiten

- Ein Tipp im Startbildschirm-Widget oder auf eine Benachrichtigung wechselte nur Reiter und Kind unter der aktuellen Seite; die Seite des Caterers, „Essen“, Moodle oder ein offenes Blatt blieben darüber stehen. Jetzt schließen sie, und die App zeigt das Ziel.
- Liegt eine Eingabe oder ein laufender Vorgang offen (angefangene Nachricht oder Mail, Krankmeldung, gewählte Abgabe-Dateien, laufende Bestellung, Herunterladen, Anmeldung), bleibt alles stehen – mit dem Hinweis „Erst abschließen, was hier offen ist“.

**4.1.0+9537** – Essen: Speiseplan nach abgelaufener Anmeldung wieder lesbar

- War die Anmeldung beim Caterer abgelaufen, las die App die Anmeldeseite, bevor sie aufgebaut war, fand kein Anmeldefeld und gab auf – seitdem kam keine neue Woche mehr. Jetzt wartet sie die leere Zwischenseite ab und meldet sich wie vorgesehen an.

**4.1.0+9536** – Essen: kein alter Speiseplan mehr als aktueller

- Ließ sich die laufende Woche nicht lesen, stand der älteste gespeicherte Plan da (im Dezember der vom 9.11.), als wäre er aktuell. Jetzt zeigt „Essen“ den jüngsten gelesenen Stand mit dem Hinweis, dass der Speiseplan gerade nicht lesbar war, und „Details zum Abruf“ für die Fehlersuche.
- Auf altem Stand kein Bestellen oder Abbestellen in der App; „Beim Caterer bestellen“ öffnet die gewünschte Woche.
- Zurückgeblätterte Wochen bleiben sichtbar, auch wenn sie älter sind als die drei gespeicherten.

**4.1.0+9535** – Elternadresse: Statusdienst in Betrieb (weiter nur für die Entwicklung)

- Der Statusdienst je Schule läuft und ist in der App eingetragen. Die App fragt ihn erst ab, sobald die Elternadresse freigeschaltet ist; dann erfährt ein Gerät, wenn eine andere Familie die Freigabe der Schule festgestellt hat.
- Elternadressen mit Umlauten in der Domain (z. B. „schule-müller.de“) lassen sich prüfen.
- „In Vorbereitung“ im Kindblatt: antippen prüft eine andere Adresse. Die Meldung „E-Mails der Schule jetzt verfügbar“ verschwindet sofort beim Verbinden.

**4.1.0+9534** – Elternadresse je Schule (weiter nur für die Entwicklung)

- Einstieg und Kindblatt zeigen je Schule das Passende: „Verbinden“, wenn die Schule freigegeben ist; „in Vorbereitung“, wenn die Freigabe noch fehlt (du musst nichts tun); „Prüfen“, wenn noch nichts bekannt ist; nichts bei Schulen ohne Microsoft-Postfach.
- „Prüfen“: Adresse eintippen, die App fragt bei Microsoft nur den Teil hinter dem @ ab und meldet dich bei einer Microsoft-Schule gleich mit vorausgefüllter Adresse an.
- Statt der Bitte, die Schul-IT anzuschreiben, sammelt künftig ein kleiner Statusdienst je Schule, ob die Elternadresse dort funktioniert, und die Freigabe wird einmal gesammelt angefragt. Der Dienst ist vorbereitet, aber noch nicht in Betrieb.

**4.1.0+9533** – Elternadresse: kopierte Eingangsbestätigung zählt einmal (weiter nur für die Entwicklung)

- Wird eine Bestätigungsmail in einen anderen Ordner kopiert, zählt sie nicht mehr als zweite Überweisung und steht in Post wie das Original. Erkannt an der unveränderten Kennung der Mail (Message-ID); gespeichert wird davon nur ein Kürzel. Schon doppelt gespeicherte Bestätigungen werden beim nächsten Abruf bereinigt.

**4.1.0+9532** – Elternadresse: Eingangsbestätigungen der Schule, Reiter „Zahlungen“ (weiter nur für die Entwicklung)

- **Eingang bestätigt:** Mails „Überweisung eingegangen“ werden der passenden Zahlungsaufforderung zugeordnet (gleiche Adresse, gleicher Betrag, Aufforderung vorher eingegangen). Passen mehrere gleich hohe Zahlungen, rät die App nicht: Sie stehen zusammen in einer Karte („1 von 2 Eingängen bestätigt“) mit dem Hinweis, dass eine Bestätigung noch fehlt. Eine Bestätigung ohne passende Zahlung steht in Post mit „keiner Zahlung zugeordnet“.
- **Post:** Reiter „Nachrichten | Zahlungen“ statt des Knopfs; die Zahl am Reiter nennt Zahlungen ohne Bestätigung und ohne eigene Markierung.
- **Benachrichtigungen (ohne Betrag):** „Zahlung eingegangen: …“, „Zahlungserinnerung: …“ und ab drei Tagen vor der Frist einmal „Frist für Zahlung …“ – nur, wenn weder die Schule bestätigt noch du markiert hast.

**4.1.0+9531** – Anonymer Export: Wahltool, Videokonferenz, Oberstufenkurswahl

- Der anonyme Export (Einstellungen → Über die App) enthält jetzt auch die Seiten von Wahltool, Videokonferenz und Oberstufenkurswahl, sofern die Schule sie anbietet. Grundlage für eigene App-Ansichten dieser Angebote.

**4.1.0+9530** – Datenschutz auf dem Sperrbildschirm, ruhigerer Abruf

- **Sperrbildschirm:** Neuer Schalter „Nicht auf dem Sperrbildschirm“ (Benachrichtigungen → Was und wann, Standard an): Hinweise erscheinen erst nach dem Entsperren, Ton bleibt. Zahlungen stehen in Benachrichtigungen ohne Betrag.
- **Leiste:** Der Reiter heißt „Post“; alle Beschriftungen sind gleich groß.
- **Abruf:** Morgens 6–8 Uhr stündlich, sonst alle 2 Stunden (vorher stündlich); der Abruf nach dem Öffnen startet zufällig 10 s bis 3 min später. Erst Vertretungen und Nachrichten für alle Kinder samt Sammelmeldung, danach Dateien, Wahlen und Kursmappen.
- **Fehlerprotokoll:** Der Hintergrund schreibt eine eigene Datei; nichts geht mehr verloren, wenn App und Hintergrund gleichzeitig laufen.

**4.1.0+9529** – Benachrichtigungen: Korrekturen nach einer Gesamtprüfung

- **Essen bestellen bei Geschwistern:** Die Erinnerung nennt das richtige Kind und klingelt nach dem Öffnen der App nicht erneut.
- **Kind abmelden:** Seine Benachrichtigungen verschwinden sofort, auch die Zeilen der Sammelmeldung; ein laufender Abruf bringt sie nicht zurück.
- **Kein doppelter Abruf:** Zwei Hintergrundabrufe laufen nicht mehr gleichzeitig (doppelter Ton).
- **Zeitfenster über Mitternacht:** Beginn nach Ende (z. B. 21–6 Uhr) schaltete still alles ab; jetzt gilt es als Fenster über Mitternacht, und die Einstellung sagt „Über Mitternacht – tagsüber ist Ruhe“.
- **Tipp auf eine Meldung eines entfernten Kindes:** öffnet „Heute“ statt einer Seite beim falschen Kind.
- **Kursseite:** Bei großer Schrift stößt der Name der Lehrkraft nicht mehr an „Schreiben“.

**4.1.0+9528** – Elternadresse: Hinweis bei Erinnerungsmails (weiter nur für die Entwicklung)

- **Erinnerung erkannt:** Ist eine gleiche Zahlung (gleiches Kind, gleicher Betrag, gleicher Posten, höchstens drei Monate auseinander) schon als bezahlt markiert, steht in der Liste „Gleiche Zahlung markiert“ statt der Frist und oben in der Karte „Gleiche Zahlung am … als bezahlt markiert – vor erneutem Überweisen Kontoauszug prüfen.“ Kopierfelder und „Als bezahlt markieren“ bleiben, weil es auch eine neue Forderung gleicher Höhe sein kann.

**4.1.0+9527** – Elternadresse: Korrekturen nach einer Gesamtprüfung (weiter nur für die Entwicklung)

- **Senden:** Bricht die Verbindung erst nach dem Abschicken ab, meldet die App „unklar“ und bittet, zuerst in Outlook unter „Gesendete Elemente“ nachzusehen – statt „fehlgeschlagen“, was zum doppelten Senden verleitete. Längeres Zeitlimit für Mails mit Anhängen.
- **Anmeldung:** Entzieht die Schule der App die Freigabe, steht jetzt „Neu anmelden“ statt dauerhaft „gerade nicht erreichbar“.
- **Zahlungen:** Mails in Papierkorb, „Gesendet“ oder „Entwürfe“ zählen auch beim Öffnen und in gewählten Ordnern nicht als Zahlung. Einträge älter als 400 Tage verschwinden zuverlässig. Geteilte GiroCodes werden beim Trennen mit gelöscht.
- **Testseite:** Vor dem Verbinden ein Hinweis, was gespeichert wird.
- **Fehlerberichte:** Schulnamen und Namen eigener Angebote der Schule gehen nie als „unbekannter Begriff“ mit.

**4.1.0+9526** – Elternadresse: Übersicht „Zahlungen“ (weiter nur für die Entwicklung)

- **Übersicht „Zahlungen“:** kommende Fristen, Fristen der letzten 3 Monate, darunter ein zugeklapptes Archiv (als bezahlt markiert oder älter). Erreichbar über „Zahlungen“ in „Nachrichten“ und über „Heute“.
- **Heute:** je Kind eine graue Zeile für Fristen der nächsten 14 Tage, z. B. „Skifahrt Klasse 8 · 280,00 € bis Fr 15.1.“; nach der Frist steht die Zahlung nur noch in der Übersicht.
- **Nie „offen“:** Die App sieht das Konto nicht und schreibt deshalb nur die Frist („bis …“, „Frist war …“) oder „Als bezahlt markiert“ – damit niemand doppelt überweist. Erinnerungsmails derselben Zahlung zählen einmal; Mails im Papierkorb oder in „Gesendet“ zählen nicht.
- **Benachrichtigung:** Eine neue Zahlungsaufforderung erscheint einmal als „Zahlung Skifahrt Klasse 8 · 280,00 € bis Fr 15.1.“.
- **Im Hintergrund:** Die App sucht Zahlungsaufforderungen auch ohne Öffnen von „Nachrichten“. „Als bezahlt markiert“ bleibt erhalten, wenn die Mail in Outlook verschoben wird.

**4.1.0+9525** – Elternadresse: Zahlungsaufforderungen (weiter nur für die Entwicklung)

- **In der Liste:** Zahlungsaufforderungen, die die Schule an die Elternadresse schickt, heißen „Zahlung: Skifahrt · 280,00 €“; darunter Absender und „Offen · bis Fr 15.1.“ bzw. „Als bezahlt markiert“.
- **Geöffnet:** Oben eine Karte mit Betrag und Frist; Empfänger, IBAN, Verwendungszweck und Betrag lassen sich je mit einem Tipp kopieren und in jeder Banking-App einfügen. „GiroCode verwenden“ zeigt den Code der Schule groß (zum Scannen mit einem zweiten Gerät) oder gibt ihn über „Teilen“ an die Banking-App. „Als bezahlt markieren“ merkt sich das nur auf dem Gerät. Die App überweist nie selbst.
- **Vorsicht eingebaut:** Widersprechen sich Beträge, stehen zwei Konten im Text oder ist der Verwendungszweck nicht eindeutig, zeigt die Karte keine Kopierfelder, sondern verweist auf den Mailtext.

**4.1.0+9524** – Elternadresse: Schulportal wartet nicht mehr auf das Postfach (weiter nur für die Entwicklung)

- **Sofort sichtbar:** Antwortet ein Postfach langsam, stehen die Schulportal-Nachrichten trotzdem gleich da; die Mails sortieren sich nach Zeit ein, sobald sie kommen. Bis dahin steht über der Liste „Elternadresse wird noch geladen …“ und oben „Wird geladen …“ statt „Alles gelesen“. Antwortet das Postfach nach 12 Sekunden nicht, steht wie bisher „… gerade nicht erreichbar“.
- **Aktualisieren:** Der Kreis beim Herunterziehen endet, sobald das Schulportal neu ist; die Liste bleibt stehen, bis auch die Mails da sind.

**4.1.0+9523** – Elternadresse: Antworten und neue E-Mail (weiter nur für die Entwicklung)

- **Antworten / Allen antworten:** In einer geöffneten Mail stehen unten „Antworten“ und – wenn es weitere Empfänger gibt – „Allen antworten“. „An“ und „Kopie (Cc)“ stehen je als eine Zeile mit den ersten Namen und „n von m gewählt“; ein Tipp öffnet die Auswahl mit „Neuen Empfänger hinzufügen“ (Vorschläge aus früheren Mails), „In der Liste suchen“ und „Alle auswählen“. Gibt die Mail eine Antwortadresse an (z. B. Rundmail von einer noreply-Adresse), geht die Antwort dorthin; bei eigenen Mails an die ursprünglichen Empfänger.
- **Verteilerschutz:** Kam die Mail nicht direkt an die Elternadresse, gelten die übrigen Empfänger als vermutlicher Verteiler – gelb markiert und nicht gewählt. Ab 10 Empfängern fragt „Senden“ einmal nach.
- **Neue E-Mail:** „Neue Nachricht“ fragt „Über das Schulportal“ oder „Als E-Mail“; Absender wählbar bei mehreren Kindern, Betreff, Text, Anhänge bis zusammen 2,8 MB.
- **Senden:** fest unten, darunter an wen; gesperrt ohne Text oder Anhang, mindestens ein Empfänger unter „An“. Antworten und Mails stehen danach auch in Outlook unter „Gesendete Elemente“. Angefangene Mails fragen beim Schließen „Entwurf verwerfen?“.

**4.1.0+9522** – Elternadresse: Benachrichtigung und Erstanmeldung (weiter nur für die Entwicklung)

- **Benachrichtigung:** Neue ungelesene Mails im Posteingang einer verbundenen Elternadresse (letzte 7 Tage) stehen in der Sammel-Benachrichtigung „Das Wichtigste“ – als „E-Mail von …“, mit dem Namen des Kindes; eine gemeinsame Adresse von Geschwistern einmal mit beiden Namen. Folgt dem Schalter für Nachrichten. Gelesene Mails (in der App oder in Outlook) fallen heraus, in der App sofort beim Öffnen. Nach „Trennen“ verschwinden die Zeilen der Adresse.
- **Hintergrund:** Der Abruf läuft gleichzeitig mit den Portal-Anmeldungen, je Adresse höchstens 15 Sekunden; scheitert eine Adresse, bleiben nur ihre bisherigen Zeilen stehen.
- **Erstanmeldung (vorbereitet):** Auf „Konten eingerichtet“ je Kind „Elternadresse der Schule · Verbinden“; Fehler stehen unter der Zeile, fehlt die Freigabe der Schule, ein verständlicher Satz. Nicht bei Lehrkräften. Sichtbar erst mit der Freischaltung für alle.
- **Freigabeseite:** Nach der Freigabe durch die Schul-IT zeigt eine eigene Seite, ob es geklappt hat.

**4.1.0+9521** – Elternadresse in „Nachrichten“ (Stufe 1, zunächst nur für die Entwicklung)

- **Verbinden:** Unter „Über die App“ → „E-Mail-Anmeldung testen“ (nach 7× Antippen der Version) gibt es „Elternadresse verbinden“: Kind wählen, bei Microsoft anmelden. Die App merkt sich nur die Erneuerung der Anmeldung im geschützten Speicher des Geräts, kein Passwort. Auch bei Schülerkonten möglich; teilen sich Geschwister eine Adresse, erscheint sie einmal („Lena + Tim“).
- **Eine Liste:** Sobald eine Adresse verbunden ist, zeigt „Nachrichten“ Schulportal und Mails zusammen, neueste zuerst; jede Zeile nennt Kind und Herkunft („Lena · Elternadresse · Klassenfahrt“), Mails mit Anhang tragen eine Büroklammer. Ältere Mails lädt die App beim Weiterscrollen nach, die Suche durchsucht Mails (bei Microsoft) und Portalnachrichten.
- **Auswahl:** Der Knopf über der Liste öffnet „Was soll die Liste zeigen?“ – je Kind Schulportal und Elternadresse, jede Adresse aufklappbar mit ihren Ordnern und Unterordnern zum Anhaken. Am Anfang: Schulportal und Posteingang.
- **Mail öffnen:** Von, An, Zeit, Anhänge (Antippen öffnet) und Text; Bilder und Tabellen im Text zeigt „In Outlook öffnen“. Beim Öffnen gilt die Mail als gelesen, auch in Outlook.
- **Einstellungen:** Im Blatt des Kindes steht die verbundene Adresse mit „Neu anmelden“ und „Trennen“. Wer ein Konto entfernt, trennt auch dessen Adressen.
- **Noch nicht:** Benachrichtigung bei neuen Mails, Antworten und Schreiben. Für alle sichtbar wird das Verbinden erst, wenn die Schule die App freigegeben hat und der Datenschutzhinweis Microsoft nennt.

**4.1.0+9520** – Anmeldetest für Eltern-E-Mail (Microsoft 365)

- **Nur für die Entwicklung:** Unter „Über die App“ (nach 7× Antippen der Version) gibt es „E-Mail-Anmeldung testen“. Er meldet sich über die Microsoft-Seite bei einem Eltern-Postfach (Microsoft 365) an und zeigt die letzten fünf Betreffs. Die App bewahrt nichts auf; die Daten gehen nur zwischen Gerät und Microsoft. Zweiter Knopf: nur Leserecht, zum Vergleich.
- **Hintergrund:** Vorstufe, um Mails einer Eltern-Adresse später in „Nachrichten“ beim Kind anzuzeigen. Die Schul-IT muss die App dafür einmal freigeben; vorher zeigt Microsoft „Administratorgenehmigung erforderlich“.

**4.1.0+9519** – Abgegebene Abgaben unter „Erledigt“

- **Abgabe mit Datei gilt als erledigt:** Sobald mindestens eine Datei hochgeladen ist, steht die Abgabe in „Unterricht“ nicht mehr bei den offenen Hausaufgaben, sondern unter „Erledigt“ – mit Fach, „N Dateien abgegeben“, Frist und „Ändern“ (öffnet bis zur Frist die Abgabeseite). Vorher führte das Portal sie bis zur Frist als „Abgabe aktuell möglich“, und die App zählte sie weiter als offen.
- **Zahlen:** Die Marke am Reiter Unterricht und „Aufgaben“ auf Heute zählen hochgeladene Abgaben nicht mehr mit.
- **Grenze:** Verlangt die Lehrkraft mehrere Dateien, erkennt die App das nicht – ab der ersten Datei gilt die Abgabe als erledigt.

**4.1.0+9518** – Hinweis auf neue Versionen

- **Neue Version verfügbar:** Die App fragt etwa einmal am Tag beim Öffnen bei GitHub nach der neuesten Version. Ist eine neuere da, steht oben auf Heute ein Hinweis mit „Aktualisieren“ (lädt die neue Version im Browser herunter) und „Später“ (7 Tage Ruhe). Abschaltbar unter „Über die App“ → „Nach neuen Versionen suchen“.
- **32-Bit-Geräte:** Dort öffnet „Aktualisieren“ die Download-Seite und nennt die passende Datei („armeabi-v7a“).
- **Datenschutzhinweis (Stand 19.11.2026):** Abschnitte 2 und 4 nennen die tägliche Abfrage bei GitHub mit Rechtsgrundlage. Weil damit ein Empfänger dazukommt, fragt die App einmal neu nach der Zustimmung. Bis dahin ruht der Hintergrundabruf; eine einmalige Benachrichtigung erinnert daran, die App zu öffnen.
- Im Demo-Modus fragt die App nie bei GitHub nach.

**4.1.0+9517** – Offene Abgaben in Unterricht und auf Heute

- **Abgaben sichtbar:** Die App liest zusätzlich die Seite „Abgaben“ aus „mein Unterricht“ (nur Schülerkonten, nicht im Hintergrund). Offene Abgaben stehen in „Unterricht“ ganz oben unter „Offene Hausaufgaben“ – gelb hervorgehoben, mit Frist, Stand („noch nicht abgegeben“ / „N Dateien abgegeben“) und Knopf „Abgeben“, der direkt die Abgabeseite öffnet; danach liest die App neu. Auch in „Alle“, mit Kind.
- **Heute:** Am Tag der Frist und am Vortag steht die Abgabe unter den Hinweisen („Abgabe bis 09:50“); sie zählt bei „Aufgaben“ und an der Marke des Reiters Unterricht mit.
- **Grenzen:** Elternkonten sehen keine Abgaben; offline (gespeicherter Stand) erscheinen sie nicht.

**4.1.0+9516** – Kompakter Kopf auf Heute, klarer Caterer-Knopf

- **Heute:** Der Kopf der Kinderkarte ist kompakter – kleineres Bild, Name und „Schule · Klasse“ in einer Zeile, solange beides passt; bei langen Namen oder großer Schrift rutscht „Schule · Klasse“ ganz in die zweite Zeile statt abgeschnitten zu werden.
- **Essen:** „Bestellen oder ändern“ heißt jetzt „Beim Caterer bestellen“, damit klar ist, dass der Knopf die Seite des Caterers öffnet; verweisende Texte angepasst.

**4.1.0+9515** – Essen: In der App bestellen leichter finden

- **Hinweis im Wochenplan:** Ist „In der App bestellen“ aus, steht unter „Bestellen oder ändern“ der Link „In der App bestellen einschalten“. Eine kurze Rückfrage weist auf die Testfunktion ohne Gewähr und ohne Haftung hin; danach erscheinen die Knöpfe an den Gerichten sofort. Ausschalten weiter unter Mehr → Essen und Caterer.

**4.1.0+9514** – Querformat und Angebote verfeinert

- **Querformat, Platz neben der Leiste:** Heute, Kalender und Kopfzeilen richten sich nach dem Platz neben der Leiste statt nach der Bildschirmbreite. Auf kleinen Handys standen quer zwei Kinderkarten gequetscht nebeneinander und Text wurde abgeschnitten; jetzt untereinander. Pixel 9a und Tablet unverändert.
- **Kind-Pillen quer:** Sie dürfen mehr Breite nutzen und bleiben auch mit drei Kindern in normaler Größe; erst auf sehr schmalen Bildschirmen verkleinert.
- **Angebot in der App:** Kopf wie die übrigen Unterseiten (große Überschrift, Kind-Pillen oben, quer in einer Zeile); Ladebalken und Knöpfe in den Farben der App. E-Mail- und Telefon-Links öffnen die passende App; andere App-Links bleiben gesperrt.
- **Navigationsleiste:** Die Beschriftung wächst mit der Systemschrift, so weit Platz ist (vorher fest höchstens ×1,3).

**4.1.0+9513** – Nachbesserungen aus der Nachprüfung

- **Angebote der Schule gehören sichtbar einem Kind:** Die Rubrik-Seite zeigt oben die Kind-Pillen; ein anderes Kind führt zurück zu „Mehr“. Vorher fehlte jede Zuordnung.
- **Alle Angebote:** Auch direkte Links der Schule auf fremde Seiten erscheinen; sie öffnen im Browser.
- **Fremde Angebote:** Die Seite schließt sich, sobald das Portal zum fremden Angebot weiterleitet – auch bei Weiterleitung per Formular (am Gerät noch zu prüfen).
- **Vorlage bei anderen Arten:** Meldet die Schule z. B. „beurlaubt“, heißt die Vorlage „Abwesenheit“ und behauptet keine Krankheit; bei gemischten oder leeren Arten ebenso, ohne Klammer.
- **Portal-Links:** Ein absoluter Link der Schule ins Portal öffnet angemeldet in der App und doppelt keine App-Funktion. Ein direkter Bestell-Link des Caterers kann zusätzlich zu „Essen und Caterer“ erscheinen (gewollt: alles anzeigen).
- **Datenschutz:** Unbekannte Portal-Module werden nicht mehr als Begriff gemeldet (wie vor 9512 entschieden).

**4.1.0+9512** – Angebote der Schule unter „Mehr“

- **Angebote der Schule:** „Mehr“ zeigt alle weiteren Angebote aus dem App-Menü des Portals – je Rubrik wie im Portal (z. B. Organisation, Unterricht) eine Zeile, die Angebote auf einer Unterseite. Die Liste kommt automatisch aus dem Portal, je Kind; was die App selbst zeigt (Kalender, Stundenplan …), steht nicht doppelt da.
- **Öffnen in der App:** Ein Tipp öffnet das Angebot angemeldet mit dem Konto des Kindes, direkt auf seiner Seite (z. B. Wahltool, Videokonferenz). Fremde Angebote (z. B. Lernprogramme, Office) leitet das Portal weiter; sie öffnen im Browser.
- **Fehler automatisch im Bericht:** Scheitert das Öffnen, steht es im Fehlerbericht – ohne den Namen des Angebots, nur mit der technischen Kennung. Neue, der App unbekannte Portal-Module werden mit erweiterter Zustimmung als Begriff gemeldet.
- **Weniger Rauschen:** Doppelt eingetragene Fehlstunden der Lehrkraft werden nicht mehr gemeldet.

**4.1.0+9511** – Querformat auch auf dem Tablet, Krankmeldung mit passenden Lehrkräften

- **Querformat überall gleich:** Handy und Tablet folgen quer derselben Regel – Leiste links (auf dem Tablet mittig), Kinder neben der Überschrift. Im Kalender stehen die Kinder auf einer Zeile neben „Kalender“, in „Heute“ steht „Stand“ klein unter dem Datum.
- **Krankmeldung → „An die Schule schreiben“:** Oben stehen nur die Lehrkräfte mit Unterricht an den gemeldeten Tagen, dazu Vertretungen aus dem Vertretungsplan. „Vertretung: Fach“ steht nur dabei, wo jemand das Fach sonst nicht unterrichtet. Alle übrigen unter „Weitere Lehrkräfte“.
- **Vorlage „Krankmeldung“:** Füllt Betreff und Text mit Kind und Tagen der laufenden Meldung, immer auf Deutsch.
- **Große Schrift:** „Alle Termine“ läuft in der schmalen Terminspalte nicht mehr über.

**4.1.0+9510** – Querformat am Handy

- **Leiste links:** Im Querformat steht die Navigationsleiste auf dem Handy als schmale Pille am linken Rand statt unten. So bleibt die ganze Höhe für den Inhalt. Im Hochformat und auf dem Tablet bleibt sie unten.
- **Kopf in einer Zeile:** Quer stehen die Kinder direkt neben der Überschrift (z. B. neben „Kalender“), der Zurück-Pfeil neben dem Titel, und oben ist weniger Rand. Lädt eine Seite oder zeigt sie einen Fehler, bleibt die Kinderwahl darüber. Ab sehr großer Systemschrift bleibt der gewohnte Aufbau.
- **Kamera-Rand:** Die Inhalte halten im Querformat Abstand zur Kameraaussparung, auf beiden Seiten.
- **Große Schrift:** Die Uhrzeiten unter der Zeitleiste in „Heute“ und die Beschriftung der unteren Leiste auf dem Tablet laufen bei sehr großer Systemschrift nicht mehr über.

**4.1.0+9509** – Stundenplan nach Sitzungsende, Diagnose Anmeldung

- **Leerer Stundenplan nach Sitzungsende:** Lieferte das Portal nach abgelaufener Anmeldung eine leere Seite, meldete die App einen leeren Stundenplan als Fehler. Sie erkennt solche Seiten jetzt als Sitzungsende, meldet sich neu an und lädt den Plan noch einmal.
- **Diagnose Anmeldung:** Kann die App die Liste der Module beim Anmelden nicht lesen, vermerkt sie im Fehlerprotokoll nur Kennzahlen (Statuscode, ungefähre Länge, Art des ersten Zeichens), keine Inhalte. Das Verhalten der App ändert sich nicht.

**4.1.0+9508** – Schulzeiten statt alter eigener Zeiten

- **Stundenzeiten der Schule gehen vor alten Einträgen:** Wer vor dem Schulzeiten-Katalog (9505) selbst Zeiten eingetragen hatte, sah sie weiter in Stundenplan, Widget und Benachrichtigungen statt der richtigen Schulzeiten. An Schulen mit hinterlegten Zeiten verwirft die App solche alten Einträge jetzt einmalig. Danach selbst eingetragene Zeiten bleiben bestehen.

**4.1.0+9507** – Namen mit „�“ selbst korrigieren

- **„Name korrigieren“:** Verrät das Kürzel den fehlenden Buchstaben nicht, zeigt „Neue Nachricht“ unter dem Namen den Link „Name korrigieren“, ebenso die Stunden-Details im Stundenplan. In der Eingabe ist das „�“ schon markiert – den richtigen Buchstaben tippen, speichern. Der Name gilt danach überall.

**4.1.0+9506** – Namen mit „�“ reparieren, eigene Namen überall

- **Umlaute über das Kürzel:** Manche Namen schickt schon das Portal mit „�“ statt Umlaut (im Browser genauso zu sehen). Steht im Kürzel derselben Lehrkraft der richtige Buchstabe an derselben Stelle, setzt die App ihn ein – im Stundenplan, bei den Kursen und bei „Neue Nachricht“. Absender in „Nachrichten“ und im Verlauf bekommen die Reparatur, wenn es dieselbe Lehrkraft ist (ganzer Name). Geraten wird nicht: Ohne passendes Kürzel bleibt „�“ stehen.
- **Eigene Namen überall:** Ein im Stundenplan eingetragener Name zu einem Kürzel gilt jetzt auch bei „Neue Nachricht“, in der Nachrichtenliste und im Verlauf.
- **Empfänger mit „�“ finden:** „Neue Nachricht“ sucht solche Lehrkräfte im Portal nacheinander mit mehreren Schreibweisen. Ohne Rückfrage wählt sie nur einen genau passenden Treffer; Auswahl und Bestätigung zeigen den Namen so, wie das Portal ihn führt.

**4.1.0+9505** – Stundenzeiten der Schule

- **Hinterlegte Stundenzeiten:** Für Schulen, deren Stundenplan im Portal keine Uhrzeiten zeigt, kennt die App jetzt die Zeiten der Schule selbst – ohne Eintragen auf jedem Gerät. Der Stundenplan zeigt dann „Stundenzeiten der Schule“. Selbst eingetragene Zeiten gehen weiter vor; wer sie löscht (Stundenplan → Ändern → Löschen), bekommt die der Schule.

**4.1.0+9504** – Umlaute in Namen

- **Namen mit Umlaut:** Lehrkräfte mit Umlaut im Namen erschienen mit „�“ (z. B. bei „Neue Nachricht“). Vermutlich liefert das Portal solche Namen in einer anderen Kodierung als den Rest der Seite; die App liest diese Zeichen jetzt als Umlaute statt sie zu verwerfen und vermerkt den Fall im Fehlerprotokoll (nur die Anzahl).

**4.1.0+9503** – App weitergeben, Direktlink zur APK

- **App weitergeben:** Unter Einstellungen → Über die App zeigt ein neuer Eintrag einen QR-Code zum Abscannen und teilt Link und Kurzanleitung über andere Apps.
- Jedes Release enthält zusätzlich `schulkompass.apk`; der Link `github.com/rw-apps/schulkompass/releases/latest/download/schulkompass.apk` lädt immer die neueste Version.

**4.1.0+9502** – Bessere Fehlerberichte für neue Schulen

- **Unbekannte Fachbegriffe:** Trifft die App in Spalten, die die Schule mit eigenen Wörtern füllt, auf ein Wort, das sie nicht kennt – etwa eine neue Art von Vertretung wie „Freisetzung“, eine Spalte der Anwesenheit oder eine Kalender-Kategorie –, meldet sie dieses eine Wort mit dem Fehlerbericht. So fällt eine falsche Deutung auf, bevor jemand falsch informiert wird. Einsehen und löschen lässt sich alles unter „Erkannte Probleme“.
- **„kein Unterricht“** im Vertretungsplan gilt jetzt als Ausfall.
- **Kontext ohne Namen:** Berichte nennen Kontoart, Zahl der Kinder, angebotene Module (als Dateiname) und Gerätesprache.
- **Hinweise auf „Heute“:** Längere Hinweise nutzen die ganze Breite der Karte, Knöpfe stehen unten rechts; „Nicht jetzt“ sitzt in der Karte.
- **Neue Zustimmung:** Beides nur mit Zustimmung; wer schon zugestimmt hatte, wird auf „Heute“ einmal gefragt. Datenschutzhinweis Abschnitt 5 entsprechend erweitert.

**4.1.0+9501** – Neue Adresse: Schulkompass; Essen nach der Anmeldung

- **Essen – Anmeldung beim Caterer:** Konnte „Essen“ den Plan nicht lesen und meldet man sich über „Bestellen oder ändern“ beim Caterer an, kehrt die App danach von selbst in ihre Ansicht zurück und lädt den Plan neu.
- **Repo und Download heißen jetzt wie die App:** github.com/rw-apps/schulkompass, Dateien `schulkompass-v….apk`. Die alte Adresse leitet weiter; Obtainium-Quellen und Links müssen nicht geändert werden.

**4.1.0+9500** – Abwesenheiten

- **Doppelte Fehlzeit:** Steht dieselbe Stunde zweimal in der Kursmappe, zeigen Abwesenheiten und Kursseite sie nur noch einmal. Eine schon gesendete Entschuldigung bleibt vermerkt.
- **Zählung:** Die Übersicht zählt Unterrichtsstunden statt Einträge – eine Doppelstunde sind 2 Stunden, wie im Portal.

**4.1.0+9499** – Datenschutzhinweis

- Kontakt des Verantwortlichen nur noch per E-Mail; an der Datenverarbeitung ändert sich nichts.

**4.1.0+9498** – Benachrichtigungen öffnen die passende Seite

- **Antippen einer Benachrichtigung** führt jetzt direkt hin, beim richtigen Kind: neue Noten und Arbeiten → „Arbeiten & Noten“, Vorabend-Hinweis (Arbeiten, freie Tage, Termine) → Kalender „Termine“, neue Datei der Schule → Dateispeicher, Sammelmeldung und Wahl → Heute. Bisher öffnete jede Meldung nur Heute. Gilt für Meldungen ab diesem Stand.

**4.1.0+9497** – Vertretungsplan: Freisetzung ist kein Ausfall

- **Freisetzung:** Steht im Vertretungsplan „Freisetzung“, zeigt die App die Stunde nicht mehr rot als „fällt aus“, sondern gelb als Änderung mit dem Wort der Schule – die Klasse hat dann statt der Stunde etwas anderes. Echte Ausfälle („Entfall“) bleiben rot.

**4.1.0+9496** – Feiertage, nächster Schultag je Kind

- **Gesetzliche Feiertage:** Die App kennt jetzt die Feiertage in Hessen (Ostern, Himmelfahrt, Pfingsten, Fronleichnam usw.) auch dann, wenn der Schulkalender sie nicht führt oder nicht geladen ist. Heute, Stundenplan, Unterricht, Hausaufgaben-Fristen, Widget und „Krank melden“ zeigen bzw. schlagen dafür keinen Unterricht mehr vor.
- **Hinweis vor freien Tagen:** Unter „Nächster Schultag“ steht, was dazwischen frei ist, z. B. „Herbstferien bis Fr 23.10.“ oder „Christi Himmelfahrt am Do 14.5.“. An Himmelfahrt selbst nennt er den Brückentag danach.
- **Mehrere Konten:** Der nächste Schultag gilt je Konto nach dessen Schulkalender – wichtig, wenn Geschwister an verschiedenen Schulen unterschiedliche Ferien oder bewegliche Ferientage haben.
- **Sammel-Benachrichtigung:** nennt vor einem Feiertag die Änderungen des Tages danach statt des leeren Feiertags.

**4.1.0+9495** – Heute: nächster Schultag ohne Ferien

- **Vor den Ferien:** Nach Schulschluss zeigt die Karte den ersten Schultag nach den Ferien (laut Schulkalender) statt beim Ferien-Montag stehen zu bleiben – mit Band „krank gemeldet“ und „Gemeldet“, wenn dieser Tag schon gemeldet ist. Auch während der Ferien steht dort der erste Schultag danach. Hinweise und Arbeiten gehören zu diesem Tag.

**4.1.0+9494** – Krankmeldung: Korrekturen nach der Gesamtprüfung

- **Widget bei Verspätung:** Fällt bei einem verspätet gemeldeten Kind die erste Stunde aus oder verschiebt sich der Beginn, zeigt das Widget wieder „ab 09:45“ bzw. den Ausfall – das ist für ein verspätetes Kind die wichtigste Angabe. „verspätet gemeldet“ steht nur, wenn sonst nichts abweicht.
- **Benachrichtigungen:** Konnte die App die Krankmeldungen nicht lesen (z. B. offline), glich sie die Sammel-Benachrichtigung nicht mehr ab; jetzt nutzt sie die zuletzt bekannten Krankheitstage. „krank bis …“ im Widget berücksichtigt auch im Hintergrund Studientage.
- **„Krank melden“:** schlägt den nächsten Schultag nur noch nach Schulschluss, am Wochenende oder an freien Tagen vor – nicht morgens, wenn heute alle Stunden ausfallen. Ein Vorschlag außerhalb des erlaubten Bereichs entfällt.
- **Essen abbestellen:** Die Rückfrage prüft die Frist gegen die Uhrzeit und erscheint nicht mehr, wenn man inzwischen in eine andere Woche geblättert hat. Ohne lesbare Frist steht kein „bis –“ mehr da.
- **Export:** Der Stundenplan-Abruf je Kind stellt zum Schluss wieder auf das erste Kind.

**4.1.0+9493** – Anonymer Export: Stundenplan je Kind

- **Für Geschwister-Familien:** Der „Anonyme Export“ in den Einstellungen ruft bei Elternkonten jetzt auch den Stundenplan je Kind ab und nennt Weiterleitungen. So kann eine Familie mit zwei Kindern an einer Schule die nötige Auskunft schicken, ohne echte Namen preiszugeben.

**4.1.0+9492** – Fehlerexport: Stundenplan je Kind

- **Vorbereitung für Geschwister:** Der Fehlerexport kann bei einem Elternkonto mit mehreren Kindern zusätzlich den Stundenplan je Kind abrufen („Stundenplan je Kind“). Damit lässt sich klären, ob das Portal den Plan eines zweiten Kindes liefert – Voraussetzung für eine eigene Karte je Kind. An der Anzeige ändert sich nichts.

**4.1.0+9491** – Krankmeldung: Ferien und Geschwister

- **Ferien:** „Krank melden“ nach Schulschluss und „Auch … melden“ in der Krankmeldung schlagen keinen Ferien- oder Studientag mehr vor, sondern den nächsten Schultag laut Schulkalender.
- **Geschwister in einem Elternkonto:** „Daran denken“ in der Krankmeldung nennt Essen und Arbeiten für jedes gemeldete Kind, mit Namen; „Abbestellen“ öffnet die Essensseite des richtigen Kindes.

**4.1.0+9490** – Krankmeldung: Essen abbestellen, verpasste Arbeit, nächster Tag

- **Essen abbestellen:** Ist für einen Krankheitstag Essen bestellt und die Frist noch offen, steht auf „Heute“ „Essen abbestellen bis 08:30“. Antippen öffnet die Essensseite gleich mit der Rückfrage für genau diesen Tag – abbestellt wird erst nach deiner Bestätigung. In der Krankmeldung steht dasselbe unter „Daran denken“ mit einem Knopf je Tag. (Nur wenn „Bestellen und Abbestellen in der App“ eingeschaltet ist; sonst ein Hinweis.)
- **Verpasste Arbeit:** Eine Arbeit an einem Krankheitstag heißt „verpasst“; die Krankmeldung erinnert daran, dass die Schule ein Attest verlangen kann.
- **Nächster Schultag:** Nach Schulschluss zeigt die Karte für einen gemeldeten nächsten Schultag „Morgen krank gemeldet“, der Plan ist gedämpft, Ausfälle und „Essen bestellen“ für diesen Tag entfallen. „Krank melden“ schlägt nachmittags gleich den nächsten Schultag vor.

**4.1.0+9489** – Keine Erinnerungen für krank gemeldete Kinder

- **Benachrichtigungen:** Für Tage, an denen ein Kind krank gemeldet ist, meldet die Sammel-Benachrichtigung keine Ausfälle und Vertretungen mehr und erinnert nicht ans Essen-Bestellen. Bei einer Verspätung bleibt alles wie bisher.
- Bei Geschwistern in einem Elternkonto gilt das nur für das gemeldete Kind.

**4.1.0+9488** – Widget-Krankmeldung abgesichert

- **Behoben:** In seltenen Fällen konnte eine gerade gesendete Krankmeldung im Widget kurz fehlen – wenn die Aktualisierung im Hintergrund gleichzeitig eine ältere Liste las oder der Name des Kindes noch nicht bekannt war. Bekannte Meldungen bleiben jetzt stehen, bis eine neuere Liste da ist.
- Das Band auf „Heute“ erkennt Verspätungen genauso wie die Auswahl dahinter.

**4.1.0+9487** – Krankmeldung von „Heute“ aus öffnen

- **Antippen:** Das Band „Heute krank gemeldet“ auf „Heute“ öffnet jetzt direkt die Krankmeldung des Kindes – wie die Zeile unter „Nachrichten“ (Pfeil rechts).

**4.1.0+9486** – Krankmeldung im Startbildschirm-Widget

- **Widget zeigt gemeldete Abwesenheit:** Statt der Unterrichtszeit steht beim Kind ein Haken mit „krank gemeldet“, bei mehreren Tagen „krank bis 16.11.“ (letzter gemeldeter Schultag, auch über mehrere Meldungen und das Wochenende). Arbeit, Aufgaben und Essen sind an diesen Tagen blass; knappes Guthaben bleibt sichtbar. Im großen Widget steht in der Tagesvorschau „krank“ statt der Symbole.
- **Verspätung:** „verspätet gemeldet“ statt der Zeit, die Symbole bleiben.
- **Auch im Hintergrund:** Die Aktualisierung im Hintergrund liest bei Elternkonten die Meldungen mit, damit das Widget das Kind nicht nach einer Weile wieder mit vollem Plan zeigt.
- Die Erklärung der Widget-Symbole in den Einstellungen nennt den Haken.

**4.1.0+9485** – Gesendete Krankmeldung als Anzeige

- **Krankmeldung öffnen nach dem Melden:** Gibt es schon eine Meldung ab heute, zeigt die Seite sie nur an (Kind, Art, Tag, Eintragszeit, Kommentar). Darunter „Auch Fr 6.11. melden“ (nächster Schultag, vorausgefüllt) und „Andere Meldung“ für einen anderen Tag oder eine Verspätung.
- **Formular bleibt offen:** Das automatische Neuladen wirft einen nicht mehr aus einem halb ausgefüllten Formular; während des Sendens sind Zurück, „Ändern“ und Neu laden gesperrt, und die Zurück-Geste führt im Formular zur Anzeige.
- **„Ändern“ oben rechts:** Das Portal kennt für gesendete Meldungen weder Ändern noch Zurückziehen – „Ändern“ erklärt das und öffnet eine Nachricht an die Schule oder das Portal.

**4.1.0+9483** – Krankmeldung auf „Heute“ und bei den Nachrichten

- **Heute:** Ist ein Kind für heute gemeldet, steht unter seinem Namen „Heute krank gemeldet“ (bzw. „Heute Verspätung gemeldet“) mit Tag und Eintragszeit; der Knopf heißt dann „Gemeldet“. Bei Krankmeldung ist der Stundenplan gedämpft, und die heutigen Hinweise (z. B. Essen nicht bestellt) entfallen.
- **Nachrichten:** Über dem Postfach stehen unter „Krankmeldungen“ alle aktuellen und kommenden Meldungen; Antippen öffnet die Krankmeldung. Es sind keine Nachrichten – das Portal führt sie getrennt.
- **Behoben:** In 9481/9482 erschienen die Meldungen nicht – die App las sie zwar, gab sie aber nicht an „Heute“ und „Nachrichten“ weiter.
- In „Alle“ öffnet jede Meldung die Krankmeldung ihres eigenen Kontos; ohne Postfach der Schule stehen die Meldungen trotzdem unter „Nachrichten“. Das Guthaben bleibt an Kranktagen sichtbar.
- Die Meldungen liest die App bei Elternkonten beim normalen Aktualisieren mit. Die Erinnerungen im Hintergrund (Benachrichtigungen) kennen sie noch nicht.

**4.1.0+9480** – Krankmeldung ohne Testknöpfe

- **Einfacher:** „Beim Portal prüfen“ und „Vorschau der Portal-Felder“ aus der Probephase sind weg. Es gibt nur noch „Abwesenheit melden“ mit der Rückfrage – geprüft wird dabei automatisch.

**4.1.0+9479** – Krankmeldung absenden (abgesichert)

- **Krankmeldung wirklich senden:** „Abwesenheit melden“ bzw. „Verspätung melden“ schickt die Meldung jetzt an die Schule – nach einer Rückfrage mit Zusammenfassung. Wie im Portal prüft das Portal zuerst, erst danach wird gespeichert.
- **Kontrolle danach:** Die App lädt die Liste „Aktuelle und zukünftige Meldungen“ neu und zeigt, ob die Meldung dort steht. Ist das unklar (z. B. Verbindung weg), sendet sie nie von selbst noch einmal und verweist aufs Portal; wer dieselbe Meldung gleich noch einmal senden will, bekommt einen Hinweis – auch nachdem die Seite neu geladen hat. Während des Sendens lädt die Seite nicht mehr von selbst neu.
- **Demo:** Dort lässt sich nichts absenden.
- **Umstieg von 4.1.0+9472 oder älter** (neue Signatur, einmalig): In der alten App Einstellungen → Daten → „Auf neues Gerät übertragen“ (dort noch der alte Name) → „Nur Eingaben per Datei“ → „Als Datei senden“. Alte App deinstallieren, in Obtainium „Installieren“, dann „Sicherungsdatei“.

**4.1.0+9477** – Vollständiger Datenschutzhinweis

- **Datenschutzhinweis neu:** Verantwortlicher mit Kontakt, alle Verbindungen der App, Rechtsgrundlagen, Speicherdauer der Fehlerberichte (spätestens 12 Monate), Übertragen zwischen Geräten, Kinder, deine Rechte und die zuständige Aufsichtsbehörde. Die App fragt deshalb einmal neu nach deiner Zustimmung.
- **Umstieg von 4.1.0+9472 oder älter** (neue Signatur, einmalig): In der alten App Einstellungen → Daten → „Auf neues Gerät übertragen“ (dort noch der alte Name) → „Nur Eingaben per Datei“ → „Als Datei senden“. Alte App deinstallieren, in Obtainium „Installieren“, dann „Sicherungsdatei“.

**4.1.0+9476** – Willkommen auf einer Seite, QR-Übertragung ohne Scrollen

- **Willkommensseite:** Symbol und Name nebeneinander, die Funktionen als knappe Liste, darunter „Anmelden“ und – nebeneinander – „Sicherungsdatei“ und „Anderes Gerät“. Alles passt auch bei großer Schrift auf eine Seite.
- **„Zwischen Geräten übertragen“** heißt jetzt der Eintrag unter Einstellungen → Daten (vorher „Auf neues Gerät übertragen“) – darüber wird gesendet und empfangen, per QR-Code oder Datei.
- **QR-Übertragung:** Der Code auf dem neuen Gerät ist etwas kleiner, damit Prüfcode, Hinweis und „Code des alten Geräts scannen“ ohne Scrollen zu sehen sind. Die Codes des alten Geräts bleiben groß.
- **Umstieg von 4.1.0+9472 oder älter** (neue Signatur, einmalig): In der alten App Einstellungen → Daten → „Auf neues Gerät übertragen“ (dort noch der alte Name) → „Nur Eingaben per Datei“ → „Als Datei senden“. Alte App deinstallieren, in Obtainium „Installieren“, dann „Sicherungsdatei“.

**4.1.0+9474** – Mit Sicherungsdatei einrichten

- **Neu einrichten ohne Abtippen:** Auf der Willkommensseite und bei der Anmeldung gibt es „Mit Sicherungsdatei einrichten“. Die App liest Schule und Benutzername aller Konten aus der Datei; je Konto nur noch das Passwort eingeben. Stundenzeiten, Gruppenwahl, Mensa und Haken werden nach jeder Anmeldung gleich übernommen. „Von anderem Gerät übernehmen“ (QR-Code, mit Passwörtern) steht jetzt auch auf der Anmeldeseite.
- **Kompass auch auf der Willkommensseite** statt des alten Doktorhuts.
- **Hinweis auf Bestellseiten:** Beim Übernehmen einer Datei nennt die App die Bestellseiten für „Essen“ aus der Datei – das funktionierte bei echten Dateien bisher nicht.
- **Umstieg von 4.1.0+9472 oder älter** (neue Signatur, einmalig): In der alten App Einstellungen → Daten → „Auf neues Gerät übertragen“ → „Nur Eingaben per Datei“ → „Als Datei senden“ und die Datei sichern. Alte App deinstallieren, in Obtainium „Installieren“, dann „Mit Sicherungsdatei einrichten“.

**4.1.0+9473** – Neuer Name „Schulkompass“, neue Signatur: einmal neu installieren

- **Neuer Name:** Die App heißt jetzt „Schulkompass“ und hat ein Kompass-Symbol. „Schulportal“ ist der Name des Portals selbst; die App sollte nicht wie ein offizielles Angebot wirken.
- **Neue Signatur – einmalig neu installieren:** Die App ist mit einem neuen Schlüssel signiert. Android installiert das Update deshalb nicht über die alte App („App nicht installiert“ bzw. Signaturfehler in Obtainium). So gehts:
  1. In der alten App: Einstellungen → Daten → „Auf neues Gerät übertragen“ → „Nur Eingaben per Datei“ → „Als Datei senden“ und die Datei z. B. per Mail an dich selbst oder in „Dateien“ speichern (Gruppenwahl und Lehrernamen im Stundenplan, Stundenzeiten, Mensa-Adressen, abgehakte Hausaufgaben, gesendete Entschuldigungen; Zugangsdaten sind nicht enthalten).
  2. Alte App deinstallieren.
  3. Neue App installieren – in Obtainium auf „Installieren“ tippen oder die APK aus dem Release laden.
  4. Alle Konten wieder anmelden, dann Einstellungen → Daten → „Auf neues Gerät übertragen“ → „Nur Eingaben per Datei“ → „Datei übernehmen“.
- **Prüfen:** Zertifikat SHA-256 `8D:4A:42:80:3C:12:28:D9:D3:D3:0E:EC:C8:40:5A:55:15:E6:97:97:B9:5B:12:C5:44:AE:62:0F:4C:64:FC:EE` (auch im README).

**4.1.0+9351** – Krankmeldung: Zurück statt totem Menü-Knopf

- Oben links in der Krankmeldung stand noch der Menü-Knopf der alten Ansicht; Antippen tat nichts und erzeugte einen Fehler. Jetzt steht dort der Zurück-Pfeil.

**4.1.0+9350** – Absturz in „Unterricht“ behoben

- Nach einem Kindwechsel konnte „Unterricht“ mit „Ein Fehler ist aufgetreten“ abstürzen, wenn eine Kursseite offen war. Geöffnete Seiten werden jetzt einmal aufgebaut und hängen nicht mehr an der Seite, aus der sie kamen.

**4.1.0+9349** – Kindwahl bleibt beim Reiterwechsel

- **Ein Kind für alle Bereiche:** Die Wahl oben (Kalender, Unterricht, Nachrichten, Mehr) gilt jetzt für alle Reiter; nach einem Wechsel bleibt das gewählte Kind stehen.
- **Fehlersuche:** Bleibt ein Stundenplan leer, obwohl das Portal Einträge liefert, steht unter Einstellungen → Fehlersuche ein Eintrag mit Zählwerten (ohne Inhalte), damit sich die Ursache eingrenzen lässt.

**4.1.0+9348** – Stundenzeiten selbst eintragen

- **Für Schulen ohne Uhrzeiten im Stundenplan:** Im Kalender (Tag) steht „Stundenzeiten eintragen“. Einmal Beginn der 1. Stunde, Länge einer Stunde, Pause nach je wie vielen Stunden und Pausenlänge wählen (Vorgabe: 8:00, 45 Minuten, Pause nach je 2 Stunden, 15 Minuten) – die Vorschau zeigt sofort die Zeiten. Danach gibt es wieder „Jetzt“, „Danach“, die Zeitlinie und Uhrzeiten in Heute, Kalender und Kursseite.
- Ohne Eintrag funktioniert alles wie bisher mit Stundennummern. Gespeichert wird nur auf dem Handy und nur für dieses Konto; „Ändern“ oder „Löschen“ jederzeit. Liefert das Portal Uhrzeiten, gelten immer diese.

**4.1.0+9348** – 0. Stunde, Stundenzeiten selbst eintragen

- **0. Stunde/Block fehlte:** Stand in der ersten Zeile des Stundenplans ein Eintrag (z. B. die Klassenstunde im 0. Block um 8:00), ließ die App ihn weg – Heute und Kalender begannen erst mit dem 1. Block. Jetzt erscheint er wie im Portal.
- **Stundenzeiten selbst eintragen** (für Schulen ohne Uhrzeiten im Stundenplan): Im Kalender (Tag) steht „Stundenzeiten eintragen“. Beginn der 1. Stunde, Länge einer Stunde, Pause nach je wie vielen Stunden und Pausenlänge wählen (Vorgabe: 8:00, 45 Minuten, Pause nach je 2 Stunden, 15 Minuten); die Vorschau zeigt sofort die Zeiten. Danach gibt es wieder „Jetzt“, „Danach“, die Zeitlinie und Uhrzeiten.
- Ohne Eintrag funktioniert alles wie bisher mit Stundennummern. Gespeichert wird nur auf dem Handy und nur für dieses Konto; „Ändern“ oder „Löschen“ jederzeit. Liefert das Portal Uhrzeiten, gelten immer diese.

**4.1.0+9347** – Wochen blättern, Raster ohne abgeschnittene Zeilen

- **Kalender: Wochen wechseln.** Über den Tagen steht die Woche („19.10.–23.10. · KW 43“) mit Pfeilen; Wischen nach links/rechts blättert ebenfalls. Antippen der Woche öffnet einen Kalender, um auch Monate weiter zu springen; „Diese Woche“ führt zurück. Vertretungen erscheinen, soweit das Portal sie für jene Tage schon zeigt.
- **Wochenraster:** Kurze Stunden zeigen nur noch ganze Zeilen (Fach und Raum) statt einer halb abgeschnittenen Lehrkraft.
- Die Kinder behalten ihre Reihenfolge und Farbe, auch nach einem Kontowechsel.

**4.1.0+9346** – Stundenplan ohne Uhrzeiten

- **Schulen ohne Uhrzeiten im Stundenplan:** Der Plan blieb leer, und alle Kurse landeten unter „Weitere Angebote“. Jetzt baut die App den Plan aus den Stundennummern: Kalender, Heute und Unterricht zeigen die Stunden mit „1. Stunde“ usw. statt Uhrzeiten. „Heute“ nennt dann die erste Stunde des Tages; was gerade läuft, kann die App ohne Uhrzeiten nicht wissen.
- Kurse werden ihrem Fach im Plan auch bei anderer Schreibweise zugeordnet („Ev. Religion“ ↔ „Religion - evangelisch“, Kurs mit Kürzel als Namen).
- Einstellungen zeigen die weiteren angemeldeten Konten der Familie.

**4.1.0+9345** – Familienansicht über mehrere Konten

- **Alle Kinder zusammen:** Sind mehrere Konten eingerichtet (z. B. Elternkonto an der einen Schule, Schülerkonto an der anderen), meldet die App alle an. „Heute“ zeigt eine Karte je Kind, der Kalender die Pläne aller Kinder zur Auswahl und die Termine beider Schulen.
- **Unterricht, Nachrichten und Mehr** bleiben je Kind getrennt: oben wählt man das Kind. Schreiben, Krankmeldung, Abgabe und Unterhaltungen laufen immer über das Konto dieses Kindes.
- Die Zahlen an der Leiste (Hausaufgaben, ungelesene Nachrichten) zählen alle Kinder. Einstellungen und Abmelden gelten weiter für das aktive Konto.

**4.1.0+9344** – Leiste auf allen Lese-Seiten, mehrere Konten beim Einrichten

- **Leiste unten bleibt sichtbar** auf Kursseite, Unterhaltung, Statistik und Einstellungen. Jeder Bereich merkt sich, wo man war; erneutes Antippen des Bereichs führt an seinen Anfang. „Zurück“ geht erst im Bereich zurück, dann nach „Heute“.
- **Ohne Leiste** öffnen die Seiten zum Eingeben: Neue Nachricht, Krankmeldung, Abgabe und Mensa-Bestellseite – dort steht „Schließen“ oben, und kein angefangener Text bleibt versehentlich liegen.
- **Erste Anmeldung mit mehreren Schulen:** Nach dem ersten Konto fragt die App, ob ein weiteres Kind an einer anderen Schule eingerichtet werden soll, und zeigt die bisher eingerichteten Zugänge.

**4.1.0+9343** – Fehlersuche und Aufräumen

- **Probleme erkennen ohne Inhalte:** Die App merkt sich Abstürze und Lesefehler nur auf dem Handy, ohne Namen, Noten oder Nachrichten. Unter Einstellungen → Fehlersuche steht dann „1 Problem erkannt“; der Bericht ist vor dem Senden vollständig sichtbar und lässt sich teilen (Messenger, Mail) oder auf GitHub melden. Automatisch gesendet wird nichts.
- **Debug-Export versteckt:** Er enthält echte Portalseiten und erscheint erst nach siebenmaligem Antippen der Version.
- **Zwischenspeicher räumt sich selbst auf:** Geöffnete Dateien werden nach 30 Tagen gelöscht; der Knopf „Zwischenspeicher leeren“ entfällt.
- **Mensa-Adresse vorgeschlagen:** Führt die Schule die Essensbestellung in ihrer App-Liste, schlägt die App diese Adresse beim Eintragen vor.

**4.1.0+9342** – Essen bestellen je Kind, direkt in der App

- **Eine Bestellseite je Kind:** Unter „Mehr“ steht bei mehreren Kindern je Kind ein Eintrag „Essen bestellen · Name“. Die bisher eingetragene Adresse gilt weiter, bis ein Kind eine eigene bekommt.
- **Bestellseite in der App:** Sie öffnet jetzt in der App statt im Browser und bleibt angemeldet. Steht in der eingetragenen Adresse eine Woche (…/2025/35/), öffnet die App stattdessen die aktuelle Bestellwoche, ab Freitagmittag die nächste.
- **Schutz vor Bestellung fürs falsche Kind:** War auf derselben Bestellseite zuletzt ein anderes Kind angemeldet, erscheint ein Hinweis mit „Abmelden“.
- Fremde Links der Bestellseite (z. B. Zahlungsanbieter) öffnen im Browser. „Abmelden“ in den Einstellungen meldet auch dort ab.

**4.1.0+9341** – Mehrsprachigkeit, Teil 2

- **Nachrichten, Neue Nachricht und Krankmeldung** erscheinen jetzt auch auf Englisch und Türkisch, samt Prüfhinweisen der Krankmeldung.
- Vorlagen für Nachrichten bleiben deutsch, weil die Schule Deutsch liest; in Englisch und Türkisch steht ein Hinweis dazu, die Auswahl selbst ist übersetzt.
- Datumsangaben der Krankmeldung folgen der gewählten Sprache. Was an das Portal geht, bleibt unverändert.

**4.1.0+9340**

- **Kursseite, Leistungskontrollen:** Jede Kontrolle steht als eigene Zeile mit Datum vorn, doppelte Einträge entfallen. Vorher brach die Überschrift Buchstabe für Buchstabe um.
- Die nächste Leistungskontrolle aus der Kursmappe erscheint unter „Als Nächstes“, wenn der Schulkalender keine Arbeit für das Fach nennt.

**4.1.0+9339** – Korrekturen nach der Code-Prüfung

- **Kursseite:** „Schreiben“ wählt immer die richtige Lehrkraft (vorher verschoben, wenn ein eigener Lehrername gelöscht war). Schnelles Umschalten der Halbjahre zeigt nicht mehr das falsche; Aktualisieren behält den Stand, bis der neue da ist.
- **Elternkonto:** Solange der Name des Kindes noch nicht geladen ist, steht „Dein Kind“ statt des Namens des Elternteils.
- **Benachrichtigungen:** Es gilt nur noch das Zeitfenster aus den Einstellungen; die zusätzliche feste Ruhezeit 21–6 Uhr entfällt (ein Ende um 22 Uhr wirkte vorher nicht).
- Kleinere Stabilitätskorrekturen (Dialoge und Auswahlfenster).

**4.1.0+9338** – Aufräumen, Teil 2

- **Alte Lanis-Ansichten entfernt** (rund 16 000 Zeilen): Gerüst mit Schublade, alte Bereiche (Vertretungsplan, Kalender, Stundenplan, Unterricht, Nachrichtenliste, Dateispeicher, Lerngruppen), alte Einstellungen und ungenutzte Bausteine. Unterhaltung, Abgabe, Moodle, Kontowechsel und Anmeldung bleiben.
- **Ohne Verbindung beim Start:** „Letzten Stand ansehen“ öffnet Heute und Kalender aus dem gespeicherten Stundenplan und Vertretungsplan, mit dem Hinweis „Offline · Stand …“. Nachrichten, Unterricht und Termine brauchen eine Verbindung.
- Sechs nicht mehr benötigte Bibliotheken entfernt.

**4.1.0+9337** – Aufräumen, Teil 1

- Fehlerbericht-Anbindung (Sentry) ausgebaut – sie war ohne Server ohnehin stumm; die APK wird etwas kleiner.
- Entfernt: iOS-Projekt, F-Droid-Metadaten der Original-App (6,7 MB im Repository), alte Bau-Skripte, unbenutzte Bilder und vier Dateien ohne Verwendung. Keine Änderung an der Bedienung.

**4.1.0+9336** – Sicherheitsprüfung

- **Benachrichtigungen vertraulich:** Auf dem gesperrten Handy zeigt Android nur „Schulportal“ ohne Inhalt, wenn unter Sperrbildschirm „sensible Inhalte ausblenden“ gewählt ist.
- **Keine Übertragung beim Gerätewechsel:** Konten und gespeicherte Daten gehen weder ins Cloud-Backup noch beim Umzug aufs neue Handy; dort meldet man sich neu an.
- **Kein „lanis://“-Link mehr:** Webseiten können die App nicht mehr mit eigenen Adressen öffnen; die Abgabe-Seite lädt nur Adressen aus „Mein Unterricht“.
- **Dateinamen geprüft:** Namen von heruntergeladenen Dateien können keine Pfade mehr enthalten.
- **Moodle:** Downloads nur vom Schulportal, fremde Seiten öffnen erst nach Antippen, die Anmeldung schickt das Passwort nur an Adressen des Schulportals.
- **Abmelden** entfernt auch die heruntergeladenen Dateien und die Moodle-Anmeldung.
- **Fehlersuche:** Der Bericht schwärzt alle Sitzungs-Cookies und Weiterleitungsadressen; ältere Berichtsdateien werden gelöscht; eigene Portal-Anfragen gibt es nur noch in Entwicklerversionen.
- **Mensa-Adresse** nur noch mit https und ohne Anmeldedaten in der Adresse.
- Türkisch steht in den Android-Spracheinstellungen der App zur Auswahl.

**4.1.0+9335**

- **Kleinere Downloads:** Je Prozessorart eine eigene APK – „arm64-v8a“ für fast alle Handys (etwa 20 MB statt 53 MB), „armeabi-v7a“ für ältere 32-Bit-Geräte. In Obtainium einmal die arm64-Datei wählen (APK-Filter „arm64“). Keine Änderung an der App selbst.
- Die Release-Notizen zeigen nur noch die Neuerungen der jeweiligen Version.

**4.1.0+9334**

- **Neue Kursseite** statt der bisherigen Lanis-Ansicht: getrennte Bereiche mit eigenem Kopf – Als Nächstes (nächste Stunde laut Plan, anstehende Arbeit laut Schulkalender, offene Abgaben), Lehrkraft mit „Schreiben“ und letzter Nachricht, Anwesenheit als Balken mit den Fehltagen, Verlauf zugeklappt und nach Themen gegliedert, Material gesammelt, Leistungen. Halbjahr umschaltbar, wenn das Portal es anbietet; leere Kursmappe mit Hinweis.
- **Unterricht neu geordnet:** offene Hausaufgaben oben, Fächer in Reihenfolge und Farbe des Wochenplans mit Marken für offene Hausaufgabe und Fehlstunden, weitere Angebote (Ganztag u. a.) eingeklappt.
- **Marken in der unteren Leiste:** offene Hausaufgaben, ungelesene Nachrichten, „!“ bei Ausfall heute oder morgen; Leiste etwas flacher.
- **Schriftgrößen** Klein, Normal, Groß – jede etwa 2 Punkte kleiner als bisher; „Sehr groß“ entfällt.
- Alle neuen Texte in Deutsch, Englisch und Türkisch.

**4.1.0+9333**

- **Sprachen Deutsch, Englisch und Türkisch:** Neue Wahl unter Einstellungen → Darstellung → Sprache (wie das Handy, Deutsch, English, Türkçe). Übersetzt sind in diesem Schritt Heute, Kalender (Tag, Woche, Termine), Mehr, Einstellungen, die Benachrichtigungen und alle übernommenen Lanis-Seiten; Unterricht, Nachrichten und Krankmeldung folgen. Datum und Wochentage stehen in der gewählten Sprache. Inhalte der Schule (Fächer, Termine, Nachrichten) bleiben, wie die Schule sie schreibt.
- Die Texte stehen in eigenen Sprachdateien, getrennt vom Code. Ein Handy in einer anderen Sprache bekommt Englisch.

**4.1.0+9332**

- **Neues Repository mit bereinigter Projektgeschichte:** Ältere Stände mit Schul- und Personendaten sind nicht mehr öffentlich. Keine Änderung an der App; die Version zeigt, dass Updates über Obtainium mit demselben Schlüssel weiterlaufen.

**4.1.0+9331**

- **Einstellungen neu** im Stil der App, nur noch das Nötige: Konto (Benutzerdaten, wechseln/hinzufügen, abmelden), Benachrichtigungen (an/aus, Vertretungen, Nachrichten, Zeitfenster), Darstellung (hell/dunkel/wie das Handy, Schriftgröße), Daten (Termine abonnieren, Zwischenspeicher), Über die App (Version, Neuerungen, Datenschutz, Quellcode und Lizenz), Fehlersuche (Debug-Export, eingeklappt). Entfallen: Sprache, Farbschemata, Moodle, Stundenplan-Anpassung, Lanis-Mitwirkende.
- **Bisherige Ansicht entfernt:** Die App startet immer mit der neuen Oberfläche; „Alle Funktionen“ und der Start-Schalter sind weg.
- **Kalender zeigt Vertretungen:** Ausfall, Vertretung und Raumwechsel der laufenden Woche stehen jetzt auch in Tag und Woche, nicht nur unter „Heute“.
- **Schriftgröße gilt überall**, auch auf Kursseite, Unterhaltung, Krankmeldung und Einstellungen.
- „Mehr“ ist aufgeräumt: Krank melden, Essen bestellen, Lernplattform (falls angeboten), Schulportal im Browser, Einstellungen.

**4.1.0+9330**

- **Datenschutz:** Schulnamen, Schulnummer, Räume und der Caterer stehen nicht mehr im öffentlichen Code. Die Fachnamen-Zuordnung „TXT → Projekt Text“ stand fest im Code an der Schulnummer; jetzt erkennt die App den Fachnamen allgemein über die Lehrkräfte des passenden Kurses in „Mein Unterricht“.
- **Essen bestellen:** Die Adresse der Bestellseite trägst du einmal selbst ein (Mehr → Essen bestellen); sie bleibt nur auf dem Gerät. Danach erscheint der Knopf wieder auf der Kinderkarte.
- **Hintergrund-Abfrage abgesichert:** Schlägt bei einem Konto die Anmeldung oder eine Abfrage fehl, wird dieses Konto übersprungen und sauber abgemeldet; die übrigen Konten werden weiter geprüft.

**4.1.0+9329**

Korrekturen nach der Nachprüfung von 9328:
- **Laden konnte dauerhaft hängen bleiben** (in 9328 neu eingeführt): Lief ein Ladedurchgang ohne eine einzige Abfrage durch – etwa kurz vor der Anmeldung oder nach einem Kontowechsel –, blieb jedes weitere Laden gesperrt und „Erneut versuchen“ wirkungslos. Der Lader ist jetzt ein eigener, getesteter Baustein.
- Nachladen alle 10 Minuten nur noch bei geöffneter App und nur Vertretungen und Nachrichten; beim Zurückkehren nach mehr als 10 Minuten alles.
- Nachrichten: Aktualisieren und das Nachladen nach dem Lesen laufen über denselben Lader; ein Fehler zeigt „Erneut versuchen“ statt endlos „Wird geladen …“.
- Benachrichtigungen: Die ganze Aufgabe ist gegen Fehler abgesichert, andere Konten werden weiter geprüft. Elternkonto ohne geladene Kinder: „… bei deinem Kind“.

**4.1.0+9328**

Korrekturen nach einer unabhängigen Prüfung des Codes:
- „Heute“ und die anderen Bereiche laden alle 10 Minuten und beim Zurückkehren in die App neu. Vorher konnte das Nachladen nach einem Besuch der bisherigen Ansicht stehen bleiben.
- Schlägt eine Quelle fehl (z. B. Neuanmeldung), werden die übrigen trotzdem geladen; Unterricht und Nachrichten zeigen dann „Erneut versuchen“ statt endlos „Wird geladen …“.
- „Ziehen zum Aktualisieren“ während eines laufenden Ladens wird nachgeholt statt verworfen.
- Nachricht schreiben: Ist die Nachricht beim Portal angekommen, meldet die App keinen Fehler mehr, nur weil das anschließende Nachladen der Liste scheitert (verhinderte doppeltes Senden).
- Benachrichtigungen: Ein Fehler bei einem Konto bricht die Prüfung der übrigen Konten nicht mehr ab; Schülerkonten heißen „Heute in der Schule“.
- Menü der bisherigen Ansicht: Trennlinien wieder an der richtigen Stelle.

**4.1.0+9327**

- **Benachrichtigungen neu** (ersetzen die bisherige Vertretungsplan-Meldung, die jede Zeile der ganzen Klasse schickte):
  - **Heute:** Ausfall, Vertretung oder Raumwechsel einer noch kommenden Stunde des Kindes – sobald es im Plan steht.
  - **Vorabend ab 19 Uhr:** Änderungen für den nächsten Schultag plus große Termine (Arbeiten, schulfreie Tage, Fristen, Elternabende, Feste, Ausflüge). Freitagabend nichts, Sonntagabend für Montag.
  - **Ruhezeit 21–6 Uhr.** Nichts kommt doppelt; kommt etwas hinzu, ersetzt eine vollständige Meldung die vorige.
  - Es gelten dieselben Stunden und Gruppen wie in „Heute“ (andere Projekt-Text-Gruppen bleiben stumm).
- Standard der Benachrichtigungszeiten jetzt **alle Tage 6–21 Uhr** (vorher angezeigt Mo–Fr 6:30–15:00). Wer die Zeiten selbst eingestellt hat, behält seine Werte – für die Vorabend-Meldung muss das Ende nach 19 Uhr liegen.
- Grenze: Android lässt die App nur etwa alle 15–60 Minuten nachsehen; eine Meldung kann entsprechend später kommen.

**4.1.0+9326**

- **Die neue Oberfläche ist jetzt die Startseite.** Nach dem Öffnen und nach einem Kontowechsel erscheint direkt „Heute“.
- Die bisherige Ansicht bleibt vollständig erreichbar: „Mehr“ → „Alle Funktionen“. „Zurück“ führt von dort wieder in die neue Oberfläche. Im Menü der bisherigen Ansicht steht oben „Neue Oberfläche“.
- Unter „Mehr“ lässt sich der Start umstellen („Mit der neuen Oberfläche starten“).
- „Zurück“ in der neuen Oberfläche führt erst nach „Heute“, erst dann aus der App.
- Kurs- und Kalenderseiten aus der neuen Oberfläche öffnen sich darüber; „Zurück“ kehrt an dieselbe Stelle zurück.

**4.1.0+9325**

- **Nachrichten** im neuen Stil: Liste der Unterhaltungen, ungelesene hervorgehoben mit Punkt, oben „Neue Nachricht“. Lesen und Antworten öffnet die gewohnte Unterhaltung.
- **Neue Nachricht in drei Schritten:** (1) An wen? – Lehrkräfte aus dem Unterricht des Kindes mit ihren Fächern zum Antippen, Fachlehrkräfte oben, große Ganztags-Teams unten; freie Suche als Rückfall. (2) Worum geht es? – Vorlagen „Frage zur Hausaufgabe“, „Bitte um Rückruf“, „Termin vereinbaren“. (3) Senden – mit Rückfrage „Nachricht senden?“.
- Ob das Portal eine Lehrkraft für Eltern freigibt, zeigt sich beim Antippen; wenn nicht: „Über das Portal nicht erreichbar“.

**4.1.0+9324**

- **Unterricht** im neuen Stil: oben die Hausaufgaben (offene gelb, erledigte darunter), darunter alle Kurse mit Lehrkräften, neuestem Eintrag der Kursmappe und Fehlzeiten. Antippen öffnet die Kursseite mit allen Einträgen.
- Kurse heißen kurz nach dem Fach („Naturwissenschaften“ statt „Naturwissenschaften 06 … (061BSP05-XYZ)“); lange Lehrerlisten werden gekürzt („… +4“).
- Auf der Kinderkarte in „Heute“ erscheint die Zahl offener Hausaufgaben und ungelesener Nachrichten; Antippen führt in den jeweiligen Bereich.

**4.1.0+9323**

- Neue Leiste nach dem Konzept vom 17.10.: **Heute · Kalender · Unterricht · Nachrichten · Mehr**. Jedes Ding hat einen Ort, „Heute“ zeigt nur Auszüge.
- **Kalender** vereint Stundenplan und Termine: Tag, Woche und neu „Termine“ (alle Schultermine der nächsten vier Monate, nach Tagen gruppiert, Arbeiten und schulfreie Tage markiert, mehrtägige mit „bis …“).
- **Mittagessen:** „Kein Essen …“ erscheint nicht mehr als Kachel unter „Demnächst“, sondern als Hinweis an der Kinderkarte (ab 14 Uhr der von morgen). Neuer Knopf **„Essen bestellen“** öffnet die Bestellseite der Mensa im Browser.
- **Mehr:** Krank melden, Essen bestellen, Termine in eigenen Kalender, Schulportal im Browser, alle bisherigen Funktionen, Einstellungen, Schriftgröße.
- **Moodle** erscheint nur noch, wenn die Schule es anbietet (an manchen Schulen nicht).
- Alle Bereiche teilen sich die Daten: Stundenplan, Unterricht, Vertretungen, Kalender und Nachrichten werden einmal und nacheinander geladen. Ziehen nach unten lädt neu.
- Unterricht und Nachrichten im neuen Stil folgen in den nächsten Versionen; bis dahin führt ein Knopf in die bisherige Ansicht.

**4.1.0+9322**

- Vorschau „Heute“ zeigt jetzt **echte Daten** des angemeldeten Kontos: den heutigen Plan mit „Jetzt“, „Danach“ und Tagesleiste, dieselben Gruppen und Lehrernamen wie unter „Plan“.
- Vertretungen aus dem Vertretungsplan erscheinen im Kasten „Wichtig heute und morgen“, als Punkte in der Wochenleiste und in der Tagesliste (Ausfall rot, Raumwechsel und Vertretung gelb). Vertretungen der anderen Projekt-Text-Gruppen werden übergangen. Fehlt bei Doppelbesetzung nur eine Lehrkraft, gilt die Stunde nicht als Ausfall.
- „Demnächst“ zeigt die Termine der nächsten 14 Tage aus dem Schulkalender, Arbeiten und Lernkontrollen als solche erkannt. Termine für andere Jahrgänge („8-10 Klassen …“) werden ausgeblendet.
- „Krank melden“ öffnet die Krankmeldung (weiterhin nur prüfen).
- Tagesliste: „1.“ statt „1. Block“ in der schmalen Spalte.

**4.1.0+9321**

- Gruppen werden automatisch vorgewählt, wenn „Mein Unterricht“ sie verrät. Projekt Text: Der Kurs nennt zwei Lehrkräfte, beide stehen in jeder TXT-Stunde – die App zeigt beide als eine Stunde. Ändern über das Tauschen-Symbol; die Wahl ist mit „Erkannt über den Kurs in „Mein Unterricht““ markiert.
- Fachnamen: TXT = „Projekt Text“ (an einer Schule), ÄSTH = „Ästhetik“, KL = „Klassenstunde“.
- Schriftgröße in der Vorschau unter „Mehr“: Normal / Groß / Sehr groß, alle Stufen größer als bisher.
- Lehrernamen fett.
- Unbekannte Kürzel lassen sich benennen: Stunde antippen → „Name für …“. Die Namen bleiben nur auf diesem Gerät, je Konto.
- Titel „Stundenplan“ bricht bei großer Schrift nicht mehr mitten im Wort um.

**4.1.0+9320**

- Vorschau „Plan“ zeigt jetzt den **echten Stundenplan** des angemeldeten Kontos (Einstellungen → „Neue Oberfläche (Vorschau)“ → Plan). „Heute“ bleibt vorerst mit Beispieldaten.
- Lehrkräfte mit Namen aus „Mein Unterricht“, Fächer ausgeschrieben, wo das Kürzel eindeutig ist (sonst bleibt das Kürzel, z. B. TXT).
- Doppelbesetzung (gleiches Fach, gleicher Raum, zwei Lehrkräfte) wird eine Stunde; nur echte Parallelgruppen erscheinen unter „Gruppe wählen“.
- Die Gruppenwahl wird je Konto gespeichert.

**4.1.0+9319**

- Krankmeldung: neuer Knopf **„Beim Portal prüfen (sendet nichts)“**. Das Portal sagt, ob es die Meldung annehmen würde, oder nennt seine Gründe. Es wird nichts gespeichert, die Schule sieht davon nichts.
- Absenden bleibt gesperrt.

**4.1.0+9318**

- Krankmeldung wie im Portal: „Abwesend“ = Von- und Bis-Tag ohne Blöcke, „Verspätet“ = ein Tag („Am“) mit Block von–bis.
- Kommentarfeld zeigt die Warnung des Portals „Bitte keine Gesundheitsdaten eingeben“.
- Bestehende Meldungen der Schule erscheinen unter der Maske.
- Abschicken bleibt gesperrt, bis es ausdrücklich freigegeben ist.

**4.1.0+9317**

- Wochenansicht: Zeilen höchstens 72 dp hoch; bei wenigen Blöcken nicht mehr aufgebläht, unten bleibt Platz frei.
- Lehrkräfte ausgeschrieben statt Kürzel: Tagesansicht und Gruppenwahl mit Vor- und Nachname, Wochenraster mit Nachname. Die Namen kommen später aus „Mein Unterricht“; wer dort nicht vorkommt (z. B. Vertretung), bleibt als Kürzel.

**4.1.0+9316**

- Vorschau: Inhalte laufen nicht mehr unter die untere Leiste, sie enden darüber.
- Wochenansicht neu: Die ganze Woche passt ohne Scrollen auf den Bildschirm, Zeilenhöhe nach freiem Platz. Breitere Zellen mit lesbaren Fachnamen, Raum und Lehrkraft. Pausen als sichtbare Lücke, heutige Spalte hinterlegt mit Jetzt-Linie. Jedes Fach eines Kindes bekommt eine eigene Farbe.
- „Gruppe wählen“ nur noch als eine Zeile über dem Plan.

**4.1.0+9315**

- Vorschau „Plan“ im neuen Stil: je Kind umschaltbar, Tagesansicht (Uhrzeit links, laufende Stunde mit Fortschritt, Vertretung/Ausfall farbig, Pausen) und Wochenraster (Doppelstunden als ein Block, Farbe je Fach, Tag antippen öffnet ihn).
- Neu: **Gruppe wählen** bei Parallelgruppen (z. B. vier Textil-Gruppen oder Religion/Ethik). Einmal je Fach gewählt, zeigt der Plan nur noch die eigene Gruppe – statt jede Kachel einzeln auszublenden.

**4.1.0+9314**

- Vorschau „Heute“ im neuen Stil (Entwurf A + C): Begrüßung, Wochenleiste mit Terminpunkten, Kasten „Wichtig heute und morgen“ für alle Kinder, je Kind eine Karte mit „Jetzt“ und Restzeit, Tagesleiste und aufklappbarem Tag (Doppelstunden zusammengefasst, längere Pausen sichtbar), „Demnächst“ als Kacheln, schwebende Leiste unten.
- Eigene Schrift (Manrope), fest eingebaut; hell und dunkel nach Handy-Einstellung.
- Behoben (nur Vorschau): Datumsrechnung über die Zeitumstellung, Leiste bei großer Systemschrift.

**4.1.0+9313**

- Neu: **Vorschau der neuen Oberfläche** unter Einstellungen → „Neue Oberfläche (Vorschau)“. Erster Entwurf der Seite „Heute“: je Kind eine Karte (laufende und nächste Stunde, Vertretungen und Ausfälle, Hausaufgaben, Nachrichten, Krankmeldung) und darunter „Demnächst“ für alle Kinder. Nur erfundene Beispieldaten, keine Abfragen beim Portal.
- Neue untere Leiste im Entwurf: Heute · Plan · Nachrichten · Termine · Mehr (die übrigen Ziele folgen nach Abnahme).

**4.1.0+9312**

- Behoben: Die Krankmeldung ließ sich nicht ganz nach unten scrollen; der letzte Knopf lag halb unter der Navigationsleiste.

**4.1.0+9311**

- Neu für Elternkonten: **Krankmeldung** im Menü, wenn die Schule das Modul anbietet. Die Maske übernimmt Kind, Art (abwesend/verspätet), Blöcke und die erlaubten Tage direkt vom Portal und prüft die Eingaben.
- Abschicken ist noch gesperrt, bis wir es gemeinsam getestet haben. „Vorschau der Portal-Felder“ zeigt, was gesendet würde.
- Debug-Export „Abwesenheiten“ liest zusätzlich das Portal-Skript der Seite (nur lesen). Daraus geht hervor, wie das Portal die Meldung abschickt.

**4.1.0+9310**

- Neu für Elternkonten: **Unterricht**, also die Kurse des Kindes mit aktuellen Einträgen, Kursseiten und Anwesenheiten. Bei mehreren Kindern an einer Schule steht der Vorname vor dem Kurs.
- Eltern sehen den Hausaufgaben-Stand, abhaken kann ihn nur das Kind. Abgaben gibt es im Elternkonto nicht.

**4.1.0+9309**

- Behoben: Beim Elternkonto zeigte „Stundenplan“ nur einen Fehlerhinweis. Die Navigation sprang noch auf den Pfad für Schülerkonten.

**4.1.0+9308**

- Debug-Export: neuer Punkt „Mein Unterricht: Kursseiten“, öffnet die ersten zwei Kurse nur lesend. Nötig, um Hausaufgaben und Kurse für Elternkonten zu bauen.

**4.1.0+9307**

- Neu für Elternkonten: **Stundenplan** des Kindes (bisher nur für Schülerkonten).

**4.1.0+9306**

- Debug-Export fragt nur noch Module ab, die die Schule freigeschaltet hat. Ruft man ein anderes auf, beendet das Portal die Anmeldung, und alle weiteren Abfragen wären leer gewesen.
- Neuer Export-Punkt „Abwesenheiten“ (Krankmeldung), nur die Ansicht, es wird nichts abgeschickt.
- Zurückgenommen: die Cookie-Korrektur aus 4.1.0+9305. Der Export hat gezeigt, dass das Portal die Sitzung absichtlich beendet und keinen Schlüssel austauscht; die Korrektur war wirkungslos.

**4.1.0+9305**

- Debug-Export schwärzt den Sitzungsschlüssel und prüft die Anmeldung auch nach allen Abfragen.
- (Zurückgenommen in 9306: vermutete Korrektur zum Sitzungsschlüssel, sie war wirkungslos.)

**4.1.0+9304**

- Debug-Export prüft vorab, ob die Anmeldung beim Portal noch gilt, und meldet sich bei Bedarf einmal neu an. Das Ergebnis steht im Export, ohne Sitzungsschlüssel.

**4.1.0+9303**

- Debug-Export um die „App-Übersicht der Schule“ ergänzt: Sie zeigt, welche Portal-Module die Schule freigeschaltet hat (z. B. Krankmeldung).

**4.1.0+9302**

- Debug-Export wieder erreichbar: jetzt direkt unter Einstellungen, statt wie bisher über die entfernte Seite „Fehlerberichte“.

**Erste Fassung (Basis Lanis-Mobile 4.1.0)**

- Eigener Name „Schulportal“ und eigene App-ID. Die App läuft neben dem Original und ersetzt es nicht.
- Keine Login-Statistik mehr an Server der Original-Entwickler.
- Keine automatischen Fehlerberichte; Einstellung und Login-Häkchen sind entfernt.
- Update-Hinweise, Quellcode- und Fehler-Links zeigen auf dieses Repository.
- Absturzbericht per Mail-Entwurf ohne festen Empfänger, nicht öffentlich.
- Gegenüber dem Schulportal meldet sich die App mit eigenem Namen.
- Eigener Datenschutzhinweis: PRIVACY.md.
