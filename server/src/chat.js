// Les fils sont adressés par correspondant. La session fournit toujours l'autre moitié de la paire.
import { tx } from './db.js';
import { HttpError } from './world.js';
import { checkContact } from './blocks.js';

const PAGE = 30;
const fields = `m.id, m.author_id, m.recipient_id, m.body, m.read_at,
  (extract(epoch from m.created_at) * 1000)::bigint AS time_ms,
  coalesce(nullif(h.name,''), a.username) AS author_name, a.username AS author_username`;
const sources = `chat_messages m JOIN holdings h ON (h.world_id,h.id)=(m.world_id,m.author_id)
  JOIN accounts a ON a.id=h.account_id`;

// Les messages d'un joueur que je bloque n'existent plus pour moi, où qu'il les écrive.
const visible = (me) => `NOT EXISTS(SELECT 1 FROM player_blocks b WHERE (b.world_id,b.holding_id,b.target_id)=(m.world_id,${me},m.author_id))`;

function forViewer(message, holdingId) {
  return { ...message, is_own: message.author_id === holdingId };
}

function number(value) {
  if (!/^\d+$/.test(String(value)) || !Number.isSafeInteger(Number(value)) || Number(value) <= 0)
    throw new HttpError(400, 'invalid_id', 'Identifiant incorrect');
  return Number(value);
}
// Les pseudos de connexion sont uniques et peuvent contenir des lettres Unicode, chiffres, points, tirets et soulignés.
async function saveMentions(c, worldId, author, messageId, body) {
  const names = [...body.matchAll(/(?<![\p{L}\p{N}_.@-])@([\p{L}\p{N}_.-]+)/gu)].map(match => match[1].toLowerCase());
  if (!names.length) return [];
  // Une phrase peut se terminer par « @Pseudo. ». Un pseudo qui inclut réellement le point est prioritaire.
  const keys = names.flatMap(name => [name, name.replace(/\.+$/, '')]);
  const { rows } = await c.query(`SELECT a.username_key, h.id FROM accounts a
    JOIN holdings h ON h.account_id=a.id WHERE h.world_id=$1 AND a.username_key=ANY($2::text[])
    AND NOT EXISTS(SELECT 1 FROM player_blocks b WHERE (b.world_id,b.holding_id,b.target_id)=(h.world_id,h.id,$3))`, [worldId, keys, author]);
  const holdings = new Map(rows.map(r => [r.username_key, r.id]));
  const mentions = new Set(names.map(name => holdings.get(name) ?? holdings.get(name.replace(/\.+$/, ''))));
  mentions.delete(undefined);
  mentions.delete(author);
  const ids = [...mentions];
  if (ids.length) await c.query(`INSERT INTO unread_chat_mentions(world_id, holding_id, message_id)
    SELECT $1, unnest($2::bigint[]), $3`, [worldId, ids, messageId]);
  return ids;
}

export async function emit(world, participants, event, mentions = []) {
  const recipients = [...world.clients].filter(client => !participants || participants.includes(client.holdingId));
  if (!recipients.length) return;
  // Une autre passerelle du même cluster peut avoir révoqué la session depuis l'abonnement WSS.
  const { rows } = await world.pool.query(`SELECT s.id, h.id AS holding FROM sessions s
    JOIN holdings h ON h.account_id=s.account_id AND h.world_id=$1
    WHERE s.id=ANY($2::bigint[]) AND s.revoked_at IS NULL AND s.expires_at>now()`,
    [world.worldId, recipients.map(client => client.sessionId)]);
  const active = new Map(rows.map(row => [row.id, row.holding]));
  const deaf = !event.message ? new Set() : new Set((await world.pool.query(
    'SELECT holding_id FROM player_blocks WHERE world_id=$1 AND target_id=$2', [world.worldId, event.message.author_id])).rows.map(r => r.holding_id));
  for (const client of recipients) {
    if (active.get(client.sessionId) !== client.holdingId) client.invalidate();
    else if (world.clients.has(client)) {
      if (!event.message) { client.send(event); continue; }
      if (deaf.has(client.holdingId)) continue;
      const message = forViewer(event.message, client.holdingId);
      if (mentions.includes(client.holdingId)) message.mention_unread = true;
      client.send({ ...event, message });
    }
  }
}

export function attachChat(app, world, needAuth) {
  const wid = world.worldId;
  app.use('/v1/chat', needAuth);
  app.get('/v1/chat/online', async (req, res) => {
    const sessions = [...world.clients].map(client => client.sessionId);
    const { rows } = await world.pool.query(`SELECT DISTINCT a.username FROM sessions s
      JOIN accounts a ON a.id=s.account_id JOIN holdings h ON h.account_id=a.id
      WHERE h.world_id=$1 AND h.id<>$2 AND s.id=ANY($3::bigint[]) AND s.revoked_at IS NULL AND s.expires_at>now()
      ORDER BY a.username`, [wid, req.account.holdingId, sessions]);
    res.json({ players: rows.map(row => row.username) });
  });

  app.get('/v1/chat/mentions', async (req, res) => {
    const { rowCount } = await world.pool.query(
      'SELECT 1 FROM unread_chat_mentions WHERE world_id=$1 AND holding_id=$2 LIMIT 1', [wid, req.account.holdingId]);
    res.json({ unread: rowCount > 0 });
  });

  app.get('/v1/chat/inbox', async (req, res) => {
    const me = req.account.holdingId;
    const threads = await world.pool.query(`
      WITH mine AS (
        SELECT id, body, CASE WHEN author_id=$2 THEN recipient_id ELSE author_id END AS peer,
               recipient_id=$2 AND read_at IS NULL AS unread
        FROM chat_messages WHERE world_id=$1 AND recipient_id IS NOT NULL AND (author_id=$2 OR recipient_id=$2)
      ), latest AS (
        SELECT DISTINCT ON (peer) peer,id,body,count(*) FILTER (WHERE unread) OVER (PARTITION BY peer)::int AS unread
        FROM mine ORDER BY peer,id DESC
      ) SELECT l.*, coalesce(nullif(h.name,''),a.username) AS name, a.username FROM latest l
        JOIN holdings h ON (h.world_id,h.id)=($1,l.peer) JOIN accounts a ON a.id=h.account_id
        WHERE NOT EXISTS(SELECT 1 FROM player_blocks b WHERE (b.world_id,b.holding_id,b.target_id)=($1,$2,l.peer)) ORDER BY l.id DESC`, [wid, me]);
    res.json({ threads: threads.rows, total: threads.rows.reduce((n, r) => n + r.unread, 0) });
  });

  // Aucun identifiant de fil arbitraire ni paramètre de monde ne vient du client.
  app.param('channel', async (req, _res, next, channel) => {
    if (channel !== 'global') {
      const peer = number(channel);
      const member = await world.pool.query('SELECT 1 FROM holdings WHERE world_id=$1 AND id=$2', [wid, peer]);
      if (peer === req.account.holdingId || !member.rowCount) throw new HttpError(404, 'no_peer', 'Correspondant introuvable');
      req.peer = peer;
    }
    next();
  });

  app.get('/v1/chat/:channel', async (req, res) => {
    const me = req.account.holdingId, peer = req.peer;
    const after = req.query.after !== undefined;
    if (after && req.query.before !== undefined) throw new HttpError(400, 'invalid_cursor', 'Choisis une seule direction de lecture');
    const params = [wid, me];
    let selection = fields;
    let filter = 'm.pair_low IS NULL';
    if (peer) {
      params.push(Math.min(peer, me), Math.max(peer, me));
      filter = 'm.pair_low=$3 AND m.pair_high=$4';
    } else {
      selection += `, EXISTS(SELECT 1 FROM unread_chat_mentions u
        WHERE (u.world_id,u.holding_id,u.message_id)=(m.world_id,$2,m.id)) AS mention_unread`;
    }
    const cursor = after ? req.query.after : req.query.before;
    if (cursor !== undefined) {
      params.push(after && cursor === '0' ? 0 : number(cursor));
      filter += ` AND m.id ${after ? '>' : '<'} $${params.length}`;
    }
    const { rows } = await world.pool.query(`SELECT ${selection} FROM ${sources} WHERE m.world_id=$1 AND m.removed_at IS NULL AND ${visible('$2')} AND ${filter}
      ORDER BY m.id ${after ? 'ASC' : 'DESC'} LIMIT ${PAGE + 1}`, params);
    const page = rows.slice(0, PAGE).map(message => forViewer(message, me));
    res.json({ messages: after ? page : page.reverse(), more: rows.length > PAGE });
  });

  app.post('/v1/chat/:channel', async (req, res) => {
    const me = req.account.holdingId, peer = req.peer ?? null;
    const body = typeof req.body?.body === 'string' ? req.body.body.trim() : '';
    const key = req.body?.send_id;
    if (!body || [...body].length > 500 || /[\u0000-\u0008\u000b-\u001f\u007f]/u.test(body))
      throw new HttpError(400, 'invalid_text', 'Écris un message de 1 à 500 caractères');
    if (typeof key !== 'string' || !/^[A-Za-z0-9_-]{8,64}$/.test(key))
      throw new HttpError(400, 'invalid_send_id', 'Identifiant d’envoi incorrect');
    const result = await tx(world.pool, async (c) => {
      // Attribuer les numéros dans l'ordre des commits, pour que le curseur de pagination ne saute aucun envoi.
      await c.query('SELECT pg_advisory_xact_lock(5063,$1)', [wid]);
      const existing = await c.query(`SELECT ${fields} FROM ${sources} WHERE m.world_id=$1 AND m.author_id=$2 AND m.send_id=$3`, [wid, me, key]);
      if (existing.rowCount) {
        const message = existing.rows[0];
        if (message.body !== body || message.recipient_id !== peer) throw new HttpError(409, 'send_conflict', 'Cet identifiant correspond à un autre envoi');
        return { message, replayed: true };
      }
      if (peer) await checkContact(c, wid, me, peer);
      const recent = await c.query(`SELECT count(*)::int AS n FROM chat_messages WHERE world_id=$1 AND author_id=$2
        AND created_at>clock_timestamp()-interval '10 seconds'`, [wid, me]);
      if (recent.rows[0].n >= 8) throw new HttpError(429, 'rate_limited', 'Patiente quelques secondes avant de réessayer');
      const inserted = await c.query('INSERT INTO chat_messages(world_id,author_id,recipient_id,body,send_id) VALUES($1,$2,$3,$4,$5) RETURNING id', [wid, me, peer, body, key]);
      const row = await c.query(`SELECT ${fields} FROM ${sources} WHERE m.id=$1`, [inserted.rows[0].id]);
      const mentions = peer ? [] : await saveMentions(c, wid, me, inserted.rows[0].id, body);
      return { message: row.rows[0], replayed: false, mentions };
    });
    if (!result.replayed) await emit(world, peer ? [me, peer] : null, { type: 'chat_message', message: result.message }, result.mentions);
    if (world.faults.fire('drop_response', 'ChatSend')) { req.socket.destroy(); return; }
    res.json({ message: forViewer(result.message, me), replayed: result.replayed });
  });

  app.post('/v1/chat/:channel/read', async (req, res) => {
    const ids = req.body?.ids;
    if (!Array.isArray(ids) || !ids.length || ids.length > 100)
      throw new HttpError(400, 'invalid_read', 'Messages à marquer comme lus incorrects');
    const me = req.account.holdingId;
    if (!req.peer) {
      const { rows } = await world.pool.query(`DELETE FROM unread_chat_mentions WHERE world_id=$1 AND holding_id=$2
        AND message_id=ANY($3::bigint[]) RETURNING message_id`, [wid, me, ids.map(number)]);
      if (rows.length) await emit(world, [me], { type: 'chat_mentions_read', ids: rows.map(r => r.message_id) });
      return res.json({ ok: true });
    }
    const updated = await world.pool.query(`UPDATE chat_messages SET read_at=now() WHERE world_id=$1 AND author_id=$2
      AND recipient_id=$3 AND read_at IS NULL AND id=ANY($4::bigint[]) RETURNING id`, [wid, req.peer, me, ids.map(number)]);
    if (updated.rowCount) await emit(world, [me], { type: 'chat_read', peer: req.peer, ids: updated.rows.map(r => r.id) });
    res.json({ ok: true });
  });
}
