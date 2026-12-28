// Choix du serveur : chiffres réels, progression privée, entrée d'un compte existant dans un second monde de la même base.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { freePort, startDb, startGodot, startNode, pickParcels, Player, rawQuery, setupProducer, assertOk } from './helpers/stack.js';
import { parseWorlds } from '../src/config.js';

let db, godots, one, two, parcels;
const worlds = [{ id: 1, name: 'Serveur 1', url: 'https://un.example.test' }, { id: 2, name: 'Serveur 2', url: 'https://deux.example.test' }];
before(async () => {
  db = await startDb();
  godots = await Promise.all([freePort(), freePort()].map(async (p) => startGodot(await p)));
  parcels = await pickParcels(godots[0].port, 'agriculture', 1);
  one = await startNode(db.url, godots[0].port, { tickMs: 1800000, worlds });
  two = await startNode(db.url, godots[1].port, { worldId: 2, worldCode: 'deux', worlds });
});
after(async () => { await two?.stop(); await one?.stop(); await Promise.all((godots ?? []).map((g) => g.stop())); await db?.stop(); });

test('la liste publique donne les chiffres réels, la progression reste privée', async () => {
  const A = new Player(one.base, 'alix'); await A.register();
  await setupProducer(A, 'Alix SA', parcels[0]);
  const anon = await new Player(one.base, 'anon').http('GET', '/v1/worlds');
  assert.equal(anon.status, 200);
  assert.deepEqual(anon.worlds.map((w) => [w.id, w.name, w.url, w.here, w.players, w.plots - w.free, w.me]),
    [[1, 'Serveur 1', 'https://un.example.test', true, 1, 1, null], [2, 'Serveur 2', 'https://deux.example.test', false, 0, 0, null]]);
  assert.equal(anon.worlds[0].speed, 2, 'vitesse calculée sur la cadence réelle');
  assert.match(anon.worlds[0].opened, /^\d{4}-\d{2}-\d{2}$/);
  assert.equal(anon.worlds[0].plots, 4200);
  const mine = await A.http('GET', '/v1/worlds');
  const [h] = await rawQuery(db.url, 'SELECT level, cash_cents::int FROM holdings WHERE world_id=1');
  assert.deepEqual(mine.worlds[0].me, { level: h.level, parcels: 1, cash_cents: h.cash_cents });
  assert.equal(mine.worlds[1].me, null);
  A.token = 'x'.repeat(43);
  assert.equal((await A.http('GET', '/v1/worlds')).status, 401, 'session inconnue refusée');
});

test('un compte rejoint le second monde sans toucher au premier', async () => {
  const B = new Player(one.base, 'bao'); await B.register();
  assertOk(await B.cmd('FoundSociety', { name: 'Bao SA', family: 'agriculture' }), 'fondation');
  const there = new Player(two.base, 'bao'); there.token = B.token;
  assert.equal((await there.http('GET', '/v1/sync')).status, 401, 'aucune société ici avant de rejoindre');
  const joined = await there.http('POST', '/v1/worlds/join', {});
  assert.equal(joined.status, 200);
  assert.equal((await there.http('POST', '/v1/worlds/join', {})).holding_id, joined.holding_id, 'rejoindre deux fois ne crée rien');
  const s = await there.sync(0);
  assert.equal(s.status, 200); assert.equal(s.state.society.name ?? '', '');
  assert.equal((await B.sync(0)).state.society.name, 'Bao SA', 'premier monde inchangé');
  const rows = await rawQuery(db.url, 'SELECT world_id FROM holdings h JOIN accounts a ON a.id=h.account_id WHERE a.username=$1 ORDER BY 1', ['bao']);
  assert.deepEqual(rows.map((r) => r.world_id), [1, 2]);
  assert.equal((await new Player(two.base, 'nul').http('POST', '/v1/worlds/join', {})).status, 401);
});

test('la configuration refuse une liste douteuse', () => {
  assert.deepEqual(parseWorlds(undefined), []);
  assert.deepEqual(parseWorlds('[{"id":1,"name":" Serveur 1 ","url":"https://un.example.test/x"}]'), [{ id: 1, name: 'Serveur 1', url: 'https://un.example.test' }]);
  for (const bad of ['{}', '[{"id":1,"name":"A","url":"http://exemple.fr"}]', '[{"id":0,"name":"A","url":"https://a.fr"}]', '[{"id":1,"name":"","url":"https://a.fr"}]',
    '[{"id":1,"name":"A","url":"https://a.fr"},{"id":1,"name":"B","url":"https://b.fr"}]'])
    assert.throws(() => parseWorlds(bad));
});
