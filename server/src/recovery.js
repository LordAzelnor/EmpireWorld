import { digest, emailAddress, requestLink } from './account.js';
import { hashPassword } from './auth.js';
import { tx } from './db.js';
import { HttpError } from './world.js';

export const RESET_MINUTES = 30;
const minute = 60000;

// Les demandes publiques répondent de façon identique ; seul le travail mis en file varie.
export async function requestMail(auth, raw, reset) {
  let address;
  try { address = emailAddress(raw); } catch { return; }
  const now = auth.now();
  await tx(auth.pool, async c => {
    const { rows: [entry] } = await c.query(
      'SELECT account_id,confirmed FROM account_emails WHERE address=$1' + (reset ? ' FOR KEY SHARE' : ''), [address]);
    if (!entry || entry.confirmed !== reset) return;
    if (reset) {
      await c.query(`INSERT INTO password_resets(address, requested_at, send_due) VALUES ($1,$2,$2)
        ON CONFLICT(address) DO UPDATE SET requested_at=$2,send_due=$2,attempts=0
        WHERE password_resets.requested_at <= $3`, [address, now, new Date(+now-minute)]);
    } else {
      try { await requestLink(c, entry.account_id, address, now, true); }
      catch (e) { if (!['email_rate','bad_email','already_confirmed'].includes(e.code)) throw e; }
    }
  });
  auth.wakeMailer();
}

export async function resetPassword(auth, token, password) {
  const invalid = () => new HttpError(400, 'invalid_link', 'Ce lien a expiré ou a déjà servi.');
  if (typeof token !== 'string' || !/^[\w-]{43}$/.test(token)) throw invalid();
  auth.validatePassword(password);
  const key = digest(token), now = auth.now();
  const id = await tx(auth.pool, async c => {
    const {rows:[owner]} = await c.query(`SELECT e.account_id FROM account_emails e JOIN password_resets r USING(address)
      WHERE e.confirmed AND r.token_hash=$1 AND r.expires_at>$2`, [key,now]);
    if (!owner) throw invalid();
    await c.query('SELECT id FROM accounts WHERE id=$1 FOR UPDATE',[owner.account_id]);
    const used = await c.query(`DELETE FROM password_resets r USING account_emails e
      WHERE r.address=e.address AND e.account_id=$3 AND e.confirmed AND r.token_hash=$1 AND r.expires_at>$2`,[key,now,owner.account_id]);
    if (!used.rowCount) throw invalid();
    await c.query('UPDATE accounts SET password_hash=$2 WHERE id=$1',[owner.account_id,await hashPassword(password)]);
    await c.query('UPDATE sessions SET revoked_at=$2 WHERE account_id=$1 AND revoked_at IS NULL',[owner.account_id,now]);
    return owner.account_id;
  });
  for (const cl of auth.world.clients) if (cl.accountId === id) cl.invalidate();
}
