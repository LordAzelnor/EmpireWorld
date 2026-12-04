import { test } from 'node:test';
import assert from 'node:assert/strict';
import { freePort, startDb, startGodot, startNode, Player, assertOk, waitFor, rawQuery } from './helpers/stack.js';
import { migrate } from '../src/migrate.js';

const juniors = player => player.state.listings.filter(offer => offer.id <= -2 && offer.kind === 'employee');

test('Bureau de recrutement : 50 offres partagées, achat unique et reprise après redémarrage', async t => {
  const db = await startDb();
  let engine, svc;
  const players = [];
  t.after(async () => { players.forEach(p => p.closeWs()); await svc?.stop(); await engine?.stop(); await db.stop(); });
  assert.ok((await migrate(db.url)).includes('0015_recrues_du_marche'));
  engine = await startGodot(await freePort());
  svc = await startNode(db.url, engine.port, { tickMs: 120000 });
  players.push(new Player(svc.base, 'recruteur-a'), new Player(svc.base, 'recruteur-b'));
  for (const p of players) {
    await p.register();
    assertOk(await p.cmd('FoundSociety', { name: p.name, family: 'agriculture' }), 'fondation');
    await p.sync();
    await p.connectWs();
  }
  const [a, b] = players;
  const offers = juniors(a);
  assert.equal(offers.length, 50);
  assert.deepEqual(offers, juniors(b));
  assert.equal(new Set(offers.map(o => o.employee.name)).size, 50);
  const counts = new Map();
  const managers = [];
  for (const o of offers) {
    const e = o.employee;
    assert.equal(e.train_level, 1);
    assert.equal(o.qty, 1);
    assert.ok(o.unit_cents > 0 && ['H', 'G', 'F'].includes(e.rarity));
    if (e.role === 'manager') managers.push(o);
    else counts.set(e.spec, 1 + (counts.get(e.spec) || 0));
  }
  assert.deepEqual([...counts.keys()].sort(), ['agriculture','commerce','extraction','manufacturing','services_tech','transformation']);
  assert.ok([...counts.values()].every(n => n === 8));
  assert.equal(managers.length, 2);
  assert.ok(managers.every(o => ['H','G'].includes(o.employee.rarity)));
  assert.equal((await a.cmd('BuyListing', { listing_id: managers[0].id })).reason, 'manager_locked');
  const offer = offers.find(o => o.employee.role === 'worker');
  const cash = players.map(p => p.cash);
  svc.world.hooks = { beforeCommit: () => { throw new Error('interruption de test avant COMMIT'); } };
  try {
    assert.equal((await a.cmd('BuyListing', { listing_id: offer.id })).status, 503);
  } finally { svc.world.hooks = null; }
  await a.sync();
  assert.equal(a.cash, cash[0]);
  assert.equal(a.state.employees.length, 1);
  assert.equal(juniors(a).length, 50);
  const results = await Promise.all(players.map(p => p.cmd('BuyListing', { listing_id: offer.id, qty: 1 })));
  const win = results.findIndex(r => r.accepted);
  assert.ok(win >= 0);
  assert.equal(results[1-win].reason, 'listing_gone');
  await waitFor(() => players.every(p => juniors(p).length === 49), { what: 'retrait dans les deux marchés' });
  assert.equal(players[win].cash, cash[win] - offer.unit_cents);
  assert.equal(players[1-win].cash, cash[1-win]);
  assert.equal(players[win].state.employees.filter(e => e.id >= 2000000 && e.name === offer.employee.name).length, 1);
  assert.equal(players[1-win].state.employees.length, 1);
  const winner = players[win], other = players[1-win];
  const recruit = winner.state.employees.find(e => e.id >= 2000000);
  const replay = await players[win].cmd('BuyListing', { listing_id: offer.id, qty: 1 }, results[win].sentId);
  assert.ok(replay.replayed);
  const starter = winner.state.employees.find(e => e.id === 1000000);
  assertOk(await winner.cmd('ListEmployee', { employee_id: starter.id, price_cents: 100 }), 'annonce du joueur');
  await other.sync();
  const listing = other.state.foreign_listings.find(l => l.kind === 'employee');
  assert.equal(listing.employee.name, starter.name);
  for (const p of players) p.closeWs();
  await svc.stop();
  svc = null;
  await engine.stop();
  engine = await startGodot(await freePort());
  await rawQuery(db.url, 'UPDATE worlds SET epoch_ms=$1-23*tick_ms::bigint WHERE id=1', [Date.now()]);
  svc = await startNode(db.url, engine.port, { tickMs: 120000 });
  for (const p of players) {
    p.base = svc.base;
    await p.connectWs();
    assert.equal(p.state.tick, 23);
    assert.equal(juniors(p).length, 49);
  }
  assert.deepEqual(winner.state.employees.find(e => e.id === recruit.id), recruit);
  assert.equal((await a.cmd('BuyListing', { listing_id: offer.id })).reason, 'listing_gone');
  const midnightEpoch = Date.now() - 24 * svc.world.tickMs;
  await rawQuery(db.url, 'UPDATE worlds SET epoch_ms=$1 WHERE id=1', [midnightEpoch]);
  svc.world.epochMs = midnightEpoch;
  await svc.world.catchUp();
  await waitFor(() => players.every(p => p.state.tick === 24 && p.events.some(e => e.type === 'RecruitmentRenewed')), { what: 'minuit diffusé aux deux comptes' });
  assert.equal(juniors(a).length, 50);
  assert.deepEqual(juniors(a), juniors(b));
  assert.ok(juniors(a).every(o => !offers.some(old => old.id === o.id)));
  assert.deepEqual((await rawQuery(db.url, 'SELECT cardinality(junior_hires) AS n FROM worlds WHERE id=1'))[0], { n: 0 });
  assert.equal((await a.cmd('BuyListing', { listing_id: offers[1].id })).reason, 'listing_gone');
  assert.equal(winner.state.employees.find(e => e.id === recruit.id).name, recruit.name);
  assert.equal(other.state.foreign_listings.find(l => l.id === listing.id).employee.name, starter.name);
  const cashBefore = other.cash;
  assertOk(await other.cmd('BuyListing', { listing_id: listing.id, qty: 1 }), 'embauche auprès du joueur');
  await other.sync();
  assert.equal(other.cash, cashBefore - 100);
  assert.equal(other.state.employees.find(e => e.id >= 2000000).name, starter.name);
  assert.equal(juniors(other).length, 50);
});
