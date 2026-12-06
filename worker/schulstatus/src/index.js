// Cloudflare-Worker des Statusdienstes. Bindungen (wrangler.toml):
// - KV-Namensraum SCHULSTATUS (Schlüssel „s:<Schulnummer>“)
// - Geheimnis ADMIN_KEY (für Übersicht und Handfestlegung)
// - Variable CLIENT_ID (App-Kennung bei Microsoft, für den Freigabe-Link)
// - optional EMAIL (send_email) und DIGEST_TO für die Wochenübersicht
import {
  STATES,
  RESULTS,
  applyReport,
  digest,
  isSchool,
  overview,
  sinceOf,
  stateOf,
} from './logic.js';

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

const admin = (req, env) =>
  !!env.ADMIN_KEY &&
  req.headers.get('authorization') === `Bearer ${env.ADMIN_KEY}`;

async function all(env) {
  const out = [];
  let cursor;
  do {
    const page = await env.SCHULSTATUS.list({ prefix: 's:', cursor });
    for (const k of page.keys) {
      const rec = await env.SCHULSTATUS.get(k.name, 'json');
      if (rec) out.push([k.name.slice(2), rec]);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return out;
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    const path = url.pathname;

    if (req.method === 'GET' && path === '/status') {
      const schule = url.searchParams.get('schule');
      if (!isSchool(schule)) return json({ fehler: 'schule' }, 400);
      const rec = await env.SCHULSTATUS.get(`s:${schule}`, 'json');
      return json({ zustand: stateOf(rec), seit: sinceOf(rec) });
    }

    if (req.method === 'POST' && path === '/meldung') {
      let body;
      try {
        body = await req.json();
      } catch {
        return json({ fehler: 'json' }, 400);
      }
      const { schule, ergebnis, tenant } = body ?? {};
      if (!isSchool(schule) || !RESULTS.includes(ergebnis)) {
        return json({ fehler: 'meldung' }, 400);
      }
      const key = `s:${schule}`;
      const rec = await env.SCHULSTATUS.get(key, 'json');
      const next = applyReport(rec, { ergebnis, tenant }, new Date());
      await env.SCHULSTATUS.put(key, JSON.stringify(next));
      return json({ ok: true });
    }

    if (req.method === 'GET' && path === '/uebersicht') {
      if (!admin(req, env)) return json({ fehler: 'zugriff' }, 401);
      return json(overview(await all(env), env.CLIENT_ID));
    }

    if (req.method === 'PUT' && path === '/status') {
      if (!admin(req, env)) return json({ fehler: 'zugriff' }, 401);
      const { schule, zustand, angefragt } = (await req.json()) ?? {};
      if (!isSchool(schule)) return json({ fehler: 'schule' }, 400);
      const key = `s:${schule}`;
      const rec = (await env.SCHULSTATUS.get(key, 'json')) ?? {};
      if (zustand === null) {
        delete rec.hand;
        delete rec.handSeit;
      } else if (STATES.includes(zustand)) {
        rec.hand = zustand;
        rec.handSeit = new Date().toISOString();
      }
      if (typeof angefragt === 'string') rec.angefragt = angefragt;
      await env.SCHULSTATUS.put(key, JSON.stringify(rec));
      return json({ ok: true, zustand: stateOf(rec) });
    }

    return json({ fehler: 'unbekannt' }, 404);
  },

  // Wochenübersicht (cron in wrangler.toml), nur mit E-Mail-Bindung.
  async scheduled(_event, env) {
    if (!env.EMAIL || !env.DIGEST_TO) return;
    const text = digest(overview(await all(env), env.CLIENT_ID));
    const { EmailMessage } = await import('cloudflare:email');
    const raw = [
      `From: ${env.DIGEST_FROM}`,
      `To: ${env.DIGEST_TO}`,
      'Subject: Schulkompass: Wochenuebersicht Schulstatus',
      'Content-Type: text/plain; charset=utf-8',
      '',
      text,
    ].join('\r\n');
    await env.EMAIL.send(new EmailMessage(env.DIGEST_FROM, env.DIGEST_TO, raw));
  },
};
