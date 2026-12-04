import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';

const read = file => JSON.parse(readFileSync(new URL('../../empire/atlas/' + file, import.meta.url), 'utf8'));
const names = read('noms.json');
const parcels = read('monde.json').regions.flatMap(region => region.plots.map(p => ({
  parcel_id: p.id, region: region.id, longitude: p.lon, latitude: p.lat, name: names[p.id].name,
})));
if (parcels.length !== 5250 || new Set(parcels.map(p => p.parcel_id)).size !== 5250)
  throw new Error('Registre géographique incomplet');

export const atlasCount = parcels.length;
export const atlasVersion = 2;
const previous = JSON.parse(gunzipSync(readFileSync(new URL('./atlas-v1.json.gz', import.meta.url))));

function matchesPrevious(row) {
  const [publishedRegion, localRegion, longitude, latitude, name] = previous[row.parcel_id - 1];
  return (row.region === publishedRegion || row.region === localRegion) &&
    row.longitude === longitude && row.latitude === latitude && row.name === name;
}

export async function installAtlas(pool, worldId, validateLegacy) {
  const c = await pool.connect();
  try {
    await c.query('BEGIN');
    await c.query('SELECT id FROM worlds WHERE id=$1 FOR UPDATE', [worldId]);
    const known = (await c.query('SELECT parcel_id, region, longitude, latitude, name FROM world_parcels WHERE world_id=$1', [worldId])).rows;
    const existing = new Map(known.map(p => [p.parcel_id, p]));
    const missing = [];
    const relocated = [];
    for (const p of parcels) {
      const row = existing.get(p.parcel_id);
      if (!row) missing.push(p);
      else if (row.region !== p.region || row.longitude !== p.longitude || row.latitude !== p.latitude || row.name !== p.name) {
        if (!matchesPrevious(row)) throw new Error('Collision géographique sur la parcelle ' + p.parcel_id);
        relocated.push(p);
      }
    }
    if (relocated.length)
      await c.query(`UPDATE world_parcels AS w SET region=p.region, longitude=p.longitude, latitude=p.latitude, name=p.name
        FROM jsonb_to_recordset($2::jsonb) AS p(parcel_id integer, region text, longitude double precision, latitude double precision, name text)
        WHERE w.world_id=$1 AND w.parcel_id=p.parcel_id`, [worldId, JSON.stringify(relocated)]);
    if (missing.length) {
      if (!known.length && (await c.query('SELECT 1 FROM holdings WHERE world_id=$1 LIMIT 1', [worldId])).rowCount)
        await validateLegacy();
      const invalid = await c.query('SELECT parcel_id FROM parcel_owners WHERE world_id=$1 AND parcel_id NOT BETWEEN 1 AND 5250 LIMIT 1', [worldId]);
      if (invalid.rowCount) throw new Error('Propriété hors atlas : ' + invalid.rows[0].parcel_id);
      await c.query(`INSERT INTO world_parcels (world_id,parcel_id,region,longitude,latitude,name) SELECT $1, p.* FROM jsonb_to_recordset($2::jsonb)
        AS p(parcel_id integer, region text, longitude double precision, latitude double precision, name text)`, [worldId, JSON.stringify(missing)]);
    }
    await c.query('COMMIT');
  } catch (error) {
    await c.query('ROLLBACK');
    throw error;
  } finally { c.release(); }
}
