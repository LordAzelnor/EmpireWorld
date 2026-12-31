import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { fixture } from './helpers/admin.js';
import { LEGAL, providers } from './helpers/pay.js';
import { TERMS_VERSION } from '../src/legal.js';

test('client Godot : achat web et Google Play de bout en bout', async (t) => {
  const pay = await providers(t);
  const f = await fixture(t, 'https://console.test', 3600000, { payments: pay.config });
  const owner = await f.register('patronne'), buyer = await f.register('acheteuse');
  await owner.enroll(await f.provision(owner.id));
  await owner.publish('legal', 'world', LEGAL);
  await owner.publish('sales', 'world', { open: true, countries: ['FR'], testers: [buyer.id] });
  for (const p of [owner, buyer]) await p.game.http('POST', '/v1/account/update', { field: 'terms', value: true, version: TERMS_VERSION });

  const game = spawn(process.env.GODOT_BIN || 'godot', ['--headless', '--path', '.', '--script', 'res://empire/tests/run_euro_remote_tests.gd', '--', '--server', f.svc.base, '--user', 'acheteuse', '--password', 'motdepasse-test'],
    { cwd: fileURLToPath(new URL('../../', import.meta.url)), windowsHide: true });
  let out = '';
  const seen = new Set();
  const read = async (chunk) => {
    out += chunk;
    for (const [line, kind, id] of out.matchAll(/^(PAY|PLAY) ([\w-]{36})\r?$/gm)) {
      if (seen.has(line)) continue;
      seen.add(line);
      if (kind === 'PAY') await pay.post(f.svc, pay.paid(id), f.now);
      else pay.play('jeton-' + id, id, 'jetons_80');
    }
  };
  game.stdout.on('data', read);
  game.stderr.on('data', (d) => { out += d; });
  const code = await new Promise((done) => game.on('close', done));
  assert.equal(code, 0, out.slice(-3000));
  assert.match(out, /DONE euro 0 échec/);
  const rows = await f.sql('SELECT channel,state,consumed_at IS NOT NULL AS consumed FROM purchases ORDER BY created_at');
  assert.deepEqual(rows, [{ channel: 'stripe', state: 'refunded', consumed: false }, { channel: 'google', state: 'credited', consumed: true }]);
});
