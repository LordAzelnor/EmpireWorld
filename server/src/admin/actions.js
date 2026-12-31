// Interventions directes de l'administration : une seule porte (`/api/act`), avec session, droit, motif et journal.
// Les contenus versionnés passent par operations.js ; ici, on agit sur un compte, un achat, une demande ou un message.
import crypto from 'node:crypto';
import { statSync } from 'node:fs';
import { tx } from '../db.js';
import { emit } from '../chat.js';
import { companyName } from '../world.js';
import { conflict as accountConflict } from '../account.js';
import { requestMail } from '../recovery.js';
import { active, nowOf } from './content.js';
import { audit, can, fail, id, reason, requireRight, session } from './access.js';
import { execute, target } from './operations.js';
import { paying } from '../deletion.js';
import { VERSION } from '../version.js';

export const requestNames = { access: 'accès', rectification: 'rectification', erasure: 'effacement' };
const uuid = (v) => typeof v === 'string' && /^[a-f0-9-]{36}$/.test(v) ? v : fail(400, 'uuid', 'Référence invalide.');
const gone = (message) => fail(409, 'conflict', message);

/** Coupe les connexions en direct d'un compte. Ses jetons de session sont révoqués avant. */
function dropClients(w, account) {
  for (const client of w.clients) if (String(client.accountId) === account) client.invalidate();
}
const mail = (c, account, subject, body, now) => c.query(`INSERT INTO service_mails(account_id,address,subject,body,created_at,send_due)
  SELECT account_id,address,$2,$3,$4,$4 FROM account_emails WHERE account_id=$1 AND confirmed`, [account, subject, body, now]);

/** act → [droit, effet]. L'effet reçoit { c, a, b, why, now } dans une transaction où la session est verrouillée. */
const handlers = {
  // --- Compte -------------------------------------------------------------------------------------
  username: ['moderation', async ({ w, auth, c, a, b, why }) => {
    const t = await target(w, a, b.account, c);
    auth.validateUsername(b.value);
    await c.query('UPDATE accounts SET username=$2,username_key=$3 WHERE id=$1', [b.account, b.value, b.value.toLowerCase()]).catch(accountConflict);
    await audit(c, w, a.id, 'account.username', b.account, 'ok', { reason: why, prior: { username: t.username }, effect: { username: b.value } });
    return () => { for (const cl of w.clients) cl.send({ type: 'profiles_changed', holding_id: Number(t.hid) }); };
  }],
  logout: ['moderation', async ({ w, c, a, b, why, now }) => {
    await target(w, a, b.account, c);
    const r = await c.query('UPDATE sessions SET revoked_at=$2 WHERE account_id=$1 AND revoked_at IS NULL', [b.account, now]);
    await audit(c, w, a.id, 'account.logout', b.account, 'ok', { reason: why, effect: { sessions: r.rowCount } });
    return () => dropClients(w, b.account);
  }],
  link: ['requests', async ({ w, auth, c, a, b, why }) => {
    await target(w, a, b.account, c);
    const { rows } = await c.query('SELECT address,confirmed FROM account_emails WHERE account_id=$1 ORDER BY confirmed DESC', [b.account]);
    const reset = b.kind === 'reset', entry = rows.find((x) => x.confirmed === reset);
    if (!entry) gone(reset ? 'Aucune adresse confirmée sur ce compte.' : 'Aucune adresse à confirmer sur ce compte.');
    await audit(c, w, a.id, 'account.link', b.account, 'ok', { reason: why, effect: { kind: reset ? 'reset' : 'confirm' } });
    return () => requestMail(auth, entry.address, reset);
  }],
  purchases_off: ['purchases', async ({ w, c, a, b, why, now }) => {
    await target(w, a, b.account, c);
    const r = await c.query('UPDATE purchase_settings SET enabled=false,changed_at=$2 WHERE account_id=$1 AND enabled', [b.account, now]);
    if (!r.rowCount) gone('Les achats sont déjà désactivés sur ce compte.');
    await audit(c, w, a.id, 'purchases.off', b.account, 'ok', { reason: why });
  }],
  // --- Achats --------------------------------------------------------------------------------------
  refund_done: ['purchases', async ({ w, c, a, b, why, now }) => {
    const r = await c.query("UPDATE purchases SET state='refunded',closed_at=$2,next_try=NULL,last_error=NULL WHERE id=$1 AND state='refunding' AND refund_manual RETURNING account_id::text account,refund_cents", [uuid(b.purchase), now]);
    if (!r.rowCount) gone('Aucun remboursement manuel en attente sur cet achat.');
    await audit(c, w, a.id, 'purchases.refunded', r.rows[0].account, 'ok', { reason: why, reference: b.purchase, effect: { cents: r.rows[0].refund_cents } });
  }],
  refund_drop: ['purchases', async ({ w, c, a, b, why, now }) => {
    const r = await c.query("UPDATE purchases SET state='credited',refund_reason=NULL,refund_at=NULL WHERE id=$1 AND state='refund_requested' AND claim IS NULL RETURNING account_id::text account,offer", [uuid(b.purchase)]);
    if (!r.rowCount) gone('Aucune demande de rétractation en attente sur cet achat.');
    await mail(c, r.rows[0].account, `Empire World · Réponse à ta demande de rétractation`, `Achat : ${r.rows[0].offer.name}\nRéférence : ${b.purchase}\n\n${why}`, now);
    await audit(c, w, a.id, 'purchases.refund_refused', r.rows[0].account, 'ok', { reason: why, reference: b.purchase });
  }],
  retry: ['purchases', async ({ w, payments, c, a, b, why, now }) => {
    const r = await c.query("UPDATE purchases SET next_try=$2,attempts=0 WHERE id=$1 AND (claim IS NOT NULL OR state IN ('paid','refunding') OR (channel='google' AND consumed_at IS NULL)) RETURNING account_id::text account", [uuid(b.purchase), now]);
    if (!r.rowCount) gone('Rien n’est en attente sur cet achat.');
    await audit(c, w, a.id, 'purchases.retry', r.rows[0].account, 'ok', { reason: why, reference: b.purchase });
    return () => payments.wake();
  }],
  flag: ['purchases', async ({ w, c, a, b, why, now }) => {
    const r = await c.query('UPDATE account_flags SET resolved_at=$2,resolved_by=$3,resolution=$4 WHERE id=$1 AND resolved_at IS NULL RETURNING account_id::text account,kind', [id(b.flag), now, a.id, why]);
    if (!r.rowCount) gone('Signalement absent ou déjà traité.');
    await audit(c, w, a.id, 'purchases.flag', r.rows[0].account, 'ok', { reason: why, effect: { kind: r.rows[0].kind } });
  }],
  // --- Demandes sur les données ------------------------------------------------------------------------
  answer: ['requests', async ({ w, c, a, b, now }) => {
    const text = typeof b.answer === 'string' ? b.answer.trim() : '';
    if (text.length < 3 || text.length > 4000) fail(400, 'answer', 'Écris une réponse de 3 à 4 000 caractères.');
    const { rows: [r] } = await c.query('SELECT id,kind,account_id::text account FROM privacy_requests WHERE id=$1 AND completed_at IS NULL FOR UPDATE', [id(b.request)]);
    if (!r) gone('Demande absente ou déjà traitée.');
    if ((await c.query('SELECT 1 FROM account_deletions WHERE request_id=$1 AND cancelled_at IS NULL AND completed_at IS NULL', [r.id])).rowCount) fail(409, 'deletion_open', 'Cette suppression s’exécute seule. Annule-la si le joueur le demande.');
    await c.query('UPDATE privacy_requests SET completed_at=$2,answer=$3,closed_by=$4 WHERE id=$1', [r.id, now, text, a.id]);
    if (r.account) await mail(c, r.account, `Empire World · Réponse à ta demande d’${requestNames[r.kind] === 'rectification' ? 'rectification' : requestNames[r.kind]}`.replace('d’rect', 'de rect'), `Demande n° ${r.id}\n\n${text}`, now);
    await audit(c, w, a.id, 'requests.answer', r.account ?? '—', 'ok', { reason: text.slice(0, 500), effect: { request: r.id, kind: r.kind } });
  }],
  deletion_cancel: ['requests', async ({ w, deletions, c, a, b, why }) => {
    const after = await deletions.cancel(id(b.account), `Annulée par l’assistance. ${why}`, c, a.id);
    await audit(c, w, a.id, 'requests.deletion_cancel', b.account, 'ok', { reason: why });
    return after;
  }],
  // --- Messages ------------------------------------------------------------------------------------
  message_remove: ['moderation', async ({ w, c, a, b, why, now }) => {
    const r = await c.query(`UPDATE chat_messages SET removed_at=$3,removed_by=$4 WHERE world_id=$1 AND id=$2 AND recipient_id IS NULL AND removed_at IS NULL
      RETURNING body,(SELECT account_id::text FROM holdings h WHERE h.world_id=chat_messages.world_id AND h.id=author_id) account`, [w.worldId, id(b.message), now, a.id]);
    if (!r.rowCount) gone('Message absent ou déjà retiré.');
    await c.query('DELETE FROM unread_chat_mentions WHERE world_id=$1 AND message_id=$2', [w.worldId, b.message]);
    await audit(c, w, a.id, 'messages.remove', r.rows[0].account, 'ok', { reason: why, prior: { body: r.rows[0].body }, effect: { message: b.message } });
    return () => emit(w, null, { type: 'chat_removed', id: Number(b.message) });
  }],
  message_restore: ['moderation', async ({ w, c, a, b, why }) => {
    const r = await c.query('UPDATE chat_messages SET removed_at=NULL,removed_by=NULL WHERE world_id=$1 AND id=$2 AND removed_at IS NOT NULL RETURNING id', [w.worldId, id(b.message)]);
    if (!r.rowCount) gone('Ce message n’est pas retiré.');
    await audit(c, w, a.id, 'messages.restore', b.message, 'ok', { reason: why });
  }],
};

export async function act(w, req, { auth, payments, deletions }) {
  const b = req.body, name = b.act;
  if (name === 'refund') return refund(w, req, payments);
  if (name === 'company') return company(w, req);
  if (typeof name !== 'string' || !Object.hasOwn(handlers, name)) fail(400, 'act', 'Action inconnue.');
  const [right, effect] = handlers[name];
  const after = await tx(w.pool, async (c) => {
    const a = await session(c, w, req, 'active', true);
    requireRight(a, right);
    if (b.account !== undefined) id(b.account);
    return effect({ w, auth, payments, deletions, c, a, b, why: name === 'answer' ? '' : reason(b.reason), now: nowOf(w) });
  });
  await after?.();
  auth.wakeMailer?.();
  return { ok: true };
}

/** Remboursement décidé par l'éditeur : jetons restants repris, montant choisi, journal dans la même transaction. */
async function refund(w, req, payments) {
  const a = await session(w.pool, w, req), why = reason(req.body.reason), cents = req.body.cents;
  requireRight(a, 'purchases');
  if (!Number.isSafeInteger(cents) || cents < 0) fail(400, 'amount', 'Montant invalide.');
  return payments.refund(uuid(req.body.purchase), { by: a.id, cents, note: why, save: async (c, p, effect) => {
    requireRight(await session(c, w, req, 'active', true), 'purchases');
    await audit(c, w, a.id, 'purchases.refund', p.account_id, 'ok', { reason: why, reference: p.id, effect });
  } });
}

/** Renommer une compagnie passe par le monde : le nom vit dans l'état du jeu. */
async function company(w, req) {
  return w.mutex.run(async () => {
    const a = await session(w.pool, w, req), why = reason(req.body.reason), b = req.body;
    requireRight(a, 'moderation');
    const t = await target(w, a, b.account), name = companyName(b.value), reference = crypto.randomUUID();
    const { rows: [h] } = await w.pool.query('SELECT name,founded FROM holdings WHERE id=$1', [t.hid]);
    const save = async (c) => {
      requireRight(await session(c, w, req, 'active', true), 'moderation');
      await target(w, a, b.account, c);
      await audit(c, w, a.id, 'account.company', b.account, 'ok', { reason: why, reference, prior: { name: h.name }, effect: { name } });
    };
    if (!h.founded) {
      await tx(w.pool, async (c) => { await c.query('UPDATE holdings SET registration_name=$2 WHERE id=$1 AND NOT founded', [t.hid, name]); await save(c); });
    } else {
      await execute(w, { entry: { category: 'rename', item: b.account, version: 1, value: { name } }, holding_id: t.hid }, reference, save,
        [{ holding_id: Number(t.hid), type: 'AdminNotice', payload: { title: 'Nom de compagnie modifié', body: `Ta compagnie s’appelle désormais « ${name} ». Motif : ${why}`, reference } }]);
    }
    return { ok: true };
  });
}

// --- Lectures ---------------------------------------------------------------------------------------

/** Onglet « Compte » de la fiche joueur. L'adresse n'apparaît qu'à ceux qui traitent les demandes ou les achats. */
export async function accountSheet(w, a, account) {
  const one = async (sql, args = [account]) => (await w.pool.query(sql, args)).rows[0], all = async (sql, args = [account]) => (await w.pool.query(sql, args)).rows;
  const out = { sessions: (await one('SELECT count(*)::int n FROM sessions WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>now()')).n };
  out.terms = await all('SELECT version,accepted_at FROM terms_acceptances WHERE account_id=$1 ORDER BY accepted_at DESC');
  if (can(a, 'requests') || can(a, 'purchases')) out.emails = await all('SELECT address,confirmed FROM account_emails WHERE account_id=$1 ORDER BY confirmed DESC');
  if (can(a, 'requests')) out.requests = await all('SELECT id::text,kind,created_at,completed_at FROM privacy_requests WHERE account_id=$1 ORDER BY id DESC');
  if (can(a, 'purchases')) {
    out.settings = await one('SELECT enabled,adult_at,cap_cents,next_cap_cents,next_cap_from FROM purchase_settings WHERE account_id=$1') ?? null;
    out.lots = await all(`SELECT source,sum(left_qty)::bigint left_qty FROM token_lots l JOIN holdings h ON h.world_id=l.world_id AND h.id=l.holding_id WHERE h.account_id=$1 AND l.world_id=$2 AND left_qty>0 GROUP BY source`, [account, w.worldId]);
    out.purchases = await purchaseRows(w, account);
  }
  return out;
}
export async function purchaseRows(w, account = null) {
  return (await w.pool.query(`SELECT p.id,p.account_id::text account,a.username,h.avatar,p.channel,p.test,p.offer_id,p.offer->>'name' name,p.offer->'rewards' rewards,p.price_cents,p.tokens,coalesce(l.left_qty,0) left_qty,
    p.state,p.claim,p.reference,p.payment,p.country,p.terms_version,p.immediate_at,p.created_at,p.paid_at,p.credited_at,p.consumed_at,p.closed_at,p.blocked,p.refund_cents,p.refund_tokens,p.refund_reason,p.refund_manual,p.refund_at,p.attempts,p.last_error
    FROM purchases p JOIN accounts a ON a.id=p.account_id JOIN holdings h ON h.world_id=p.world_id AND h.id=p.holding_id LEFT JOIN token_lots l ON l.purchase_id=p.id
    WHERE p.world_id=$1 AND ($2::bigint IS NULL OR p.account_id=$2) ORDER BY p.created_at DESC LIMIT 2000`, [w.worldId, account])).rows;
}

const reads = {
  purchases: async (w) => ({
    purchases: await purchaseRows(w), live: w.config.payments?.live === true,
    flags: (await w.pool.query(`SELECT f.id::text,f.account_id::text account,a.username,h.avatar,f.kind,f.detail,f.purchase_id,f.at,f.resolved_at,f.resolution FROM account_flags f JOIN accounts a ON a.id=f.account_id
      LEFT JOIN holdings h ON h.account_id=f.account_id AND h.world_id=$1 ORDER BY f.resolved_at IS NOT NULL,f.at DESC LIMIT 500`, [w.worldId])).rows,
  }),
  requests: async (w) => ({
    requests: (await w.pool.query(`SELECT r.id::text,r.kind,r.details,r.created_at,r.completed_at,r.answer,r.account_id::text account,a.username,a.deleted_at,h.avatar,d.due_at,
      CASE WHEN d.due_at<=$2 THEN CASE WHEN ${paying('$2')} THEN 'paiement' WHEN m.account_id IS NOT NULL THEN 'administration' END END waiting,
      (SELECT address FROM account_emails e WHERE e.account_id=r.account_id ORDER BY confirmed DESC LIMIT 1) address
      FROM privacy_requests r LEFT JOIN accounts a ON a.id=r.account_id LEFT JOIN holdings h ON h.account_id=r.account_id AND h.world_id=$1
      LEFT JOIN account_deletions d ON d.request_id=r.id AND d.cancelled_at IS NULL AND d.completed_at IS NULL LEFT JOIN admin_members m ON m.account_id=r.account_id AND m.status<>'revoked'
      ORDER BY r.completed_at IS NOT NULL,r.created_at LIMIT 1000`, [w.worldId, nowOf(w)])).rows,
  }),
  /** Tchat général seulement : les messages privés ne se lisent que par la preuve jointe à un signalement. */
  messages: async (w, q) => ({
    messages: (await w.pool.query(`SELECT m.id::text,m.body,m.created_at,m.removed_at,r.username removed_by,a.id::text account,a.username,h.avatar FROM chat_messages m
      JOIN holdings h ON h.world_id=m.world_id AND h.id=m.author_id JOIN accounts a ON a.id=h.account_id LEFT JOIN accounts r ON r.id=m.removed_by
      WHERE m.world_id=$1 AND m.recipient_id IS NULL AND ($2='' OR m.body ILIKE $2 OR a.username ILIKE $2) ORDER BY m.id DESC LIMIT 500`, [w.worldId, q ? `%${q}%` : ''])).rows,
  }),
  status: async (w) => {
    const one = async (sql, args = []) => (await w.pool.query(sql, args)).rows[0], now = nowOf(w);
    const queue = await one(`SELECT (SELECT count(*) FROM account_emails WHERE send_due IS NOT NULL)::int confirmations,(SELECT count(*) FROM password_resets WHERE send_due IS NOT NULL)::int resets,
      (SELECT count(*) FROM service_mails WHERE send_due IS NOT NULL)::int service,
      (SELECT min(d) FROM (SELECT min(send_due) d FROM account_emails WHERE attempts>0 AND send_due IS NOT NULL UNION ALL SELECT min(created_at) FROM service_mails WHERE attempts>0 AND send_due IS NOT NULL) x) blocked_since`);
    const pay = await one(`SELECT (SELECT count(*) FROM payment_failures WHERE at>$1::timestamptz-interval '24 hours')::int failures,(SELECT max(received_at) FROM payment_events) last_event,
      count(*) FILTER(WHERE state='paid' OR claim IS NOT NULL)::int waiting,count(*) FILTER(WHERE state='refunding')::int refunding,count(*) FILTER(WHERE state='refunding' AND refund_manual)::int manual,
      count(*) FILTER(WHERE last_error IS NOT NULL AND (state IN ('paid','refunding') OR claim IS NOT NULL))::int errors FROM purchases`, [now]);
    const failures = (await w.pool.query('SELECT channel,reason,at FROM payment_failures ORDER BY id DESC LIMIT 20')).rows;
    const alerts = (await w.pool.query('SELECT kind,detail,opened_at,closed_at FROM service_alerts WHERE world_id=$1 ORDER BY id DESC LIMIT 20', [w.worldId])).rows;
    const db = await one('SELECT pg_database_size(current_database())::bigint size,(SELECT count(*) FROM accounts WHERE deleted_at IS NULL)::int accounts,(SELECT count(*) FROM sessions WHERE revoked_at IS NULL AND expires_at>now())::int sessions');
    let backup = null;
    try { backup = w.config.backupStamp ? statSync(w.config.backupStamp).mtime : null; } catch { /* aucune sauvegarde relevée */ }
    const minutes = w.tickMs / 60000, late = Math.max(0, Math.round((Date.now() - (w.epochMs + (w.tick + 1) * w.tickMs)) / 60000));
    return { ...VERSION, now, uptime: Math.round(process.uptime()), tick: w.tick, tick_minutes: minutes, late_minutes: late, moving: w.link.up && !w.recovering && late <= Math.max(5, minutes / 6),
      godot: w.link.up, recovering: Boolean(w.recovering), online: Object.keys(w.onlineSince()).length, smtp: Boolean(w.config.smtpUrl || w.config.mailTransport), queue, pay, failures, alerts, db, backup, backup_watched: Boolean(w.config.backupStamp), registry: Boolean(w.config.deletionsFile) };
  },
};
export const serviceStatus = reads.status;
const rights = { messages: 'moderation' };
export const isActionSection = (k) => Object.hasOwn(reads, k);
export async function readActionSection(w, a, k, search) {
  requireRight(a, rights[k] ?? k);
  return reads[k](w, search);
}

/** Réponse à une demande d'accès : tout ce qui concerne le compte, sans empreinte de mot de passe ni donnée d'un tiers. */
export async function accountExport(w, req) {
  requireRight(req.actor, 'requests');
  const account = id(req.query.account), all = async (sql) => (await w.pool.query(sql, [account])).rows;
  const [profile] = await all('SELECT id::text,username,created_at,marketing,marketing_changed_at,verification_due_at FROM accounts WHERE id=$1');
  if (!profile) fail(404, 'missing', 'Compte absent.');
  const mine = 'JOIN holdings h ON h.world_id=x.world_id AND h.id=x.holding_id WHERE h.account_id=$1';
  const data = {
    genere_le: nowOf(w), compte: profile, adresses: await all('SELECT address,confirmed FROM account_emails WHERE account_id=$1'),
    consentements: { conditions: await all('SELECT version,accepted_at,minimum_age FROM terms_acceptances WHERE account_id=$1 ORDER BY accepted_at'), promotions: await all('SELECT agreed,changed_at,wording_version FROM marketing_choices WHERE account_id=$1 ORDER BY changed_at') },
    sessions: await all('SELECT created_at,expires_at,revoked_at FROM sessions WHERE account_id=$1 ORDER BY id'),
    parties: await all('SELECT world_id,name,registration_name,avatar,level,xp,cash_cents,founded,extra,updated_at FROM holdings WHERE account_id=$1'),
    parcelles: await all(`SELECT x.* FROM parcel_owners x ${mine}`), stocks: await all(`SELECT x.* FROM stocks x ${mine}`), annonces: await all(`SELECT x.* FROM listings x ${mine}`),
    messages: await all('SELECT m.world_id,m.id::text,m.body,m.created_at,m.recipient_id IS NOT NULL AS prive FROM chat_messages m JOIN holdings h ON h.world_id=m.world_id AND h.id=m.author_id WHERE h.account_id=$1 ORDER BY m.id'),
    achats: await all('SELECT id,channel,offer,price_cents,tokens,state,country,terms_version,immediate_at,created_at,paid_at,credited_at,refund_cents,refund_at FROM purchases WHERE account_id=$1 ORDER BY created_at'),
    reglages_achat: await all('SELECT enabled,adult_at,cap_cents,next_cap_cents,next_cap_from,changed_at FROM purchase_settings WHERE account_id=$1'),
    demandes: await all('SELECT id::text,kind,details,created_at,completed_at,answer FROM privacy_requests WHERE account_id=$1 ORDER BY id'),
    suppressions: await all('SELECT requested_at,due_at,cancelled_at,completed_at FROM account_deletions WHERE account_id=$1 ORDER BY requested_at'),
    signalements_envoyes: await all('SELECT created_at,reason FROM admin_reports WHERE reporter=$1 ORDER BY id'),
    sanctions: [...w.content.values()].filter((r) => r.category === 'moderation' && r.item === account).map((r) => ({ action: r.value.action, message: r.value.message, fin: r.value.end, en_cours: active(r.value, nowOf(w)) })),
  };
  await audit(w.pool, w, req.actor.id, 'requests.export', account);
  return JSON.stringify(data, null, 2);
}
