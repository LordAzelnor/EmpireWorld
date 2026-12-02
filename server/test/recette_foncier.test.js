import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Player, startDb, startGodot, startNode, freePort, assertOk, newId } from './helpers/stack.js';

const read = file => JSON.parse(readFileSync(new URL('../../empire/' + file, import.meta.url)));
const prices = read('data/foncier_prix.json');
const plots = read('atlas/monde.json').regions.flatMap(r => r.plots);
const quote = (p, rank) => ({parcel_id:p.id, rank, price_cents:prices.classes[prices.plots[p.id-1]].prices[rank-1]});

test('Enchères A/S, perte, rang modifié, cession et prix accepté', async t => {
  const db = await startDb();
  const host = await startGodot(await freePort());
  const svc = await startNode(db.url,host.port,{tickMs:3600000});
  t.after(async()=>{ await svc.stop(); await host.stop(); await db.stop(); });
  const a = new Player(svc.base,'Agathe'), b = new Player(svc.base,'Benoit');
  for (const p of [a,b]) {
    await p.register();
    assertOk(await p.cmd('FoundSociety',{name:p.name, family:'agriculture'}),'fondation');
  }
  await svc.pool.query('UPDATE holdings SET level=40,cash_cents=1000000000');
  await svc.world.mutex.run(()=>svc.world.reloadAll());
  // Lot de 11 voitures, exécution de dix puis annulation de la dernière.
  await svc.pool.query("INSERT INTO stocks(world_id,holding_id,enterprise_id,product,qty) VALUES(1,$1,1,'cars',11)",[a.holdingId]);
  await svc.world.mutex.run(()=>svc.world.reloadAll());
  const list = async (seller,buyer,qty) => {
    const result = await seller.cmd('ListProduct',{product:'cars',qty,unit_cents:100000});
    assertOk(result,'publication');
    await buyer.sync();
    return buyer.state.foreign_listings.find(l=>l.product==='cars').id;
  };
  await a.sync(); await b.sync();
  const wallets=[a.cash,b.cash];
  const lid = await list(a,b,11);
  const buyId = newId();
  const buy = () => b.cmd('BuyListing',{listing_id:lid,qty:10},buyId);
  assertOk(await buy(),'achat partiel');
  assert.equal((await buy()).replayed,true);
  await a.sync(); await b.sync();
  assert.equal(a.cash-wallets[0],990000);
  assert.equal(wallets[1]-b.cash,1010000);
  assert.equal(b.stock('cars'),10);
  const left=a.state.listings.find(l=>l.product==='cars' && l.seller==='player');
  assert.equal(left.qty,1);
  assertOk(await a.cmd('CancelListing',{listing_id:left.id}),'annulation du reliquat');
  const back=await list(b,a,10);
  assertOk(await a.cmd('BuyListing',{listing_id:back,qty:10}),'revente');
  await a.sync(); await b.sync();
  assert.equal(a.stock('cars'),11);
  assert.equal(b.stock('cars'),0);
  assert.equal(wallets[1]-b.cash,20000);
  const settlements=await svc.pool.query('SELECT gross,buyer_fee,seller_fee FROM goods_settlements ORDER BY buyer');
  assert.deepEqual(settlements.rows,[1,2].map(()=>({gross:1000000,buyer_fee:10000,seller_fee:10000})));
  const wages = async player => {
    const {rows:[row]} = await svc.pool.query("SELECT coalesce(sum((payload->>'total')::bigint),0)::bigint AS paid FROM events WHERE holding_id=$1 AND kind='WagesPaid'",[player.holdingId]);
    return row.paid;
  };
  const close = async () => {
    const {rows:[row]} = await svc.pool.query('UPDATE worlds SET epoch_ms=epoch_ms-25*tick_ms WHERE id=1 RETURNING epoch_ms');
    svc.world.epochMs=row.epoch_ms;
    await svc.world.catchUp();
  };
  const low = plots.find(p => p.type === 'agriculture' && p.rarity === 'H');
  const auction = grade=>plots.find(p=>p.rarity === grade && p.type === 'agriculture');
  const first = auction('A'), second = auction('S');
  const bid = (p,plot,rank,offer,id,last=0) => p.cmd('PlaceLandBid',{...quote(plot,rank),bid_cents:offer,last_bid_cents:last},id);
  await a.sync(); await b.sync();
  const before = a.cash;
  const wagesBefore = await wages(a);
  const id = newId();
  for (const offer of [1.5, Number.MAX_SAFE_INTEGER+1])
    assert.equal((await bid(a,first,1,offer)).status,400);
  const initial = await bid(a,first,1,1250000,id);
  assertOk(initial,'mise A');
  const duty=initial.events.find(e=>e.type==='LandBidPlaced').payload.duty;
  await a.sync(); assert.equal(a.cash,before-1250000-duty);
  assert.equal((await bid(a,first,1,1250000,id)).replayed,true);
  assert.equal((await bid(b,first,1,1300000)).reason,'bid_changed');
  assert.equal((await bid(b,first,1,1250001,undefined,1250000)).reason,'bid_changed');
  // Avance l'heure du monde juste avant la fin. Le pas et la durée restent en temps réel.
  const ends = initial.events.find(e=>e.type==='LandBidPlaced').payload.end_ms;
  const nearEnd = Date.now() - (ends - 5 * 60000);
  await svc.pool.query('UPDATE worlds SET epoch_ms=$1 WHERE id=1',[nearEnd]);
  svc.world.epochMs=nearEnd;
  const win = await bid(b,first,1,1300000,undefined,1250000);
  assert.equal(win.events.find(e=>e.type==='LandBidPlaced').payload.end_ms,ends+10*60000);
  assertOk(win,'surenchère');
  await a.sync(); await b.sync();
  assert.equal(a.cash,before-(await wages(a)-wagesBefore));
  assert.equal(b.state.society.land_bids[first.id].total,1300000+duty);
  await svc.world.mutex.run(()=>svc.world.reloadAll());
  await b.sync();
  assert.equal(b.state.world_bids[first.id].bid,1300000);
  await close(); await b.sync();
  assert.ok(b.state.owners[first.id]);
  assert.equal(b.state.world_bids[first.id],undefined);
  assert.equal(b.cash,before-1300000-duty-await wages(b));
  assertOk(await bid(a,second,1,2500000),'mise S');
  assertOk(await a.cmd('AcquireParcel',quote(low,1)),'achat avant adjudication');
  await close(); await a.sync();
  assert.equal(a.state.owners[second.id],undefined);
  assert.equal(a.state.society.land_bids[second.id],undefined);
  assert.equal(a.cash,before-quote(low,1).price_cents-await wages(a));
  assertOk(await a.cmd('CedeParcel',{parcel_id:low.id,price_cents:70000}),'cession');
  assertOk(await a.cmd('AcquireParcel',quote(low,1)),'retour au rang 1');
  const winner = await bid(a,second,2,2500000);
  assertOk(winner,'nouvelle acceptation au rang 2');
  await close(); await a.sync();
  assert.ok(a.state.owners[second.id]);
  assert.equal(Object.keys(a.state.owners).length,2);
  const target = plots.find(p => p.type === 'agriculture' && p.rarity === 'H' && p.id !== low.id);
  await a.sync(); await b.sync();
  const balances=[a.cash,b.cash];
  const quotes=[quote(target,3),quote(target,2)];
  const race=await Promise.all([a,b].map((p,i)=>p.cmd('AcquireParcel',quotes[i])));
  assert.deepEqual(race.map(r=>r.accepted).sort(),[false,true]);
  assert.equal(race.find(r=>!r.accepted).reason,'parcel_taken');
  for(const [i,p] of [a,b].entries()) {
    await p.sync();
    assert.equal(p.cash,balances[i]-(race[i].accepted?quotes[i].price_cents:0));
    assert.equal(Boolean(p.state.owners[target.id]),race[i].accepted);
  }
});
