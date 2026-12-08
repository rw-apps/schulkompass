# Statusdienst „Elternadresse je Schule“

Kleiner Cloudflare-Worker zum Konzept vom 06.12.26: Er führt je Schulnummer
den Zustand der Elternadresse (unbekannt, in Vorbereitung, freigegeben,
kein Microsoft). Die App fragt ihn ab (`GET /status?schule=NNNN`) und meldet
ihre Beobachtungen (`POST /meldung`). Reinhard sieht die Übersicht mit
Freigabe-Links und setzt Zustände von Hand auf der Seite `/admin` (siehe
unten); für Skripte gibt es dasselbe als `GET /uebersicht` und
`PUT /status` mit `Authorization: Bearer <ADMIN_KEY>`.

Gespeichert wird nur: Zustand, Microsoft-Kennung der Schule, Zahl und
Zeitraum der Meldungen, Handfestlegung, Datum der Anfrage bei der Schule.
Keine Namen, keine Mailadressen, keine IP-Adressen.

## Einrichten über GitHub (empfohlen)

1. Cloudflare: Mein Profil → API-Tokens → „Token erstellen“ → Vorlage
   „Cloudflare Workers bearbeiten“. Dazu die Konto-ID (Workers-Übersicht,
   rechte Spalte).
2. GitHub, Repo → Settings → Secrets and variables → Actions, drei
   Geheimnisse: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`,
   `SCHULSTATUS_ADMIN_KEY` (ein langes Zufallswort, z. B. 40 Zeichen).
3. Inhalt von `github-workflow.yml` als `.github/workflows/schulstatus.yml`
   auf main anlegen.
4. Actions → „Schulstatus“ → Run workflow (rollt aus).

## Übersicht und Handfestlegung

Im Browser: `https://schulkompass-schulstatus.rideguide-family-2026.workers.dev/admin`.
Der Browser fragt nach einer Anmeldung: Benutzername beliebig, Passwort =
`SCHULSTATUS_ADMIN_KEY`. Die Seite zeigt je Schule Zustand, Meldungen,
abweichende Kennungen und bei „in Vorbereitung“ den Freigabe-Link; darunter
lässt sich ein Zustand festlegen oder die Handfestlegung aufheben.

Bewusst nicht im GitHub-Workflow: Das Repo ist öffentlich, Actions-Protokolle
kann dort jeder lesen.

## Einrichten von Hand

1. `npx wrangler kv namespace create SCHULSTATUS` und die ID in eine Kopie
   von `wrangler.toml.example` als `wrangler.toml` eintragen.
2. `npx wrangler secret put ADMIN_KEY` (langes Zufallswort).
3. `npx wrangler deploy`.
4. Die Adresse des Workers in der App eintragen
   (`lib/fork/mail/school_status.dart`, `schoolStatusBase`).

Die Wochenübersicht per Mail braucht Cloudflare Email Routing mit einer
bestätigten Zieladresse (auskommentiert in der Vorlage).
`/admin` zeigt oben die Schulen, die die Apps in den letzten 14 Tagen selbst
umgestellt haben (nicht von Hand), je Schule die letzte Umstellung.

`/meldung` nimmt je Absender höchstens 10 Meldungen in der Minute an
(Bindung `MELDUNG_LIMIT`, `[[ratelimits]]` in der Vorlage, Wrangler 4.36 oder
neuer). Gezählt wird nur bei Cloudflare (je Minute, je Standort); der Dienst
speichert keine IP-Adressen. Das bremst einen einzelnen Absender, schützt aber
nicht die KV-Schreibgrenze von 1000 am Tag (10 je Minute sind bis zu 14 400
am Tag). Fehlt die Bindung, gibt es keine Begrenzung.

## Tests

`npm test` (Node 20 oder neuer, ohne Abhängigkeiten).
