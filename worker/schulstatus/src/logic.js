// Statusdienst „Elternadresse je Schule“ (Konzept 06.12.26, abgenommen).
// Reine Logik ohne Cloudflare-Bindungen, damit sie mit `node --test` läuft.
// Gespeichert wird je Schulnummer nur: Zustand, Microsoft-Kennung der Schule
// (Tenant-ID), Zahl und Zeitraum der Meldungen, Handfestlegung und das
// Datum der Anfrage bei der Schule. Keine Namen, keine Adressen, keine
// IP-Adressen.

export const STATES = ['unknown', 'pending', 'released', 'none'];
export const RESULTS = ['freigabe-fehlt', 'angemeldet'];

// Schulnummern im Schulportal Hessen sind kurze Ziffernfolgen.
export const isSchool = (s) => typeof s === 'string' && /^\d{1,6}$/.test(s);
export const isTenant = (s) =>
  typeof s === 'string' &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(s);

// Privatkonten-Verzeichnis von Microsoft: nie eine Schule.
export const CONSUMER_TENANT = '9188040d-6c67-4c5b-b112-36a304b66dad';

/** Gültiger Zustand: Handfestlegung vor Beobachtung. */
export const stateOf = (rec) => rec?.hand ?? rec?.zustand ?? 'unknown';

/** Seit wann der gültige Zustand gilt (ISO-Zeit), für den Vorrang in der App. */
export const sinceOf = (rec) => (rec?.hand ? rec.handSeit : rec?.geaendert) ?? null;

/**
 * Meldung eines Geräts einarbeiten; liefert den neuen Eintrag.
 * Regeln (Konzept, Abschnitt Automatik):
 * - „freigegeben“ nur nach geklappter Anmeldung;
 * - an der Freigabe gescheitert setzt auf „in Vorbereitung“ zurück;
 * - eine Handfestlegung bleibt, die Meldung zählt nur.
 */
//
// Kennung der Schule: Die erste gültige bleibt. Eine Meldung mit anderer
// Kennung (jemand prüfte z. B. seine Firmenadresse) zählt nur als
// „abweichend“ und ändert nichts – sonst kippte eine falsche Eingabe die
// Schule für alle Familien, und der Freigabe-Link zeigte auf die Firma
// (Prüfbefund 06.12.26). Grenze: Ist die allererste Meldung die falsche,
// hilft nur die Handfestlegung.
export function applyReport(rec, { ergebnis, tenant }, now) {
  const r = { ...(rec ?? {}) };
  const day = now.toISOString().slice(0, 10);
  const valid = isTenant(tenant) && tenant !== CONSUMER_TENANT;
  if (valid && r.tenant && r.tenant !== tenant) {
    r.abweichend = (r.abweichend ?? 0) + 1;
    return r;
  }
  r.meldungen = (r.meldungen ?? 0) + 1;
  r.erste ??= day;
  r.letzte = day;
  if (valid) r.tenant = tenant;
  const before = r.zustand;
  if (ergebnis === 'angemeldet') {
    if (r.zustand !== 'released') r.freigegeben = day;
    r.zustand = 'released';
    delete r.zweifel;
  } else if (ergebnis === 'freigabe-fehlt') {
    // Ohne Kennung (Verbinden bei freigegebener Schule, das Konto ist
    // unbekannt) kippt eine einzelne Meldung die Freigabe nicht – es kann
    // ein falsches Konto gewesen sein. Erst die zweite (Prüfbefund
    // 06.12.26). Mit passender Kennung sofort.
    if (r.zustand === 'released' && !valid) {
      r.zweifel = (r.zweifel ?? 0) + 1;
      if (r.zweifel < 2) return r;
    }
    r.zustand = 'pending';
    delete r.freigegeben;
    delete r.zweifel;
  }
  if (r.zustand !== before) r.geaendert = now.toISOString();
  return r;
}

/** Link zur Administratorfreigabe für die Schule (einmal anklicken). */
export const consentLink = (tenant, clientId) =>
  tenant && clientId
    ? `https://login.microsoftonline.com/${tenant}/adminconsent?client_id=${clientId}`
    : null;

/** Übersicht für Reinhard: in Vorbereitung zuerst, nach Meldungen. */
export function overview(entries, clientId) {
  const order = { pending: 0, unknown: 1, released: 2, none: 3 };
  return entries
    .map(([schule, rec]) => ({
      schule,
      zustand: stateOf(rec),
      hand: rec.hand ?? null,
      meldungen: rec.meldungen ?? 0,
      erste: rec.erste ?? null,
      letzte: rec.letzte ?? null,
      angefragt: rec.angefragt ?? null,
      // Meldungen mit anderer Microsoft-Kennung: Viele davon heißen, die
      // gespeicherte Kennung ist falsch (z. B. Firmenadresse als erste
      // Meldung) – dann von Hand klären.
      abweichend: rec.abweichend ?? 0,
      freigabeLink:
        stateOf(rec) === 'pending' ? consentLink(rec.tenant, clientId) : null,
    }))
    .sort(
      (a, b) =>
        order[a.zustand] - order[b.zustand] || b.meldungen - a.meldungen,
    );
}

/** Wochenübersicht als Text für die Mail an Reinhard. */
export function digest(rows) {
  const open = rows.filter((r) => r.zustand === 'pending' && !r.angefragt);
  const asked = rows.filter((r) => r.zustand === 'pending' && r.angefragt);
  const lines = [
    `Schulen in Vorbereitung, noch nicht angefragt: ${open.length}`,
    ...open.map(
      (r) =>
        `- Schule ${r.schule}: ${r.meldungen} Meldungen seit ${r.erste}` +
        (r.freigabeLink ? `\n  Freigabe-Link: ${r.freigabeLink}` : ''),
    ),
    '',
    `Angefragt, Freigabe steht aus: ${asked.length}`,
    ...asked.map((r) => `- Schule ${r.schule}: angefragt am ${r.angefragt}`),
    ...(() => {
      const odd = rows.filter((r) => r.abweichend > 0);
      return odd.length
        ? [
            '',
            `Zu klären (Meldungen mit anderer Microsoft-Kennung): ${odd.length}`,
            ...odd.map(
              (r) => `- Schule ${r.schule}: ${r.abweichend} abweichend, ${r.meldungen} passend`,
            ),
          ]
        : [];
    })(),
  ];
  return lines.join('\n');
}
