import test from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { installAtlas } from '../src/atlas.js';
import { migrate } from '../src/migrate.js';
import { startDb } from './helpers/stack.js';

const read = file => JSON.parse(readFileSync(new URL('../../empire/atlas/' + file, import.meta.url)));
const {regions} = read('monde.json');
const names = read('noms.json');
const reserve = read('retrait.json');
const catalog = regions.flatMap(r => [...r.plots, ...reserve[r.id].plots].map(p =>
  ({id: p.id, region: r.id, lon: p.lon, lat: p.lat, name: names[p.id].name})));

test('réduction régionale des mondes neufs, v1 et v2 avec propriétés et enchères', async () => {
  const db = await startDb();
  const pool = new pg.Pool({connectionString: db.url});
  const closed = [];
  pool.on('connect', client => closed.push(new Promise(resolve => client.once('end', resolve))));
  const geography = async () => (await pool.query(`SELECT parcel_id AS id, region, longitude AS lon,
    latitude AS lat, name FROM world_parcels WHERE world_id=9 ORDER BY parcel_id`)).rows;
  const seed = async rows => {
    await pool.query('UPDATE worlds SET retired_parcels=NULL WHERE id=9');
    await pool.query(`INSERT INTO world_parcels(world_id,parcel_id,region,longitude,latitude,name)
      SELECT 9,p.* FROM jsonb_to_recordset($1::jsonb) AS p(id int,region text,lon float8,lat float8,name text)
      ON CONFLICT(world_id,parcel_id) DO UPDATE SET region=EXCLUDED.region,longitude=EXCLUDED.longitude,
        latitude=EXCLUDED.latitude,name=EXCLUDED.name`, [JSON.stringify(rows)]);
  };
  let checks = 0;
  const install = () => installAtlas(pool, 9, async () => { checks++; });
  try {
    await migrate(db.url);
    await pool.query("INSERT INTO worlds (id,code,seed,epoch_ms,tick_ms) VALUES (9,'atlas',2026,0,1000)");
    const account = (await pool.query("INSERT INTO accounts (username,username_key,password_hash) VALUES ('Atlas','atlas','fixture') RETURNING id")).rows[0];
    const holding = (await pool.query('INSERT INTO holdings(world_id,account_id,cash_cents) VALUES (9,$1,90000) RETURNING id', [account.id])).rows[0];
    await assert.rejects(installAtlas(pool, 9, async () => { throw Error('Collision 570'); }), /570/);
    assert.deepEqual(await geography(), []);
    assert.equal((await pool.query('SELECT retired_parcels FROM worlds WHERE id=9')).rows[0].retired_parcels, null);
    const [fresh, retry] = await Promise.all([install(), install()]);
    assert.equal(checks, 1);
    assert.deepEqual(fresh, retry);
    assert.equal(fresh.parcel_count, 4200);
    const defaultIds = regions.flatMap(r => r.plots.map(p => p.id)).sort((a,b) => a-b);
    assert.deepEqual((await geography()).map(p => p.id), defaultIds);

    // Deux sites retirés par défaut de la même région : un titre et une mise séquestrée.
    const r = regions.find(r => reserve[r.id].plots.some(p => ['A','S'].includes(p.rarity)));
    const auction = reserve[r.id].plots.find(p => ['A','S'].includes(p.rarity)).id;
    const owned = reserve[r.id].plots.find(p => p.id !== auction).id;
    const extra = {society: {land_bids: {[auction]: {total: 1300000, end_ms: 4102444800000}}}};
    await pool.query('UPDATE holdings SET extra=$1 WHERE id=$2', [extra, holding.id]);
    await pool.query("INSERT INTO enterprises(world_id,holding_id,id,name,family) VALUES (9,$1,1,'Atlas','agriculture')", [holding.id]);
    await pool.query('INSERT INTO parcel_owners(world_id,parcel_id,holding_id,enterprise_id) VALUES (9,$1,$2,1)', [owned, holding.id]);
    const original = (await pool.query('TABLE holdings')).rows;
    const v1 = JSON.parse(gunzipSync(readFileSync(new URL('../src/atlas-v1.json.gz', import.meta.url))));
    const legacy = idx => v1.map((p,i) => ({id:i+1, region:p[idx], lon:p[2], lat:p[3], name:p[4]}));
    let plan;
    for (const previous of [legacy(0), legacy(1), catalog]) {
      await seed(previous);
      const current = await install();
      if (plan) assert.deepEqual(current, plan);
      plan = current;
      assert.equal(current.parcel_count, 4200);
      const retired = new Set(current.retired);
      assert.deepEqual(await geography(), catalog.filter(p => !retired.has(p.id)).sort((a,b) => a.id-b.id));
      for (const region of regions) {
        const order = reserve[region.id].retire_first;
        assert.equal(order.filter(id => !retired.has(id)).length, region.count);
      }
      assert.deepEqual(fresh.retired.filter(id => !retired.has(id)).sort((a,b) => a-b), [owned,auction].sort((a,b) => a-b));
      assert.deepEqual((await pool.query('SELECT parcel_id FROM parcel_owners')).rows, [{parcel_id:owned}]);
      assert.deepEqual((await pool.query('TABLE holdings')).rows, original);
    }
    await pool.query("UPDATE holdings SET extra='{}'");
    await pool.query('DELETE FROM parcel_owners');
    assert.deepEqual(await install(), plan);
    const before = await geography();
    await pool.query('UPDATE world_parcels SET longitude=longitude+1 WHERE parcel_id=570');
    await assert.rejects(install(), /570/);
    assert.equal((await geography()).length, before.length);

    // Une région pleine garde tous ses sites engagés et ne retire rien aux autres régions.
    await seed(catalog);
    const all = reserve[r.id].retire_first;
    await pool.query('INSERT INTO parcel_owners(world_id,parcel_id,holding_id,enterprise_id) SELECT 9,id,$1,1 FROM unnest($2::int[]) AS id', [holding.id, all.slice(1)]);
    const saturated = await install();
    assert.equal(saturated.parcel_count, 4200 + all.length - 1 - r.count);
    assert.deepEqual(saturated.retired.filter(id => all.includes(id)), [all[0]]);
    for (const region of regions.filter(region => region.id !== r.id)) {
      const ids = reserve[region.id].retire_first;
      assert.equal(ids.filter(id => !saturated.retired.includes(id)).length, region.count);
    }
  } finally {
    await pool.end();
    await Promise.all(closed);
    await db.stop();
  }
});
