import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { tmpdir } from 'node:os';
import { mkdtemp } from 'node:fs/promises';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { GODOT_BIN, PROJECT, freePort, startDb, startGodot, startNode, pickParcels, purchaseQuote, Player, assertOk, rawQuery, waitFor } from './helpers/stack.js';

import { migrateResales } from '../scripts/ew066-resales.js';
import { createPool } from '../src/db.js';

const day = 86400000;
function publish(st, pid) {
  const b = st.buildings.find(b => b.parcel_id === pid);
  const seal = ['resale-v2', pid, st.parcel_development[pid].epoch, st.society.sale_seq ?? 0,
    { level: 1, pads: [], sites: [[b.type, 0, 1]] }, st.employees.filter(e => e.assigned === b.id).map(e => e.id), 1000, 24];
  return { parcel_id: pid, price_cents: 50000, confirmed: true, quote: createHash('sha256').update(JSON.stringify(seal)).digest('hex') };
}
function offer(sale, buyer) {
  return { sale_id: sale.id, version: sale.version, parcel_id: sale.pid, last_bid_cents: sale.bid,
    minimum_cents: sale.bid ? sale.bid * 1.01 : sale.start, bid_cents: sale.bid ? sale.bid * 1.01 : sale.start,
    pricing: 2 };
}

test('enchères · publications, conflits, séquestres, transferts croisés hors ligne et reprise', async t => {
  const db = await startDb();
  let game, svc, otherGame, other;
  t.after(async () => { await other?.stop(); await otherGame?.stop(); await svc?.stop(); await game?.stop(); await db.stop(); });
  const start = async () => {
    game = await startGodot(await freePort());
    svc = await startNode(db.url, game.port, { tickMs: day, worldId: 1 });
  };
  game = await startGodot(await freePort());
  const [p, q] = await pickParcels(game.port, 'agriculture', 2);
  svc = await startNode(db.url, game.port, { tickMs: day, worldId: 1 });
  const [a,b,c] = ['vendeur','acheteur','temoin'].map(name => new Player(svc.base, name));
  for (const player of [a,b,c]) {
    await player.register();
    assertOk(await player.cmd('FoundSociety', { name: player.name, family:'agriculture' }), 'fondation');
  }
  for (const [player,pid] of [[a,p],[b,q]]) {
    assertOk(await player.cmd('AcquireParcel', purchaseQuote(pid)), 'titre');
    assertOk(await player.cmd('BuildBuilding', { parcel_id:pid, building_id:'field_wheat' }), 'site');
    await player.sync();
    assertOk(await player.cmd('AssignEmployee',{ employee_id:1000000, building_id:player.state.buildings[0].id }), 'employé');
    await player.sync();
    const params = publish(player.state,pid);
    const results = await Promise.all([player.cmd('PublishParcelSale',params), player.cmd('PublishParcelSale',params)]);
    assert.equal(results.filter(x=>x.accepted).length,1,JSON.stringify(results));
    assert.equal((await player.cmd('PublishParcelSale',params,results.find(x=>x.accepted).sentId)).replayed,true);
    await player.sync();
    assert.equal(player.state.employees[0].assigned,0);
  }
  await c.sync();
  const sale = pid => Object.values(c.state.world_sales).find(s=>s.pid===pid);
  const initial = offer(sale(p),c);
  assert.equal((await c.cmd('BidParcelSale',{...initial,pricing:undefined,rank:1,duty_cents:0})).status,409);
  assert.equal((await c.cmd('BidParcelSale',{...initial,bid_cents:50000.1})).status,400);
  assert.equal((await c.cmd('BidParcelSale',{...initial,bid_cents:Number.MAX_SAFE_INTEGER+1})).status,400);
  assert.equal((await c.cmd('BidParcelSale',{...initial,bid_cents:49999})).accepted,false);
  assert.equal((await a.cmd('BidParcelSale',initial)).accepted,false);
  const cash = c.cash;
  const [first,repeat] = await Promise.all([c.cmd('BidParcelSale',initial,'same_command'), c.cmd('BidParcelSale',initial,'same_command')]);
  assertOk(first,'prix de départ'); assertOk(repeat,'réponse perdue');
  assert.equal([first,repeat].filter(x=>x.replayed).length,1);
  await c.sync();
  assert.equal(c.cash,cash-initial.bid_cents);
  assert.equal((await a.cmd('WithdrawParcelSale',{parcel_id:p,sale_id:initial.sale_id,version:2})).accepted,false);
  const counter = offer(sale(p),b);
  assert.equal(counter.bid_cents,50500);
  const res = await Promise.all([b.cmd('BidParcelSale',counter),b.cmd('BidParcelSale',counter)]);
  assert.equal(res.filter(x=>x.accepted).length,1,JSON.stringify(res));
  const recovered = await c.sync();
  assert.equal(c.cash,cash);
  assert.equal(recovered.events.filter(e=>e.type==='ParcelAuctionNotice').length,1);
  assert.equal(sale(p).leader,undefined);
  assert.equal(sale(p).duty,undefined);
  assertOk(await a.cmd('BidParcelSale',offer(sale(q),a)), 'mise inverse');
  otherGame = await startGodot(await freePort());
  other = await startNode(db.url,otherGame.port,{worldId:2,worldCode:'second',tickMs:day});
  const witness = new Player(other.base,'autremonde');
  await witness.register();
  await witness.sync();
  assert.deepEqual(witness.state.world_sales,{});
  assert.equal((await witness.cmd('BidParcelSale',counter)).accepted,false);
  const before = await Promise.all([a,b].map(async x=>{await x.sync();return x.cash;}));
  const state = () => rawQuery(db.url,'SELECT parcel_id,holding_id FROM parcel_owners WHERE world_id=1 ORDER BY parcel_id');
  const titles = await state();
  await svc.stop(); await game.stop();
  // Reconstituer la réserve EW-058 et son journal sur cette base éphémère.
  const pool = createPool(db.url);
  try {
    const id = initial.sale_id;
    const {rows:[buyer]} = await pool.query("SELECT id,extra,cash_cents FROM holdings WHERE world_id=1 AND extra->'society'->'parcel_escrows' ? $1",[id]);
    const soc = buyer.extra.society;
    for (const h of [soc.parcel_escrows[id],soc.parcel_offers[id]]) Object.assign(h,{total:h.bid+1000,rank:2,duty:1000});
    await pool.query('UPDATE holdings SET extra=$2,cash_cents=cash_cents-1000 WHERE world_id=1 AND id=$1',[buyer.id,buyer.extra]);
    await assert.rejects(migrateResales(pool,1,true),/incohérente/);
    await pool.query(`UPDATE cash_entries SET net=net-1000,after_cents=after_cents-1000,
      details=details || '{"fees":1000}'::jsonb WHERE world_id=1 AND holding_id=$1 AND seq=$2`,[buyer.id,soc.parcel_escrows[id].seq]);
    assert.equal((await migrateResales(pool,1)).refundCents,1000);
    assert.equal((await migrateResales(pool,1,true)).refundCents,1000);
    assert.equal((await migrateResales(pool,1,true)).reservations,0);
    const {rows:[reloaded]} = await pool.query('SELECT cash_cents,extra FROM holdings WHERE world_id=1 AND id=$1',[buyer.id]);
    assert.equal(reloaded.cash_cents,buyer.cash_cents);
    assert.equal(reloaded.extra.society.parcel_escrows[id].total,counter.bid_cents);
    assert.equal(reloaded.extra.society.parcel_escrows[id].duty,undefined);
  } finally { await pool.end(); }
  await start();
  for (const x of [a,b,c]) x.base = svc.base;
  await c.sync();
  assert.equal(sale(p).bid,50500);
  assert.equal(sale(p).version,3);
  assert.equal((await b.cmd('BidParcelSale',counter,res.find(x=>x.accepted).sentId)).replayed,true);
  clearInterval(svc.world.timer);
  svc.world.epochMs -= 2*day;
  // Échec d'écriture après le déplacement des titres, avant le commit.
  await rawQuery(db.url,`CREATE FUNCTION refuse_sale() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN IF NEW.kind='ParcelSalesChanged' THEN RAISE EXCEPTION 'panne de recette'; END IF; RETURN NEW; END $$;
    CREATE TRIGGER reject_sale BEFORE INSERT ON events FOR EACH ROW EXECUTE FUNCTION refuse_sale()`);
  await assert.rejects(svc.world.catchUp(),/panne de recette/);
  assert.deepEqual(await state(),titles);
  await rawQuery(db.url,'DROP TRIGGER reject_sale ON events');
  await svc.world.catchUp();
  // Les ventes viennent d'être relues en base : le monde doit continuer d'avancer après leur clôture.
  svc.world.epochMs -= 3*svc.world.tickMs;
  await svc.world.catchUp();
  assert.equal(svc.world.tick,svc.world.currentTick());
  assert.deepEqual((await rawQuery(db.url,"SELECT extra->'society'->'parcel_sales' AS s FROM holdings WHERE extra->'society'->'parcel_sales' <> '{}'")),[]);
  for (const [x,pid,index,paid] of [[a,q,0,50500],[b,p,1,50000]]) {
    await x.sync();
    assert.equal(x.cash,before[index]+paid);
    assert.deepEqual(Object.keys(x.state.owners),[String(pid)]);
    assert.equal(x.state.buildings[0].parcel_id,pid);
    assert.deepEqual(x.state.society.parcel_escrows,{});
    assert.equal(x.state.buildings[0].lines[0].queue.length,0);
    assert.equal(x.state.employees[0].assigned,0);
  }
  assert.equal((await rawQuery(db.url,"SELECT * FROM cash_entries WHERE reason='Acquisition aux enchères'")).length,2);
  assert.equal((await rawQuery(db.url,"SELECT * FROM events WHERE kind='ParcelOwnerChanged' AND payload->>'holding_id'='0'")).length,0);
  await svc.stop(); await game.stop(); await start();
  c.base=svc.base;
  await c.sync();
  assert.equal(sale(p).status,'sold');
  const recoveredNotices = (await c.sync(-1)).state.auction_notices;
  assert.equal(recoveredNotices.filter(x => x.id===initial.sale_id && x.title==='Offre dépassée').length,1);
  assert.equal((await rawQuery(db.url,"SELECT * FROM cash_entries WHERE reason='Vente de parcelle'")).length,2);
});

test('enchères · courses entre acheteurs et retrait concurrent, diffusion uniquement après validation', async t => {
  const db = await startDb();
  const game = await startGodot(await freePort());
  let svc;
  const [pid] = await pickParcels(game.port,'agriculture',1);
  svc = await startNode(db.url,game.port,{tickMs:day});
  const [a,b,c] = ['vendeur','acheteur','temoin'].map(name=>new Player(svc.base,name));
  t.after(async () => { for (const p of [a,b,c]) p.closeWs(); await svc.stop(); await game.stop(); await db.stop(); });
  for (const player of [a,b,c]) {
    await player.register();
    assertOk(await player.cmd('FoundSociety',{name:player.name,family:'agriculture'}),'fondation');
    await player.sync();
  }
  assertOk(await a.cmd('AcquireParcel',purchaseQuote(pid)),'achat');
  assertOk(await a.cmd('BuildBuilding',{parcel_id:pid,building_id:'field_wheat'}),'chantier');
  await a.sync();
  await c.connectWs();
  const first = publish(a.state,pid);
  assertOk(await a.cmd('PublishParcelSale',first),'première vente');
  await waitFor(()=>Object.keys(c.state.world_sales).length===1);
  const old = Object.values(c.state.world_sales)[0];
  const withdraw = {parcel_id:pid,sale_id:old.id,version:old.version};
  const expired = offer(old,b);
  assertOk(await a.cmd('WithdrawParcelSale',withdraw),'retrait autorisé');
  await a.sync();
  assertOk(await a.cmd('PublishParcelSale',publish(a.state,pid)),'nouvelle vente');
  await waitFor(()=>Object.values(c.state.world_sales).some(x=>x.id!==old.id));
  const sale = Object.values(c.state.world_sales)[0];
  assert.notEqual(sale.id,old.id);
  assert.equal((await b.cmd('BidParcelSale',expired)).accepted,false);
  const funds = b.cash + c.cash;
  const payload = offer(sale,b);
  const results = await Promise.all([
    b.cmd('BidParcelSale',payload), c.cmd('BidParcelSale',payload),
    a.cmd('WithdrawParcelSale',{...withdraw,sale_id:sale.id})
  ]);
  assert.equal(results.filter(x=>x.accepted).length,1);
  await Promise.all([a.sync(),b.sync(),c.sync()]);
  if (results[2].accepted) {
    assert.equal(b.cash+c.cash,funds);
    assert.deepEqual(c.state.world_sales,{});
  } else {
    assert.equal(b.cash+c.cash,funds-payload.bid_cents);
    const entries = await rawQuery(db.url,"SELECT * FROM cash_entries WHERE details->>'sale_id'=$1",[sale.id]);
    assert.equal(entries.length,1);
    assert.equal(c.state.world_sales[sale.id].count,1);
    assert.equal(a.state.world_sales[sale.id].count,1);
    assert.equal(c.state.world_sales[sale.id].leader,undefined);
    assert.equal(c.state.world_sales[sale.id].lot.employees,undefined);
    assert.equal(c.state.world_sales[sale.id].lot.stocks,undefined);
  }
  assert.ok(c.updates.every(update=>update.state.world_owners[pid].holding===a.holdingId));
});

if (process.env.AUCTION_UI === '1') test('enchères · clients graphiques reliés au monde local', async t => {
  const db = await startDb();
  const game = await startGodot(await freePort());
  let svc;
  t.after(async () => { await svc?.stop(); await game.stop(); await db.stop(); });
  const [pid] = await pickParcels(game.port,'agriculture',1);
  svc = await startNode(db.url,game.port,{tickMs:3600000});
  const [a,b] = ['vendeur','acheteur'].map(name=>new Player(svc.base,name));
  for (const player of [a,b]) {
    await player.register();
    assertOk(await player.cmd('FoundSociety',{name:player.name,family:'agriculture'}),'fondation');
  }
  assertOk(await a.cmd('AcquireParcel',purchaseQuote(pid)),'achat');
  assertOk(await a.cmd('BuildBuilding',{parcel_id:pid,building_id:'field_wheat'}),'chantier');
  for (const [player,size] of [[a,'1440x900'],[b,'844x390']]) {
    const data = await mkdtemp(path.join(tmpdir(),'ew-auction-ui-'));
    const { stdout } = await promisify(execFile)(GODOT_BIN, [
      '--path',PROJECT,'--rendering-method','gl_compatibility','--resolution',size,
      '--script','res://empire/tests/run_auction_ui_tests.gd','--','--server',svc.base,
      '--user',player.name,'--password','motdepasse-test','--plot',String(pid),...(player===a ? ['--publish'] : []),
    ],{windowsHide:true,timeout:65000,env:{...process.env,XDG_DATA_HOME:data,APPDATA:data,LOCALAPPDATA:data}});
    assert.match(stdout,/erreurs 0/);
    await player.sync();
    const sale = Object.values(player.state.world_sales)[0];
    assert.equal(sale.pid,pid);
    assert.equal(sale.start,50000);
    assert.equal(sale.lead,player===b);
  }
  await a.sync();
  assert.equal(Object.values(a.state.world_sales)[0].bid,50000);
  const flow = await b.http('GET','/v1/finance/transactions');
  assert.equal(flow.entries.filter(e=>e.reason==='Réservation d’enchère').length,1);
});
