// Conservation, règles de l'éditeur : messages et journaux 12 mois, preuves d'achat 10 ans. Les sauvegardes (30 jours) sont gérées par leur script.
// Par petits lots, pour ne jamais gêner le jeu.
export const GRACE_DAYS = 7, KEEP_MONTHS = 12, KEEP_PROOF_YEARS = 10, KEEP_BACKUP_DAYS = 30;
const LOT = 5000;

const old = (table, where) => `DELETE FROM ${table} WHERE ctid = ANY(ARRAY(SELECT ctid FROM ${table} WHERE ${where} LIMIT ${LOT}))`;
const MONTHLY = [
  old('chat_messages', 'created_at<$1'),
  old('events', 'created_at<$1'),
  old('commands', 'created_at<$1'),
  old('cash_entries', 'at_ms<(extract(epoch FROM $1::timestamptz)*1000)::bigint'),
  old('daily_cash', 'day<$1::date'),
  old('service_mails', 'created_at<$1 AND send_due IS NULL'),
  old('service_alerts', 'closed_at<$1'),
  old('payment_failures', 'at<$1'),
  old('sessions', 'expires_at<$1'),
  // La base refuse elle-même d'effacer une écriture plus récente (0029) : même calcul ici, pour ne jamais la solliciter à tort.
  old('admin_log', "at<$1 AND at<now()-interval '12 months'"),
  // Chaque opération y laisse une copie de son contenu et de son motif.
  old('admin_requests', "created_at<$1 AND state<>'pending'"),
];

export async function purge(pool, now) {
  const since = new Date(now), proofs = new Date(now);
  since.setUTCMonth(since.getUTCMonth() - KEEP_MONTHS); proofs.setUTCFullYear(proofs.getUTCFullYear() - KEEP_PROOF_YEARS);
  let gone = 0;
  const run = async (sql, args) => { const n = (await pool.query(sql, args)).rowCount; gone += n; return n; };
  // Une vente du marché suit la commande qui l'a créée : effacée avant elle.
  while (await run(`DELETE FROM goods_settlements WHERE ctid = ANY(ARRAY(SELECT g.ctid FROM goods_settlements g JOIN commands c USING(world_id,account_id,command_id) WHERE c.created_at<$1 LIMIT ${LOT}))`, [since]) === LOT);
  for (const sql of MONTHLY) while (await run(sql, [since]) === LOT);
  // La copie du message jointe à un signalement commence par sa date.
  await run(`UPDATE admin_reports SET evidence='' WHERE evidence<>'' AND evidence COLLATE "C" < $1`, [since.toISOString()]);
  // Preuves d'achat d'un compte supprimé, avec l'identité gardée pour elles.
  const { rows } = await pool.query(`SELECT p.id FROM purchases p JOIN accounts a ON a.id=p.account_id WHERE a.deleted_at IS NOT NULL AND p.created_at<$1 LIMIT ${LOT}`, [proofs]);
  if (rows.length) {
    const ids = [rows.map((r) => r.id)];
    for (const table of ['payment_events', 'account_flags', 'token_lots']) await run(`DELETE FROM ${table} WHERE purchase_id=ANY($1::uuid[])`, ids);
    await run('DELETE FROM purchases WHERE id=ANY($1::uuid[])', ids);
  }
  await pool.query('UPDATE account_deletions d SET proof=NULL WHERE proof IS NOT NULL AND NOT EXISTS(SELECT 1 FROM purchases p WHERE p.account_id=d.account_id)');
  return gone;
}

export function startRetention({ pool, now, log }) {
  let running = null;
  const run = () => running ??= purge(pool, now()).then((n) => { if (n) log('conservation', `${n} ligne(s) effacée(s)`); }, (e) => log('conservation', e.message)).finally(() => { running = null; });
  const timer = setInterval(run, 3600000);
  timer.unref();
  run();
  return { run, async stop() { clearInterval(timer); await running; } };
}
