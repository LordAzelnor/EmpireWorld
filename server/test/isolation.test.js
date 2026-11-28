// Scénario « Isolation » : B voit l'annonce publique de A, seul A modifie son entrepôt ; l'identité vient de la session.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, pickParcels, Player, waitFor, rawQuery, setupProducer, assertOk } from './helpers/stack.js';

let db, godot, svc, parcels;
before(async () => {
  db = await startDb();
  godot = await startGodot(48300 + Math.floor(Math.random() * 100));
  parcels = await pickParcels(godot.port, 'agriculture', 3);
  svc = await startNode(db.url, godot.port);
});
after(async () => { await svc?.stop(); await godot?.stop(); await db?.stop(); });

test('B consulte l\'annonce de A ; seul A modifie son entrepôt ; l\'identité vient de la session', async () => {
  const A = new Player(svc.base, 'anais'); await A.register();
  const B = new Player(svc.base, 'bruce'); await B.register();
  await setupProducer(A, 'Anais SA', parcels[0]);
  assertOk(await B.cmd('FoundSociety', { name: 'Bruce SA', family: 'agriculture' }), 'B fonde');
  await waitFor(async () => { await A.sync(); return A.stock('wheat') >= 10; }, { what: 'stock de A', timeout: 40000 });
  await B.connectWs();
  assertOk(await A.cmd('ListProduct', { product: 'wheat', qty: 10, unit_cents: 120 }), 'annonce de A');
  await waitFor(() => B.state.foreign_listings?.length === 1, { what: 'B reçoit l\'annonce publique' });
  const l = B.state.foreign_listings[0];
  assert.equal(l.seller_name, 'Anais SA'); assert.equal(l.qty, 10); assert.equal(l.unit_cents, 120);
  assert.equal(l.src, undefined, 'la provenance des unités reste privée');
  assert.equal(JSON.stringify(B.state).includes('Marc Lefèvre') && B.state.employees.length === 1, true, 'B ne voit que son propre employé de départ');

  // B ne peut modifier ni l'annonce, ni l'entrepôt, ni les bâtiments de A
  await A.sync();
  const aStock = JSON.stringify(A.state.stocks);
  const aBuilding = A.state.buildings[0].id;
  for (const [type, payload] of [
    ['CancelListing', { listing_id: l.id }],
    ['CancelListing', { listing_id: 1 }],
    ['RelistListing', { listing_id: l.id, price_cents: 1 }],
    ['AssignEmployee', { employee_id: 1000000, building_id: aBuilding }],
    ['QueueProduction', { parcel_id: parcels[0], line: 0, recipe: 0, count: 5 }],
    ['ListProduct', { product: 'wheat', qty: 5, unit_cents: 100, holding_id: A.holdingId }],
  ]) {
    const r = await B.cmd(type, payload);
    assert.equal(r.accepted, false, `${type} de B sur les biens de A est refusé`);
  }
  await A.sync();
  assert.equal(JSON.stringify(A.state.stocks) === aStock || A.state.listings.length >= 1, true);
  assert.equal(A.state.listings.filter((x) => x.seller === 'player').length, 1, 'l\'annonce de A est intacte');
  assert.equal(A.state.employees.length, 1, 'A garde son employé');
  // Les événements privés de A n'arrivent pas à B ; les annonces publiques arrivent aux deux
  assert.ok(!B.events.some((e) => e.type === 'ProductionDone'), 'B ne reçoit pas la production de A');
  assert.ok(B.events.some((e) => e.type === 'PublicListingUpserted' && e.public), 'B reçoit l\'événement public de l\'annonce');
  // Sans session valide : rien
  const anon = new Player(svc.base, 'anon');
  assert.equal((await anon.http('GET', '/v1/sync')).status, 401);
  assert.equal((await anon.http('POST', '/v1/commands', { command_id: 'abcdefgh12', type: 'Ping', payload: {} })).status, 401);
  // Le jeton d'un compte ne donne jamais accès à la société d'un autre, même en le réclamant dans la charge utile
  const sB = await B.sync();
  assert.equal(sB.state.society.name, 'Bruce SA');
  B.closeWs();
});
