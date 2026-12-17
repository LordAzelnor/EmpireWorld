import { readFile } from 'node:fs/promises';
// Scénario « Concurrence » : deux acheteurs visent en même temps le dernier lot d'un troisième compte.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { purchaseQuote, freePort, startDb, startGodot, startNode, pickParcels, parcelOffers, Player, waitFor, rawQuery, setupProducer, assertOk } from './helpers/stack.js';

let db, godot, svc, parcels, secondParcel;
before(async () => {
  db = await startDb();
  godot = await startGodot(await freePort());
  parcels = await pickParcels(godot.port, 'agriculture', 8);
  secondParcel = await parcelOffers(godot.port, 'agriculture', 1, parcels, 1);
  svc = await startNode(db.url, godot.port);
});
after(async () => { await svc?.stop(); await godot?.stop(); await db?.stop(); });

async function makeBuyer(name, parcel) {
  const P = new Player(svc.base, name);
  await P.register();
  assertOk(await P.cmd('FoundSociety', { name: `Soc-${name}`, family: 'agriculture' }), 'fondation acheteur');
  assertOk(await P.cmd('AcquireParcel', purchaseQuote(parcel)), 'parcelle acheteur');
  await P.sync();
  return P;
}

test('deux acheteurs, un seul lot : une vente aboutit, le perdant garde son argent et reçoit un motif', async () => {
  const S = new Player(svc.base, 'vendeur'); await S.register();
  await setupProducer(S, 'Vendeuse', parcels[0]);
  await waitFor(async () => { await S.sync(); return S.stock('wheat') >= 5; }, { what: 'stock du vendeur', timeout: 40000 });
  const B = await makeBuyer('bruno', parcels[1]);
  const C = await makeBuyer('carla', parcels[2]);
  assertOk(await S.cmd('ListProduct', { product: 'wheat', qty: 5, unit_cents: 120 }), 'annonce');
  await B.sync(); await C.sync();
  const lid = B.state.foreign_listings[0].id;
  const [b0, c0] = [B.cash, C.cash];
  const [rb, rc] = await Promise.all([B.cmd('BuyListing', { listing_id: lid, qty: 5 }), C.cmd('BuyListing', { listing_id: lid, qty: 5 })]);
  const winners = [rb, rc].filter((r) => r.accepted);
  const losers = [rb, rc].filter((r) => !r.accepted);
  assert.equal(winners.length, 1, 'une seule vente aboutit');
  assert.equal(losers.length, 1);
  assert.equal(losers[0].reason, 'listing_gone', 'motif explicite pour le perdant');
  await B.sync(); await C.sync(); await S.sync();
  const [winner, loser] = rb.accepted ? [B, C] : [C, B];
  assert.equal(loser.cash, loser === B ? b0 : c0, 'le perdant conserve son argent');
  assert.equal(loser.stock('wheat'), 0, 'le perdant ne reçoit rien');
  assert.equal(winner.cash, (winner === B ? b0 : c0) - 606, 'le gagnant est débité une fois');
  assert.equal(winner.stock('wheat'), 5);
  const debits = await rawQuery(db.url, "SELECT count(*)::int AS n FROM events WHERE kind='ListingBought'");
  assert.equal(debits[0].n, 1, 'une seule livraison dans le journal');
  const cmds = await rawQuery(db.url, "SELECT accepted, reason FROM commands WHERE type='BuyListing' ORDER BY accepted DESC");
  assert.deepEqual(cmds.map((c) => c.reason), ['', 'listing_gone'], 'les deux résultats sont conservés durablement');
});

test('garde SQL : si l\'annonce a changé en base entre la décision et la validation, la transaction refuse et la mémoire revient à la base', async () => {
  const S = new Player(svc.base, 'vendeur2'); await S.register();
  await setupProducer(S, 'Vendeuse2', parcels[3]);
  await waitFor(async () => { await S.sync(); return S.stock('wheat') >= 5; }, { what: 'stock du vendeur 2', timeout: 40000 });
  const B = await makeBuyer('basile', parcels[4]);
  assertOk(await S.cmd('ListProduct', { product: 'wheat', qty: 5, unit_cents: 120 }), 'annonce');
  await B.sync();
  const lid = B.state.foreign_listings.find((l) => l.seller_name === 'Vendeuse2').id;
  const cashBefore = B.cash;
  // Un autre écrivain vide l'annonce en base après la décision de Godot : la garde « FOR UPDATE + qty >= n » doit le voir.
  svc.world.hooks = { afterWorldLock: async () => { await rawQuery(db.url, "UPDATE listings SET qty = 2 WHERE holding_id = (SELECT id FROM holdings WHERE name='Vendeuse2')"); } };
  const r = await B.cmd('BuyListing', { listing_id: lid, qty: 5 });
  svc.world.hooks = null;
  assert.equal(r.accepted, false);
  assert.equal(r.reason, 'quantity_unavailable', 'motif explicite');
  await B.sync();
  assert.equal(B.cash, cashBefore, 'aucun débit');
  assert.equal(B.stock('wheat'), 0, 'aucune livraison');
  const row = (await rawQuery(db.url, "SELECT cash_cents FROM holdings WHERE name = 'Soc-basile'"))[0];
  assert.equal(row.cash_cents, cashBefore, 'base inchangée pour l\'acheteur');
  const l = await rawQuery(db.url, "SELECT qty FROM listings WHERE holding_id = (SELECT id FROM holdings WHERE name='Vendeuse2')");
  assert.equal(l[0].qty, 2, 'la mémoire du jeu a été rechargée depuis la base (qui fait foi)');
  await S.sync();
  const mine = S.state.listings.find((x) => x.seller === 'player');
  assert.equal(mine.qty, 2);
});

test('parcelle : la clé primaire de la base est la barrière ultime contre deux acquisitions', async () => {
  const B = await makeBuyer('barnabe', parcels[5]);
  const { ids: [target], prices: [price] } = secondParcel;
  const holding = (await rawQuery(db.url, "SELECT id FROM holdings WHERE name = 'Soc-barnabe'"))[0].id;
  // Une autre société « prend » la parcelle en base juste avant la validation (écrivain concurrent)
  const other = (await rawQuery(db.url, "SELECT id FROM holdings WHERE name = 'Vendeuse2'"))[0].id;
  const ent = (await rawQuery(db.url, 'SELECT id FROM enterprises WHERE holding_id = $1', [other]))[0].id;
  svc.world.hooks = { afterWorldLock: async () => { await rawQuery(db.url, 'INSERT INTO parcel_owners (world_id, parcel_id, holding_id, enterprise_id) VALUES (1,$1,$2,$3)', [target, other, ent]); } };
  const r = await B.cmd('AcquireParcel', { parcel_id: target, price_cents: price });
  svc.world.hooks = null;
  assert.equal(r.accepted, false);
  assert.equal(r.reason, 'parcel_taken');
  const n = await rawQuery(db.url, 'SELECT count(*)::int AS n FROM parcel_owners WHERE parcel_id = $1', [target]);
  assert.equal(n[0].n, 1, 'un seul propriétaire en base');
  const mine = await rawQuery(db.url, 'SELECT count(*)::int AS n FROM parcel_owners WHERE holding_id = $1', [holding]);
  assert.equal(mine[0].n, 1, 'B n\'a que sa première parcelle');
});

test('deux achats concurrents partagent la dernière place, même sur des produits différents', async () => {
  const B = await makeBuyer('derniereplace', parcels[6]);
  const seller = new Player(svc.base, 'placevendeur');
  await seller.register();
  await setupProducer(seller, 'Verger du stock', parcels[7]);
  await waitFor(async () => { await seller.sync(); return seller.stock('wheat') >= 2; });
  assertOk(await seller.cmd('ListProduct', { product: 'wheat', qty: 2, unit_cents: 100 }), 'deux unités disponibles');
  await B.sync();
  const offer = B.state.foreign_listings.find(l => l.seller_name === 'Verger du stock');
  assert.ok(offer, 'annonce de blé disponible');
  const config = JSON.parse(await readFile(new URL('../../empire/data/hq.json', import.meta.url), 'utf8'));
  const capacity = config.warehouse_base_capacity;
  // Seul le jeu de recette est préparé en SQL, sous le même verrou que les commandes.
  await svc.world.mutex.run(async () => {
    await rawQuery(db.url, 'INSERT INTO stocks(world_id,holding_id,enterprise_id,product,qty) VALUES($1,$2,$3,$4,$5)',
      [svc.world.worldId, B.holdingId, B.state.enterprises[0].id, 'fruit', capacity - 1]);
    await svc.world.reloadAll();
  });
  const price = 100;
  const fees = JSON.parse(await readFile(new URL('../../empire/data/sales.json', import.meta.url), 'utf8')).buyer_fee_bps;
  const before = B.cash;
  const commands = await Promise.all([1, 2].map(() => B.cmd('BuyListing', { listing_id: offer.id, qty: 1 })));
  assert.equal(commands.filter(cmd => cmd.accepted).length, 1);
  assert.equal(commands.find(cmd => !cmd.accepted).reason, 'warehouse_full');
  await B.sync(0);
  assert.equal(B.stock('fruit') + B.stock('wheat'), capacity);
  assert.equal(B.cash, before - price - Math.round(price * fees / 10000), 'un seul débit');
});
