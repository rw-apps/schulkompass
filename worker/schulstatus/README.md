# Statusdienst „Elternadresse je Schule“

Kleiner Cloudflare-Worker zum Konzept vom 06.12.26: Er führt je Schulnummer
den Zustand der Elternadresse (unbekannt, in Vorbereitung, freigegeben,
kein Microsoft). Die App fragt ihn ab (`GET /status?schule=NNNN`) und meldet
ihre Beobachtungen (`POST /meldung`). Reinhard sieht die Übersicht mit
Freigabe-Links (`GET /uebersicht`) und kann jeden Zustand von Hand setzen
(`PUT /status`), beides mit `Authorization: Bearer <ADMIN_KEY>`.

Gespeichert wird nur: Zustand, Microsoft-Kennung der Schule, Zahl und
Zeitraum der Meldungen, Handfestlegung, Datum der Anfrage bei der Schule.
Keine Namen, keine Mailadressen, keine IP-Adressen.

## Einrichten

1. `npx wrangler kv namespace create SCHULSTATUS` und die ID in eine Kopie
   von `wrangler.toml.example` als `wrangler.toml` eintragen.
2. `npx wrangler secret put ADMIN_KEY` (langes Zufallswort).
3. `npx wrangler deploy`.
4. Die Adresse des Workers in der App eintragen
   (`lib/fork/mail/school_status.dart`, `schoolStatusBase`).

Die Wochenübersicht per Mail braucht Cloudflare Email Routing mit einer
bestätigten Zieladresse (auskommentiert in der Vorlage).

## Tests

`npm test` (Node 20 oder neuer, ohne Abhängigkeiten).
