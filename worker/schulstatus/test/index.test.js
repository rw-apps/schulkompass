import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker from '../src/index.js';

// KV im Speicher, zählt Schreibvorgänge.
const kv = () => {
  const m = new Map();
  return {
    puts: 0,
    async get(k) { return m.has(k) ? JSON.parse(m.get(k)) : null; },
    async put(k, v) { this.puts++; m.set(k, v); },
  };
};
const post = (ip) =>
  new Request('https://x.example/meldung', {
    method: 'POST',
    headers: { 'cf-connecting-ip': ip, 'content-type': 'application/json' },
    body: JSON.stringify({ schule: '1001', ergebnis: 'angemeldet' }),
  });

test('/meldung: über der Grenze 429, nichts geschrieben; ohne Bindung frei', async () => {
  const seen = [];
  let left = 1;
  const env = {
    SCHULSTATUS: kv(),
    MELDUNG_LIMIT: { async limit({ key }) { seen.push(key); return { success: left-- > 0 }; } },
  };
  assert.equal((await worker.fetch(post('192.0.2.1'), env)).status, 200);
  assert.equal((await worker.fetch(post('192.0.2.1'), env)).status, 429);
  assert.equal(env.SCHULSTATUS.puts, 1);
  assert.deepEqual(seen, ['192.0.2.1', '192.0.2.1']);
  const free = { SCHULSTATUS: kv() };
  assert.equal((await worker.fetch(post('192.0.2.1'), free)).status, 200);
});
