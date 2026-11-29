// Comptes et sessions. Mot de passe : scrypt (Node, sans dépendance native). Jeton de session : 32 octets aléatoires, seul son SHA-256 est stocké.
import crypto from 'node:crypto';
import { promisify } from 'node:util';
import { tx } from './db.js';
import { HttpError } from './world.js';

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
  constructor({ pool, world, sessionDays }) { this.pool = pool; this.world = world; this.sessionDays = sessionDays; }

  validateCredentials(username, password) {
    if (typeof username !== 'string' || !/^[\p{L}\p{N}_.-]{3,24}$/u.test(username)) throw new HttpError(400, 'bad_username', 'pseudo : 3 à 24 caractères (lettres, chiffres, _ . -)');
    if (typeof password !== 'string' || password.length < 8 || password.length > 200) throw new HttpError(400, 'bad_password', 'mot de passe : 8 caractères minimum');
  }

  async createSession(client, accountId) {
    const token = crypto.randomBytes(32).toString('base64url');
    await client.query('INSERT INTO sessions (account_id, token_hash, expires_at) VALUES ($1,$2, now() + ($3 || \' days\')::interval)', [accountId, sha256(token), String(this.sessionDays)]);
    return token;
  }

  async register(username, password) {
    this.validateCredentials(username, password);
    const hash = await hashPassword(password);
    let out;
    try {
      out = await tx(this.pool, async (c) => {
        const a = await c.query('INSERT INTO accounts (username, username_key, password_hash) VALUES ($1,$2,$3) RETURNING id', [username, username.toLowerCase(), hash]);
        const accountId = a.rows[0].id;
        const h = await c.query('INSERT INTO holdings (world_id, account_id) VALUES ($1,$2) RETURNING id', [this.world.worldId, accountId]);
        const token = await this.createSession(c, accountId);
        return { accountId, holdingId: h.rows[0].id, token };
      });
    } catch (e) {
      if (e.code === '23505') throw new HttpError(409, 'username_taken', 'ce pseudo est déjà pris');
      throw e;
    }
    await this.world.ensureHolding(out.holdingId);
    return { token: out.token, username, holding_id: out.holdingId };
  }

  async login(username, password) {
    if (typeof username !== 'string' || typeof password !== 'string') throw new HttpError(400, 'bad_credentials', 'identifiants invalides');
    const a = await this.pool.query('SELECT id, username, password_hash FROM accounts WHERE username_key=$1', [username.toLowerCase()]);
    const row = a.rows[0];
    const ok = row ? await verifyPassword(password, row.password_hash) : (await verifyPassword(password, `scrypt$${N}$${R}$${P}$AAAAAAAAAAAAAAAAAAAAAA==$${Buffer.alloc(64).toString('base64')}`), false);
    if (!ok) throw new HttpError(401, 'bad_credentials', 'pseudo ou mot de passe incorrect');
    const h = await this.pool.query('SELECT id FROM holdings WHERE world_id=$1 AND account_id=$2', [this.world.worldId, row.id]);
    let holdingId = h.rows[0]?.id;
    if (!holdingId) {
      holdingId = (await this.pool.query('INSERT INTO holdings (world_id, account_id) VALUES ($1,$2) RETURNING id', [this.world.worldId, row.id])).rows[0].id;
      await this.world.ensureHolding(holdingId);
    }
    const token = await tx(this.pool, (c) => this.createSession(c, row.id));
    return { token, username: row.username, holding_id: holdingId };
  }

  /** Société et compte identifiés par la SESSION : jamais par ce que le client déclare. */
  async authenticate(token) {
    if (typeof token !== 'string' || token.length < 20 || token.length > 100) return null;
    const r = await this.pool.query(
      `SELECT s.id AS session_id, s.expires_at, a.id AS account_id, a.username, h.id AS holding_id
         FROM sessions s JOIN accounts a ON a.id = s.account_id JOIN holdings h ON h.account_id = a.id AND h.world_id = $2
        WHERE s.token_hash = $1 AND s.revoked_at IS NULL AND s.expires_at > now()`, [sha256(token), this.world.worldId]);
    const row = r.rows[0];
    return row ? { sessionId: row.session_id, expiresAt: row.expires_at.getTime(), accountId: row.account_id, username: row.username, holdingId: row.holding_id } : null;
  }

  async logout(sessionId) {
    await this.pool.query('UPDATE sessions SET revoked_at = now() WHERE id=$1', [sessionId]);
    for (const client of this.world.clients) {
      if (client.sessionId === sessionId) { this.world.clients.delete(client); client.invalidate(); }
    }
  }
}
