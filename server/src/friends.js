import { tx } from './db.js';
import { HttpError } from './world.js';
import { emit as notifyParticipants } from './chat.js';
import { checkContact } from './blocks.js';

// L'identité et le monde proviennent exclusivement de la session authentifiée.
async function list(pool, worldId, me) {
  const { rows } = await pool.query(`
    SELECT id, CASE WHEN lo=$2 THEN hi ELSE lo END AS peer,
      CASE WHEN accepted THEN 'friends' WHEN sender=$2 THEN 'sent' ELSE 'received' END AS state
    FROM friendships WHERE world_id=$1 AND (lo=$2 OR hi=$2) ORDER BY id DESC`, [worldId, me]);
  return { relations: rows };
}

export function attachFriends(app, world, needGame) {
  const wid = world.worldId;
  app.get('/v1/friends', needGame, async (req, res) => {
    res.json(await list(world.pool, wid, req.account.holdingId));
  });

  app.post('/v1/friends', needGame, async (req, res) => {
    const me = req.account.holdingId;
    const { peer, action, id } = req.body ?? {};
    if (!Number.isSafeInteger(peer) || peer <= 0 || peer === me ||
        !['request', 'accept', 'decline', 'cancel', 'remove'].includes(action) ||
        (action !== 'request' && (!Number.isSafeInteger(id) || id <= 0))) {
      throw new HttpError(400, 'invalid_friend_action', 'Demande incorrecte.');
    }
    const pair = [wid, Math.min(me, peer), Math.max(me, peer)];
    const changed = await tx(world.pool, async c => {
      if (action === 'request') {
        // Une seule ligne par paire. Deux demandes croisées ne valent pas acceptation.
        const eligible = await c.query(`SELECT id FROM holdings WHERE world_id=$1
          AND id IN ($2,$3) AND founded ORDER BY id FOR KEY SHARE`, pair);
        if (eligible.rowCount !== 2)
          throw new HttpError(404, 'unknown_player', 'Joueur indisponible.');
        await checkContact(c, wid, me, peer);
        const added = await c.query(`INSERT INTO friendships(world_id,lo,hi,sender)
          VALUES ($1,$2,$3,$4) ON CONFLICT (world_id,lo,hi) DO NOTHING`, [...pair, me]);
        return added.rowCount === 1;
      }
      // L'identifiant protège une nouvelle invitation des actions tardives sur l'ancienne.
      const sender = action === 'cancel' ? me : peer;
      const where = 'world_id=$1 AND lo=$2 AND hi=$3 AND id=$4';
      const result = action === 'accept'
        ? await c.query(`UPDATE friendships SET accepted=true WHERE ${where}
          AND sender=$5 AND NOT accepted`, [...pair, id, sender])
        : await c.query(`DELETE FROM friendships WHERE ${where}
          AND (CASE WHEN $6 THEN accepted ELSE NOT accepted AND sender=$5 END)`,
          [...pair, id, sender, action === 'remove']);
      if (result.rowCount !== 1)
        throw new HttpError(409, 'friend_state_changed', 'Cette relation a changé. Liste actualisée.');
      return true;
    });
    if (changed) {
      // Signal sans données de profil. La liste est relue via la session de chaque participant.
      await notifyParticipants(world, [me, peer], {type:'friends_changed'}).catch(() => {});
    }
    res.json(await list(world.pool, wid, me));
  });
}
