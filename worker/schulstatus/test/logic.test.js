import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  adminPage,
  applyReport,
  applySetting,
  isAdmin,
  parseSetting,
  sameSecret,
  consentLink,
  CONSUMER_TENANT,
  digest,
  isSchool,
  overview,
  recentAuto,
  sinceOf,
  stateOf,
} from '../src/logic.js';

const T = '11111111-2222-3333-4444-555555555555';
const d = (s) => new Date(`${s}T10:00:00Z`);

test('Meldungen: Freigabe nur nach Anmeldung, Rücksetzen, Hand vor', () => {
  let r = applyReport(undefined, { ergebnis: 'freigabe-fehlt', tenant: T }, d('2026-12-01'));
  assert.equal(stateOf(r), 'pending');
  assert.equal(r.tenant, T);
  assert.equal(r.meldungen, 1);
  r = applyReport(r, { ergebnis: 'angemeldet' }, d('2026-12-05'));
  assert.equal(stateOf(r), 'released');
  assert.equal(r.freigegeben, '2026-12-05');
  assert.equal(r.erste, '2026-12-01');
  r = applyReport(r, { ergebnis: 'freigabe-fehlt', tenant: T }, d('2026-12-06'));
  assert.equal(stateOf(r), 'pending');
  assert.equal(r.freigegeben, undefined);
  r = { ...r, hand: 'none' };
  r = applyReport(r, { ergebnis: 'angemeldet' }, d('2026-12-07'));
  assert.equal(stateOf(r), 'none');
  assert.equal(r.meldungen, 4);
});

test('andere Kennung ändert nichts, Änderungszeit nur bei Wechsel', () => {
  let r = applyReport(undefined, { ergebnis: 'freigabe-fehlt', tenant: T }, d('2026-12-01'));
  assert.equal(r.geaendert, '2026-12-01T10:00:00.000Z');
  const other = '99999999-2222-3333-4444-555555555555';
  r = applyReport(r, { ergebnis: 'angemeldet', tenant: other }, d('2026-12-02'));
  assert.equal(stateOf(r), 'pending');
  assert.equal(r.abweichend, 1);
  assert.equal(r.meldungen, 1);
  r = applyReport(r, { ergebnis: 'freigabe-fehlt', tenant: T }, d('2026-12-03'));
  assert.equal(r.geaendert, '2026-12-01T10:00:00.000Z');
  r = applyReport(r, { ergebnis: 'angemeldet', tenant: T }, d('2026-12-04'));
  assert.equal(sinceOf(r), '2026-12-04T10:00:00.000Z');
  assert.equal(sinceOf({ ...r, hand: 'none', handSeit: 'h' }), 'h');
});

test('Freigabe kippt ohne Kennung erst bei der zweiten Meldung', () => {
  let r = applyReport(undefined, { ergebnis: 'angemeldet', tenant: T }, d('2026-12-01'));
  r = applyReport(r, { ergebnis: 'freigabe-fehlt' }, d('2026-12-02'));
  assert.equal(stateOf(r), 'released');
  r = applyReport(r, { ergebnis: 'freigabe-fehlt' }, d('2026-12-03'));
  assert.equal(stateOf(r), 'pending');
  const odd = overview([['1009', { zustand: 'pending', meldungen: 1, abweichend: 3 }]], 'app');
  assert.match(digest(odd), /Zu klären.*: 1\n- Schule 1009: 3 abweichend, 1 passend/);
});

test('Privat-Verzeichnis und Unsinn werden nicht als Kennung übernommen', () => {
  const r = applyReport(undefined, { ergebnis: 'freigabe-fehlt', tenant: CONSUMER_TENANT }, d('2026-12-01'));
  assert.equal(r.tenant, undefined);
  const q = applyReport(undefined, { ergebnis: 'freigabe-fehlt', tenant: 'x' }, d('2026-12-01'));
  assert.equal(q.tenant, undefined);
});

test('Schulnummer und Übersicht', () => {
  assert.ok(isSchool('1001'));
  assert.ok(!isSchool('10a1'));
  assert.ok(!isSchool('1234567'));
  assert.ok(!isSchool(1001));
  const rows = overview(
    [
      ['1001', { zustand: 'released', meldungen: 9 }],
      ['1002', { zustand: 'pending', meldungen: 2, tenant: T, erste: '2026-12-01' }],
      ['1003', { zustand: 'pending', meldungen: 5, tenant: T, erste: '2026-11-20', angefragt: '2026-12-02' }],
    ],
    'app',
  );
  assert.deepEqual(rows.map((r) => r.schule), ['1003', '1002', '1001']);
  assert.equal(rows[1].freigabeLink, consentLink(T, 'app'));
  assert.equal(rows[2].freigabeLink, null);
  const text = digest(rows);
  assert.match(text, /noch nicht angefragt: 1/);
  assert.match(text, /Schule 1002: 2 Meldungen seit 2026-12-01/);
  assert.match(text, /Schule 1003: angefragt am 2026-12-02/);
});

test('Zugang: Bearer und Basic mit Schlüssel, sonst nicht', () => {
  const k = 'geheim-0123456789';
  assert.ok(isAdmin(`Bearer ${k}`, k));
  assert.ok(isAdmin(`Basic ${btoa(`egal:${k}`)}`, k));
  assert.ok(!isAdmin(`Basic ${btoa(`${k}:falsch`)}`, k));
  assert.ok(!isAdmin('Bearer geheim', k));
  assert.ok(!isAdmin('Basic %%%', k));
  assert.ok(!isAdmin(`Bearer ${k}`, undefined));
  assert.ok(!isAdmin(null, k));
  assert.ok(!sameSecret('', ''));
  assert.ok(sameSecret('abc', 'abc'));
  assert.ok(!sameSecret('abcd', 'abc'));
});

test('Handfestlegung: prüfen und übernehmen', () => {
  assert.equal(parseSetting({ schule: 'x', zustand: 'released' }), null);
  assert.equal(parseSetting({ schule: '1', zustand: 'offen' }), null);
  assert.equal(parseSetting({ schule: '1', angefragt: '8.12.' }), null);
  const s = parseSetting({ schule: '1', zustand: 'aufheben', angefragt: '2026-12-08' });
  assert.deepEqual(s, { schule: '1', zustand: null, angefragt: '2026-12-08' });
  let r = applySetting({ zustand: 'pending' }, { zustand: 'released' }, d('2026-12-08'));
  assert.equal(stateOf(r), 'released');
  r = applySetting(r, s, d('2026-12-09'));
  assert.equal(stateOf(r), 'pending');
  assert.equal(r.angefragt, '2026-12-08');
  r = applySetting(r, parseSetting({ schule: '1', zustand: '', angefragt: '' }), d('2026-12-10'));
  assert.equal(r.angefragt, '2026-12-08');
  assert.equal(r.hand, undefined);
  // Datum löschen, unmögliche Daten ab
  r = applySetting(r, parseSetting({ schule: '1', angefragt: null }), d('2026-12-10'));
  assert.equal(r.angefragt, undefined);
  assert.equal(parseSetting({ schule: '1', angefragt: '2026-13-45' }), null);
  // Gleiche Festlegung noch einmal: Zeit bleibt
  r = applySetting(r, { zustand: 'none' }, d('2026-12-11'));
  const seit = r.handSeit;
  r = applySetting(r, { zustand: 'none' }, d('2026-12-12'));
  assert.equal(r.handSeit, seit);
});

test('Verwaltungsseite maskiert Werte', () => {
  const html = adminPage([
    { schule: '1<x>', zustand: 'pending', hand: null, meldungen: 2, erste: '2026-12-01',
      letzte: '2026-12-02', angefragt: '"a"', abweichend: 1,
      freigabeLink: consentLink(T, 'c') },
  ]);
  assert.ok(!html.includes('1<x>'));
  assert.ok(html.includes('1&lt;x&gt;'));
  assert.ok(html.includes('&quot;a&quot;'));
  assert.ok(html.includes('1 abweichend'));
  assert.ok(adminPage([]).includes('Noch keine Meldungen'));
  // Ohne Hand ist „unverändert“ vorgewählt
  assert.match(html, /<option value="" selected>Zustand unverändert/);
});

test('Verwaltungsseite: Umstellungen durch die Apps oben, Hand nicht', () => {
  const now = new Date('2026-12-20T12:00:00Z');
  const rows = overview(
    [
      ['1001', { zustand: 'released', geaendert: '2026-12-19T08:00:00Z', meldungen: 1 }],
      ['1002', { zustand: 'pending', geaendert: '2026-12-10T08:00:00Z', meldungen: 2 }],
      ['1003', { zustand: 'pending', geaendert: '2026-11-01T08:00:00Z', meldungen: 1 }],
      ['1004', { zustand: 'pending', hand: 'released', handSeit: '2026-12-19T09:00:00Z',
        geaendert: '2026-12-19T10:00:00Z', meldungen: 1 }],
    ],
    'app',
  );
  assert.deepEqual(recentAuto(rows, now).map((r) => r.schule), ['1001', '1002']);
  const html = adminPage(rows, now);
  assert.match(html, /Von den Apps umgestellt[^]*Schule 1001: freigegeben seit 2026-12-19/);
  assert.ok(!/umgestellt[^]*Schule 1004:/.test(html.split('</section>')[0]));
  // Keine Umstellung: kein Abschnitt
  assert.ok(!adminPage([], now).includes('umgestellt'));
});
