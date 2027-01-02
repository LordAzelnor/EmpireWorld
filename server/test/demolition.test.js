import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fixture } from './helpers/admin.js';
import { GODOT_BIN, PROJECT, Player, assertOk, newId, purchaseQuote, waitFor } from './helpers/stack.js';
import { Faults } from '../src/faults.js';

const demolish = 'DemolishBuilding';
const refund = 'Remboursement de démolition';

// Le devis est entièrement calculé par un second processus Godot (client),
// à partir du seul état public/privé reçu par ce joueur.
async function client(state, pid, slot = 0, service = false, work, send, replacement) {
  const dir = mkdtempSync(path.join(tmpdir(), 'ew071-quote-'));
  const input = path.join(dir,'state.json'), output = path.join(dir,'quote.json');
  try {
    writeFileSync(input, JSON.stringify({state,pid,slot,service,work,send,replacement}));
    await promisify(execFile)(GODOT_BIN, ['--headless','--path',PROJECT,'--script','res://empire/tests/demolition_client.gd','--',input,output],
      {windowsHide:true, timeout:45000});
    return JSON.parse(readFileSync(output, 'utf8'));
  } finally { rmSync(dir,{recursive:true,force:true}); }
}

async function setup(t) {
  const f = await fixture(t, undefined, 3600000);
  const admin = await f.register('MaitreOuvrage'), seller = await f.register('Chantiers'), buyer = await f.register('Voisin');
  await admin.enroll(await f.provision(admin.id));
  const a = seller.game, b = buyer.game;
  const pid = (await f.svc.world.link.request('pick_parcels',{count:1})).ids[0];
  const reload = () => f.svc.world.mutex.run(() => f.svc.world.reloadAll());
  // Capital et niveau de recette dans le seul PostgreSQL éphémère.
  await f.sql('UPDATE holdings SET level=15, cash_cents=500000000 WHERE id IN ($1,$2)',[a.holdingId,b.holdingId]);
  await reload();
  const ok = async (type, payload, player = a) => {
    const result = assertOk(await player.cmd(type,payload),type);
    await player.sync();
    return result;
  };
  await ok('AcquireParcel',purchaseQuote(pid));
  const advance = async hours => {
    await f.svc.world.mutex.run(async () => {
      const [row] = await f.sql('UPDATE worlds SET epoch_ms=epoch_ms-$1::bigint*tick_ms WHERE id=1 RETURNING epoch_ms',[hours]);
      f.svc.world.epochMs = row.epoch_ms;
    });
    await f.svc.world.catchUp();
    await a.sync();
  };
  const plot = () => a.state.parcel_development[pid];
  const land = async level => {
    for(let n=plot().level+1; n<=level; n++){
      await ok('UpgradeParcel',{parcel_id:pid,epoch:plot().epoch,target:n,cost:50000*n*(n-1)});
      await advance(plot().upgrade_left);
      assert.equal(plot().level,n);
    }
  };
  const build = (slot=0,building_id='field_wheat') => ok('BuildBuilding',{parcel_id:pid,slot,building_id});
  const ledger = player => f.sql('SELECT net,reason,details,after_cents FROM cash_entries WHERE holding_id=$1 AND reason=$2 ORDER BY seq',[player.holdingId,refund]);
  return {f,admin,a,b,pid,reload,ok,advance,plot,land,build,ledger};
}

test('EW-071 · devis, publication, panne SQL, réponse perdue, visites et reconstruction',async t=>{
  const {f,admin,a,b,pid,ok,advance,plot,land,build,ledger} = await setup(t);
  const {base} = await admin.get('data/economy');
  assert.equal(base.economy.demolition_percent,50);
  assert.deepEqual(base.economy_ranges.demolition_percent,[0,100]);
  for(const n of [-1,0.5,101]){
    const r=await admin.request('preview',{category:'economy',item:'world',version:0,value:{...base.economy,demolition_percent:n}});
    assert.ok([400,422].includes(r.status));
  }
  await land(4);
  const initial = a.cash;
  await build();
  const price = initial-a.cash;
  const solo = (await client(a.state,pid)).quote;
  assert.equal(solo.reason,'');
  assert.equal(solo.energy_lost_milli,a.state.energy_pool);
  assert.ok(solo.energy_lost_milli>0);
  assert.equal(solo.refund,Math.floor(price/2));
  await build(1);
  const first = a.state.buildings[0].id, second = a.state.buildings[1].id;
  await ok('AssignEmployee',{employee_id:1000000,building_id:first});
  const stale = (await client(a.state,pid));
  assert.equal(stale.quote.reason,'');
  assert.equal(stale.quote.energy_lost_milli,undefined);
  assert.equal(stale.quote.refund, Math.floor(price/2));
  assert.equal(stale.quote.employees.length,1);
  const plan = {...base.economy,demolition_percent:37,upgrade:50,energy_speed:0};
  const preview = await admin.prepare('economy','world',plan);
  assert.equal(preview.info.prior.demolition_percent,50);
  assert.equal(preview.info.proposed.demolition_percent,37);
  assert.ok(preview.info.warnings.some(w=>w.includes('démolition')));
  await admin.post('publish',preview.body);
  assert.equal((await a.cmd(demolish,stale.confirmation)).reason,'quote_changed');
  await a.sync();
  assert.equal(a.cash,initial-price*2);
  assert.equal((await ledger(a)).length,0);
  const preUpgrade = a.cash;
  await ok('UpgradeBuilding',{parcel_id:pid,building_id:first});
  const upgrade = preUpgrade-a.cash;
  assert.ok(upgrade>0);
  assert.equal((await a.cmd(demolish,stale.confirmation)).reason,'upgrading');
  await advance(a.state.buildings[0].upgrade_left);
  await b.connectWs();
  const display=()=>b.state.world_owners[pid].display;
  assert.equal(display().sites.length,2);
  const {quote:q,confirmation:p} = (await client(a.state,pid));
  assert.equal(q.reason,'',q.message);
  assert.equal(q.upgrades,upgrade);
  assert.equal(q.refund,Math.floor((price+upgrade)*37/100));
  const before = structuredClone(a.state);
  assert.equal((await b.cmd(demolish,p)).reason,'parcel_not_owned');
  assert.equal((await a.cmd(demolish,{...p,refund:99999999})).status,400);
  assert.equal((await a.cmd(demolish,{...p,confirmed:false})).status,400);
  assert.equal((await a.cmd(demolish,{...p,slot:0.2})).status,400);
  assert.equal((await a.cmd(demolish,{...p,stamp:'0'.repeat(64)})).reason,'quote_changed');
  const id = newId();
  f.svc.world.hooks = {beforeCommit: async()=>{throw new Error('Panne de recette');}};
  assert.equal((await a.cmd(demolish,p,id)).error,'persistence_failed');
  f.svc.world.hooks = null;
  await a.sync();
  for(const k of ['buildings','society','employees','parcel_development','energy_pool','stocks'])assert.deepEqual(a.state[k],before[k],k);
  assert.equal(display().sites.length,2);
  assert.equal((await ledger(a)).length,0);
  assert.equal((await f.sql('SELECT * FROM commands WHERE command_id=$1',[id])).length,0);
  f.svc.world.faults = new Faults('drop_response:DemolishBuilding');
  await assert.rejects(a.cmd(demolish,p,id));
  await waitFor(()=>display().sites.length===1,{what:'visite actualisée après démolition'});
  assert.equal(display().sites[0][1],1);
  assert.ok(!JSON.stringify(b.updates).includes(p.instance),'investissements et reçus privés');
  b.closeWs();
  await f.restart({engine:true});
  const back = new Player(f.svc.base,a.name);
  await back.login(); await back.sync();
  const replay = assertOk(await back.cmd(demolish,p,id),'reprise');
  assert.equal(replay.replayed,true);
  assert.equal(replay.events.find(e=>e.type==='BuildingDemolished').payload.refund,q.refund);
  assert.equal(back.cash,q.balance);
  assert.equal(back.state.employees[0].assigned,0);
  assert.deepEqual(back.state.employees[0].skills,before.employees[0].skills);
  assert.equal(back.state.buildings[0].id,second);
  assert.equal(back.state.buildings.length,1);
  assert.equal(back.state.energy_capacity,100000);
  // Le temps passé au tarif précédent reste acquis à la publication.
  // Les millièmes qui dépassent ce plafond doivent figurer au devis.
  const afterRemoval = Math.min(before.energy_pool,100000);
  assert.equal(q.energy_lost_milli ?? 0,before.energy_pool-afterRemoval);
  assert.equal(back.state.energy_pool,afterRemoval);
  assert.equal(back.state.parcel_development[pid].level,4);
  const entries = await ledger(a);
  assert.equal(entries.length,1);
  assert.equal(entries[0].details.instance,p.instance);
  assert.equal(entries[0].net,q.refund);
  assert.equal(entries[0].after_cents,q.balance);
  assert.equal((await back.cmd(demolish,{...p,slot:1},id)).error,'command_conflict');
  await b.connectWs();
  await a.sync();
  const work = {action:'BuildBuilding',parcel_id:pid,slot:0,building_id:'orchard'};
  assert.equal((await a.cmd('BuildBuilding',work)).accepted,false);
  await ok('BuildBuilding',(await client(a.state,pid,0,false,work)).work);
  await waitFor(()=>display().sites.some(([kind,slot])=>kind==='orchard'&&slot===0),{what:'visite après reconstruction'});
  const replacement = a.state.buildings.find(x=>x.slot===0);
  assert.equal(replacement.level,1);
  assert.notEqual(replacement.investment.instance,p.instance);
  assert.equal(a.state.energy_pool,afterRemoval);
  assert.equal(a.state.society.xp,before.society.xp);
  const cash = a.cash;
  assert.equal((await a.cmd(demolish,p,id)).replayed,true);
  assert.equal((await a.cmd(demolish,p)).reason,'quote_changed');
  await a.sync();
  assert.equal(a.cash,cash);
  assert.deepEqual(a.state.buildings.find(x=>x.slot===0),replacement);
  assert.equal((await ledger(a)).length,1);
  const next=(await client(a.state,pid)).confirmation;
  const double = await Promise.all([a.cmd(demolish,next),a.cmd(demolish,next)]);
  assert.equal(double.filter(x=>x.accepted).length,1);
  assert.equal((await ledger(a)).length,2);
  assert.equal(plot().level,4);

  // Dernier site, réserve pleine. Aucune restitution d'énergie au redémarrage
  // ni lors de la reconstruction. Le crédit reste en Ducats uniquement.
  await a.sync();
  const last = await client(a.state,pid,1);
  const energyBefore = a.state.energy_pool, cashBefore = a.cash;
  assert.equal(last.quote.reason,'');
  assert.ok(energyBefore>0);
  assert.equal(last.quote.energy_lost_milli,energyBefore);
  const lastId = newId();
  f.svc.world.hooks = {beforeCommit: async()=>{throw new Error('Panne de recette');}};
  assert.equal((await a.cmd(demolish,last.confirmation,lastId)).error,'persistence_failed');
  f.svc.world.hooks = null;
  await a.sync();
  assert.equal(a.state.energy_pool,energyBefore);
  assert.equal(a.cash,cashBefore);
  assert.equal(a.state.buildings.length,1);
  assertOk(await a.cmd(demolish,last.confirmation,lastId));
  await f.restart({engine:true});
  await a.login(); await a.sync();
  assert.equal(a.state.buildings.length,0);
  assert.equal(a.state.energy_pool,0);
  assert.equal(a.state.energy_capacity,0);
  assert.equal(a.cash,cashBefore+last.quote.refund);
  assert.equal((await a.cmd(demolish,last.confirmation,lastId)).replayed,true);
  const rows = await ledger(a);
  assert.equal(rows.length,3);
  assert.equal(rows.find(r=>r.details.instance===last.quote.instance).details.energy_lost_milli,energyBefore);
  const fresh = {action:'BuildBuilding',parcel_id:pid,slot:1,building_id:'field_wheat'};
  await ok('BuildBuilding',(await client(a.state,pid,1,false,fresh)).work);
  assert.equal(a.state.energy_pool,0);
  assert.equal(a.state.energy_capacity,100000);
});

test('EW-071 · historique PostgreSQL figé, service, taux nul, redémarrage et ancien ordre',async t=>{
  const {f,admin,a,pid,ok,advance,plot,land,build,ledger,reload} = await setup(t);
  await land(4);
  const initial = a.cash;
  await build();
  const paid = initial-a.cash;
  await build(1);
  const service = {action:'UpgradeHq',kind:'warehouse',parcel_id:pid,slot:0,enterprise_id:a.state.owners[pid]};
  const install = async()=>{
    const r=await ok('UpgradeHq',(await client(a.state,pid,0,true,service)).work);
    assert.equal((await client(a.state,pid,0,true)).quote.reason,'upgrading');
    await advance(plot().services.warehouse.upgrade_left);
    return r.events.find(e=>e.type==='HqUpgradeStarted').payload.cost;
  };
  const hqCost=await install();
  const snapshot = () => f.sql('SELECT extra,version FROM holdings WHERE id=$1',[a.holdingId]).then(r=>r[0]);
  const {extra} = await snapshot();
  delete extra.investment_schema;
  for (const building of extra.buildings) delete building.investment;
  delete extra.parcel_development[pid].services.warehouse.investment;
  delete extra.society.site_progress;
  // Anciennes lignes sans identifiant d'instance ni emplacement.
  await f.sql("UPDATE cash_entries SET details=details-'instance'-'kind'-'slot' WHERE holding_id=$1",[a.holdingId]);
  await f.sql('UPDATE holdings SET extra=$2 WHERE id=$1',[a.holdingId,extra]);
  await reload();
  const first = await snapshot();
  assert.equal(first.extra.investment_schema,1);
  for(const building of first.extra.buildings)
    assert.deepEqual(building.investment.levels[1],{cents:paid,source:'history'},'reçus de deux exemplaires identiques');
  assert.equal(first.extra.investment_receipts,undefined);
  assert.deepEqual(first.extra.parcel_development[pid].services.warehouse.investment.levels[1],{cents:hqCost,source:'history'});
  assert.equal(first.extra.investment_history,undefined);
  await reload();
  assert.deepEqual(await snapshot(),first,'deuxième lecture sans nouvelle écriture');
  await a.sync();
  const initialQuote = (await client(a.state,pid,0,true));
  assert.equal(initialQuote.quote.refund,Math.floor(hqCost/2));
  const {base} = await admin.get('data/economy');
  await admin.publish('economy','world',{...base.economy,demolition_percent:0});
  assert.equal((await a.cmd(demolish,initialQuote.confirmation)).reason,'quote_changed');
  await a.sync();
  const {confirmation,quote:q}=(await client(a.state,pid,0,true));
  assert.equal(q.refund,0);
  const cash = a.cash, capacity = a.state.storage_capacity, energy = a.state.energy_pool;
  // Sur le vrai RemoteAuthority, perdre la première lecture après succès.
  const move = await client(a.state,pid,0,true,undefined,{url:f.svc.base,user:a.name});
  assert.equal(move.accepted,true);
  assert.equal(move.replayed,true);
  assert.equal(move.empty,true,'le rappel de succès doit voir le nouvel état');
  await a.sync();
  assert.equal(a.cash,cash);
  assert.equal(a.state.energy_pool,energy);
  assert.equal(a.state.buildings.length,2);
  assert.ok(a.state.storage_capacity<capacity);
  assert.equal(plot().services.warehouse,undefined);
  const rows=await ledger(a);
  assert.equal(rows.length,1);
  assert.equal(rows[0].net,0);
  const xp=a.state.society.xp;
  await install();
  assert.equal(a.state.storage_capacity,capacity);
  assert.equal(a.state.society.xp,xp);
  const replacement=plot().services.warehouse.investment;
  assert.notEqual(replacement.instance,confirmation.instance);
  await f.restart();
  assert.equal((await a.cmd(demolish,confirmation,move.sentId)).replayed,true);
  assert.equal((await a.cmd(demolish,confirmation)).reason,'quote_changed');
  await a.sync();
  assert.deepEqual(plot().services.warehouse.investment,replacement);
  assert.equal((await ledger(a)).length,1);
  await admin.publish('economy','world',base.economy,1,{},0);
  await a.sync();
  assert.equal((await client(a.state,pid,0,true)).quote.refund,Math.floor(hqCost/2));
});

test('EW-071 · vente concurrente et base reprise chez l’acquéreur sans le prix du terrain',async t=>{
  const {f,admin,a,b,pid,ok,advance,plot,land,build,ledger} = await setup(t);
  await land(3);
  const initial = a.cash;
  await build();
  const construction = initial-a.cash;
  const service = {action:'UpgradeHq',kind:'management',parcel_id:pid,slot:0,enterprise_id:a.state.owners[pid]};
  const hq=await ok('UpgradeHq',(await client(a.state,pid,0,true,service)).work);
  const servicePrice=hq.events.find(e=>e.type==='HqUpgradeStarted').payload.cost;
  await advance(plot().services.management.upgrade_left);
  const {base} = await admin.get('data/economy');
  await admin.publish('economy','world',{...base.economy,demolition_percent:100,energy_speed:0,'cost:field_wheat':construction*2});
  await a.sync();
  const proposal = async () => (await client(a.state,pid,0,true));
  const salePayload = sale => ({parcel_id:pid,price_cents:50000,confirmed:true,quote:sale.quote});
  const pre=await proposal();
  assert.equal(pre.sale.reason,'');
  const [sale,remove] = await Promise.all([a.cmd('PublishParcelSale',salePayload(pre.sale)),a.cmd(demolish,pre.confirmation)]);
  assert.equal([sale,remove].filter(x=>x.accepted).length,1);
  // Si le retrait a obtenu le verrou en premier, réinstaller et proposer le nouveau lot.
  if(remove.accepted){
    await a.sync();
    await ok('UpgradeHq',(await client(a.state,pid,0,true,service)).work);
    await advance(plot().services.management.upgrade_left);
    await ok('PublishParcelSale',salePayload((await proposal()).sale));
  }
  assert.equal((await a.cmd(demolish,pre.confirmation)).reason,'parcel_for_sale');
  await b.sync();
  const lot = Object.values(b.state.world_sales).find(x=>x.pid===pid);
  assert.ok(!JSON.stringify(lot).includes('investment'));
  await ok('BidParcelSale',{sale_id:lot.id,version:lot.version,parcel_id:pid,last_bid_cents:0,minimum_cents:lot.start,bid_cents:lot.start,pricing:2},b);
  await advance(25);
  await f.restart();
  await b.sync();
  assert.ok(b.state.owners[pid]);
  assert.equal((await a.cmd(demolish,pre.confirmation)).reason,'parcel_not_owned');
  const pad=(await client(b.state,pid,0,true));
  assert.equal(pad.quote.refund,servicePrice);
  await ok(demolish,pad.confirmation,b);
  const building=(await client(b.state,pid));
  assert.equal(building.quote.construction,construction);
  assert.equal(building.quote.refund,construction);
  await ok(demolish,building.confirmation,b);
  assert.deepEqual((await ledger(b)).map(row=>row.net),[servicePrice,construction]);
  assert.equal(b.state.buildings.length,0);
  assert.equal(b.state.parcel_development[pid].level,3);
  assert.ok(b.state.owners[pid]);
});

test('EW-072 · remplacement atomique, refus concurrent et reprise du reçu net', async t => {
  const {f, a, build, pid, ledger} = await setup(t);
  await build(0,'orchard');
  const before = a.cash, previous = a.state.buildings[0].investment.instance;
  const {quote:q, confirmation:p} = await client(a.state,pid,0,false,undefined,undefined,'field_wheat');
  assert.equal(q.reason,'');
  assert.equal(q.net, -40000);
  assert.equal((await a.cmd(demolish,{...p, new_cost:0})).error,'bad_payload');
  assert.equal((await a.cmd(demolish,{...p,replacement:'orchard'})).reason,'quote_changed');
  f.svc.world.hooks = {beforeCommit: async()=>{ throw new Error('D03'); }};
  assert.equal((await a.cmd(demolish,p)).error,'persistence_failed');
  f.svc.world.hooks = null;
  await a.sync();
  assert.equal(a.cash,before);
  assert.equal(a.state.buildings[0].investment.instance,previous);
  const ids = [newId(), newId()];
  const replies = await Promise.all(ids.map(id => a.cmd(demolish,p,id)));
  assert.equal(replies.filter(x=>x.accepted).length,1);
  await f.restart({engine:true});
  await a.login(); await a.sync();
  assert.equal((await a.cmd(demolish,p,ids[replies.findIndex(x=>x.accepted)])).replayed,true);
  assert.equal(a.cash,before+q.net);
  assert.equal(a.state.buildings.length,1);
  assert.equal(a.state.buildings[0].type,'field_wheat');
  assert.notEqual(a.state.buildings[0].investment.instance,previous);
  const entries = await ledger(a);
  assert.equal(entries.length,1);
  assert.equal(entries[0].details.new_instance,a.state.buildings[0].investment.instance);
  assert.equal(entries[0].net,q.net);
});

test('EW-072 · centrale sur parcelle pleine et nouveau chantier de service', async t => {
  const {f,a,ok,advance,plot,land,build,pid,ledger} = await setup(t);
  await land(3);
  await build();
  const warehouse = {action:'UpgradeHq',kind:'warehouse',parcel_id:pid,slot:0,enterprise_id:a.state.owners[pid]};
  await ok('UpgradeHq',(await client(a.state,pid,0,true,warehouse)).work);
  await advance(plot().services.warehouse.upgrade_left);
  const replace = async (service,kind) => {
    const {quote:q,confirmation:p} = await client(a.state,pid,0,service,undefined,undefined,kind);
    assert.equal(q.reason,'',q.message);
    const before = a.cash;
    await ok(demolish,p);
    assert.equal(a.cash,before+q.net);
    return q;
  };
  const solar = await replace(false,'solar_plant');
  assert.equal(solar.work.cost,320000);
  assert.equal(a.state.energy_pool,0);
  assert.equal(a.state.buildings.length,1);
  assert.equal(a.state.buildings[0].type,'solar_plant');
  const service = await replace(true,'management');
  await f.restart({engine:true});
  await a.login(); await a.sync();
  assert.equal(plot().services.warehouse,undefined);
  assert.equal(plot().services.management.slot,0);
  assert.equal(plot().services.management.upgrade_to,1);
  assert.equal(plot().services.management.investment.levels['1'].cents,service.work.cost);
  assert.deepEqual((await ledger(a)).map(row=>row.net),[solar.net,service.net]);
});
