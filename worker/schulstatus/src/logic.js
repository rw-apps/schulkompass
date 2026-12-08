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
      // Seit wann die Apps den Zustand so führen – nur ohne Hand (die Hand
      // geht vor, eine Umstellung durch Meldungen wirkt dann nicht).
      autoSeit: rec.hand ? null : (rec.geaendert ?? null),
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

// ---------------------------------------------------------------------------
// Verwaltungsseite /admin (Prüfbefund 06.12.26): Übersicht und Handfestlegung
// im Browser statt im GitHub-Workflow. Ursache: Das Repo ist öffentlich, und
// Actions-Protokolle öffentlicher Repos kann jeder lesen – „uebersicht“ hätte
// Schulnummern und Microsoft-Kennungen dort abgelegt, „setzen“ die
// Schulnummer im Kopf des Schritts.

/** Gleichlange Zeichenketten zeitkonstant vergleichen. */
export function sameSecret(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || !b) return false;
  let diff = a.length ^ b.length;
  for (let i = 0; i < b.length; i++) {
    diff |= (a.charCodeAt(i) || 0) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/**
 * Zugang: „Bearer <Schlüssel>“ (Skripte) oder Basic mit dem Schlüssel als
 * Passwort (Browser fragt, Benutzername egal).
 */
export function isAdmin(authorization, key) {
  if (!key || typeof authorization !== 'string') return false;
  if (authorization.startsWith('Bearer ')) {
    return sameSecret(authorization.slice(7), key);
  }
  if (authorization.startsWith('Basic ')) {
    let plain;
    try {
      plain = new TextDecoder().decode(
        Uint8Array.from(atob(authorization.slice(6).trim()), (c) =>
          c.charCodeAt(0),
        ),
      );
    } catch {
      return false;
    }
    const colon = plain.indexOf(':');
    return colon >= 0 && sameSecret(plain.slice(colon + 1), key);
  }
  return false;
}

/**
 * Handfestlegung aus Formular oder JSON prüfen. zustand null/„aufheben“ =
 * Hand aufheben, ''/undefined = unverändert; angefragt null = Datum
 * löschen, ''/undefined = unverändert. Liefert null bei ungültiger Eingabe.
 */
export function parseSetting({ schule, zustand, angefragt }) {
  if (!isSchool(schule)) return null;
  let z;
  if (zustand === null || zustand === 'aufheben') z = null;
  else if (STATES.includes(zustand)) z = zustand;
  else if (zustand === undefined || zustand === '') z = undefined;
  else return null;
  let a;
  if (angefragt === null) a = null;
  else if (angefragt === undefined || angefragt === '') a = undefined;
  else if (isDay(angefragt)) a = angefragt;
  else return null;
  return { schule, zustand: z, angefragt: a };
}

function isDay(s) {
  if (typeof s !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const t = Date.parse(`${s}T00:00:00Z`);
  return !Number.isNaN(t) && new Date(t).toISOString().slice(0, 10) === s;
}

/**
 * Handfestlegung in den Eintrag übernehmen; liefert den neuen Eintrag.
 * Dieselbe Festlegung noch einmal ändert „handSeit“ nicht – die Zeit
 * entscheidet in der App über den Vorrang (Prüfbefund 06.12.26).
 */
export function applySetting(rec, { zustand, angefragt }, now) {
  const r = { ...(rec ?? {}) };
  if (zustand === null) {
    delete r.hand;
    delete r.handSeit;
  } else if (zustand !== undefined && zustand !== r.hand) {
    r.hand = zustand;
    r.handSeit = now.toISOString();
  }
  if (angefragt === null) delete r.angefragt;
  else if (angefragt !== undefined) r.angefragt = angefragt;
  return r;
}

const esc = (v) =>
  String(v ?? '').replace(
    /[&<>"']/g,
    (c) =>
      ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[
        c
      ],
  );

const LABEL = {
  pending: 'in Vorbereitung',
  unknown: 'unbekannt',
  released: 'freigegeben',
  none: 'kein Microsoft',
};

/** Tage, in denen die Verwaltungsseite Umstellungen durch die Apps oben zeigt. */
export const RECENT_DAYS = 14;

/**
 * Von den Apps (nicht von Hand) in den letzten [RECENT_DAYS] Tagen
 * umgestellte Schulen, neueste zuerst. Ursache (Prüfbefund 08.12.26):
 * Meldungen an /meldung sind nicht angemeldet – eine gefälschte Meldung
 * könnte eine Schule ohne Handfestlegung umstellen; die Wochenübersicht
 * ist ohne Mail-Einrichtung aus. So sieht Reinhard beim Öffnen der Seite die
 * letzte Umstellung je Schule (geaendert wird überschrieben).
 * Grenze: Ältere Umstellungen stehen nur noch in der
 * Liste darunter.
 */
export function recentAuto(rows, now) {
  const from = now.getTime() - RECENT_DAYS * 86400000;
  return rows
    .filter((r) => r.autoSeit && Date.parse(r.autoSeit) >= from)
    .sort((a, b) => Date.parse(b.autoSeit) - Date.parse(a.autoSeit));
}

/** HTML der Verwaltungsseite aus [overview]-Zeilen. */
export function adminPage(rows, now = new Date()) {
  // Erste Wahl „unverändert“: Wer nur das Anfragedatum einträgt, soll die
  // Schule nicht nebenbei von Hand festlegen – sonst hielte die Hand sie
  // auch nach der Freigabe auf „in Vorbereitung“ (Prüfbefund 06.12.26).
  const options = (sel) =>
    ['', ...STATES, 'aufheben']
      .map(
        (s) =>
          `<option value="${s}"${s === sel ? ' selected' : ''}>${
            s === '' ? 'Zustand unverändert' : (LABEL[s] ?? 'Hand aufheben')
          }</option>`,
      )
      .join('');
  const form = (schule, sel, asked) =>
    `<form method="post" action="/admin">` +
    (schule
      ? `<input type="hidden" name="schule" value="${esc(schule)}">`
      : `<input name="schule" inputmode="numeric" pattern="\\d{1,6}" required placeholder="Schulnummer">`) +
    `<select name="zustand">${options(sel)}</select>` +
    `<input name="angefragt" type="date" title="angefragt am">` +
    (asked
      ? `<label><input type="checkbox" name="ohneAnfrage" value="1"> Datum löschen</label>`
      : '') +
    `<button>Setzen</button></form>`;
  const card = (r) =>
    `<section><h2>Schule ${esc(r.schule)} · ${esc(LABEL[r.zustand])}${
      r.hand ? ' (Hand)' : ''
    }</h2><p>${esc(r.meldungen)} Meldungen${
      r.erste ? `, ${esc(r.erste)} bis ${esc(r.letzte)}` : ''
    }${r.abweichend ? ` · <b>${esc(r.abweichend)} abweichend</b>` : ''}${
      r.angefragt ? ` · angefragt am ${esc(r.angefragt)}` : ''
    }</p>${
      r.freigabeLink
        ? `<p><a href="${esc(r.freigabeLink)}" rel="noreferrer">Freigabe-Link</a></p>`
        : ''
    }${form(r.schule, r.hand ?? '', !!r.angefragt)}</section>`;
  const body = rows.length
    ? rows.map(card).join('')
    : '<p>Noch keine Meldungen.</p>';
  const recent = recentAuto(rows, now);
  const notice = recent.length
    ? `<section><h2>Von den Apps umgestellt (letzte ${RECENT_DAYS} Tage)</h2>${recent
        .map(
          (r) =>
            `<p>Schule ${esc(r.schule)}: ${esc(LABEL[r.zustand])} seit ${esc(
              r.autoSeit.slice(0, 10),
            )}</p>`,
        )
        .join('')}</section>`
    : '';
  return `<!doctype html><html lang="de"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Schulstatus</title>
<style>
body{font:15px/1.4 system-ui,sans-serif;margin:16px;color:#1d1b16;background:#faf8f4}
section{padding:12px 0;border-bottom:1px solid #ddd6ca}h1{font-size:20px}h2{font-size:16px;margin:0 0 4px}
p{margin:0 0 8px}form{display:flex;flex-wrap:wrap;gap:6px}input,select,button{font:inherit;padding:4px 6px}
@media (prefers-color-scheme:dark){body{color:#ece6da;background:#1b1a17}section{border-color:#3a3730}a{color:#9cc3ff}}
</style></head><body>
<h1>Schulstatus</h1>
${notice}${body}
<section><h2>Andere Schule festlegen</h2>${form(null, 'released', false)}</section>
</body></html>`;
}
