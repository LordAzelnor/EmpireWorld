import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdtemp, writeFile, readFile, unlink, rmdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fixture } from './helpers/admin.js';
import { GODOT_BIN, PROJECT, assertOk, purchaseQuote } from './helpers/stack.js';

// Les prix et les commissions viennent du client sur l'instantané du joueur.
async function quotes(state, ...orders) {
  const dir = await mkdtemp(path.join(tmpdir(), 'ew072-solar-'));
  const input = path.join(dir,'state.json'), output = path.join(dir,'quotes.json');
  try {
    await writeFile(input, JSON.stringify({state,orders,seed:2026}));
    await promisify(execFile)(GODOT_BIN, ['--headless','--path',PROJECT,'--script','res://empire/tests/solar_market_client.gd','--',input,output],
      {windowsHide:true, timeout:45000});
    return JSON.parse(await readFile(output,'utf8'));
  } finally {
    await Promise.allSettled([unlink(input),unlink(output)]);
    await rmdir(dir);
  }
}

test('EW-072 · centrale, marché solaire et reprise de commande',async t=>{
  // PostgreSQL jetable créé par la fixture. La durée du tick garde les cotations
  // stables entre deux avances manuelles, sans désactiver le traitement de l’hôte.
  const f=await fixture(t, undefined, 900000);
  const a=(await f.register('Solstice')).game;
  const [pid,second]=(await f.svc.world.link.request('pick_parcels',{count:2})).ids;
  const ok=async(type,payload)=>{
    const result=assertOk(await a.cmd(type,payload),type);
    await a.sync(0);
    return result;
  };
  const reload=async()=>{
    await f.svc.world.mutex.run(()=>f.svc.world.reloadAll());
    await a.sync(0);
  };
  const advance=async(hours)=>{
    await f.svc.world.mutex.run(async()=>{
      const [row]=await f.sql('UPDATE worlds SET epoch_ms=epoch_ms-$1::bigint*tick_ms WHERE id=1 RETURNING epoch_ms',[hours]);
      f.svc.world.epochMs=row.epoch_ms;
    });
    await f.svc.world.catchUp();
    await a.sync(0);
  };
  const ledger=()=>f.sql(`SELECT net,reason,details,after_cents FROM cash_entries
    WHERE holding_id=$1 AND details->>'product'='energy' ORDER BY seq`,[a.holdingId]);
  const checkPools=(e,g)=>{
    assert.deepEqual([a.state.energy_pool,a.state.solar_pool],[e,g]);
    assert.ok(Object.values(a.state.stocks).every(stock=>!Object.hasOwn(stock,'energy')));
  };
  const build=(id,slot=0)=>({parcel_id:id,slot,building_id:'solar_plant'});
  await f.sql('UPDATE holdings SET level=15, cash_cents=500000000 WHERE id=$1',[a.holdingId]);
  await reload();
  await ok('AcquireParcel',purchaseQuote(pid));
  for(let level=2;level<=4;level++){
    const current=()=>a.state.parcel_development[pid];
    await ok('UpgradeParcel',{parcel_id:pid,epoch:current().epoch,target:level,cost:50000*level*(level-1)});
    await advance(current().upgrade_left);
    assert.equal(current().level,level);
  }
  const capital=a.cash;
  const first=await ok('BuildBuilding',build(pid));
  assert.equal(a.cash,capital-320000);
  checkPools(0,0);
  assert.equal(a.state.buildings.length,1);
  assert.deepEqual(a.state.buildings[0].lines,[]);
  assert.equal((await a.cmd('BuildBuilding',build(pid,1))).reason,'solar_exists');
  assert.equal((await a.cmd('BuildBuilding',build(pid),first.sentId)).replayed,true);
  await advance(4);
  checkPools(58500,48000);
  assert.equal(a.cash,capital-320000);

  await t.test('E09 · frais, plafond, solaire libre et confirmation du cours',async()=>{
    const {buy25,buy42,sell49}=await quotes(a.state,['buy',25],['buy',42],['sell',49]);
    assert.equal(buy25.cap,100000);
    assert.equal(buy42.free,41);
    assert.equal(sell49.free,48);
    for(const request of [buy42.request,sell49.request]){
      assert.equal((await a.cmd('TradeEnergy',request)).reason,'energy_unavailable');
    }
    const changed={...buy25.request,unit:buy25.price+1};
    assert.equal((await a.cmd('TradeEnergy',changed)).reason,'quote_changed');
    assert.equal((await a.cmd('TradeEnergy',{...buy25.request,qty:1.5})).reason,'bad_quantity');
    const before=a.cash;
    assert.ok(buy25.fee>0);
    await f.sql('UPDATE holdings SET cash_cents=$1 WHERE id=$2',[buy25.gross,a.holdingId]);
    await reload();
    assert.equal((await a.cmd('TradeEnergy',buy25.request)).reason,'energy_unavailable');
    await a.sync(0);
    checkPools(58500,48000);
    assert.equal(a.cash,buy25.gross);
    assert.deepEqual(await ledger(),[]);
    await f.sql('UPDATE holdings SET cash_cents=$1 WHERE id=$2',[before,a.holdingId]);
    await reload();
    await ok('TradeEnergy',buy25.request);
    checkPools(83500,48000);
    assert.equal(a.cash,before-buy25.gross-buy25.fee);
    assert.equal((await ledger())[0].net,buy25.delta);
  });

  await t.test('E10 · deux ventes de 20 avec 25 disponibles, redémarrage et rejeu',async()=>{
    // Une vente réglée crée la réserve exacte du scénario, sans modifier la base.
    const {sell23}=await quotes(a.state,['sell',23]);
    await ok('TradeEnergy',sell23.request);
    checkPools(60500,25000);
    const {sell20}=await quotes(a.state,['sell',20]);
    const before=a.cash;
    const attempts=await Promise.all([a.cmd('TradeEnergy',sell20.request),a.cmd('TradeEnergy',sell20.request)]);
    assert.equal(attempts.filter(r=>r.accepted).length,1);
    assert.ok(['energy_unavailable','quote_changed'].includes(attempts.find(r=>!r.accepted).reason));
    const winner=attempts.find(r=>r.accepted);
    await a.sync(0);
    checkPools(40500,5000);
    assert.equal(a.cash,before+sell20.gross-sell20.fee);
    const rows=await ledger();
    assert.deepEqual(rows.map(row=>row.details.qty),[25,23,20]);
    assert.equal(rows.at(-1).net,sell20.delta);
    assert.equal(rows.at(-1).after_cents,a.cash);
    assert.equal(a.state.market.energy.volume,68);
    await f.restart({engine:true});
    assert.equal((await a.cmd('TradeEnergy',sell20.request,winner.sentId)).replayed,true);
    await a.sync(0);
    assert.deepEqual(await ledger(),rows);
    assert.equal(a.cash,before+sell20.delta);
    checkPools(40500,5000);
  });

  await t.test('E11 · une centrale sur un autre terrain, jamais deux au même endroit',async()=>{
    await ok('AcquireParcel',purchaseQuote(second,2));
    const before=a.cash;
    await ok('BuildBuilding',build(second));
    assert.equal(a.cash,before-320000);
    checkPools(40500,5000);
    const {buy1}=await quotes(a.state,['buy',1]);
    assert.equal(buy1.cap,200000);
    assert.deepEqual(a.state.buildings.map(b=>b.parcel_id).sort(),[pid,second].sort());
    await advance(1);
    checkPools(69750,29000);
  });
});
