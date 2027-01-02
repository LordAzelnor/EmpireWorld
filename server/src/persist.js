import { readFileSync } from 'node:fs';
import { settleTokens } from './ledger.js';
const fees = JSON.parse(readFileSync(new URL('../../empire/data/sales.json', import.meta.url)));
// Écritures SQL du monde. Une seule transaction par commande ou par lot de ticks :
//   état des sociétés touchées + résultat de la commande + journal d'événements + échéances + dernier tick réglé.
// Le serveur de jeu (Godot) décide ; ici on VÉRIFIE avant d'écrire (versions, annonce, fonds) et on refuse de valider si les deux versions du monde divergent.

export class GuardFailed extends Error {
  constructor(reason, detail = '') { super(`${reason}${detail ? ` (${detail})` : ''}`); this.reason = reason; }
}
export class StaleState extends Error {
  constructor(detail) { super(`état périmé : ${detail}`); }
}
export class Desync extends Error {
  constructor(detail) { super(`écart entre le serveur de jeu et la base : ${detail}`); }
}

const NOISY = new Set(['MarketTick']);   // recréé côté client à chaque mise à jour : inutile dans le journal

/** Lit toutes les sociétés du monde au format de lignes attendu par le serveur de jeu (HoldingCodec.from_rows). */
export async function loadWorldRows(db, worldId) {
  const [h, e, o, s, l] = await Promise.all([
    db.query('SELECT id, name, founded, cash_cents, level, xp, extra, version FROM holdings WHERE world_id=$1 ORDER BY id', [worldId]),
    db.query('SELECT holding_id, id, name, family, hq FROM enterprises WHERE world_id=$1 ORDER BY holding_id, id', [worldId]),
    db.query('SELECT holding_id, parcel_id, enterprise_id FROM parcel_owners WHERE world_id=$1 ORDER BY holding_id, parcel_id', [worldId]),
    db.query('SELECT holding_id, enterprise_id, product, qty FROM stocks WHERE world_id=$1 ORDER BY holding_id, enterprise_id, product', [worldId]),
    db.query('SELECT holding_id, id, kind, product, qty, qty0, unit_cents, expires_tick, sold, earned_cents, acc, src, seller_name, employee FROM listings WHERE world_id=$1 ORDER BY holding_id, id', [worldId]),
  ]);
  const by = new Map();
  const versions = new Map();
  for (const r of h.rows) {
    by.set(r.id, {
      holding_id: r.id,
      holding: { name: r.name, founded: r.founded, cash_cents: r.cash_cents, level: r.level, xp: r.xp },
      enterprises: [], stocks: [], owners: [], listings: [], extra: r.extra || {},
    });
    versions.set(r.id, r.version);
  }
  for (const r of e.rows) by.get(r.holding_id)?.enterprises.push({ id: r.id, name: r.name, family: r.family, hq: r.hq });
  for (const r of o.rows) by.get(r.holding_id)?.owners.push({ parcel_id: r.parcel_id, enterprise_id: r.enterprise_id });
  for (const r of s.rows) by.get(r.holding_id)?.stocks.push({ enterprise_id: r.enterprise_id, product: r.product, qty: r.qty });
  for (const r of l.rows) by.get(r.holding_id)?.listings.push({ id: r.id, kind: r.kind, product: r.product, qty: r.qty, qty0: r.qty0, unit_cents: r.unit_cents, expires_tick: r.expires_tick, sold: r.sold, earned_cents: r.earned_cents, acc: r.acc, src: r.src, seller_name: r.seller_name, employee: r.employee });
  // Pièces justificatives EW-071, lues une fois. Le journal normal de l'hôte
  // ne contient que les écritures à insérer, jamais ces lignes déjà réglées.
  const legacy = h.rows.filter(r => r.founded && !r.extra?.investment_schema).map(r => r.id);
  if (legacy.length) {
    const history = await db.query(
      `SELECT holding_id, reason, source, net, details FROM cash_entries
       WHERE world_id=$1 AND holding_id=ANY($2::bigint[])
         AND reason IN ('Acquisition foncière','Acquisition aux enchères','Cession foncière',
                        'Vente de parcelle','Construction','Amélioration','Travaux')
       ORDER BY holding_id, seq`, [worldId, legacy]);
    for (const { holding_id, ...row } of history.rows) {
      (by.get(holding_id).extra.investment_history ??= []).push(row);
    }
    // Deux exemplaires du même type ne sont pas distinguables dans les
    // anciennes écritures Finance. Le reçu privé, lui, désigne l'activité.
    // Un service n'avait pas d'id. Exiger la preuve du titre le plus récent.
    const receipts = await db.query(
      `WITH titles AS (
         SELECT DISTINCT ON (payload->>'parcel_id') payload->>'parcel_id' AS pid, payload->>'holding_id' AS owner, seq
         FROM events WHERE world_id=$1 AND kind='ParcelOwnerChanged'
         ORDER BY payload->>'parcel_id', seq DESC
       )
       SELECT c.holding_id, event->>'type' AS kind, event->'payload' AS data
       FROM commands c JOIN holdings h ON h.world_id=c.world_id AND h.id=c.holding_id AND h.account_id=c.account_id
       CROSS JOIN LATERAL jsonb_array_elements(c.result->'events') event
       LEFT JOIN titles ON titles.pid=event->'payload'->>'parcel_id'
       WHERE c.world_id=$1 AND c.holding_id=ANY($2::bigint[]) AND c.accepted
         AND c.type IN ('BuildBuilding','UpgradeBuilding','UpgradeHq')
         AND (event->>'type' IN ('BuildingBuilt','UpgradeStarted') OR
            (event->>'type'='HqUpgradeStarted' AND titles.owner=c.holding_id::text AND titles.seq<c.first_seq))`, [worldId, legacy]);
    for (const {holding_id, kind, data} of receipts.rows) {
      if (!Number.isSafeInteger(data?.cost) || data.cost < 0) continue;
      const extra = by.get(holding_id).extra;
      let key;
      if (kind === 'HqUpgradeStarted') {
        if (!Object.hasOwn(extra.parcel_development?.[data.parcel_id]?.services ?? {}, data.kind)) continue;
        key = `s:${data.parcel_id}:${data.kind}:${data.level}`;
      } else {
        const site = (extra.buildings ?? []).find(b => b.id === (data.building?.id ?? data.building_id));
        if (!site || (data.building && ['parcel_id','type','slot'].some(k => site[k] !== data.building[k]))) continue;
        key = `b:${site.id}:${kind === 'BuildingBuilt' ? 1 : data.level}`;
      }
      const book = extra.investment_receipts ??= {};
      book[key] = Object.hasOwn(book,key) ? -1 : data.cost;
    }
  }
  return { holdings: [...by.values()], versions };
}

// Figer le coût historique dès la première lecture, même si aucun joueur ne se
// connecte ensuite. Ne remplacer ni les stocks ni les autres champs du JSON.
export async function saveInvestments(pool, worldId, versions, investments) {
  const ids = Object.keys(investments).map(Number).sort((a,b) => a-b);
  if (!ids.length) return;
  const c = await pool.connect();
  const saved = new Map();
  try {
    await c.query('BEGIN');
    await c.query('SELECT id FROM worlds WHERE id=$1 FOR UPDATE', [worldId]);
    for (const id of ids) {
      const row = (await c.query('SELECT extra,version FROM holdings WHERE world_id=$1 AND id=$2 FOR UPDATE', [worldId,id])).rows[0];
      if (!row || row.version !== versions.get(id)) throw new StaleState('migration des investissements');
      const { extra } = row, source = investments[id];
      for (const b of extra.buildings ?? []) {
        b.investment = source.buildings[b.id];
        if (!b.investment?.instance) throw new Desync('investissement de bâtiment absent');
      }
      for (const [pid,plot] of Object.entries(extra.parcel_development ?? {})) {
        for (const [kind,task] of Object.entries(plot.services ?? {})) {
          task.investment = source.services[pid]?.[kind];
          if (!task.investment?.instance) throw new Desync('investissement de service absent');
        }
      }
      if (source.site_progress) extra.society.site_progress = source.site_progress;
      extra.investment_schema = 1;
      const updated = await c.query('UPDATE holdings SET extra=$3,version=version+1 WHERE world_id=$1 AND id=$2 RETURNING version', [worldId,id,extra]);
      saved.set(id, updated.rows[0].version);
    }
    await c.query('COMMIT');
    for (const [id,version] of saved) versions.set(id,version);
  } catch (e) {
    await c.query('ROLLBACK').catch(() => {});
    throw e;
  } finally { c.release(); }
}

async function replaceHolding(c, worldId, hid, rows, tick, expectedVersion) {
  const h = rows.holding;
  const up = await c.query(
    `UPDATE holdings SET name=$3, founded=$4, cash_cents=$5, level=$6, xp=$7, extra=$8::jsonb, version=version+1, updated_tick=$9, updated_at=now()
      WHERE world_id=$1 AND id=$2 AND version=$10 RETURNING version`,
    [worldId, hid, h.name, h.founded, h.cash_cents, h.level, h.xp, JSON.stringify(rows.extra || {}), tick, expectedVersion],
  );
  if (up.rowCount !== 1) throw new StaleState(`société ${hid}`);
  await c.query('DELETE FROM listings WHERE world_id=$1 AND holding_id=$2', [worldId, hid]);
  await c.query('DELETE FROM stocks WHERE world_id=$1 AND holding_id=$2', [worldId, hid]);
  await c.query('DELETE FROM enterprises WHERE world_id=$1 AND holding_id=$2', [worldId, hid]);
  const J = (a) => JSON.stringify(a || []);
  if (rows.cash_entries?.length) {
    await c.query(`INSERT INTO cash_entries(world_id, holding_id, seq, at_ms, mode, reason, source, net, before_cents, after_cents, details)
      SELECT $1, $2, x.* FROM jsonb_to_recordset($3::jsonb) AS
      x(seq bigint, at_ms bigint, mode text, reason text, source text, net bigint, before_cents bigint, after_cents bigint, details jsonb)`,
      [worldId, hid, J(rows.cash_entries)]);
  }
  if (rows.enterprises?.length) {
    await c.query(`INSERT INTO enterprises (world_id, holding_id, id, name, family, hq)
      SELECT $1, $2, x.id, x.name, x.family, COALESCE(x.hq, '{}'::jsonb) FROM jsonb_to_recordset($3::jsonb) AS x(id int, name text, family text, hq jsonb)`, [worldId, hid, J(rows.enterprises)]);
  }
  if (rows.owners?.length) {
    try {
      await c.query(`INSERT INTO parcel_owners (world_id, parcel_id, holding_id, enterprise_id)
        SELECT $1, x.parcel_id, $2, x.enterprise_id FROM jsonb_to_recordset($3::jsonb) AS x(parcel_id int, enterprise_id int)`, [worldId, hid, J(rows.owners)]);
    } catch (e) {
      if (e.code === '23505') throw new GuardFailed('parcel_taken', 'parcelle déjà attribuée à une autre société');
      throw e;
    }
  }
  if (rows.stocks?.length) {
    await c.query(`INSERT INTO stocks (world_id, holding_id, enterprise_id, product, qty)
      SELECT $1, $2, x.enterprise_id, x.product, x.qty FROM jsonb_to_recordset($3::jsonb) AS x(enterprise_id int, product text, qty bigint)`, [worldId, hid, J(rows.stocks)]);
  }
  if (rows.listings?.length) {
    await c.query(`INSERT INTO listings (world_id, holding_id, id, kind, product, qty, qty0, unit_cents, expires_tick, sold, earned_cents, acc, src, seller_name, employee)
      SELECT $1, $2, x.id, x.kind, x.product, x.qty, x.qty0, x.unit_cents, x.expires_tick, x.sold, x.earned_cents, x.acc, COALESCE(x.src, '[]'::jsonb), x.seller_name, COALESCE(x.employee, '{}'::jsonb)
        FROM jsonb_to_recordset($3::jsonb) AS x(id int, kind text, product text, qty bigint, qty0 bigint, unit_cents bigint, expires_tick bigint, sold bigint, earned_cents bigint, acc int, src jsonb, seller_name text, employee jsonb)`, [worldId, hid, J(rows.listings)]);
  }
  return expectedVersion + 1;
}

// Le moteur décide du montant. Sous les verrous, vérifier que le bâtiment payé,
// le propriétaire, le devis et le reçu sont bien ceux de la transaction.
async function guardDemolition(c, {worldId, command, quote, rows}, locked) {
  const hid = command.holdingId, pid = quote.parcel_id, after = rows[hid];
  const receipt = command.result.events.filter(e => e.type === 'BuildingDemolished');
  const event = receipt[0]?.payload;
  if (!after || !locked.has(hid) || receipt.length !== 1 || !event ||
      ['parcel_id','slot','service','instance','level'].some(k => event[k] !== quote[k]) ||
      !Number.isSafeInteger(event.refund) || event.refund < 0)
    throw new Desync('reçu de démolition incohérent');
  const title = await c.query('SELECT holding_id FROM parcel_owners WHERE world_id=$1 AND parcel_id=$2 FOR UPDATE', [worldId,pid]);
  const { extra } = (await c.query('SELECT extra FROM holdings WHERE world_id=$1 AND id=$2', [worldId,hid])).rows[0];
  const plot = extra.parcel_development?.[pid];
  const target = state => quote.service
    ? Object.values(state.parcel_development?.[pid]?.services ?? {}).find(s => s.slot === quote.slot)
    : state.buildings.find(b => b.parcel_id === pid && b.slot === quote.slot);
  const old = target(extra);
  if (title.rows[0]?.holding_id !== hid || !plot || (plot.epoch ?? 0) !== quote.epoch ||
      extra.society.parcel_sales?.[pid] || old?.investment?.instance !== quote.instance || old.level !== quote.level)
    throw new StaleState('emplacement ou vente modifié');
  const rule = (await c.query(`SELECT version, value FROM admin_versions
    WHERE world_id=$1 AND category='economy' AND item='world' ORDER BY version DESC LIMIT 1`,[worldId])).rows[0];
  if (event.revision !== (rule?.value.demolition_percent == null ? 0 : rule.version))
    throw new StaleState('taux de démolition modifié');
  const entries = after.cash_entries.filter(e => e.reason === 'Remboursement de démolition');
  const current = target(after.extra);
  if (quote.replacement) {
    const kind = quote.service ? after.extra.parcel_development[pid].services[quote.replacement] : current;
    if (event.replacement !== quote.replacement || !current || kind !== current ||
        (!quote.service && current.type !== quote.replacement) || event.new_instance === quote.instance ||
        !event.new_instance || current.investment?.instance !== event.new_instance ||
        !Number.isSafeInteger(event.new_cost) || event.new_cost < 0 ||
        current.investment.levels?.['1']?.cents !== event.new_cost ||
        current.level + current.upgrade_to !== 1 || event.net !== event.refund - event.new_cost ||
        entries[0]?.details.new_instance !== event.new_instance || entries[0]?.details.new_cost !== event.new_cost)
      throw new Desync('chantier de remplacement incohérent');
  } else if (current || event.replacement) {
    throw new Desync('emplacement encore occupé');
  }
  const net = quote.replacement ? event.net : event.refund;
  if (entries.length !== 1 || entries[0].details.instance !== quote.instance || entries[0].net !== net ||
      entries[0].details.refund !== event.refund || entries[0].after_cents - entries[0].before_cents !== net ||
      after.cash_entries.reduce((cash,e) => cash + e.net, locked.get(hid).cash_cents) !== after.holding.cash_cents ||
      !after.owners.some(o => o.parcel_id === pid))
    throw new Desync('remboursement ou libération du site incohérent');
}

/**
 * Garde de l'achat entre joueurs, exécutée DANS la transaction avec les verrous de ligne :
 *   - l'annonce existe encore, avec assez d'unités et au prix décidé ;
 *   - l'acheteur a les fonds ;
 *   - mises à jour conditionnelles (qty >= n, cash >= coût) : même si deux transactions se croisent, la seconde échoue proprement.
 * Retourne les valeurs attendues après l'échange, comparées ensuite à ce que le serveur de jeu a calculé.
 */
async function guardTrade(c, worldId, trade) {
  const { seller, buyer, listing_id: lid, qty, cost, unit_cents: unit } = trade;
  const l = await c.query('SELECT qty, unit_cents, product FROM listings WHERE world_id=$1 AND holding_id=$2 AND id=$3 FOR UPDATE', [worldId, seller, lid]);
  if (l.rowCount === 0) throw new GuardFailed('listing_gone', 'annonce absente ou déjà vendue');
  if (l.rows[0].qty < qty) throw new GuardFailed('quantity_unavailable', `reste ${l.rows[0].qty}`);
  if ((trade.product && trade.product !== l.rows[0].product) || l.rows[0].unit_cents !== unit || unit * qty !== cost) throw new GuardFailed('price_changed', 'le prix de l\'annonce a changé');
  const latest = (await c.query("SELECT value FROM admin_versions WHERE world_id=$1 AND category='economy' AND item='world' ORDER BY version DESC LIMIT 1",[worldId])).rows[0]?.value;
  const commission = (bps) => Number((BigInt(cost)*BigInt(bps)+5000n)/10000n);
  const debit = trade.product ? cost + commission(latest?.buyer??fees.buyer_fee_bps) : cost;
  const credit = trade.product ? cost - commission(latest?.seller??fees.seller_fee_bps) : cost;
  if (trade.product && (debit !== trade.debit || credit !== trade.credit)) throw new Desync('commission incohérente');
  const b = await c.query('SELECT cash_cents FROM holdings WHERE world_id=$1 AND id=$2 FOR UPDATE', [worldId, buyer]);
  if (b.rowCount === 0 || b.rows[0].cash_cents < debit) throw new GuardFailed('insufficient_funds', 'fonds insuffisants à la validation');
  const upL = await c.query('UPDATE listings SET qty = qty - $4 WHERE world_id=$1 AND holding_id=$2 AND id=$3 AND qty >= $4', [worldId, seller, lid, qty]);
  const upB = await c.query('UPDATE holdings SET cash_cents = cash_cents - $3 WHERE world_id=$1 AND id=$2 AND cash_cents >= $3 RETURNING cash_cents', [worldId, buyer, debit]);
  if (upL.rowCount !== 1 || upB.rowCount !== 1) throw new GuardFailed('listing_gone', 'mise à jour conditionnelle refusée');
  const upS = await c.query('UPDATE holdings SET cash_cents = cash_cents + $3 WHERE world_id=$1 AND id=$2 RETURNING cash_cents', [worldId, seller, credit]);
  return { buyerCash: upB.rows[0].cash_cents, sellerCash: upS.rows[0].cash_cents, listingLeft: l.rows[0].qty - qty };
}

// Sous les verrous du monde et des sociétés. L'offre et le séquestre sont
// persistés dans les instantanés versionnés, la propriété reste relationnelle.
async function guardParcelSale(c, batch, locked, { id, parcel_id: pid }) {
  const { rows, worldId, command, quote } = batch;
  const { rows: [title] } = await c.query(
    'SELECT holding_id FROM parcel_owners WHERE world_id=$1 AND parcel_id=$2 FOR UPDATE', [worldId, pid]);
  const seller = title?.holding_id;
  if (!locked.has(seller)) throw new StaleState('titre de vente absent');
  const { rows: [source] } = await c.query(
    "SELECT extra->'society'->'parcel_sales'->$3::text AS sale FROM holdings WHERE world_id=$1 AND id=$2",
    [worldId, seller, String(pid)]);
  const old = source.sale;
  const soc = rows[seller].extra.society;
  const sale = soc.parcel_sales?.[pid] ?? soc.sale_history?.[id];
  const sold = sale?.status === 'sold';
  const owner = sold ? sale.leader : seller;
  if (!sale || sale.id !== id || sale.pid !== pid || sale.seller !== seller ||
      !rows[owner]?.owners.some(o => o.parcel_id === pid) || sale.version !== (old?.version ?? 0) + 1)
    throw new StaleState('lot ou version modifié');
  if (command?.type === 'PublishParcelSale') {
    if (old || command.holdingId !== seller || sale.start !== quote.price_cents || sale.count || sale.start <= 0)
      throw new StaleState('publication périmée');
    return;
  }
  if (!old || old.id !== id || old.status !== 'open' || old.start !== sale.start ||
      (command && (old.version !== quote.version || quote.sale_id !== id)))
    throw new StaleState('vente périmée');
  if (command?.type === 'WithdrawParcelSale') {
    if (old.count || seller !== command.holdingId || sale.status !== 'withdrawn') throw new StaleState('retrait impossible');
    return;
  }
  const checkFlow = (hid, net) => {
    const row = rows[hid];
    const movements = row?.cash_entries.filter(e => e.details.sale_id === id);
    if (!Number.isSafeInteger(net) || movements?.length !== 1 || movements[0].net !== net ||
        !Number.isSafeInteger(row.holding.cash_cents) ||
        (command && locked.get(hid).cash_cents + net !== row.holding.cash_cents))
      throw new Desync('flux de vente incohérent');
  };
  if (old.leader) {
    const { rows: [prev] } = await c.query(
      "SELECT extra->'society'->'parcel_escrows'->$3::text AS hold FROM holdings WHERE world_id=$1 AND id=$2",
      [worldId, old.leader, id]);
    const hold = prev?.hold;
    if (!hold || !locked.has(old.leader) || hold.version !== old.version || hold.bid !== old.bid ||
        (hold.total !== old.bid || hold.duty !== undefined || hold.rank !== undefined) || rows[old.leader].extra.society.parcel_escrows?.[id])
      throw new StaleState('réserve périmée');
    if (!sold) checkFlow(old.leader, hold.total);
    else {
      if (sale.leader !== old.leader || sale.bid !== old.bid) throw new Desync('adjudication incohérente');
      checkFlow(seller, sale.bid);
      // Le seul débit reste la réservation initiale. La ligne acquittée
      // identifie le règlement sans gonfler les entrées/sorties de Finance.
      const paid = await c.query(`UPDATE cash_entries SET reason='Acquisition aux enchères',
        details=details || '{"settled":true}'::jsonb
        WHERE world_id=$1 AND holding_id=$2 AND seq=$3 AND (net=$4 OR (net+COALESCE((details->>'refunded_extra')::bigint,0)=$4 AND details->>'pricing_migration'='EW-066')) AND details->>'sale_id'=$5`,
        [worldId, old.leader, hold.seq, -hold.total, id]);
      if (!paid.rowCount) throw new Desync('réservation introuvable');
    }
  }
  if (command?.type === 'BidParcelSale') {
    const buyer = sale.leader;
    const hold = rows[buyer]?.extra.society.parcel_escrows?.[id];
    if (buyer !== command.holdingId || buyer === seller || buyer === old.leader || old.bid !== quote.last_bid_cents ||
        sale.bid !== quote.bid_cents || sale.bid < quote.minimum_cents || sale.count !== old.count + 1 ||
        hold?.version !== sale.version || hold.bid !== sale.bid || quote.pricing !== 2 ||
        hold.total !== sale.bid || 'rank' in hold || 'duty' in hold || locked.get(buyer).cash_cents < hold.total) throw new StaleState('devis de mise modifié');
    checkFlow(buyer, -hold.total);
  }
}

/**
 * Valide un lot dans UNE transaction.
 * batch = { worldId, rows: {hid: rows}, versions: Map, events: [{holding_id, type, payload, tick}], deadlines: {hid: [...]}, tick, lastTick?,
 *           command?: {accountId, commandId, holdingId, type, requestHash, accepted, reason, result}, trade?, hooks? }
 * Retourne { firstSeq, lastSeq, versions: Map(nouvelles versions) }.
 */
export async function commitBatch(pool, batch) {
  const { worldId } = batch;
  const c = await pool.connect();
  try {
    await c.query('BEGIN');
    const w = (await c.query('SELECT event_seq, last_tick, COALESCE(clock_epoch_ms,epoch_ms) AS epoch_ms, tick_ms FROM worlds WHERE id=$1 FOR UPDATE', [worldId])).rows[0];
    if (!w) throw new Error('monde inconnu');
    if (batch.hooks?.afterWorldLock) await batch.hooks.afterWorldLock(c);   // points d'injection des tests de concurrence
    const hids = Object.keys(batch.rows).map(Number).sort((a, b) => a - b);   // même ordre de verrouillage partout : pas d'interblocage
    const locked = new Map();
    for (const hid of hids) {
      const r = await c.query('SELECT version, cash_cents FROM holdings WHERE world_id=$1 AND id=$2 FOR UPDATE', [worldId, hid]);
      if (r.rowCount === 0) throw new StaleState(`société ${hid} inconnue`);
      if (r.rows[0].version !== batch.versions.get(hid)) throw new StaleState(`société ${hid} : version ${r.rows[0].version} en base, ${batch.versions.get(hid)} en mémoire`);
      locked.set(hid, r.rows[0]);
    }
    if (batch.command?.accepted && batch.command.type === 'DemolishBuilding') await guardDemolition(c, batch, locked);
    if (batch.command?.accepted && batch.command.type === 'AcquireParcel') {
      const hid = batch.command.holdingId;
      const after = batch.rows[String(hid)];
      const event = batch.command.result.events.find(e => e.type === 'ParcelAcquired');
      if (!event || !after || !locked.has(hid)) throw new Desync('acquisition incomplète');
      const { count } = (await c.query('SELECT count(*)::int AS count FROM parcel_owners WHERE world_id=$1 AND holding_id=$2', [worldId, hid])).rows[0];
      if (count + 1 !== after.owners.length || event.payload.rank !== count + 1) throw new GuardFailed('land_price_changed', 'le nombre de parcelles a changé');
      const price = event.payload.price;
      const cash = locked.get(hid).cash_cents;
      if (!Number.isSafeInteger(price) || price < 0 || !Number.isSafeInteger(cash)) throw new Desync('montant foncier invalide');
      if (cash < price) throw new GuardFailed('insufficient_funds', 'fonds insuffisants à la validation');
      if (cash - price !== after.holding.cash_cents) throw new Desync('débit foncier incohérent');
    }
    const hire = batch.events.find(e => e.type === 'JuniorRecruited');
    if (hire) {
      const claimed = await c.query(`UPDATE worlds SET junior_hires = array_append(junior_hires, $2::bigint)
        WHERE id=$1 AND last_tick=$3 AND NOT ($2::bigint = ANY(junior_hires))`, [worldId, hire.payload.listing_id, batch.tick]);
      if (claimed.rowCount !== 1) throw new GuardFailed('listing_gone', 'recrue engagée ou rotation périmée');
    }
    for (const { payload } of batch.events.filter((e) => e.type === 'EmployeeReleased'))
      await c.query('INSERT INTO free_employees(world_id,id,employee) VALUES($1,$2,$3)', [worldId, payload.listing_id, payload.employee]);
    const rehire = batch.events.find((e) => e.type === 'EmployeeRehired');
    if (rehire && (await c.query('DELETE FROM free_employees WHERE world_id=$1 AND id=$2', [worldId, rehire.payload.listing_id])).rowCount !== 1)
      throw new GuardFailed('listing_gone', 'employé déjà engagé');
    if (batch.events.some(e => e.type === 'RecruitmentRenewed')) {
      // Une reprise tardive d'un ancien tick ne doit jamais rouvrir des places déjà prises.
      if (batch.fromTick !== w.last_tick) throw new StaleState('rotation de recrutement déjà traitée');
      await c.query(`UPDATE worlds SET junior_hires = '{}' WHERE id=$1`, [worldId]);
    }
    if (batch.trade) {
      // Les gardes conditionnelles sont exécutées pour chaque annonce sous les
      // mêmes verrous. Comparer les soldes finaux seulement après le dernier achat.
      const {buyer, npc_debit: npcDebit = 0} = batch.trade;
      const trades = batch.trade.parts ?? [batch.trade];
      const sellers = new Map();
      if (!locked.has(buyer) || batch.command.holdingId !== buyer || !Number.isSafeInteger(npcDebit) || npcDebit < 0)
        throw new Desync('acheteur du devis incohérent');
      let buyerCash = locked.get(buyer).cash_cents;
      for (const t of trades) {
        if (t.buyer !== buyer || buyer === t.seller || !locked.has(t.seller))
          throw new Desync('vendeur du devis incohérent');
        const after = await guardTrade(c, worldId, t);
        buyerCash = after.buyerCash;
        sellers.set(t.seller, after.sellerCash);
        if (t.product) {
          await c.query(`INSERT INTO goods_settlements(world_id,account_id,command_id,listing_id,buyer,seller,qty,gross,buyer_fee,seller_fee)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`, [worldId,batch.command.accountId,batch.command.commandId,t.listing_id,t.buyer,t.seller,t.qty,t.cost,t.buyer_fee,t.seller_fee]);
        }
        const left = batch.rows[t.seller].listings.find(x => x.id === t.listing_id);
        if ((left?.qty ?? 0) !== after.listingLeft) throw new Desync('quantité restante de l’annonce');
      }
      const net = buyerCash - npcDebit;
      if (net < 0 || batch.rows[buyer].holding.cash_cents !== net) throw new Desync('solde acheteur incohérent');
      if (batch.trade.parts && (batch.command.type !== 'BuyMaterials' || locked.get(buyer).cash_cents - net !== batch.trade.total))
        throw new Desync('total du devis incohérent');
      for (const [hid, cash] of sellers) {
        if (batch.rows[hid].holding.cash_cents !== cash) throw new Desync('solde vendeur incohérent');
      }
    }
    for (const event of batch.events) {
      if (event.type === 'ParcelSalesChanged') await guardParcelSale(c, batch, locked, event.payload);
    }
    // Libérer tous les titres concernés avant la première réinsertion, y compris
    // lors d'un échange croisé. La transaction masque cette étape aux lecteurs.
    if (hids.length) await c.query('DELETE FROM parcel_owners WHERE world_id=$1 AND holding_id=ANY($2::bigint[])', [worldId, hids]);
    const newVersions = new Map();
    for (const hid of hids) newVersions.set(hid, await replaceHolding(c, worldId, hid, batch.rows[String(hid)], batch.tick, batch.versions.get(hid)));
    await settleTokens(c, worldId, batch.rows, batch.tokenMove);
    // échéances : réécrites pour chaque société écrite
    for (const hid of hids) {
      await c.query('DELETE FROM deadlines WHERE world_id=$1 AND holding_id=$2', [worldId, hid]);
      const dl = (batch.deadlines?.[String(hid)] || []).map((d) => ({ kind: d.kind, ref: d.ref, due_tick: d.due_tick, due_ms: d.due_ms }));
      if (dl.length) {
        await c.query(`INSERT INTO deadlines (world_id, holding_id, kind, ref, due_tick, due_at)
          SELECT $1, $2, x.kind, x.ref, x.due_tick, to_timestamp(($3::bigint + COALESCE(x.due_ms,x.due_tick * $4::bigint)) / 1000.0)
            FROM jsonb_to_recordset($5::jsonb) AS x(kind text, ref text, due_tick bigint, due_ms bigint)`, [worldId, hid, w.epoch_ms, w.tick_ms, JSON.stringify(dl)]);
      }
    }
    // journal d'événements (numéros sans trou, attribués sous le verrou du monde)
    const evs = (batch.events || []).filter((e) => !NOISY.has(e.type));
    let seq = w.event_seq;
    const firstSeq = evs.length ? seq + 1 : null;
    const rowsEv = evs.map((e) => ({ seq: ++seq, holding_id: e.holding_id || null, kind: e.type, payload: e.payload || {}, tick: e.tick ?? batch.tick, command_id: batch.command?.commandId ?? null, account_id: batch.command?.accountId ?? null }));
    if (rowsEv.length) {
      await c.query(`INSERT INTO events (world_id, seq, holding_id, kind, payload, tick, command_id, account_id)
        SELECT $1, x.seq, x.holding_id, x.kind, x.payload, x.tick, x.command_id, x.account_id
          FROM jsonb_to_recordset($2::jsonb) AS x(seq bigint, holding_id bigint, kind text, payload jsonb, tick bigint, command_id text, account_id bigint)`, [worldId, JSON.stringify(rowsEv)]);
    }
    const lastSeq = evs.length ? seq : null;
    if (batch.command) {
      const k = batch.command;
      await c.query(`INSERT INTO commands (world_id, account_id, command_id, holding_id, type, request_hash, accepted, reason, result, first_seq, last_seq, tick)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb,$10,$11,$12)`,
      [worldId, k.accountId, k.commandId, k.holdingId, k.type, k.requestHash, k.accepted, k.reason || '', JSON.stringify({ ...k.result, cursor: seq }), firstSeq, lastSeq, batch.tick]);
    }
    await c.query('UPDATE worlds SET event_seq=$2, last_tick=GREATEST(last_tick,$3) WHERE id=$1', [worldId, seq, batch.lastTick ?? w.last_tick]);
    if (batch.adminCommit) await batch.adminCommit(c);
    if (batch.hooks?.beforeCommit) await batch.hooks.beforeCommit(c);
    await c.query('COMMIT');
    return { firstSeq, lastSeq, cursor: seq, versions: newVersions, journal: rowsEv };
  } catch (e) {
    try { await c.query('ROLLBACK'); } catch { /* connexion perdue */ }
    throw e;
  } finally {
    c.release();
  }
}

/** Mémorise le résultat d'un refus décidé à la validation (la mémoire du jeu a été restituée, aucune ligne n'est écrite). */
export async function recordRejection(pool, worldId, command) {
  const c = await pool.connect();
  try {
    await c.query('BEGIN');
    const w = (await c.query('SELECT event_seq FROM worlds WHERE id=$1 FOR UPDATE', [worldId])).rows[0];
    await c.query(`INSERT INTO commands (world_id, account_id, command_id, holding_id, type, request_hash, accepted, reason, result, tick)
      VALUES ($1,$2,$3,$4,$5,$6,false,$7,$8::jsonb,$9) ON CONFLICT DO NOTHING`,
    [worldId, command.accountId, command.commandId, command.holdingId, command.type, command.requestHash, command.reason, JSON.stringify({ ...command.result, cursor: w.event_seq }), command.tick]);
    await c.query('COMMIT');
    return w.event_seq;
  } catch (e) {
    try { await c.query('ROLLBACK'); } catch { /* ignoré */ }
    throw e;
  } finally {
    c.release();
  }
}

export async function findCommand(pool, worldId, accountId, commandId) {
  const r = await pool.query('SELECT request_hash, accepted, reason, result, type FROM commands WHERE world_id=$1 AND account_id=$2 AND command_id=$3', [worldId, accountId, commandId]);
  return r.rows[0] || null;
}

/** Événements visibles d'un compte après le curseur : les publics et ceux de sa société. */
export async function eventsAfter(pool, worldId, holdingId, after, limit = 1000) {
  const r = await pool.query(
    `SELECT seq, holding_id, kind, payload, tick FROM events WHERE world_id=$1 AND seq > $2 AND (holding_id IS NULL OR holding_id = $3) ORDER BY seq LIMIT $4`,
    [worldId, after, holdingId, limit + 1]);
  return r.rows;
}
