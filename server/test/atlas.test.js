import test from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { installAtlas } from '../src/atlas.js';
import { migrate } from '../src/migrate.js';
import { startDb } from './helpers/stack.js';

test('registre historique : collision sans écriture, reprise et second passage', async () => {
  const db = await startDb();
  const pool = new pg.Pool({ connectionString: db.url });
  // pg-pool peut terminer avant la fermeture effective de ses deux sockets inactives.
  const closed = [];
  pool.on('connect', client => closed.push(new Promise(resolve => client.once('end',resolve))));
  try {
    await migrate(db.url);
    await pool.query("INSERT INTO worlds (id,code,seed,epoch_ms,tick_ms) VALUES (9,'atlas',2026,0,1000)");
    const account = await pool.query("INSERT INTO accounts (username,username_key,password_hash) VALUES ('Atlas','atlas','fixture') RETURNING id");
    await pool.query("INSERT INTO holdings(world_id,account_id,cash_cents,extra) VALUES (9,$1,90000,$2)", [account.rows[0].id, { history: ['original'] }]);
    const original = (await pool.query('TABLE holdings')).rows;
    const count = async () => Number((await pool.query('SELECT count(*) FROM world_parcels')).rows[0].count);
    await assert.rejects(installAtlas(pool, 9, async () => { throw Error('Collision de la parcelle 570'); }), /570/);
    assert.equal(await count(), 0);
    let checks = 0;
    const validate = async () => { checks++; };
    await Promise.all([installAtlas(pool, 9, validate), installAtlas(pool, 9, validate)]);
    assert.equal(checks, 1);
    assert.equal(await count(), 5250);
    const { rows } = await pool.query('SELECT name,region FROM world_parcels WHERE world_id=9 AND parcel_id=570');
    assert.deepEqual(rows[0], { name: 'Fonte Boa · Forêt du nord-ouest', region: 'amazonie' });
    assert.equal((await pool.query('SELECT COUNT(DISTINCT region)::int AS n FROM world_parcels')).rows[0].n, 32);
    // Deux bases v1 connues, avec les mêmes numéros mais 69 régions différentes.
    const old = JSON.parse(gunzipSync(readFileSync(new URL('../src/atlas-v1.json.gz', import.meta.url))));
    const parcel = old.findIndex(([published, local]) => published !== local) + 1;
    await pool.query("INSERT INTO enterprises(world_id,holding_id,id,name,family) SELECT 9,id,1,'Atlas','agriculture' FROM holdings WHERE world_id=9");
    await pool.query('INSERT INTO parcel_owners(world_id,parcel_id,holding_id,enterprise_id) SELECT 9,$1,id,1 FROM holdings WHERE world_id=9', [parcel]);
    const readGeography = async () => (await pool.query('SELECT * FROM world_parcels WHERE world_id=9 ORDER BY parcel_id')).rows;
    const expected = await readGeography();
    for (const regionIndex of [0, 1]) {
      const rows = old.map((p, i) => ({ id: i+1, region: p[regionIndex], lon:p[2], lat:p[3], name:p[4] }));
      await pool.query(`UPDATE world_parcels w SET region=p.region,longitude=p.lon,latitude=p.lat,name=p.name
        FROM jsonb_to_recordset($1::jsonb) AS p(id integer,region text,lon double precision,lat double precision,name text)
        WHERE w.world_id=9 AND w.parcel_id=p.id`, [JSON.stringify(rows)]);
      await Promise.all([installAtlas(pool, 9, validate), installAtlas(pool, 9, validate)]);
      assert.deepEqual(await readGeography(), expected);
      assert.equal((await pool.query('SELECT parcel_id FROM parcel_owners WHERE world_id=9')).rows[0].parcel_id, parcel);
    }
    await pool.query('DELETE FROM world_parcels WHERE parcel_id=5250');
    await pool.query('UPDATE world_parcels SET longitude = longitude + 1 WHERE parcel_id=570');
    await assert.rejects(installAtlas(pool, 9, validate), /570/);
    assert.equal(await count(), 5249);
    assert.deepEqual((await pool.query('TABLE holdings')).rows, original);
  } finally {
    await pool.end();
    await Promise.all(closed);
    await db.stop();
  }
});
