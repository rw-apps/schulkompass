// Cloudflare-Worker des Statusdienstes. Bindungen (wrangler.toml):
// - KV-Namensraum SCHULSTATUS (Schlüssel „s:<Schulnummer>“)
// - Geheimnis ADMIN_KEY (für Übersicht und Handfestlegung)
// - Variable CLIENT_ID (App-Kennung bei Microsoft, für den Freigabe-Link)
// - optional EMAIL (send_email) und DIGEST_TO für die Wochenübersicht
// - optional MELDUNG_LIMIT (ratelimits) gegen Fluten an /meldung
import {
  RESULTS,
  adminPage,
  applyReport,
  applySetting,
  digest,
  isAdmin,
  isSchool,
  overview,
  parseSetting,
  sinceOf,
  stateOf,
} from './logic.js';

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

const admin = (req, env) =>
  isAdmin(req.headers.get('authorization'), env.ADMIN_KEY);

// Seite nie zwischenspeichern, nie einbetten, keine Skripte.
const PAGE_HEADERS = {
  'content-type': 'text/html; charset=utf-8',
  'cache-control': 'no-store',
  'x-robots-tag': 'noindex',
  'x-frame-options': 'DENY',
  // same-origin, nicht no-referrer: Bei no-referrer schicken Browser beim
  // Absenden des Formulars „Origin: null“, und die Herkunftsprüfung unten
  // wiese jede Festlegung ab (Prüfbefund 06.12.26).
  'referrer-policy': 'same-origin',
  'content-security-policy':
    "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
};

const askLogin = () =>
  new Response('Anmeldung nötig', {
    status: 401,
    headers: {
      'www-authenticate': 'Basic realm="Schulstatus", charset="UTF-8"',
      'cache-control': 'no-store',
    },
  });

async function saveSetting(env, setting) {
  const key = `s:${setting.schule}`;
  const rec = applySetting(
    await env.SCHULSTATUS.get(key, 'json'),
    setting,
    new Date(),
  );
  await env.SCHULSTATUS.put(key, JSON.stringify(rec));
  return rec;
}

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
      // Mengenbegrenzung je Absender (Prüfbefund 08.12.26): /meldung ist
      // nicht angemeldet; die Begrenzung bremst eine einfache Schleife
      // eines einzelnen Absenders. Schlüssel ist die IP-Adresse; sie geht
      // nur an den Zähler von Cloudflare (je Minute, je Standort), dieser
      // Dienst speichert sie nicht. Die App wiederholt eine abgewiesene
      // Meldung nicht (school_status.dart report); die eigene Beobachtung
      // auf dem Gerät bleibt.
      // Grenzen: Die KV-Schreibgrenze des kostenlosen Tarifs (1000 am Tag)
      // schützt sie NICHT – 10 je Minute sind bis zu 14 400 am Tag, und
      // periods gibt es nur zu 10 oder 60 s; dafür bräuchte es einen
      // Durable Object oder den bezahlten Tarif. Viele Absender kommen
      // ohnehin durch. Teilen sich viele Geräte eine IP (Mobilfunk, Schul-
      // WLAN), kann eine echte Meldung abgewiesen werden. Ohne Header
      // cf-connecting-ip (nur außerhalb von Cloudflare) teilen sich alle
      // einen Zähler. Ohne Bindung keine Begrenzung.
      if (env.MELDUNG_LIMIT) {
        const key = req.headers.get('cf-connecting-ip') ?? '';
        const { success } = await env.MELDUNG_LIMIT.limit({ key });
        if (!success) return json({ fehler: 'zu-viele' }, 429);
      }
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
      let body;
      try {
        body = await req.json();
      } catch {
        return json({ fehler: 'json' }, 400);
      }
      const setting = parseSetting(body ?? {});
      if (!setting) return json({ fehler: 'eingabe' }, 400);
      const rec = await saveSetting(env, setting);
      return json({ ok: true, zustand: stateOf(rec) });
    }

    if (path === '/admin' && (req.method === 'GET' || req.method === 'POST')) {
      if (!admin(req, env)) return askLogin();
      if (req.method === 'POST') {
        // Schutz gegen fremde Seiten, die ein Formular hierher schicken: Der
        // Browser hängt die gespeicherte Anmeldung sonst mit an.
        if (req.headers.get('origin') !== url.origin) {
          return new Response('Herkunft', { status: 403 });
        }
        let form;
        try {
          form = await req.formData();
        } catch {
          return new Response('Formular', { status: 400 });
        }
        const setting = parseSetting({
          schule: form.get('schule') ?? undefined,
          zustand: form.get('zustand') ?? undefined,
          angefragt:
            form.get('ohneAnfrage') === '1'
              ? null
              : (form.get('angefragt') ?? undefined),
        });
        // Nichts gewählt: keinen leeren Eintrag anlegen (Nachprüfung 06.12.26).
        if (
          !setting ||
          (setting.zustand === undefined && setting.angefragt === undefined)
        ) {
          return new Response('Eingabe ungültig', { status: 400 });
        }
        await saveSetting(env, setting);
        return new Response(null, {
          status: 303,
          headers: { location: '/admin', 'cache-control': 'no-store' },
        });
      }
      return new Response(adminPage(overview(await all(env), env.CLIENT_ID)), {
        headers: PAGE_HEADERS,
      });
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
