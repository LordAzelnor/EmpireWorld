// Les coordonnées privées ne transitent que sur les routes du compte authentifié.
import crypto from 'node:crypto';
import { PNG } from 'pngjs';
import { tx } from './db.js';
import { HttpError, companyName } from './world.js';

export const MARKETING_VERSION = '2026-11-30';
export const digest = (value) => crypto.createHash('sha256').update(value).digest();
const bad = (code, message) => new HttpError(400, code, message);
export function emailAddress(input) {
  const s = String(input ?? '')
    .trim()
    .toLowerCase();
  const [local, domain] = s.split('@');
  if (
    s.length > 254 ||
    !/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+$/i.test(s) ||
    local.length > 64 ||
    local.startsWith('.') ||
    local.endsWith('.') ||
    local.includes('..') ||
    !domain.includes('.') ||
    !domain.split('.').every((l) => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(l))
  )
    throw bad('bad_email', 'Indique une adresse e-mail valide.');
  return s;
}
export function cleanLogo(input) {
  if (input == null || input === '') return null;
  try {
    if (typeof input !== 'string' || input.length > 131072 || !/^[A-Za-z0-9+/]+=*$/.test(input))
      throw Error();
    const raw = Buffer.from(input, 'base64');
    if (raw.length < 33 || raw.readUInt32BE(16) > 256 || raw.readUInt32BE(20) > 256) throw Error();
    const decoded = PNG.sync.read(raw);
    const png = PNG.sync.write(decoded);
    if (png.length > 98304) throw Error();
    return png;
  } catch {
    throw bad('bad_logo', 'Choisis une image PNG ou JPEG plus petite. Le logo précédent est conservé.');
  }
}
export async function beginGrace(c, id, now, timezone) {
  let zone = 'Europe/Paris';
  try {
    if (timezone) zone = new Intl.DateTimeFormat('fr', { timeZone: timezone }).resolvedOptions().timeZone;
  } catch {
    /* fuseau du monde */
  }
  await c.query(
    `UPDATE accounts SET verification_started_at=$2,
    verification_due_at=(($2::timestamptz AT TIME ZONE $3) + interval '7 days') AT TIME ZONE $3
    WHERE id=$1 AND verification_started_at IS NULL`,
    [id, now, zone],
  );
}
export async function recordChoice(c, id, agreed, now) {
  if (typeof agreed !== 'boolean') throw bad('bad_marketing', 'Choix des promotions invalide.');
  const r = await c.query(
    `UPDATE accounts SET marketing=$2,marketing_changed_at=$3,marketing_version=$4,
    unsubscribe_key=CASE WHEN $2 THEN gen_random_uuid() ELSE unsubscribe_key END
    WHERE id=$1 AND (marketing_changed_at IS NULL OR marketing<>$2)`,
    [id, agreed, now, MARKETING_VERSION],
  );
  if (r.rowCount)
    await c.query(
      'INSERT INTO marketing_choices(account_id,agreed,changed_at,wording_version) VALUES($1,$2,$3,$4)',
      [id, agreed, now, MARKETING_VERSION],
    );
}
export async function requestLink(c, id, rawAddress, now, resend = false) {
  const account = (await c.query('SELECT last_email_request FROM accounts WHERE id=$1 FOR UPDATE', [id]))
    .rows[0];
  const { rows } = await c.query('SELECT address,confirmed FROM account_emails WHERE account_id=$1', [id]);
  const pending = rows.find((e) => !e.confirmed)?.address;
  const address = resend ? pending : emailAddress(rawAddress);
  if (!address) throw bad('bad_email', 'Indique d’abord ton adresse e-mail.');
  if (rows.some((e) => e.confirmed && e.address === address))
    throw bad('already_confirmed', 'Cette adresse est déjà confirmée.');
  if (account.last_email_request && +now - +account.last_email_request < 60000)
    throw new HttpError(429, 'email_rate', 'Attends une minute avant de demander un autre lien.');
  await c.query('DELETE FROM account_emails WHERE account_id=$1 AND NOT confirmed', [id]);
  await c.query('INSERT INTO account_emails(address,account_id,send_due) VALUES($1,$2,$3)', [
    address,
    id,
    now,
  ]);
  await c.query('UPDATE accounts SET last_email_request=$2 WHERE id=$1', [id, now]);
}
export async function accountView(auth, a) {
  const {
    rows: [r],
  } = await auth.pool.query(
    `SELECT a.username,a.verification_due_at,a.marketing,h.id AS holding_id,
    coalesce(nullif(h.name,''), h.registration_name) AS company_name,h.logo_png,
    confirmed.address AS email, pending.address AS pending_email
    FROM accounts a JOIN holdings h ON h.account_id=a.id AND h.world_id=$2
    LEFT JOIN account_emails confirmed ON confirmed.account_id=a.id AND confirmed.confirmed
    LEFT JOIN account_emails pending ON pending.account_id=a.id AND NOT pending.confirmed WHERE a.id=$1`,
    [a.accountId, auth.world.worldId],
  );
  const { verification_due_at, logo_png, ...fields } = r;
  return {
    ...fields,
    logo: logo_png?.toString('base64') || '',
    due_ms: +verification_due_at,
    blocked: !r.email && +auth.now() >= +verification_due_at,
    needs_email: !r.email && !r.pending_email,
  };
}
export function conflict(e) {
  if (e.code !== '23505') throw e;
  if (e.constraint === 'account_emails_pkey')
    throw new HttpError(409, 'email_taken', 'Cette adresse ne peut pas être utilisée.');
  if (e.constraint === 'accounts_username_key_key')
    throw new HttpError(409, 'username_taken', 'Ce pseudo est déjà pris.');
  throw e;
}
export async function confirmAddress(auth, token) {
  if (typeof token !== 'string' || !/^[\w-]{43}$/.test(token))
    throw bad('invalid_link', 'Lien invalide ou expiré. Demande un nouveau lien dans le jeu.');
  const confirmedId = await tx(auth.pool, async (c) => {
    const hash = digest(token);
    const id = (await c.query('SELECT account_id FROM account_emails WHERE token_hash=$1', [hash])).rows[0]
      ?.account_id;
    if (id) {
      await c.query('SELECT id FROM accounts WHERE id=$1 FOR UPDATE', [id]);
      const row = await c.query(
        'SELECT address FROM account_emails WHERE account_id=$1 AND token_hash=$2 AND token_expires_at>$3 AND NOT confirmed FOR UPDATE',
        [id, hash, auth.now()],
      );
      if (row.rowCount) {
        await c.query('DELETE FROM account_emails WHERE account_id=$1 AND confirmed', [id]);
        await c.query(
          'UPDATE account_emails SET confirmed=true,token_hash=NULL,token_expires_at=NULL,send_due=NULL WHERE address=$1',
          [row.rows[0].address],
        );
        return id;
      }
    }
    throw bad('invalid_link', 'Lien invalide ou expiré. Demande un nouveau lien dans le jeu.');
  });
  for (const client of auth.world.clients)
    if (client.accountId === confirmedId) {
      client.verificationDue = Infinity;
      client.send({ type: 'account_changed' });
    }
}
export async function updateAccount(auth, a, body) {
  const id = a.accountId,
    now = auth.now(),
    world = auth.world;
  if (body.field === 'company') {
    const name = companyName(body.value);
    const draft = await auth.pool.query(
      'UPDATE holdings SET registration_name=$3 WHERE world_id=$1 AND id=$2 AND NOT founded',
      [world.worldId, a.holdingId, name],
    );
    if (!draft.rowCount) {
      const result = await world.submit(a, {
        command_id: crypto.randomUUID(),
        type: 'RenameSociety',
        payload: { name },
      });
      if (!result.accepted) throw bad('bad_company', 'Nom de compagnie refusé.');
    }
    return accountView(auth, a);
  }
  try {
    await tx(auth.pool, async (c) => {
      switch (body.field) {
        case 'email':
          await requestLink(c, id, body.value, now);
          break;
        case 'resend':
          await requestLink(c, id, null, now, true);
          break;
        case 'marketing':
          await recordChoice(c, id, body.value, now);
          break;
        case 'username': {
          auth.validateUsername(body.value);
          await c.query('UPDATE accounts SET username=$2,username_key=$3 WHERE id=$1', [
            id,
            body.value,
            body.value.toLowerCase(),
          ]);
          break;
        }
        case 'logo':
          await c.query('UPDATE holdings SET logo_png=$3 WHERE world_id=$1 AND id=$2', [
            world.worldId,
            a.holdingId,
            cleanLogo(body.value),
          ]);
          break;
        case 'password':
          await auth.changePassword(c, id, a.sessionId, body.current, body.value, now);
          break;
        default:
          throw bad('bad_field', 'Champ inconnu.');
      }
    });
  } catch (e) {
    conflict(e);
  }
  if (body.field === 'password')
    for (const cl of world.clients) if (cl.accountId === id && cl.sessionId !== a.sessionId) cl.invalidate();
  if (['username', 'logo'].includes(body.field))
    for (const cl of world.clients) cl.send({ type: 'profiles_changed', holding_id: a.holdingId });
  return accountView(auth, a);
}
