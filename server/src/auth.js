// Comptes et sessions. Mot de passe : scrypt (Node, sans dépendance native). Jeton de session : 32 octets aléatoires, seul son SHA-256 est stocké.
import crypto from 'node:crypto';
import { promisify } from 'node:util';
import { acceptTerms, beginGrace, cleanAvatar, requestLink, recordChoice, conflict, accountView } from './account.js';
import { published, termsVersion } from './legal.js';
import { tx } from './db.js';
import { HttpError, companyName } from './world.js';

const scrypt = promisify(crypto.scrypt);
const N = 16384, R = 8, P = 1;

export async function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const key = await scrypt(password, salt, 64, { N, r: R, p: P });
  return `scrypt$${N}$${R}$${P}$${salt.toString('base64')}$${key.toString('base64')}`;
}

export async function verifyPassword(password, stored) {
  const [alg, n, r, p, salt, hash] = stored.split('$');
  if (alg !== 'scrypt') return false;
  const expected = Buffer.from(hash, 'base64');
  const key = await scrypt(password, Buffer.from(salt, 'base64'), expected.length, { N: Number(n), r: Number(r), p: Number(p) });
  return crypto.timingSafeEqual(key, expected);
}

const sha256 = (s) => crypto.createHash('sha256').update(s).digest();

export class Auth {
  constructor({ pool, world, sessionDays, now }) { this.pool = pool; this.world = world; this.sessionDays = sessionDays; this.now = now; }

  validateUsername(username) {
    if (typeof username !== 'string' || !/^[\p{L}\p{N}_.-]{3,24}$/u.test(username)) throw new HttpError(400, 'bad_username', 'pseudo : 3 à 24 caractères (lettres, chiffres, _ . -)');
  }

  validatePassword(password) {
    if (typeof password !== 'string' || password.length < 8 || password.length > 200) throw new HttpError(400, 'bad_password', 'mot de passe : 8 caractères minimum');
  }

  async changePassword(client, accountId, sessionId, current, replacement, now) {
    this.validatePassword(replacement);
    const result = await client.query('SELECT password_hash FROM accounts WHERE id=$1 FOR UPDATE', [accountId]);
    if (typeof current !== 'string' || current.length > 200 || !(await verifyPassword(current, result.rows[0].password_hash))) {
      throw new HttpError(400, 'current_password', 'Le mot de passe actuel est incorrect.');
    }
    await client.query('UPDATE accounts SET password_hash=$2 WHERE id=$1', [accountId, await hashPassword(replacement)]);
    await client.query('UPDATE sessions SET revoked_at=$3 WHERE account_id=$1 AND id<>$2 AND revoked_at IS NULL', [accountId, sessionId, now]);
  }

  async createSession(client, accountId, minutes = this.sessionDays * 1440) {
    const token = crypto.randomBytes(32).toString('base64url');
    await client.query('INSERT INTO sessions (account_id, token_hash, expires_at) VALUES ($1,$2, now() + ($3 || \' minutes\')::interval)', [accountId, sha256(token), String(minutes)]);
    return token;
  }

  async register({username,password,email,company_name,avatar,marketing=false,timezone,terms,terms_version}, onRegistered) {
    this.validateUsername(username);
    this.validatePassword(password);
    const company = companyName(company_name);
    const avatarId = cleanAvatar(avatar);
    const now = this.now();
    const hash = await hashPassword(password);
    let out;
    try {
      out = await tx(this.pool, async (c) => {
        const a = await c.query('INSERT INTO accounts (username, username_key, password_hash) VALUES ($1,$2,$3) RETURNING id', [username, username.toLowerCase(), hash]);
        const accountId = a.rows[0].id;
        await acceptTerms(c,this.world,accountId,terms_version,terms,now);
        await beginGrace(c,accountId,now,timezone);
        await requestLink(c,accountId,email,now);
        await recordChoice(c,accountId,marketing,now);
        const h = await c.query('INSERT INTO holdings (world_id, account_id,registration_name,avatar) VALUES ($1,$2,$3,$4) RETURNING id', [this.world.worldId, accountId,company,avatarId]);
        if (onRegistered) await onRegistered(c,accountId);
        const token = onRegistered ? null : await this.createSession(c, accountId);
        return { accountId, holdingId: h.rows[0].id, token };
      });
    } catch (e) {
      conflict(e);
    }
    await this.world.ensureHolding(out.holdingId);
    return { token: out.token, username, holding_id: out.holdingId, account:await accountView(this,out) };
  }

  async login(username, password, timezone) {
    if (typeof username !== 'string' || typeof password !== 'string' || password.length > 200) throw new HttpError(400, 'bad_credentials', 'identifiants invalides');
    const a = await this.pool.query('SELECT id, username, password_hash FROM accounts WHERE username_key=$1', [username.toLowerCase()]);
    const row = a.rows[0];
    const ok = row ? await verifyPassword(password, row.password_hash) : (await verifyPassword(password, `scrypt$${N}$${R}$${P}$AAAAAAAAAAAAAAAAAAAAAA==$${Buffer.alloc(64).toString('base64')}`), false);
    if (!ok) throw new HttpError(401, 'bad_credentials', 'pseudo ou mot de passe incorrect');
    const holdingId = await this.enterWorld(row.id);
    const token = await tx(this.pool, async c=>{
      const current = await c.query('SELECT password_hash FROM accounts WHERE id=$1 FOR UPDATE',[row.id]);
      if(current.rows[0].password_hash!==row.password_hash) throw new HttpError(401,'bad_credentials','Reconnecte-toi.');
      await beginGrace(c,row.id,this.now(),timezone);
      return this.createSession(c,row.id);
    });
    return { token, username: row.username, holding_id: holdingId, account:await accountView(this,{accountId:row.id}) };
  }

  /** Société de ce compte dans ce monde ; créée à sa première entrée. */
  async enterWorld(accountId) {
    const find = async () => (await this.pool.query('SELECT id FROM holdings WHERE world_id=$1 AND account_id=$2', [this.world.worldId, accountId])).rows[0]?.id;
    const known = await find();
    if (known) return known;
    const inserted = await this.pool.query('INSERT INTO holdings (world_id, account_id) VALUES ($1,$2) ON CONFLICT(world_id,account_id) DO NOTHING RETURNING id', [this.world.worldId, accountId]);
    if (!inserted.rowCount) return find();
    await this.world.ensureHolding(inserted.rows[0].id);
    return inserted.rows[0].id;
  }

  /** Compte d'une session valide, même s'il n'a pas encore de société dans ce monde. */
  async sessionAccount(token) {
    if (typeof token !== 'string' || token.length < 20 || token.length > 100) return null;
    const r = await this.pool.query('SELECT account_id FROM sessions WHERE token_hash=$1 AND revoked_at IS NULL AND expires_at > now()', [sha256(token)]);
    return r.rows[0]?.account_id ?? null;
  }

  /** Société et compte identifiés par la SESSION : jamais par ce que le client déclare. */
  async authenticate(token) {
    if (typeof token !== 'string' || token.length < 20 || token.length > 100) return null;
    const r = await this.pool.query(
      `SELECT s.id AS session_id, s.expires_at, a.id AS account_id, a.username, h.id AS holding_id,a.verification_due_at, EXISTS(SELECT 1 FROM account_emails e WHERE e.account_id=a.id AND e.confirmed) AS verified,
              ($3::text IS NOT NULL AND NOT EXISTS(SELECT 1 FROM terms_acceptances t WHERE t.account_id=a.id AND t.version=$3)) AS terms_due
         FROM sessions s JOIN accounts a ON a.id = s.account_id JOIN holdings h ON h.account_id = a.id AND h.world_id = $2
        WHERE s.token_hash = $1 AND s.revoked_at IS NULL AND s.expires_at > now()`, [sha256(token), this.world.worldId, published(this.world) ? termsVersion(this.world) : null]);
    const row = r.rows[0];
    if (row && !row.verification_due_at) {
      await beginGrace(this.pool,row.account_id,this.now());
      return this.authenticate(token);
    }
    return row ? { termsDue: row.terms_due, verificationDue:row.terms_due ? 0 : row.verified ? Infinity : +row.verification_due_at, sessionId: row.session_id, expiresAt: row.expires_at.getTime(), accountId: row.account_id, username: row.username, holdingId: row.holding_id } : null;
  }

  async logout(sessionId) {
    await this.pool.query('UPDATE sessions SET revoked_at = now() WHERE id=$1', [sessionId]);
    for (const client of this.world.clients) {
      if (client.sessionId === sessionId) { this.world.clients.delete(client); client.invalidate(); }
    }
  }
}
