// EW-066. À exécuter une fois les écritures arrêtées et le monde rattrapé.
// Même chemin de calcul en simulation et en application. Pas de modification
// des dates UTC du journal, des sessions, de la boutique ou de l’administration.
import { pathToFileURL } from 'node:url';
import { createPool, tx } from '../src/db.js';

const HOUR = 3600000;
const values = (obj) => Object.values(obj || {});

export function reanchorHolding(holding, clock, listings, report) {
  const { tick, old, partial, shift, phase } = clock;
  const { id, extra } = holding;
  const soc = extra.society || {};
  const fail = ref => report.blockers.push({ holding: id, ref });
  if (holding.founded && extra.tick !== tick) fail('tick de société incohérent');
  if (extra.phase_ms) fail('fraction horaire antérieure non nulle');
  extra.phase_ms = phase;
  function promise(data, field, ref) {
    if (!Number.isSafeInteger(data[field]) || data[field] <= tick) {
      fail(ref);
      return;
    }
    const due = data[field] * old + shift;
    data[field + '_ms'] = due;
    data[field] = Math.ceil(due / HOUR);
    report.dated++;
  }
  function work(obj, ref) {
    if (!obj.upgrade_to) return;
    const left = obj.upgrade_left;
    if (!Number.isSafeInteger(left) || left <= 0) return fail(ref);
    obj.work_left_ms = left * old - partial;
    obj.upgrade_left = Math.ceil(obj.work_left_ms / HOUR);
    report.dated++;
  }
  // Les lots payés continuent au rythme promis jusqu’à leur terme. Un
  // nouvel ordre placé derrière eux ne reçoit jamais cette dérogation.
  for (const b of extra.buildings || []) {
    work(b, 'b' + b.id);
    for (const [index, line] of (b.lines || []).entries()) {
      for (const order of line.queue || []) {
        // Ancienne production sans limite : aucun terme promis. Lui donner la
        // cadence historique la laisserait produire 24 fois trop vite sans fin.
        if (order.left === -1) {
          report.unlimited++;
          continue;
        }
        if (!Number.isInteger(order.left) || order.left <= 0) fail('b' + b.id + ':l' + index);
        order.legacy_tick_ms = old;
        report.orders++;
      }
      if (line.queue?.[0]?.legacy_tick_ms && line.running) line.legacy_elapsed_ms = partial;
      if (line.sale?.left) {
        line.sale.legacy_tick_ms = old;
        line.sale.legacy_elapsed_ms = partial;
        report.orders++;
      }
    }
  }
  for (const [pid, plot] of Object.entries(extra.parcel_development || {})) {
    work(plot, 'p' + pid);
    for (const [key, task] of Object.entries(plot.services || {})) work(task, 'p' + pid + ':' + key);
  }
  for (const e of extra.employees || []) {
    if (values(e.training).length) promise(e.training, 'end', 'e' + e.id);
  }
  for (const deal of soc.deals || []) {
    if (deal.status === 'active') promise(deal, 'next', 'contrat ' + deal.id);
  }
  if (soc.gift_boost?.end > tick) promise(soc.gift_boost, 'end', 'bonus');
  for (const lot of listings) {
    promise(lot, 'expires_tick', 'l' + lot.id);
    (extra.expires_ms ??= {})[lot.id] = lot.expires_tick_ms;
  }
  // Ces dates sont déjà en millisecondes réelles depuis l’époque du monde.
  // Changer seulement l’origine du repère, sans multiplier une durée.
  for (const [kind, entries] of [['land_bid',soc.land_bids],['parcel_sale',soc.parcel_sales]]) {
    for (const [key, auction] of Object.entries(entries || {})) {
      const ref = kind === 'land_bid' ? key : auction.id;
      if (!Number.isSafeInteger(auction.end_ms) || auction.end_ms <= tick*old + partial) fail(kind + ' ' + ref);
      clock.auctions?.set([id,kind,ref].join('/'),auction.end_ms);
    }
  }
  for (const auction of [...values(soc.land_bids), ...values(soc.parcel_sales), ...values(soc.sale_history)]) {
    if (!Number.isSafeInteger(auction.end_ms)) fail('enchère ' + (auction.id ?? auction.parcel_id));
    for (const key of ['end_ms', 'original_end', 'original_end_ms']) {
      if (Object.hasOwn(auction,key)) {
        if (!Number.isSafeInteger(auction[key])) fail('enchère ' + key);
        else auction[key] += shift;
      }
    }
    report.auctions++;
  }
}

export async function migrateClock(pool, { worldId, worldCode, cutoverMs, apply = false, beforeCommit }) {
  if (!Number.isSafeInteger(worldId) || !worldCode || !Number.isSafeInteger(cutoverMs) || cutoverMs > Date.now())
    throw Error('Monde ou instant de coupure invalide.');
  return tx(pool, async db => {
    await db.query("SET LOCAL lock_timeout='5s'");
    await db.query('LOCK TABLE worlds, holdings, deadlines, listings IN SHARE ROW EXCLUSIVE MODE');
    const w = (await db.query('SELECT epoch_ms,clock_epoch_ms,last_tick,tick_ms FROM worlds WHERE id=$1 AND code=$2 FOR UPDATE', [worldId,worldCode])).rows[0];
    if (!w) throw Error('Monde introuvable.');
    const { epoch_ms: epoch, last_tick: tick, tick_ms: old } = w;
    const report = { worldId, worldCode, cutoverMs, tick, old, applied:false, blockers:[], dated:0, orders:0, unlimited:0, auctions:0 };
    if (old === HOUR) return { ...report, alreadyReal:true };
    if (old <= 0 || w.clock_epoch_ms !== null) throw Error('Horloge antérieure inconnue.');
    const partial = cutoverMs - epoch - tick * old;
    if (partial < 0 || partial >= old) {
      report.blockers.push({ ref:'Rattraper au rythme antérieur avant arrêt', expectedTick:Math.floor((cutoverMs - epoch) / old) });
      return report;
    }
    const phase = Math.floor(partial * HOUR / old);
    const anchor = cutoverMs - tick * HOUR - phase;
    if (!Number.isSafeInteger(anchor)) throw Error('Époque hors plage.');
    report.anchor = anchor;
    report.phase = phase;
    const clock = { tick, old, partial, phase, shift:epoch - anchor, auctions:new Map() };
    const holdings = (await db.query('SELECT id,founded,extra FROM holdings WHERE world_id=$1 ORDER BY id FOR UPDATE', [worldId])).rows;
    const grouped = Map.groupBy((await db.query('SELECT id,holding_id,expires_tick FROM listings WHERE world_id=$1 FOR UPDATE',[worldId])).rows, row => row.holding_id);
    for (const h of holdings) reanchorHolding(h,clock,grouped.get(h.id) || [],report);
    const deadlines = (await db.query('SELECT holding_id,kind,ref,due_tick,due_at FROM deadlines WHERE world_id=$1 FOR UPDATE',[worldId])).rows;
    for (const d of deadlines) {
      const key = [d.holding_id,d.kind,d.ref].join('/');
      const precise = clock.auctions.get(key);
      const stored = d.due_at.getTime() - epoch;
      if (stored <= cutoverMs - epoch || (stored !== d.due_tick * old && stored !== precise) ||
          (['land_bid','parcel_sale'].includes(d.kind) && Math.ceil(precise / old) !== d.due_tick))
        report.blockers.push({holding:d.holding_id,ref:d.ref,kind:d.kind});
    }
    if (!apply || report.blockers.length) return report;
    for (const h of holdings) {
      await db.query('UPDATE holdings SET extra=$3::jsonb,version=version+1 WHERE world_id=$1 AND id=$2',[worldId,h.id,JSON.stringify(h.extra)]);
      for (const l of grouped.get(h.id) || []) {
        await db.query('UPDATE listings SET expires_tick=$4 WHERE world_id=$1 AND holding_id=$2 AND id=$3',[worldId,h.id,l.id,l.expires_tick]);
      }
    }
    // Ancien SQL arrondi à l'heure suivante. Pour une enchère, le contrat
    // fait foi à la milliseconde, même lorsqu'aucune ligne SQL n'existait.
    for (const [key,elapsed] of clock.auctions) {
      const [hid,kind,ref] = key.split('/');
      await db.query(`INSERT INTO deadlines(world_id,holding_id,kind,ref,due_tick,due_at)
        VALUES ($1,$2,$3,$4,$5,to_timestamp($6::bigint/1000.0))
        ON CONFLICT(world_id,holding_id,kind,ref) DO UPDATE SET due_at=EXCLUDED.due_at`,
        [worldId,hid,kind,ref,Math.ceil(elapsed/old),epoch+elapsed]);
    }
    await db.query('UPDATE deadlines SET due_tick=ceil((extract(epoch FROM due_at)*1000-$2::bigint)/3600000)::bigint WHERE world_id=$1',[worldId,anchor]);
    await db.query('UPDATE worlds SET tick_ms=$2,clock_epoch_ms=$3 WHERE id=$1',[worldId,HOUR,anchor]);
    if (beforeCommit) await beforeCommit();
    return { ...report, applied:true };
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [stamp, mode] = process.argv.slice(2);
  if (!process.env.DIRECT_URL || !['--dry-run','--apply-after-backup'].includes(mode))
    throw Error('DIRECT_URL, WORLD_CODE, WORLD_ID et arguments <date ISO UTC> --dry-run ou --apply-after-backup requis.');
  const db = createPool(process.env.DIRECT_URL,1);
  try {
    const report = await migrateClock(db,{ worldId:Number(process.env.WORLD_ID),worldCode:process.env.WORLD_CODE,cutoverMs:Date.parse(stamp),apply:mode === '--apply-after-backup' });
    console.log(JSON.stringify(report,null,2));
    if (report.blockers.length) process.exitCode = 2;
  } finally { await db.end(); }
}
