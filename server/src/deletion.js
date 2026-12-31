// Suppression d'un compte (règles de l'éditeur) : annulable pendant 7 jours, puis exécutée seule.
//   1. chacun récupère ses engagements : annonces, enchères et contrats du joueur sont annulés ;
//   2. ses parcelles redeviennent libres, ses employés, son argent et ses jetons disparaissent ;
//   3. ses données personnelles sont effacées, ses messages restent sous « Joueur supprimé ».
// Les preuves d'achat gardent leur acheteur, le temps voulu par la loi (retention.js).
// Une base restaurée oublie les suppressions faites depuis : le registre, un fichier hors de la base, les rejoue au démarrage.
import crypto from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { mkdir, open } from 'node:fs/promises';
import path from 'node:path';
import { execute } from './admin/operations.js';
import { emit } from './chat.js';
import { tx } from './db.js';
import { GRACE_DAYS, KEEP_PROOF_YEARS } from './retention.js';
import { HttpError } from './world.js';

export const GONE = 'Joueur supprimé';
const OPEN = 'cancelled_at IS NULL AND completed_at IS NULL';
/** Un paiement en route se termine d'abord : livraison, remboursement ou page de paiement encore ouverte. */
export const paying = (now) => `EXISTS(SELECT 1 FROM purchases p WHERE p.account_id=d.account_id AND (p.state IN ('paid','refund_requested','refunding') OR p.claim IS NOT NULL
  OR (p.state='created' AND p.created_at>${now}::timestamptz-interval '1 day')))`;
const identity = '(extract(epoch from created_at)*1000000)::bigint::text';   // un numéro de compte peut resservir après une restauration, pas sa date
const day = (d) => d.toLocaleString('fr-FR', { timeZone: 'Europe/Paris', dateStyle: 'long', timeStyle: 'short' });

export class Deletions {
  constructor({ world, auth, payments, config, log }) {
    Object.assign(this, { world, auth, payments, config, log, pool: world.pool, running: null, stopped: false });
  }
  now() { return this.auth.now(); }

  // --- Demande et annulation -----------------------------------------------------------------------------------------

  /** Ce que le joueur perd, et ce qu'il peut encore se faire rembourser. */
  async view(account) {
    const { rows: [d] } = await this.pool.query(`SELECT due_at FROM account_deletions WHERE account_id=$1 AND ${OPEN}`, [account.accountId]);
    const { rows: [t] } = await this.pool.query("SELECT coalesce(sum((extra->>'empire_tokens')::bigint),0)::bigint tokens FROM holdings WHERE account_id=$1", [account.accountId]);
    const refundable = (await this.payments.history(account.accountId)).filter((p) => ['auto', 'request'].includes(p.withdraw)).length;
    return { days: GRACE_DAYS, due_ms: d ? +d.due_at : null, tokens: t.tokens, refundable };
  }

  async request(accountId, details = '') {
    const now = this.now(), id = crypto.randomUUID(), due = new Date(+now + GRACE_DAYS * 86400000);
    const made = await tx(this.pool, async (c) => {
      const { rows: [a] } = await c.query(`SELECT username,${identity} created FROM accounts WHERE id=$1 AND deleted_at IS NULL FOR UPDATE`, [accountId]);
      if (!a) throw new HttpError(404, 'missing', 'Compte absent.');
      if ((await c.query("SELECT 1 FROM admin_members WHERE account_id=$1 AND status<>'revoked'", [accountId])).rowCount)
        throw new HttpError(409, 'admin_account', 'Ce compte administre le jeu. Retire d’abord son accès à l’administration.');
      const { rows: [open] } = await c.query(`SELECT due_at,request_id FROM account_deletions WHERE account_id=$1 AND ${OPEN}`, [accountId]);
      if (open) return { reference: open.request_id, due: open.due_at };
      const { rows: [r] } = await c.query(`INSERT INTO privacy_requests(account_id,kind,details,created_at) VALUES($1,'erasure',$2,$3)
        ON CONFLICT(account_id,kind) WHERE completed_at IS NULL DO UPDATE SET details=excluded.details RETURNING id`, [accountId, details, now]);
      await c.query('INSERT INTO account_deletions(id,account_id,request_id,requested_at,due_at) VALUES($1,$2,$3,$4,$5)', [id, accountId, r.id, now, due]);
      await this.mail(c, accountId, `Empire World · Ton compte sera supprimé le ${day(due)}`, [
        `Ton compte ${a.username} sera supprimé le ${day(due)} (heure de Paris).`,
        `D’ici là, il fonctionne normalement et tu peux annuler ici :\n${this.link()}`,
        `Ensuite, tes annonces, tes enchères et tes contrats seront annulés, tes parcelles libérées. Tes employés, tes ducats et tes Jetons d’Empire seront perdus. Tes messages resteront sous le nom « ${GONE} ». Les preuves d’achat exigées par la loi sont conservées.`,
        'Tu n’as rien demandé ? Annule, puis change ton mot de passe.'].join('\n\n'), now);
      return { reference: r.id, due, created: a.created };
    });
    if (made.created) await this.record({ quoi: 'demande', id, compte: accountId, cree: made.created, le: now, pour: due });
    this.auth.wakeMailer?.();
    this.tell(accountId);
    return { reference: made.reference, due_ms: +made.due };
  }

  /** Par le joueur, ou par l'administration à sa demande (dans la transaction qui tient son journal). */
  async cancel(accountId, answer = 'Annulée par le joueur.', c = null, by = null) {
    const now = this.now();
    const work = async (db) => {
      const { rows: [d] } = await db.query(`UPDATE account_deletions SET cancelled_at=$2 WHERE account_id=$1 AND ${OPEN} AND due_at>$2 RETURNING id,request_id`, [accountId, now]);
      if (!d) throw new HttpError(409, 'deletion_closed', 'Aucune suppression à annuler sur ce compte.');
      await db.query('UPDATE privacy_requests SET completed_at=$2,answer=$3,closed_by=$4 WHERE id=$1 AND completed_at IS NULL', [d.request_id, now, answer, by]);
      await this.mail(db, accountId, 'Empire World · Suppression annulée', 'La suppression de ton compte est annulée. Rien n’a été effacé.', now);
      const { rows: [a] } = await db.query(`SELECT ${identity} created FROM accounts WHERE id=$1`, [accountId]);
      // Écrit avant la validation : dans le doute, un compte est gardé.
      await this.record({ quoi: 'annulation', id: d.id, compte: Number(accountId), cree: a.created, le: now });
    };
    await (c ? work(c) : tx(this.pool, work));
    const after = () => { this.auth.wakeMailer?.(); this.tell(accountId); };
    if (c) return after;
    after();
  }

  link() { return new URL('/v1/account/ui/?action=supprimer', this.config.publicOrigin).href; }
  mail(c, accountId, subject, body, now) {
    return c.query(`INSERT INTO service_mails(account_id,address,subject,body,created_at,send_due)
      SELECT account_id,address,$2,$3,$4,$4 FROM account_emails WHERE account_id=$1 AND confirmed`, [accountId, subject, body, now]);
  }
  tell(accountId) { for (const cl of this.world.clients) if (cl.accountId === Number(accountId)) cl.send({ type: 'account_changed' }); }

  // --- Exécution -------------------------------------------------------------------------------------------------------

  sweep() {
    if (!this.running && !this.stopped) this.running = this.run().catch((e) => this.log('suppression', e.message)).finally(() => { this.running = null; });
    return this.running;
  }
  async run() {
    const { rows } = await this.pool.query(`SELECT d.id,d.account_id,h.id hid,h.removed_at FROM account_deletions d
      LEFT JOIN holdings h ON h.account_id=d.account_id AND h.world_id=$2 WHERE ${OPEN} AND d.due_at<=$1 AND NOT ${paying('$1')}
      AND NOT EXISTS(SELECT 1 FROM admin_members m WHERE m.account_id=d.account_id AND m.status<>'revoked') ORDER BY d.due_at LIMIT 50`, [this.now(), this.world.worldId]);
    for (const d of rows) {
      if (this.stopped) return;
      try { await this.remove(d); } catch (e) { this.log('suppression', `demande ${d.id} : ${e.message}`); }
    }
  }

  async remove(d) {
    const { world } = this, friends = [];
    let done = false;
    await world.mutex.run(async () => {
      if (d.hid && !d.removed_at) {
        if (world.tickMs === 3600000) await world.advanceLocked(Date.now());
        // Deux temps : la base vérifie chaque séquestre rendu tant que les titres sont encore en place.
        await execute(world, { op: 'service_apply', action: 'wind_down', holding_id: d.hid }, '', async () => {});
        await execute(world, { op: 'service_apply', action: 'remove', holding_id: d.hid }, '', async (c) => {
          friends.push(...await this.eraseHolding(c, d.hid));
          done = await this.eraseAccount(c, d);
        });
      } else done = await tx(this.pool, (c) => this.eraseAccount(c, d));
    });
    for (const cl of [...world.clients]) if (cl.accountId === d.account_id) { world.clients.delete(cl); cl.invalidate(); }
    if (d.hid) for (const cl of world.clients) cl.send({ type: 'profiles_changed', holding_id: d.hid });
    if (friends.length) await emit(world, friends, { type: 'friends_changed' }).catch(() => {});
    if (done) { this.auth.wakeMailer?.(); this.log('suppression', `demande ${d.id} exécutée`); }
  }

  /** Ce qui appartient à la société dans ce monde. Renvoie les amis à prévenir. */
  async eraseHolding(c, hid) {
    const wid = this.world.worldId, args = [wid, hid];
    const { rows } = await c.query('DELETE FROM friendships WHERE world_id=$1 AND (lo=$2 OR hi=$2) RETURNING CASE WHEN lo=$2 THEN hi ELSE lo END AS peer', args);
    await c.query('DELETE FROM player_blocks WHERE world_id=$1 AND (holding_id=$2 OR target_id=$2)', args);
    for (const table of ['unread_chat_mentions', 'cash_entries', 'daily_cash', 'events']) await c.query(`DELETE FROM ${table} WHERE world_id=$1 AND holding_id=$2`, args);
    await c.query('DELETE FROM goods_settlements WHERE world_id=$1 AND buyer=$2', args);
    await c.query('DELETE FROM commands WHERE world_id=$1 AND holding_id=$2', args);
    await c.query("UPDATE holdings SET avatar=NULL,registration_name='',removed_at=$3 WHERE world_id=$1 AND id=$2", [...args, this.now()]);
    return rows.map((r) => r.peer);
  }

  /** Dernier monde quitté : l'identité disparaît. La ligne du compte reste, vide, pour les messages et les preuves d'achat. */
  async eraseAccount(c, d) {
    const now = this.now(), id = d.account_id;
    const { rows: [a] } = await c.query(`SELECT username,${identity} created FROM accounts WHERE id=$1 AND deleted_at IS NULL FOR UPDATE`, [id]);
    if (!a || (await c.query('SELECT 1 FROM holdings WHERE account_id=$1 AND removed_at IS NULL', [id])).rowCount) return false;
    const { rows: [e] } = await c.query('SELECT address FROM account_emails WHERE account_id=$1 AND confirmed', [id]);
    const bought = (await c.query('SELECT 1 FROM purchases WHERE account_id=$1 AND paid_at IS NOT NULL LIMIT 1', [id])).rowCount > 0;
    await c.query('DELETE FROM service_mails WHERE account_id=$1', [id]);
    if (e) await c.query(`INSERT INTO service_mails(address,subject,body,created_at,send_due) VALUES($1,'Empire World · Ton compte est supprimé',$2,$3,$3)`,
      [e.address, `Ton compte est supprimé, comme tu l’as demandé.${bought ? `\n\nLes preuves de tes achats sont conservées ${KEEP_PROOF_YEARS} ans, comme la loi l’exige.` : ''}\n\nTu n’as plus rien à faire.`, now]);
    for (const table of ['account_emails', 'sessions', 'marketing_choices', 'terms_acceptances', 'purchase_settings']) await c.query(`DELETE FROM ${table} WHERE account_id=$1`, [id]);
    await c.query("UPDATE privacy_requests SET details='',completed_at=coalesce(completed_at,$2),answer=CASE WHEN completed_at IS NULL THEN 'Compte supprimé automatiquement.' ELSE '' END WHERE account_id=$1", [id, now]);
    await c.query(`UPDATE accounts SET username=$2,username_key='#'||id,password_hash='-',marketing=false,marketing_changed_at=NULL,marketing_version=NULL,
      unsubscribe_key=gen_random_uuid(),verification_started_at=NULL,verification_due_at=NULL,last_email_request=NULL,deleted_at=$3 WHERE id=$1`, [id, GONE, now]);
    await c.query('UPDATE account_deletions SET completed_at=$2,proof=$3 WHERE id=$1', [d.id, now, bought ? { username: a.username, email: e?.address ?? null } : null]);
    // Écrit avant la validation : une ligne de trop se rejoue sans effet, une ligne manquante ferait revenir le compte.
    await this.record({ quoi: 'suppression', id: d.id, compte: id, cree: a.created, le: now });
    return true;
  }

  // --- Registre hors de la base ------------------------------------------------------------------------------------------

  async record(line) {
    if (!this.config.deletionsFile) return;
    await mkdir(path.dirname(this.config.deletionsFile), { recursive: true, mode: 0o700 });
    const f = await open(this.config.deletionsFile, 'a', 0o600);
    try { await f.appendFile(JSON.stringify(line) + '\n'); await f.sync(); } finally { await f.close(); }
  }

  /** Au démarrage : ce que la base restaurée a oublié. Sans restauration, rien ne change. */
  async replay() {
    const file = this.config.deletionsFile;
    if (!file) { this.log('suppression', 'registre non configuré (DELETIONS_FILE) : rien ne serait rejoué après une restauration'); return 0; }
    if (!existsSync(file)) return 0;
    // Pour chaque compte, seule la dernière décision compte.
    const last = new Map();
    for (const text of readFileSync(file, 'utf8').split('\n')) {
      let line; try { line = JSON.parse(text); } catch { continue; }   // dernière ligne coupée par une panne
      last.set(`${line.compte}/${line.cree}`, line);
    }
    let changed = 0;
    for (const line of last.values()) changed += await tx(this.pool, async (c) => {
      const { rows: [a] } = await c.query(`SELECT id FROM accounts WHERE id=$1 AND ${identity}=$2 AND deleted_at IS NULL FOR UPDATE`, [line.compte, line.cree]);
      if (!a) return 0;
      if (line.quoi === 'annulation') return (await c.query(`UPDATE account_deletions SET cancelled_at=$2 WHERE id=$1 AND ${OPEN}`, [line.id, line.le])).rowCount;
      await c.query(`UPDATE account_deletions SET cancelled_at=$3 WHERE account_id=$1 AND id<>$2 AND requested_at<=$3 AND ${OPEN}`, [a.id, line.id, line.le]);
      const due = line.quoi === 'suppression' ? line.le : line.pour;
      return (await c.query(`INSERT INTO account_deletions(id,account_id,requested_at,due_at) VALUES($1,$2,$3,$4)
        ON CONFLICT(id) DO UPDATE SET due_at=excluded.due_at WHERE account_deletions.due_at>excluded.due_at AND account_deletions.cancelled_at IS NULL`, [line.id, a.id, line.le, due])).rowCount;
    });
    if (changed) this.log('suppression', `${changed} décision(s) reprise(s) du registre`);
    return changed;
  }

  start() {
    this.timer = setInterval(() => this.sweep(), 60000);
    this.timer.unref();
    this.sweep();
  }
  async stop() { this.stopped = true; clearInterval(this.timer); await this.running; }
}
