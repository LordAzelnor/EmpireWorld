// Monde arrêté, après sauvegarde. Sans --apply, aucun changement durable.
import { pathToFileURL } from 'node:url';
import { createPool, tx } from '../src/db.js';

export async function migrateResales(pool, worldId, apply = false) {
  if (!Number.isSafeInteger(worldId) || worldId < 1) throw Error('Monde explicite requis');
  return tx(pool, async c => {
    const world = await c.query('SELECT id FROM worlds WHERE id=$1 FOR UPDATE', [worldId]);
    if (!world.rowCount) throw Error('Monde absent');
    const { rows } = await c.query(`SELECT id,cash_cents,extra FROM holdings
      WHERE world_id=$1 ORDER BY id FOR UPDATE`, [worldId]);
    const byId = new Map(rows.map(h => [h.id, h]));
    const matched = new Set(), changes = [];
    const fail = id => { throw Error('Réservation incohérente pour la vente ' + id); };
    for (const seller of rows) {
      for (const [pid, s] of Object.entries(seller.extra?.society?.parcel_sales ?? {})) {
        const { rows: [title] } = await c.query('SELECT holding_id FROM parcel_owners WHERE world_id=$1 AND parcel_id=$2 FOR UPDATE', [worldId,pid]);
        if (s.status !== 'open' || s.seller !== seller.id || title?.holding_id !== seller.id ||
            String(s.pid) !== pid || !Number.isSafeInteger(s.count) || s.count < 0 ||
            !Number.isSafeInteger(s.version) || s.version < 1 || !Number.isSafeInteger(s.end_ms)) fail(s.id);
        if (!s.count) {
          if (s.leader || s.bid) fail(s.id);
          continue;
        }
        const buyer = byId.get(s.leader);
        const account = buyer?.extra?.society;
        const h = account?.parcel_escrows?.[s.id], receipt = account?.parcel_offers?.[s.id];
        const key = s.leader + '/' + s.id;
        const old = h && Object.hasOwn(h, 'duty');
        const extra = old ? h.duty : 0;
        if (!h || matched.has(key) || !receipt || receipt.settled || seller.id === s.leader ||
            !Number.isSafeInteger(extra) || extra < 0 || !Number.isSafeInteger(s.bid) || s.bid < 1 ||
            !Number.isSafeInteger(h.total) || !Number.isSafeInteger(h.seq) || h.seq < 1 ||
            !Number.isSafeInteger(account.cash_sequence) || h.seq > account.cash_sequence ||
            h.bid !== s.bid || h.version !== s.version || s.bid + extra !== h.total ||
            ['bid','version','total','duty','rank','seq'].some(f => h[f] !== receipt[f]) ||
            (old ? !Number.isSafeInteger(h.rank) || h.rank < 1 : 'rank' in h)) fail(s.id);
        matched.add(key);
        if (!old) continue;
        const {rows:[line]} = await c.query('SELECT net,details FROM cash_entries WHERE world_id=$1 AND holding_id=$2 AND seq=$3 FOR UPDATE',[worldId,buyer.id,h.seq]);
        if (line?.net !== -h.total || line.details.sale_id !== s.id || line.details.gross !== h.bid ||
            line.details.fees !== extra || line.details.pricing_migration) fail(s.id);
        changes.push({buyer,s,h,receipt,extra});
      }
    }
    for (const h of rows) for (const key of Object.keys(h.extra?.society?.parcel_escrows ?? {}))
      if (!matched.has(h.id + '/' + key)) fail(key);
    const changed = new Set();
    for (const {buyer,s,h,receipt,extra} of changes) {
      const soc = buyer.extra.society;
      const before = buyer.cash_cents;
      buyer.cash_cents += extra;
      if (!Number.isSafeInteger(buyer.cash_cents)) fail(s.id);
      for (const row of [h,receipt]) {
        delete row.rank;
        delete row.duty;
        row.total = row.bid;
      }
      changed.add(buyer);
      if (!apply) continue;
      await c.query(`UPDATE cash_entries SET details=details || $4::jsonb
        WHERE world_id=$1 AND holding_id=$2 AND seq=$3`,
        [worldId, buyer.id, h.seq, {pricing_migration:'EW-066', refunded_extra:extra}]);
      if (extra) await c.query(`INSERT INTO cash_entries(world_id,holding_id,seq,at_ms,mode,reason,source,net,before_cents,after_cents,details)
        VALUES($1,$2,$3,$4,'auto','Restitution de réservation','EW-066',$5,$6,$7,$8)`,
        [worldId,buyer.id,++soc.cash_sequence,Date.now(),extra,before,buyer.cash_cents,{sale_id:s.id,original_seq:h.seq}]);
    }
    if (apply) for (const h of changed) await c.query(`UPDATE holdings SET cash_cents=$3, extra=$4::jsonb,
      version=version+1, updated_at=now() WHERE world_id=$1 AND id=$2`,[worldId,h.id,h.cash_cents,h.extra]);
    return {worldId,apply,reservations:changes.length,refundCents:changes.reduce((sum,c)=>sum+c.extra,0)};
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (!process.env.DIRECT_URL) throw Error('Connexion directe requise');
  const pool = createPool(process.env.DIRECT_URL);
  try { console.log(await migrateResales(pool, Number(process.env.WORLD_ID), process.argv.includes('--apply'))); }
  finally { await pool.end(); }
}
