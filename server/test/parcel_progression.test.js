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
  const incompatible = await a.http('POST','/v1/commands',{ protocol:1, command_id:newId(), type:'AcquireParcel',payload:purchaseQuote(B,1) });
  assert.equal(incompatible.status,409);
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
  const land = async target => {
    await a.sync(-1);
    const before = a.cash, price = 50000 * target * (target - 1);
    const id = newId(), args = {parcel_id:A, epoch:a.state.parcel_development[A].epoch, target, cost:price};
    assertOk(await a.cmd('UpgradeParcel', args, id), 'chantier terrain');
    assert.equal((await a.cmd('UpgradeParcel', args, id)).replayed,true);
    await a.sync(-1);
    assert.equal(a.cash,before-price);
    const hours = a.state.parcel_development[A].upgrade_left;
    await advance(hours-1);
    if ([4,7].includes(target)) await checkLock(A,target === 4 ? 1 : 2);
    await advance(1);
    await a.sync(-1);
    assert.equal(a.state.parcel_development[A].level,target);
  };
  await advance(await upgrade(first));
  await checkLock(A,1);
  for (const n of [2,3,4]) await land(n);
  await checkLock(B,1);
  assertOk(await build(A,1),'deuxième verger');
  await a.sync();
  const second=a.state.buildings[1].id;
  for (const n of [5,6,7]) await land(n);
  assertOk(await build(A,2),'troisième verger');
  await a.sync();
  const third = a.state.buildings[2].id;
  assertOk(await a.cmd('AssignEmployee',{employee_id:1000000,building_id:third}),'équipe historique');
  assertOk(await a.cmd('StartProduction',{parcel_id:A,building_id:third,line:0,recipe:0,count:20}),'ordre historique');
  await a.sync();
  const saved=structuredClone(a.state.buildings[2]);
  const team=structuredClone(a.state.employees);
  await assert.rejects(sql("UPDATE holdings SET extra=extra-'parcel_schema' WHERE id=$1",[a.holdingId]), {code:'23514'});
  await reload();
  const reconnected=new Player(svc.base,'DeuxParcelles');
  await reconnected.login(); await reconnected.sync();
  assert.equal(reconnected.state.parcel_development[A].level,7);
  assert.equal(reconnected.state.parcel_development[B].level,1);
  assert.deepEqual(reconnected.state.buildings[2],saved);
  assert.deepEqual(reconnected.state.employees,team);
  assert.ok(saved.lines[0].queue.length);
  assert.equal((await build(A,2)).reason,'parcel_built');
  await checkLock(B,1);

  // EW-006 : la seconde activité et le chantier de gestion partagent un terrain,
  // tandis que la production du troisième bâtiment reste un ordre ordinaire.
  const hours = await upgrade(second);
  assertOk(await a.cmd('UpgradeHq', { enterprise_id: a.state.owners[A], kind: 'warehouse', epoch:a.state.parcel_development[A].epoch, target: 1, parcel_id: A, slot: 0 }), 'entrepôt sur A');
  const session = new Player(svc.base, 'DeuxParcelles');
  await session.login();
  await session.sync();
  const hq = session.state.parcel_development[A].services.warehouse;
  assert.equal(hq.slot, 0);
  assert.equal(hq.upgrade_to, 1);
  assert.equal(session.state.buildings.find(b => b.id === second).upgrade_left, hours);
  assert.equal((await session.http('POST', '/v1/auth/logout')).status, 200);
  await advance(Math.max(hours, hq.upgrade_left));
  await reload();
  await session.login();
  await session.sync(-1);
  assert.equal(session.state.buildings.find(b => b.id === second).upgrade_to, 0);
  assert.equal(session.state.parcel_development[A].services.warehouse.upgrade_to, 0);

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
