// Surveillance : chaque minute, ce qui ne va pas. Un incident confirmé trois fois prévient les propriétaires, un retour à la normale aussi.
// Si la passerelle elle-même tombe, personne n'écrit : un contrôle extérieur de /v1/status prend le relais (docs/PRODUCTION.md).
import { serviceStatus } from './admin/actions.js';
import { nowOf } from './admin/content.js';
import { tx } from './db.js';

const CONFIRM = 3, MAIL_LATE_MS = 15 * 60000, BACKUP_LATE_MS = 30 * 3600000;
const NAMES = { world: 'Le monde n’avance plus', payments: 'Paiement en échec', mail: 'E-mails bloqués', backup: 'Sauvegarde en retard' };

/** Ce qui ne va pas, d'après l'état du service : { nature: détail }. */
export function problems(s) {
  const out = {}, now = +s.now;
  if (!s.moving) out.world = !s.godot ? 'Moteur du jeu injoignable.' : s.recovering ? 'Reprise du monde en cours.' : `Retard de ${s.late_minutes} minutes.`;
  if (s.pay.failures || s.pay.errors) out.payments = `${s.pay.failures} notification(s) refusée(s) en 24 heures, ${s.pay.errors} achat(s) ou remboursement(s) en erreur.`;
  if (s.queue.blocked_since && now - +new Date(s.queue.blocked_since) > MAIL_LATE_MS) out.mail = 'Le relais SMTP refuse les envois.';
  if (s.backup_watched && !(s.backup && now - +new Date(s.backup) < BACKUP_LATE_MS)) out.backup = 'Aucune sauvegarde vérifiée depuis 30 heures.';
  return out;
}

export function startWatch({ world, config, log, wake }) {
  const seen = new Map();   // nature → nombre de contrôles consécutifs (positif : en défaut, négatif : normal)
  let last = null, running = null, stopped = false;

  async function check() {
    const status = await serviceStatus(world), now = nowOf(world), bad = problems(status);
    last = { at: Date.now(), kinds: Object.keys(bad), tick: status.tick };
    const { rows: open } = await world.pool.query('SELECT kind,opened_at FROM service_alerts WHERE world_id=$1 AND closed_at IS NULL', [world.worldId]);
    for (const kind of Object.keys(NAMES)) {
      const n = seen.get(kind) ?? 0, count = bad[kind] ? Math.max(1, n + 1) : Math.min(-1, n - 1), alert = open.find((a) => a.kind === kind);
      seen.set(kind, count);
      if (count >= CONFIRM && !alert) await record(kind, now, `Alerte · ${NAMES[kind]}`, bad[kind],
        "INSERT INTO service_alerts(world_id,kind,detail,opened_at) VALUES($1,$2,$4,$3) ON CONFLICT DO NOTHING", [bad[kind]]);
      if (count <= -CONFIRM && alert) await record(kind, now, `Rétabli · ${NAMES[kind]}`, `Incident ouvert le ${alert.opened_at.toLocaleString('fr-FR', { timeZone: 'Europe/Paris' })} (heure de Paris).`,
        'UPDATE service_alerts SET closed_at=$3 WHERE world_id=$1 AND kind=$2 AND closed_at IS NULL');
    }
  }
  /** L'incident et son e-mail sont écrits ensemble. */
  async function record(kind, now, title, detail, sql, more = []) {
    await tx(world.pool, async (c) => {
      if (!(await c.query(sql, [world.worldId, kind, now, ...more])).rowCount) return;
      await c.query(`INSERT INTO service_mails(account_id,address,subject,body,created_at,send_due) SELECT m.account_id,e.address,$1,$2,$3,$3
        FROM admin_members m JOIN account_emails e ON e.account_id=m.account_id AND e.confirmed WHERE m.role='owner'`,
      [`Empire World · ${title}`, `${title} (${config.adminEnvironment || config.worldCode})\n\n${detail}${config.adminOrigin ? `\n\nÉtat du service : ${config.adminOrigin}` : ''}`, now]);
    });
    log('alerte', title, detail);
    wake();
  }
  const run = () => { if (!running && !stopped) running = check().catch((e) => log('surveillance', e.message)).finally(() => { running = null; }); return running; };
  const timer = setInterval(run, 60000);
  timer.unref();
  run();
  return {
    check,
    /** Réponse publique : natures seulement, jamais de détail. Un contrôle trop vieux est un incident. */
    state() {
      const stale = !last || Date.now() - last.at > 180000;
      const kinds = stale ? ['watch'] : last.kinds;
      return { ok: !kinds.length, problems: kinds, tick: last?.tick ?? null };
    },
    async stop() { stopped = true; clearInterval(timer); await running; },
  };
}
