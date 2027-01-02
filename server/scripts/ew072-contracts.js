// EW-072 v1. Maintenance hors ligne. À blanc par défaut, aucune donnée privée dans le rapport.
import { fileURLToPath, pathToFileURL } from 'node:url';
import { isDeepStrictEqual as same } from 'node:util';
import { isAbsolute, relative, sep } from 'node:path';
import { open, readFile } from 'node:fs/promises';
import { createPool, tx } from '../src/db.js';

const schema = 'EW-072/contracts/1';
const live = d => ['proposed','active'].includes(d.status);
const expiry = d => d.expires_ms ?? ((d.expires ?? Infinity) * 3600000);
const facts = ['product','qty','unit_cents','recurrence','delivered','fails'];
const validId = n => Number.isSafeInteger(n) && n > 0;
const ref = (id, d) => id + '/' + d.id;
const peer = d => d.peer_id + '/' + d.peer_deal;
const fields = s => Object.fromEntries(['deals','next_deal_id'].filter(k=>Object.hasOwn(s,k)).map(k=>[k,s[k]]));

export function planContracts(rows, tick) {
  const issues = [], byId = new Map(), index = new Map(), claims = new Map();
  const note = (kind,id,d) => issues.push({ kind, holding:id, deal:d.id, status:d.status });
  function isolate(id,d,why) {
    if (d.review) return;
    note(why,id,d);
    d.review = why;
  }
  for (const row of rows) {
    const {id} = row;
    const before = fields(row.society ?? {}), after = structuredClone(before);
    const entry = { id, before, after, version:row.version, name:row.name, time:tick*3600000+(row.phase ?? 0) };
    byId.set(id,entry);
    after.deals = (after.deals ?? []).filter(d => {
      if (!validId(d?.id)) throw Error('Identifiant de contrat illisible, société ' + id);
      const key = ref(id,d), existing = index.get(key);
      if (existing && same(existing,d)) { note('duplicate',id,d); return false; }
      if (existing) {
        isolate(id,d,'conflict');
        isolate(id,existing,'conflict');
      } else index.set(key,d);
      return true;
    });
    for (const d of after.deals) {
      if (d.peer_id && live(d)) claims.set(peer(d), (claims.get(peer(d)) ?? 0) + 1);
      if (live(d) && !d.review && expiry(d) <= entry.time) {
        note('expired',id,d);
        Object.assign(d,{status:'ended',end_reason:'expired',ended_at:tick});
      }
    }
  }
  for (const {id,name,after} of byId.values()) for (const d of after.deals) {
    if (!live(d) || !d.peer_id || d.review) continue;
    const other = byId.get(d.peer_id), m = index.get(peer(d));
    if (!other || id === d.peer_id || !validId(d.peer_deal)) {
      isolate(id,d,'missing_partner');
      continue;
    }
    if (!m) {
      // Ne compléter qu'une demande jamais livrée et sans homonyme. Aucun
      // historique financier n’est déduit d'un seul miroir.
      if (d.status !== 'proposed' || d.delivered !== 0 || d.balance !== 0 || claims.get(peer(d)) !== 1 ||
          !['peer','player'].includes(d.proposer) || !['seller','buyer'].includes(d.role)) {
        isolate(id,d,'missing_mirror');
        continue;
      }
      const restored = {...d, id:d.peer_deal, peer_deal:d.id, peer_id:id, partner:name,
        role:d.role==='seller'?'buyer':'seller', proposer:d.proposer==='peer'?'player':'peer'};
      other.after.deals.push(restored);
      index.set(peer(d),restored);
      note('mirror_restored',other.id,restored);
      continue;
    }
    if (peer(m) !== ref(id,d)) {
      isolate(id,d,'broken_reference');
      continue;
    }
    if (m.review || m.proposer === d.proposer || m.role === d.role || m.balance !== -d.balance ||
        facts.some(k=>m[k]!==d[k]) || expiry(d)!==expiry(m)) {
      isolate(id,d,'divergent_terms');
      isolate(other.id,m,'divergent_terms');
    } else if (m.status === 'ended' && m.end_reason && Number.isSafeInteger(m.ended_at)) {
      Object.assign(d,{status:'ended',ended_at:m.ended_at,end_reason:m.end_reason});
      note('end_restored',id,d);
    } else if (m.status !== d.status || (m.status==='active' && (m.next_ms??m.next*3600000)!==(d.next_ms??d.next*3600000))) {
      isolate(id,d,'divergent_state');
      isolate(other.id,m,'divergent_state');
    }
  }
  const changes = [], review = [];
  for (const {id,version,before,after} of byId.values()) {
    for (const d of after.deals) {
      if (d.review) review.push({holding:id, deal:d.id, why:d.review});
      if (!(after.next_deal_id > d.id)) after.next_deal_id = d.id + 1;
    }
    if (!Object.hasOwn(before,'deals') && !after.deals.length) delete after.deals;
    if (!same(before,after)) changes.push({id,version,before,after});
  }
  return {issues,review,changes};
}

async function saveCopy(path, data) {
  if (!path || !isAbsolute(path)) throw Error('Sauvegarde privée requise (chemin absolu).');
  const location = relative(fileURLToPath(new URL('../..',import.meta.url)),path);
  if (!isAbsolute(location) && !location.startsWith('..'+sep)) throw Error('Choisir un fichier hors du dépôt.');
  const file = await open(path,'wx',0o600);
  try { await file.writeFile(JSON.stringify(data)); await file.sync(); }
  finally { await file.close(); }
  if (!same(data,JSON.parse(await readFile(path,'utf8')))) throw Error('Copie de restauration invalide.');
}

export async function repairContracts(pool, worldId, {apply=false, backup, restore}={}) {
  if (!validId(worldId)) throw Error('Monde explicite requis.');
  return tx(pool, async c => {
    const lock = apply ? ' FOR UPDATE' : '';
    if (!apply) await c.query('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY');
    const {rows:[world]} = await c.query('SELECT code,last_tick FROM worlds WHERE id=$1'+lock,[worldId]);
    if (!world) throw Error('Monde absent.');
    const {rows} = await c.query(`SELECT id,version,name,extra->'society' AS society,extra->'phase_ms' AS phase
      FROM holdings WHERE world_id=$1 AND founded ORDER BY id`+lock,[worldId]);
    const plan = planContracts(rows,world.last_tick);
    if (restore) {
      const file = JSON.parse(await readFile(restore,'utf8'));
      if (file.schema !== schema || file.worldId !== worldId || file.code !== world.code) throw Error('Sauvegarde étrangère.');
      const current = new Map(rows.map(r=>[r.id,r]));
      plan.changes = file.changes.map(({id,version,before,after})=>{
        const row = current.get(id);
        if (!row || row.version !== version+1 || !same(fields(row.society),after))
          throw Error('État plus récent, restauration automatique interdite. Société '+id);
        return {id,version:row.version,before:after,after:before};
      });
    }
    if (apply && plan.changes.length) {
      await saveCopy(backup,{schema,worldId,code:world.code,changes:plan.changes});
      for (const {id,version,after} of plan.changes) {
        const {rowCount} = await c.query(`UPDATE holdings SET
          extra=jsonb_set(extra,'{society}',((extra->'society') - 'next_deal_id' - 'deals') || $4::jsonb),
          version=version+1,updated_at=now() WHERE world_id=$1 AND id=$2 AND version=$3`,
          [worldId,id,version,after]);
        if (rowCount!==1) throw Error('Conflit de version. Société '+id);
      }
    }
    return {schema,worldId,apply,restore:!!restore,changed:plan.changes.map(x=>x.id),issues:plan.issues,review:plan.review};
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const {DIRECT_URL,WORLD_ID} = process.env;
  if (!DIRECT_URL) throw Error('Connexion directe requise.');
  const pool = createPool(DIRECT_URL);
  const arg = key => process.argv.find(x=>x.startsWith(key+'='))?.slice(key.length+1);
  try {
    console.log(JSON.stringify(await repairContracts(pool,Number(WORLD_ID),{
      apply:process.argv.includes('--apply'),backup:arg('--backup'),restore:arg('--restore')
    })));
  } catch (e) {
    console.error('Audit des contrats interrompu.', e.code || (e.message.includes(DIRECT_URL) ? 'Connexion indisponible.' : e.message));
    process.exitCode = 1;
  } finally { await pool.end(); }
}
