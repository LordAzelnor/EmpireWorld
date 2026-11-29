// Scénario « Deux joueurs » : A produit, met en vente, B achète. Vraie base PostgreSQL + vrai serveur Godot headless + vrai service.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, pickParcels, Player, waitFor, rawQuery, sleep } from './helpers/stack.js';

let db, godot, svc, parcels;
before(async () => {
  db = await startDb();
  godot = await startGodot(47100 + Math.floor(Math.random() * 500));
  parcels = await pickParcels(godot.port, 'agriculture', 4);
  svc = await startNode(db.url, godot.port);
});
after(async () => { await svc?.stop(); await godot?.stop(); await db?.stop(); });

test('deux joueurs : A produit 10 blés, les met en vente, B les achète', async () => {
  const A = new Player(svc.base, 'alice'); const B = new Player(svc.base, 'bernard');
  await A.register(); await B.register();
  await A.connectWs(); await B.connectWs();

  assert.equal((await A.cmd('FoundSociety', { name: 'Alpha', family: 'agriculture' })).accepted, true);
  assert.equal((await B.cmd('FoundSociety', { name: 'Beta', family: 'agriculture' })).accepted, true);
  assert.equal((await A.cmd('AcquireParcel', { parcel_id: parcels[0] })).accepted, true);
  const taken = await B.cmd('AcquireParcel', { parcel_id: parcels[0] });
  assert.equal(taken.accepted, false); assert.equal(taken.reason, 'parcel_taken');
  assert.equal((await B.cmd('AcquireParcel', { parcel_id: parcels[1] })).accepted, true);

  assert.equal((await A.cmd('BuildBuilding', { parcel_id: parcels[0], building_id: 'field_wheat' })).accepted, true);
  await A.sync();
  const bid = A.state.buildings[0].id;
  assert.equal((await A.cmd('AssignEmployee', { employee_id: 1000000, building_id: bid })).accepted, true);
  assert.equal((await A.cmd('StartProduction', { parcel_id: parcels[0], line: 0, recipe: 0, count: 100 })).accepted, true);

  await waitFor(async () => { await A.sync(); return A.stock('wheat') >= 10; }, { what: 'A a produit 10 blés', timeout: 40000 });
  const unit = 120;
  const aBefore = (await A.sync()) && { cash: A.cash, wheat: A.stock('wheat') };
  const bBefore = (await B.sync()) && { cash: B.cash, wheat: B.stock('wheat') };
  assert.equal((await A.cmd('ListProduct', { product: 'wheat', qty: 10, unit_cents: unit })).accepted, true);

  // B voit l'annonce publique (WSS, sans interroger)
  await waitFor(() => B.state.foreign_listings?.length === 1, { what: 'annonce publique reçue par B' });
  const listing = B.state.foreign_listings[0];
  assert.equal(listing.qty, 10); assert.equal(listing.seller_name, 'Alpha');
  const pub = await (await fetch(svc.base + '/v1/market')).json();
  assert.equal(pub.listings.length, 1);

  const buy = await B.cmd('BuyListing', { listing_id: listing.id, qty: 10 });
  assert.equal(buy.accepted, true, JSON.stringify(buy));
  await waitFor(() => B.stock('wheat') === bBefore.wheat + 10, { what: 'B reçoit le stock par WSS' });
  assert.equal(B.cash, bBefore.cash - 10 * unit);
  await waitFor(async () => { await A.sync(); return A.cash >= aBefore.cash + 10 * unit; }, { what: 'A voit son nouveau solde' });
  const aWsCash = A.updates.at(-1).state.society.cash;
  assert.ok(aWsCash >= aBefore.cash + 10 * unit, 'A est aussi informé par WSS');
  assert.ok(A.events.some((e) => e.type === 'ListingSold'), 'A reçoit ListingSold');
  assert.ok(B.events.some((e) => e.type === 'ListingBought'), 'B reçoit ListingBought');
  assert.ok(!B.events.some((e) => e.type === 'ListingSold'), 'B ne reçoit pas les résultats privés de A');
  assert.equal((await rawQuery(db.url, "SELECT count(*)::int AS n FROM listings WHERE kind='product'"))[0].n, 0, 'annonce épuisée supprimée en base');
  console.log('AVANT/APRÈS', JSON.stringify({ aBefore, bBefore, A_cash: A.cash, A_wheat: A.stock('wheat'), B_cash: B.cash, B_wheat: B.stock('wheat'), prix_unitaire: unit, frais: 0 }));
  A.closeWs(); B.closeWs();
});
