import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';

const read = file => JSON.parse(readFileSync(new URL('../../empire/atlas/' + file, import.meta.url), 'utf8'));
const names = read('noms.json');
const atlas = read('monde.json');
const reserve = read('retrait.json');
const parcels = atlas.regions.flatMap(region => region.plots.concat(reserve[region.id].plots).map(p => ({
  parcel_id: p.id, region: region.id, longitude: p.lon, latitude: p.lat, name: names[p.id].name,
})));
if (parcels.length !== 5250 || new Set(parcels.map(p => p.parcel_id)).size !== 5250)
  throw new Error('Registre géographique incomplet');

export const regionNames = Object.fromEntries(atlas.regions.map(r=>[r.id,r.name]));
export const atlasCount = atlas.parcel_count;
export const atlasVersion = 3;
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
    const world = (await c.query('SELECT retired_parcels FROM worlds WHERE id=$1 FOR UPDATE', [worldId])).rows[0];
    const protectedRows = await c.query(`SELECT parcel_id FROM parcel_owners WHERE world_id=$1
      UNION SELECT bid::int FROM holdings h CROSS JOIN LATERAL
        jsonb_object_keys(h.extra #> '{society,land_bids}') AS bids(bid) WHERE h.world_id=$1`, [worldId]);
    const protectedIds = new Set(protectedRows.rows.map(r => r.parcel_id));
    let retired = world.retired_parcels;
    if (retired === null) {
      retired = atlas.regions.flatMap(r => {
        const {retire_first, plots} = reserve[r.id];
        return retire_first.filter(id => !protectedIds.has(id)).slice(0, plots.length);
      });
      await c.query('UPDATE worlds SET retired_parcels=$2::jsonb WHERE id=$1', [worldId, JSON.stringify(retired)]);
    }
    if (!Array.isArray(retired)) throw new Error('Plan de retrait régional invalide');
    const excluded = new Set(retired);
    let accounted = 0;
    for (const {retire_first, plots} of Object.values(reserve)) {
      const removed = retire_first.filter(id => excluded.has(id)).length;
      if (removed > plots.length) throw new Error('Quota de retrait régional dépassé');
      accounted += removed;
    }
    if (accounted !== retired.length) throw new Error('Identifiant de retrait inconnu ou répété');
    for (const id of protectedIds) {
      if (id < 1 || id > parcels.length || excluded.has(id)) throw new Error('Propriété ou enchère hors atlas : ' + id);
    }
    const known = (await c.query('SELECT parcel_id, region, longitude, latitude, name FROM world_parcels WHERE world_id=$1', [worldId])).rows;
    const existing = new Map(known.map(p => [p.parcel_id, p]));
    const missing = [];
    const relocated = [];
    for (const p of parcels) {
      const row = existing.get(p.parcel_id);
      if (!row) {
        if (!excluded.has(p.parcel_id)) missing.push(p);
      } else if (row.region !== p.region || row.longitude !== p.longitude || row.latitude !== p.latitude || row.name !== p.name) {
        if (!matchesPrevious(row)) throw new Error('Collision géographique sur la parcelle ' + p.parcel_id);
        if (!excluded.has(p.parcel_id)) relocated.push(p);
      }
    }
    await c.query('DELETE FROM world_parcels WHERE world_id=$1 AND parcel_id=ANY($2::int[])', [worldId, retired]);
    if (relocated.length)
      await c.query(`UPDATE world_parcels AS w SET region=p.region, longitude=p.longitude, latitude=p.latitude, name=p.name
        FROM jsonb_to_recordset($2::jsonb) AS p(parcel_id integer, region text, longitude double precision, latitude double precision, name text)
        WHERE w.world_id=$1 AND w.parcel_id=p.parcel_id`, [worldId, JSON.stringify(relocated)]);
    if (missing.length) {
      if (!known.length && (await c.query('SELECT 1 FROM holdings WHERE world_id=$1 LIMIT 1', [worldId])).rowCount)
        await validateLegacy();
      await c.query(`INSERT INTO world_parcels (world_id,parcel_id,region,longitude,latitude,name) SELECT $1, p.* FROM jsonb_to_recordset($2::jsonb)
        AS p(parcel_id integer, region text, longitude double precision, latitude double precision, name text)`, [worldId, JSON.stringify(missing)]);
    }
    await c.query('COMMIT');
    return { retired, parcel_count: parcels.length - retired.length };
  } catch (error) {
    await c.query('ROLLBACK');
    throw error;
  } finally { c.release(); }
}
