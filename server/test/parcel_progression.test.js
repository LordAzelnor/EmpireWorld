import test from 'node:test';
import assert from 'node:assert/strict';
import { purchaseQuote, startDb, startGodot, startNode, freePort, Player, assertOk, newId } from './helpers/stack.js';

test('EW-002 : seuils locaux, travaux, devis et reprise PostgreSQL', async t => {
  const db = await startDb();
  const godot = await startGodot(await freePort());
  const svc = await startNode(db.url, godot.port, { tickMs: 3600000 });
  t.after(async () => { await svc.stop(); await godot.stop(); await db.stop(); });
  const a = new Player(svc.base, 'DeuxParcelles');
  await a.register();
  assertOk(await a.cmd('FoundSociety', { name: 'Deux parcelles', family: 'agriculture' }), 'fondation');
  const reload = () => svc.world.mutex.run(() => svc.world.reloadAll());
  const sql = (q, args) => svc.pool.query(q, args);
  await sql('UPDATE holdings SET level=15, cash_cents=500000000 WHERE id=$1', [a.holdingId]);
  await reload();
  const A = 570, B = 46;
  const buy = async (id, rank) => {
    await a.sync();
    const before = a.cash, terms = purchaseQuote(id, rank), cmdId = newId();
    const result = await a.cmd('AcquireParcel', terms, cmdId);
    assertOk(result, 'achat');
    const acquired = result.events.find(e => e.type === 'ParcelAcquired').payload;
    assert.equal(acquired.rank, rank);
    assert.equal(acquired.price, terms.price_cents);
    assert.equal((await a.cmd('AcquireParcel', terms, cmdId)).replayed, true);
    await a.sync();
    assert.equal(before - a.cash, terms.price_cents);
    t.diagnostic('Parcelle '+id+' · rang '+rank+' · devis/débit '+terms.price_cents+' centimes');
  };
  assert.notEqual(purchaseQuote(A,1).price_cents,purchaseQuote(B,1).price_cents);
  await buy(B, 1);
  assert.equal((await a.cmd('AcquireParcel', purchaseQuote(A, 1))).reason, 'land_price_changed');
  await buy(A, 2);
  const visitor = new Player(svc.base, 'VisiteurAtlas');
  await visitor.register();
  assertOk(await visitor.cmd('FoundSociety', {name:'Visiteur Atlas', family:'agriculture'}), 'seconde société');
  await visitor.sync();
  assert.ok(a.state.owners[A]);
  assert.equal(visitor.state.owners[A], undefined);
  assert.ok(visitor.state.world_owners[A]);
  assertOk(await a.cmd('CedeParcel', {parcel_id:B, price_cents:70000}), 'cession H');
  await buy(B, 2);

  const build = (pid, slot, kind='orchard', id=newId()) => a.cmd('BuildBuilding', {parcel_id:pid,slot,building_id:kind},id);
  const checkLock = async (pid, slot) => assert.equal((await build(pid,slot)).reason,'slot_locked');
  await checkLock(A,1); await checkLock(B,1);
  const id = newId();
  assertOk(await build(A,0,'orchard',id), 'verger');
  assert.equal((await build(A,0,'orchard',id)).replayed,true);
  await a.sync();
  const first = a.state.buildings[0].id;
  // Préparer le dernier niveau avant le seuil. Les chantiers et leur achèvement utilisent les commandes normales.
  const levelSix = async index => {
    await sql("UPDATE holdings SET extra=jsonb_set(extra, $2::text[], '6') WHERE id=$1",
      [a.holdingId,['buildings',String(index),'level']]);
    await reload();
  };
  const advance = async hours => {
    await svc.world.mutex.run(async () => {
      const row = await sql('UPDATE worlds SET epoch_ms=epoch_ms-$1::bigint*tick_ms WHERE id=1 RETURNING epoch_ms',[hours]);
      svc.world.epochMs=row.rows[0].epoch_ms;
    });
    await svc.world.catchUp();
  };
  const upgrade = async building => {
    assertOk(await a.cmd('UpgradeBuilding',{parcel_id:A,building_id:building}),'chantier payé');
    await a.sync();
    return a.state.buildings.find(b=>b.id===building).upgrade_left;
  };
  await levelSix(0);
  let hours=await upgrade(first);
  await advance(hours-1);
  await checkLock(A,1);
  await advance(1);
  await checkLock(B,1);
  assertOk(await build(A,1),'deuxième verger');
  await advance(await upgrade(first));
  await checkLock(A,2);
  await a.sync();
  const second=a.state.buildings[1].id;
  await levelSix(1);
  hours=await upgrade(second);
  await checkLock(A,2);
  await advance(hours);
  assertOk(await build(A,2),'troisième verger');
  await a.sync();
  const third = a.state.buildings[2].id;
  assertOk(await a.cmd('AssignEmployee',{employee_id:1000000,building_id:third}),'équipe historique');
  assertOk(await a.cmd('StartProduction',{parcel_id:A,building_id:third,line:0,recipe:0,count:20}),'ordre historique');
  await a.sync();
  const saved=structuredClone(a.state.buildings[2]);
  const team=structuredClone(a.state.employees);
  await sql("UPDATE holdings SET extra=jsonb_set(jsonb_set(extra-'parcel_tiers','{buildings,0,level}','1'),'{buildings,1,level}','1') WHERE id=$1",[a.holdingId]);
  await reload();
  const reconnected=new Player(svc.base,'DeuxParcelles');
  await reconnected.login(); await reconnected.sync();
  assert.equal(reconnected.state.parcel_tiers[A],3);
  assert.equal(reconnected.state.parcel_tiers[B] ?? 1,1);
  assert.deepEqual(reconnected.state.buildings[2],saved);
  assert.deepEqual(reconnected.state.employees,team);
  assert.ok(saved.lines[0].queue.length);
  assert.equal((await build(A,2)).reason,'parcel_built');
  await checkLock(B,1);

  // EW-006 : la seconde activité et le chantier de gestion partagent un terrain,
  // tandis que la production du troisième bâtiment reste un ordre ordinaire.
  hours = await upgrade(second);
  assertOk(await a.cmd('UpgradeHq', { enterprise_id: a.state.owners[A], kind: 'warehouse', parcel_id: A, slot: 0 }), 'entrepôt sur A');
  const session = new Player(svc.base, 'DeuxParcelles');
  await session.login();
  await session.sync();
  const hq = session.state.enterprises.find(e => e.id === session.state.owners[A]).hq;
  assert.equal(hq.place.warehouse.parcel, A);
  assert.equal(hq.upgrade_kind, 'warehouse');
  assert.equal(session.state.buildings.find(b => b.id === second).upgrade_left, hours);
  assert.equal((await session.http('POST', '/v1/auth/logout')).status, 200);
  await advance(Math.max(hours, hq.upgrade_left));
  await reload();
  await session.login();
  await session.sync(-1);
  assert.equal(session.state.buildings.find(b => b.id === second).upgrade_to, 0);
  assert.equal(session.state.enterprises.find(e => e.id === session.state.owners[A]).hq.upgrade_to, 0);

  // EW-016 : le serveur récupère aussi l'avantage d'une carrière déjà bâtie.
  await buy(1629, 3);
  assertOk(await build(1629, 0, 'quarry'), 'carrière à Tombouctou');
  await a.sync();
  const quarry = a.state.buildings.find(b => b.parcel_id === 1629);
  assert.deepEqual(quarry.effects, {yield:20});
  assertOk(await a.cmd('AssignEmployee',{employee_id:1000000,building_id:quarry.id}), 'équipe de la carrière');
  assertOk(await a.cmd('StartProduction',{parcel_id:1629,building_id:quarry.id,recipe:1,line:0,count:12}), 'extraction');
  const effectsPath = ['buildings', String(a.state.buildings.indexOf(quarry)), 'effects'];
  await sql("UPDATE holdings SET extra=jsonb_set(extra,$2::text[],'{}') WHERE id=$1", [a.holdingId,effectsPath]);
  await reload();
  await reload();
  await advance(12);
  await a.sync(-1);
  assert.deepEqual(a.state.buildings.find(b => b.id === quarry.id).effects, {yield:20});
  assert.equal(a.stock('iron_ore'), 12);
});
