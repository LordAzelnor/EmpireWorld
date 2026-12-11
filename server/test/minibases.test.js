import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { startDb, freePort, startGodot, startNode, Player, assertOk, parcelOffers, newId } from './helpers/stack.js';

test('Fonte Boa : exploitation mixte, reprise, migration et achat de la 101ᵉ parcelle', async t => {
  const db = await startDb();
  const godot = await startGodot(await freePort());
  const svc = await startNode(db.url, godot.port, { tickMs: 3600000 });
  t.after(async () => { await svc.stop(); await godot.stop(); await db.stop(); });
  const sql = (query, params) => svc.pool.query(query, params);
  const player = new Player(svc.base, 'fonteboa');
  await player.register();
  assertOk(await player.cmd('FoundSociety', { name: 'Fonte Boa', family: 'agriculture' }), 'fondation');
  const hid = player.holdingId;
  // Préconditions d'une partie bien installée. Les bâtiments, stocks et lignes passent par les commandes normales.
  await sql(`UPDATE holdings SET level=30, cash_cents=100000000,
    extra=jsonb_set(extra, '{employees}', (extra->'employees') || jsonb_build_array(((extra->'employees'->0) - 'talent') || '{"id":1000001}'::jsonb))
    WHERE id=$1`, [hid]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  assertOk(await player.cmd('AcquireParcel', {parcel_id:570,price_cents:157467}), 'achat de Fonte Boa');
  // Ancienne exploitation à deux activités de niveau 1, conservée pour la simulation de rendement.
  await sql("UPDATE holdings SET extra=jsonb_set(extra,'{parcel_tiers}','{\"570\":2}'::jsonb) WHERE id=$1",[hid]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  for (const [slot, type] of ['orchard','supermarket'].entries())
    assertOk(await player.cmd('BuildBuilding', { parcel_id:570, slot, building_id:type }), type);
  await player.sync();
  const [orchard, market] = player.state.buildings;
  assert.equal(orchard.slot,0); assert.equal(market.slot,1);
  assert.notEqual(orchard.id, market.id);
  assertOk(await player.cmd('AssignEmployee', { employee_id:1000001, building_id:market.id }), 'équipe du commerce');
  const start = {parcel_id:570, building_id:orchard.id, recipe:0, line:0, count:80, team:[1000000]};
  assert.equal((await player.cmd('StartProduction', {...start, team:[1000001]})).reason, 'employee_busy');
  const launchId = newId();
  const replies = await Promise.all([player.cmd('StartProduction', start, launchId), player.cmd('StartProduction', start, launchId)]);
  for (const reply of replies) assertOk(reply, 'lancement atomique rejouable');
  await player.sync();
  assert.equal(player.state.buildings[0].lines[0].queue.length, 1);
  const talents = player.state.employees.map(e => e.talent);
  assert.notEqual(talents[0].origin, talents[1].origin);
  assert.equal((await player.cmd('StartProduction', {parcel_id:571, building_id:orchard.id, recipe:0, line:0, count:1})).accepted,false);
  const attempts = await Promise.all([0,market.id].map(building_id=>player.cmd('AssignEmployee',{ employee_id:1000000,building_id })));
  for (const rejection of attempts) {
    assert.equal(rejection.reason,'employee_producing');
    assert.match(rejection.detail,/Fonte Boa.*Verger.*Fruit/i);
    assert.match(rejection.detail,/h de jeu/);
  }
  const hour = async () => {
    await svc.world.mutex.run(async () => {
      const row = await sql('UPDATE worlds SET epoch_ms=epoch_ms-tick_ms WHERE id=1 RETURNING epoch_ms');
      svc.world.epochMs = row.rows[0].epoch_ms;
    });
    await svc.world.catchUp();
  };
  await hour();
  await player.sync();
  const harvested = player.stock('fruit');
  assert.ok(harvested >= 5);
  assertOk(await player.cmd('StartSale',{parcel_id:570,building_id:market.id,line:0,product:'fruit',qty:5,unit_cents:80}), 'mise en rayon');
  await player.sync();
  assert.equal(player.stock('fruit'),harvested-5);

  // Simule une archive historique sur le premier bâtiment, à côté du bâtiment déjà migré.
  await sql("UPDATE holdings SET extra=extra #- '{buildings,0,slot}' WHERE id=$1", [hid]);
  const migration = await readFile(new URL('../prisma/migrations/0010_emplacements_activite/migration.sql',import.meta.url),'utf8');
  await sql(migration);
  const archive = async () => (await sql('SELECT extra FROM holdings WHERE id=$1',[hid])).rows[0].extra;
  const once = await archive();
  await sql(migration);
  assert.deepEqual(await archive(),once);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  const second = new Player(svc.base, 'fonteboa');
  await second.login(); await second.sync();
  assert.deepEqual(second.state.buildings, player.state.buildings);
  assert.deepEqual(second.state.employees.map(e=>e.assigned), [orchard.id,market.id]);
  assert.deepEqual(second.state.employees.map(e => e.talent), talents);
  assertOk(await second.cmd('StartProduction', start, launchId), 'reprise après reconnexion');
  assert.equal(second.state.buildings[1].lines[0].sale.left,5);
  const cash = second.cash;
  await hour(); await second.sync();
  assert.ok(second.cash > cash && second.stock('fruit') > harvested-5);
  assert.ok(second.state.buildings[0].lines[0].queue.length > 0);

  for (let h=0;h<24;h++) await hour();
  await second.sync();
  assert.equal(second.state.buildings[0].lines[0].queue.length,0);
  assertOk(await second.cmd('AssignEmployee',{employee_id:1000000,building_id:0}), 'libéré après fin hors ligne');
  await sql("UPDATE holdings SET cash_cents=1000000000000 WHERE id=$1",[hid]);
  // Le nombre total inclut un autre entrepôt de la même société.
  await sql("INSERT INTO enterprises (world_id, holding_id, id, name, family, hq) SELECT world_id,holding_id,2,'Magasins','commerce',hq FROM enterprises WHERE holding_id=$1 AND id=1", [hid]);
  await sql("INSERT INTO parcel_owners (world_id,parcel_id,holding_id,enterprise_id) SELECT 1,parcel_id,$1,2 FROM world_parcels WHERE world_id=1 AND parcel_id<>570 ORDER BY parcel_id LIMIT 99", [hid]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  await player.sync();
  const owned = Object.keys(player.state.owners).map(Number);
  assert.equal(owned.length,100);
  const offers = [];
  for (const family of ['agriculture','commerce']) {
    const offer = await parcelOffers(godot.port,family,1,owned,100);
    offers.push({parcel_id:offer.ids[0], price_cents:offer.prices[0]});
  }
  const make = i => offers[i];
  const ids = [newId(),newId()];
  const before = player.cash;
  const results = await Promise.all(ids.map((id,i)=>player.cmd('AcquireParcel',make(i),id)));
  const winner = results.findIndex(r=>r.accepted);
  assert.notEqual(winner,-1);
  assert.equal(results[1-winner].reason,'land_price_changed');
  assert.equal((await player.cmd('AcquireParcel',make(winner),ids[winner])).replayed,true);
  await player.sync();
  assert.equal(Object.keys(player.state.owners).length,101);
  assert.equal(player.cash,before-offers[winner].price_cents);
  assert.equal(player.state.owners[offers[winner].parcel_id],winner+1);
  const other=1-winner;
  const repriced=await parcelOffers(godot.port,['agriculture','commerce'][other],1,Object.keys(player.state.owners).map(Number),101);
  assert.equal(repriced.ids[0],offers[other].parcel_id);
  assertOk(await player.cmd('AcquireParcel',{parcel_id:repriced.ids[0],price_cents:repriced.prices[0],rank:102}),'acceptation du nouveau rang');
  await player.sync();
  assert.equal(player.state.owners[repriced.ids[0]],other+1);
  assert.equal(player.cash,before-offers[winner].price_cents-repriced.prices[0]);
  const next = await parcelOffers(godot.port,'agriculture',1,Object.keys(player.state.owners).map(Number),102);
  await sql('UPDATE holdings SET cash_cents=1 WHERE id=$1',[hid]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  assert.equal((await player.cmd('AcquireParcel',{parcel_id:next.ids[0], price_cents:next.prices[0]})).reason,'insufficient_funds');
});
