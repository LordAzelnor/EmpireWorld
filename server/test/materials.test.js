import test from 'node:test';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { fixture } from './helpers/admin.js';
import { assertOk, newId, purchaseQuote } from './helpers/stack.js';
import { migrate } from '../src/migrate.js';

const id = 'work:datacenter:1';
const materials = [{product:'bricks',qty:50},{product:'wheat',qty:2}];

test('EW-066 · devis, achat groupé concurrent, reprise et construction indépendante', async t => {
  const f = await fixture(t);
  const sql = await readFile(new URL('../prisma/migrations/0022_chantiers_ventes/rollback.sql',import.meta.url),'utf8');
  const rollback = async () => {
    const client = await f.svc.pool.connect();
    try { await client.query(sql); }
    catch (error) { await client.query('ROLLBACK'); throw error; }
    finally { client.release(); }
  };
  await rollback();
  await rollback();
  assert.deepEqual(await migrate(f.db.url),['0022_chantiers_ventes']);
  await f.sql('UPDATE worlds SET tick_ms=3600000,clock_epoch_ms=$1 WHERE id=1',[Date.now()]);
  await f.svc.world.mutex.run(()=>f.svc.world.reloadAll());
  assert.equal(f.svc.world.tickMs,3600000);
  const admin = await f.register('Administrateur');
  await admin.enroll(await f.provision(admin.id));
  const [a,b,x,y] = await Promise.all(['Architecte','Batisseur','Briquetier','Fournisseur'].map(async name => (await f.register(name)).game));
  await f.sql('UPDATE holdings SET level=40,cash_cents=100000000');
  for (const [seller,product,qty] of [[x,'bricks',20],[x,'wheat',2],[y,'bricks',30]]) {
    await f.sql('INSERT INTO stocks(world_id,holding_id,enterprise_id,product,qty) VALUES (1,$1,1,$2,$3)',[seller.holdingId,product,qty]);
  }
  await f.svc.world.mutex.run(()=>f.svc.world.reloadAll());
  const plots = (await f.svc.world.link.request('pick_parcels',{count:2})).ids;
  await admin.publish('production', id, {minutes:10, materials});
  for (const [seller,product,qty,unit_cents] of [[x,'bricks',20,8],[x,'wheat',2,5],[y,'bricks',30,12]]) {
    assertOk(await seller.cmd('ListProduct',{product,qty,unit_cents}),'annonce');
  }
  const payloads = [];
  for (const [i,client] of [a,b].entries()) {
    assertOk(await client.cmd('AcquireParcel',purchaseQuote(plots[i])),'acquisition');
    const p = {action:'BuildBuilding',building_id:'datacenter',parcel_id:plots[i],slot:0};
    const proposed = await client.cmd('QuoteMaterials',p);
    assertOk(proposed,'devis');
    const q = proposed.events[0].payload;
    assert.equal(q.lines.length,3);
    assert.equal(q.gross,530);
    assert.equal(q.fees,6);
    assert.equal(q.minutes,10);
    payloads.push({...p, target:1,cost:q.cost,epoch:q.epoch,work_quote:q.stamp,basket:q.basket,confirmed:true});
  }
  const everyone = [a,b,x,y];
  const balances = async () => Promise.all(everyone.map(async p => { await p.sync(0); return p.cash; }));
  const before = await balances();
  // Le dernier vendeur change son prix après la décision en mémoire.
  // Même les deux premières ventes, déjà contrôlées dans la transaction, sont annulées.
  const price = cents => f.sql("UPDATE listings SET unit_cents=$1 WHERE holding_id=$2 AND product='wheat'",[cents,x.holdingId]);
  f.svc.world.hooks = {afterWorldLock: () => price(6)};
  let stale;
  try { stale = await a.cmd('BuyMaterials',payloads[0]); }
  finally { f.svc.world.hooks = null; }
  assert.equal(stale.reason,'price_changed');
  assert.deepEqual(await balances(),before);
  assert.equal(a.stock('bricks'),0);
  assert.deepEqual(await f.sql('SELECT gross FROM goods_settlements'),[]);
  await price(5);
  await f.svc.world.mutex.run(()=>f.svc.world.reloadAll());
  const ids = [newId(),newId()];
  const buy = i => [a,b][i].cmd('BuyMaterials',payloads[i],ids[i]);
  const results = await Promise.all([buy(0),buy(1)]);
  assert.equal(results.filter(r => r.accepted).length,1,JSON.stringify(results.map(r=>[r.status,r.reason,r.message])));
  const win = results.findIndex(r=>r.accepted);
  const buyer = [a,b][win];
  const after = [...before];
  after[win] -= 536;
  after[2] += 168;
  after[3] += 356;
  assert.deepEqual(await balances(),after);
  assert.equal(buyer.stock('bricks'),50);
  assert.equal(buyer.stock('wheat'),2);
  assert.equal(buyer.state.buildings.length,0);
  assert.equal([b,a][win].stock('bricks'),0);
  const ledger = () => f.sql('SELECT seller,listing_id,gross FROM goods_settlements WHERE command_id=$1',[ids[win]]);
  assert.equal((await ledger()).length,3);
  await assert.rejects(rollback, /Retour 0022 refusé/);
  assert.deepEqual(await migrate(f.db.url),[]);
  await f.restart();
  assert.equal((await buy(win)).replayed,true);
  assert.deepEqual(await balances(),after);
  assert.equal((await ledger()).length,3);
  assert.deepEqual(x.state.society.sale_xp_fraction, {num:[170],den:[1000]});
  assert.deepEqual(y.state.society.sale_xp_fraction, {num:[360],den:[1000]});
  const old = payloads[win];
  await admin.publish('production',id,{minutes:12,materials},1);
  assert.equal((await buyer.cmd('BuildBuilding',old)).reason,'quote_changed');
  assert.deepEqual(await balances(),after);
  assert.equal(buyer.stock('bricks'),50);
  const next = (await buyer.cmd('QuoteMaterials',old)).events[0].payload;
  const launch = {...old,work_quote:next.stamp};
  const command = newId();
  assertOk(await buyer.cmd('BuildBuilding',launch,command),'construction');
  await f.restart();
  assert.equal((await buyer.cmd('BuildBuilding',launch,command)).replayed,true);
  after[win] -= next.cost;
  assert.deepEqual(await balances(),after);
  assert.equal(buyer.stock('bricks'),0);
  assert.equal(buyer.stock('wheat'),0);
  assert.equal(buyer.state.buildings.length,1);
  assert.equal(buyer.state.buildings[0].type,'datacenter');
  assert.equal(buyer.state.buildings[0].work_left_ms,720000);
});
