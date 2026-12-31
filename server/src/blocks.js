// Blocage entre joueurs, à sens unique et silencieux : le joueur bloqué reçoit les mêmes réponses que face à un joueur absent.
// Le marché, les enchères et les contrats déjà actifs ne changent pas.
import { execute } from './admin/operations.js';
import { emit } from './chat.js';
import { HttpError } from './world.js';

/** `holder` a-t-il bloqué `target` ? */
export async function blocked(c, worldId, holder, target) {
  return (await c.query('SELECT 1 FROM player_blocks WHERE world_id=$1 AND holding_id=$2 AND target_id=$3', [worldId, holder, target])).rowCount > 0;
}

const present = async (c, worldId, id) => (await c.query('SELECT 1 FROM holdings WHERE world_id=$1 AND id=$2 AND removed_at IS NULL', [worldId, id])).rowCount > 0;

/** Contact (message, demande d'ami) de `me` vers `peer`. */
export async function checkContact(c, worldId, me, peer) {
  if (await blocked(c, worldId, peer, me) || !(await present(c, worldId, peer))) throw new HttpError(404, 'unknown_player', 'Joueur indisponible.');
  if (await blocked(c, worldId, me, peer)) throw new HttpError(409, 'player_blocked', 'Débloque d’abord ce joueur.');
}

async function list(world, me) {
  const { rows } = await world.pool.query(`SELECT b.target_id AS id, a.username, coalesce(nullif(h.name,''),a.username) AS name
    FROM player_blocks b JOIN holdings h ON (h.world_id,h.id)=(b.world_id,b.target_id) JOIN accounts a ON a.id=h.account_id
    WHERE b.world_id=$1 AND b.holding_id=$2 ORDER BY b.created_at DESC, b.target_id`, [world.worldId, me]);
  return { blocked: rows };
}

export function attachBlocks(app, world, needGame) {
  const wid = world.worldId;
  app.get('/v1/blocks', needGame, async (req, res) => res.json(await list(world, req.account.holdingId)));

  app.post('/v1/blocks', needGame, async (req, res) => {
    const me = req.account.holdingId, { peer, block } = req.body ?? {};
    if (!Number.isSafeInteger(peer) || peer <= 0 || peer === me || typeof block !== 'boolean') throw new HttpError(400, 'invalid_block', 'Demande incorrecte.');
    world.checkRate(req.account.accountId);
    let unfriended = false;
    if (block) {
      if (!(await present(world.pool, wid, peer))) throw new HttpError(404, 'unknown_player', 'Joueur indisponible.');
      // Le blocage, la fin de l'amitié et l'annulation des propositions reçues sont écrits ensemble, sous le verrou du monde.
      await world.mutex.run(() => execute(world, { op: 'service_apply', action: 'end_proposals', holding_id: me, peer_id: peer }, '', async (c) => {
        await c.query('INSERT INTO player_blocks(world_id,holding_id,target_id,created_at) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING', [wid, me, peer, world.config.accountNow()]);
        unfriended = (await c.query('DELETE FROM friendships WHERE world_id=$1 AND lo=$2 AND hi=$3', [wid, Math.min(me, peer), Math.max(me, peer)])).rowCount > 0;
        await c.query(`DELETE FROM unread_chat_mentions u USING chat_messages m WHERE u.world_id=$1 AND u.holding_id=$2 AND m.id=u.message_id AND m.author_id=$3`, [wid, me, peer]);
      }));
    } else await world.pool.query('DELETE FROM player_blocks WHERE world_id=$1 AND holding_id=$2 AND target_id=$3', [wid, me, peer]);
    await emit(world, [me], { type: 'blocks_changed' }).catch(() => {});
    if (unfriended) await emit(world, [me, peer], { type: 'friends_changed' }).catch(() => {});
    res.json(await list(world, me));
  });
}
