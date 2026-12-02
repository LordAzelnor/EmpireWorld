import test from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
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
