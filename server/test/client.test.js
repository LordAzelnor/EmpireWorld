// Scénario « Client » : le VRAI client Godot (RemoteAuthority, deux joueurs) contre la pile complète
// (PostgreSQL réel + serveur Godot headless + service Node). Le script de test côté Godot : empire/tests/run_client_tests.gd.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import { readFileSync } from 'node:fs';
import { freePort, startDb, startGodot, startNode, GODOT_BIN, PROJECT } from './helpers/stack.js';

let db, godot, svc, retained, retired;
before(async () => {
  db = await startDb();
  godot = await startGodot(await freePort());
  svc = await startNode(db.url, godot.port);
  // Monde migré : choisir une autre parcelle libre dans la même région que le site conservé.
  const reserve = JSON.parse(readFileSync(new URL('../../empire/atlas/retrait.json', import.meta.url)));
  const region = Object.values(reserve)[0];
  retained = region.retire_first[0];
  retired = region.retire_first[region.plots.length];
  const plan = svc.world.atlas.retired.map(id => id === retained ? retired : id);
  await svc.pool.query('UPDATE worlds SET retired_parcels=$1 WHERE id=$2', [JSON.stringify(plan), svc.world.worldId]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
});
after(async () => { await svc?.stop(); await godot?.stop(); await db?.stop(); });

test('client Godot : connexion, commandes en attente puis validées, événements WSS, achat entre deux joueurs, rejeu, coupure/reprise', async () => {
  const run = crypto.randomBytes(3).toString('hex');
  const child = spawn(GODOT_BIN, ['--headless', '--path', PROJECT, '--script', 'res://empire/tests/run_client_tests.gd', '--', '--server', svc.base, '--run', run,
    '--retained', String(retained), '--retired', String(retired)], { stdio: ['ignore', 'pipe', 'pipe'] });
  let out = '';
  child.stdout.on('data', (d) => { out += d; });
  child.stderr.on('data', (d) => { out += d; });
  const code = await new Promise((resolve) => {
    const t = setTimeout(() => { child.kill('SIGKILL'); resolve(-1); }, 200000);
    child.on('exit', (c) => { clearTimeout(t); resolve(c); });
  });
  const lines = out.split('\n').filter((l) => l.includes('ÉCHEC') || l.includes('CLIENT_TESTS') || l.includes('SCRIPT ERROR') || l.includes('Parse Error'));
  console.log(lines.join('\n'));
  assert.equal(code, 0, `le client de test s'est terminé avec le code ${code}\n${out.split('\n').slice(-40).join('\n')}`);
  assert.match(out, /CLIENT_TESTS OK/);
});
