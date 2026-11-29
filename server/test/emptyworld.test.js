// Scénario « Monde vide » : plus aucun joueur connecté pendant une production ; puis arrêt complet du serveur au-delà de l'échéance.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, pickParcels, Player, waitFor, rawQuery, setupProducer, sleep } from './helpers/stack.js';

let db, godot, parcels, gport;
before(async () => {
  db = await startDb();
  gport = 48100 + Math.floor(Math.random() * 100);
  godot = await startGodot(gport);
  parcels = await pickParcels(godot.port, 'agriculture', 2);
});
after(async () => { await godot?.stop(); await db?.stop(); });

const wheatOf = async (name) => Number((await rawQuery(db.url, "SELECT COALESCE(sum(s.qty),0)::int AS n FROM stocks s JOIN holdings h ON h.id = s.holding_id WHERE h.name = $1 AND s.product='wheat'", [name]))[0].n);
const producedBetween = async (name, from, to) => {
  const rows = await rawQuery(db.url, "SELECT tick, payload FROM events WHERE kind='ProductionDone' AND holding_id = (SELECT id FROM holdings WHERE name=$1) AND tick > $2 AND tick <= $3 ORDER BY seq", [name, from, to]);
  const ticks = rows.map((r) => r.tick);
  assert.equal(new Set(ticks).size, ticks.length, 'chaque tick de production est journalisé une seule fois');
  return { units: rows.reduce((n, r) => n + r.payload.batches.reduce((m, b) => m + b.units, 0), 0), ticks };
};
const lastTick = async () => Number((await rawQuery(db.url, 'SELECT last_tick FROM worlds'))[0].last_tick);

test('joueurs déconnectés pendant la production : livrée une seule fois dans le bon stock', async () => {
  const svc = await startNode(db.url, godot.port);
  let A;
  try {
    A = new Player(svc.base, 'absente'); await A.register();
    await setupProducer(A, 'Absente', parcels[0]);
    await A.connectWs();
    await waitFor(async () => (await wheatOf('Absente')) > 0, { what: 'première production' });
    A.closeWs();   // plus personne en ligne
    const t0 = await lastTick(); const w0 = await wheatOf('Absente');
    await waitFor(async () => (await lastTick()) >= t0 + 3, { what: '3 ticks sans joueur', timeout: 30000 });
    const t1 = await lastTick(); const w1 = await wheatOf('Absente');
    const p = await producedBetween('Absente', t0, t1);
    assert.ok(w1 > w0, 'le monde a continué sans joueur');
    assert.equal(w1 - w0, p.units, 'stock = somme des productions journalisées : livrée une seule fois');
    // Reconnexion : l'état est à jour et les événements manqués sont restitués
    A.cursor = 0;
    await A.connectWs();
    const wheatView = A.stock('wheat');
    assert.ok(wheatView >= w1, 'reconnecté : le stock est celui de la base');
    assert.ok(A.events.some((e) => e.type === 'ProductionDone'), 'événements manqués restitués');
    A.closeWs();
  } finally { await svc.stop(); }
});

test('arrêt complet du serveur au-delà de l\'échéance : le retard est réglé une seule fois au redémarrage', async () => {
  let svc = await startNode(db.url, godot.port);
  // la production est lancée à la main et plafonnée à 24 h de jeu : on relance un ordre avant l'arrêt (l'ancien est arrêté d'abord)
  const A = new Player(svc.base, 'absente'); await A.login(); await A.sync();
  await A.cmd('RemoveOrder', { parcel_id: parcels[0], line: 0, index: 0 });
  assert.equal((await A.cmd('StartProduction', { parcel_id: parcels[0], line: 0, recipe: 0, count: 300 })).accepted, true, 'nouvel ordre de production');
  const t0 = await lastTick();
  const w0 = await wheatOf('Absente');
  await svc.stop(); await godot.stop();
  const downMs = 6500;   // ≥ 4 ticks de 1,5 s
  await sleep(downMs);
  const godot2 = await startGodot(gport); godot.stop = godot2.stop;
  svc = await startNode(db.url, godot2.port);
  try {
    const t1 = await lastTick();
    assert.ok(t1 >= t0 + 4, `les ticks manqués sont rattrapés au démarrage (${t0} -> ${t1})`);
    const w1 = await wheatOf('Absente');
    const p = await producedBetween('Absente', t0, t1);
    assert.ok(w1 > w0, 'production arrivée à terme pendant l\'arrêt');
    assert.equal(w1 - w0, p.units, 'livrée une seule fois : stock = somme journalisée sur les ticks rattrapés');
    // un ordre manuel (24 h de jeu max) peut se terminer pendant le rattrapage : aucun tick ne doit manquer jusqu'à sa dernière livraison
    const lastDone = Math.max(...p.ticks);
    const expected = Array.from({ length: t1 - t0 }, (_, i) => t0 + 1 + i).filter((t) => t <= lastDone);
    const doneTicks = new Set(p.ticks);
    for (const t of expected) assert.ok(doneTicks.has(t), `tick ${t} réglé (t0=${t0} t1=${t1} faits=${p.ticks.join(",")} w0=${w0} w1=${w1})`);
    const overdue = await rawQuery(db.url, 'SELECT count(*)::int AS n FROM deadlines WHERE due_tick <= (SELECT last_tick FROM worlds) - 1');
    assert.equal(overdue[0].n, 0, 'aucune échéance dépassée n\'est restée en attente');
    // Le décompte vient de l'heure serveur
    const A2 = new Player(svc.base, 'absente'); await A2.login(); await A2.sync();
    await A2.cmd('RemoveOrder', { parcel_id: parcels[0], line: 0, index: 0 });
    assert.equal((await A2.cmd('StartProduction', { parcel_id: parcels[0], line: 0, recipe: 0, count: 300 })).accepted, true, 'nouvel ordre après le rattrapage');
    const s = await A2.sync();
    const d = s.deadlines.find((x) => x.kind === 'production_unit');
    assert.ok(d, 'échéance de production exposée');
    assert.equal(d.due_at_ms, s.epoch_ms + d.due_tick * s.tick_ms, 'due_at = époque serveur + tick × durée');
  } finally { await svc.stop(); }
});
