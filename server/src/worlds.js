// Choix du serveur (EW-068) : liste publique des mondes et entrée d'un compte dans celui-ci.
// Un monde = une passerelle + un processus Godot ; comptes et sessions sont communs à la base, la société appartient à un monde.
import { policy } from './admin/schedule.js';
import { HttpError } from './world.js';

const HOUR_MS = 3600000;   // cadence ×1 : une heure de jeu par heure réelle
const FRESH_MS = 10000;

function entries(world, config) {
  const list = (config.worlds ?? []).map((w) => ({ ...w }));
  if (!list.some((w) => w.id === world.worldId)) {
    const published = world.publicSettings().settings?.name;
    list.unshift({ id: world.worldId, name: published && published !== config.worldCode ? published : `Serveur ${world.worldId}`, url: '' });
  }
  return list;
}

export function attachWorlds(app, { world, auth, config, limitAuth }) {
  let cache = { at: 0, rows: new Map() };

  const figures = async (ids) => {
    if (Date.now() - cache.at < FRESH_MS) return cache.rows;
    const { rows } = await world.pool.query(`SELECT w.id, w.tick_ms, w.created_at,
        (SELECT count(*)::int FROM world_parcels a WHERE a.world_id = w.id) AS plots,
        (SELECT count(*)::int FROM holdings h WHERE h.world_id = w.id AND h.founded) AS players,
        (SELECT count(*)::int FROM parcel_owners p WHERE p.world_id = w.id) AS owned
      FROM worlds w WHERE w.id = ANY($1::int[])`, [ids]);
    cache = { at: Date.now(), rows: new Map(rows.map((r) => [r.id, r])) };
    return cache.rows;
  };

  app.get('/v1/worlds', async (req, res) => {
    const token = /^Bearer (.+)$/.exec(req.headers.authorization || '')?.[1];
    const account = token ? await auth.sessionAccount(token) : null;
    if (token && !account) throw new HttpError(401, 'unauthorized', 'session absente ou expirée');
    const list = entries(world, config);
    const known = await figures(list.map((w) => w.id));
    const mine = new Map(account ? (await world.pool.query(`SELECT h.world_id, h.level, h.cash_cents,
        (SELECT count(*)::int FROM parcel_owners p WHERE p.world_id = h.world_id AND p.holding_id = h.id) AS parcels
      FROM holdings h WHERE h.account_id = $1 AND h.founded`, [account])).rows.map((r) => [r.world_id, r]) : []);
    res.set('Cache-Control', 'private, no-store').json({ worlds: list.filter((w) => known.has(w.id)).map((w) => {
      const row = known.get(w.id), me = mine.get(w.id);
      return { id: w.id, name: w.name, url: w.url, here: w.id === world.worldId, speed: HOUR_MS / row.tick_ms, opened: row.created_at.toISOString().slice(0, 10),
        players: row.players, plots: row.plots, free: row.plots - row.owned, me: me ? { level: me.level, parcels: me.parcels, cash_cents: me.cash_cents } : null };
    }) });
  });

  /** Un compte déjà connecté ailleurs entre dans ce monde : société neuve, mêmes règles que l'inscription. */
  app.post('/v1/worlds/join', async (req, res) => {
    limitAuth(req);
    const account = await auth.sessionAccount(/^Bearer (.+)$/.exec(req.headers.authorization || '')?.[1]);
    if (!account) throw new HttpError(401, 'unauthorized', 'session absente ou expirée');
    policy(world, account, 'register');
    res.set('Cache-Control', 'no-store').json({ holding_id: await auth.enterWorld(account) });
  });
}
