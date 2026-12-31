// API HTTPS (derrière Caddy) : sessions, commandes idempotentes, synchronisation d'état, marché public.
import { attachAdmin } from './admin/http.js';
import { policy } from './admin/schedule.js';
import { atlasVersion } from './atlas.js';
import express from 'express';
import { attachAccountRoutes } from './account_routes.js';
import { cashHistory, transactions } from './finance.js';
import { attachFriends } from './friends.js';
import { attachChat } from './chat.js';
import { attachBlocks } from './blocks.js';
import { attachWorlds } from './worlds.js';
import { attachShop, attachWebhook } from './payments/routes.js';
import { VERSION } from './version.js';
import { CLIENT_HEADER, buildOf, outdated } from './client_version.js';
import { HttpError, CrashSimulated } from './world.js';

export const PROTOCOL = 2;

export function createApp({ world, auth, config, log, payments, watch, deletions }) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', config.http.trustProxy);
  attachAdmin(app,world,{auth,payments,deletions});
  attachWebhook(app, payments);
  app.use(['/v1/auth/register','/v1/account/update','/v1/account/form/register','/v1/account/form/update'], express.json({limit:'150kb'}));
  app.use(express.json({limit:'64kb'}));

  app.use((req, res, next) => {   // CORS : seulement les origines configurées (site Vercel / back-office pour les routes publiques)
    const origin = req.headers.origin;
    if (origin && config.http.corsOrigins.includes(origin)) {
      res.set('Access-Control-Allow-Origin', origin);
      res.set('Vary', 'Origin');
      res.set('Access-Control-Allow-Headers', `Authorization, Content-Type, ${CLIENT_HEADER}`);
      res.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    }
    if (req.method === 'OPTIONS') return res.sendStatus(204);
    next();
  });

  const authRate = new Map();
  const limitAuth = (req) => {   // limite simple par IP contre l'énumération de mots de passe
    const now = Date.now();
    const arr = (authRate.get(req.ip) || []).filter((t) => now - t < 60000);
    if (arr.length >= 20) throw new HttpError(429, 'rate_limited', 'trop de tentatives : patiente une minute');
    arr.push(now); authRate.set(req.ip, arr);
  };

  const needAuth = async (req, res, next) => {
    res.set('Cache-Control', 'private, no-store');
    const m = /^Bearer (.+)$/.exec(req.headers.authorization || '');
    const account = m ? await auth.authenticate(m[1]) : null;
    if (!account) throw new HttpError(401, 'unauthorized', 'session absente ou expirée');
    req.account = account;
    next();
  };

  const gameAccess = (req, _res, next) => {
    policy(world,req.account.accountId,req.originalUrl.toLowerCase().startsWith('/v1/chat')?'chat':'game');
    if (+auth.now() >= req.account.verificationDue) throw new HttpError(403,'verification_required',req.account.termsDue?'Accepte les nouvelles conditions pour jouer.':'Confirme ton adresse e-mail pour jouer.');
    next();
  };
  const tooOld = (req) => outdated(world, buildOf(req.get(CLIENT_HEADER)));
  const needClient = (req, _res, next) => {
    if (tooOld(req)) throw new HttpError(426, 'client_outdated', 'Mets le jeu à jour pour continuer.');
    next();
  };
  const needGame = [needClient, needAuth, gameAccess];
  app.post(['/v1/auth/register', '/v1/auth/login'], needClient);
  app.post(['/v1/auth/register','/v1/account/form/register'],(_req,_res,next)=>{policy(world,null,'register');next();});
  app.post('/v1/auth/login',(_req,_res,next)=>{policy(world,null);next();});
  app.post('/v1/reports',needGame,async(req,res)=>{
    const {holding,reason,message_id:message}=req.body??{};
    if(!Number.isSafeInteger(holding)||typeof reason!=='string'||reason.length<3||reason.length>400||holding===req.account.holdingId)
      throw new HttpError(400,'report','Signalement invalide.');
    world.checkRate(req.account.accountId);
    let evidence='';
    if(message!==undefined){
      if(!Number.isSafeInteger(message)||message<1)throw new HttpError(400,'evidence','Message invalide.');
      const {rows:[msg]}=await world.pool.query(`SELECT body,created_at FROM chat_messages
        WHERE world_id=$1 AND id=$2 AND author_id=$3 AND (recipient_id IS NULL OR recipient_id=$4)`,
        [world.worldId,message,holding,req.account.holdingId]);
      if(!msg)throw new HttpError(404,'evidence','Message indisponible.');
      evidence=msg.created_at.toISOString()+' · '+msg.body;
    }
    const r=await world.pool.query(`INSERT INTO admin_reports(world_id,reporter,subject,reason,evidence,created_at)
      SELECT $1,$2,h.account_id,$4,$6,$5 FROM holdings h WHERE world_id=$1 AND id=$3 RETURNING id::text`,
      [world.worldId,req.account.accountId,holding,reason,config.accountNow(),evidence]);
    if(!r.rowCount)throw new HttpError(404,'report','Joueur absent.');
    res.status(201).json(r.rows[0]);
  });
  attachAccountRoutes(app,{auth,world,config,needAuth,gameAccess,limitAuth,payments,deletions});
  attachChat(app, world, needGame);
  attachFriends(app, world, needGame);
  attachBlocks(app, world, needGame);
  attachWorlds(app, { world, auth, config, limitAuth });
  attachShop(app, { payments, world, needAuth, needGame });

  app.get('/v1/status', (_req, res) => { const s = watch.state(); res.set('Cache-Control', 'no-store').status(s.ok ? 200 : 503).json(s); });
  app.get('/healthz', (_req, res) => res.json({ ok: true, tick: world.tick, godot: world.link.up, ...VERSION }));

  // Les applications d'avant la version minimale ne connaissent que le protocole : un protocole nul leur fait afficher « Mise à jour nécessaire ».
  app.get('/v1/world', (req, res) => res.set('Cache-Control', 'no-store').json({ protocol: tooOld(req) ? 0 : PROTOCOL, code: config.worldCode, ...world.publicSettings(), atlas_version: atlasVersion, ...world.atlas, seed: config.worldSeed, tick: world.tick, ...VERSION, ...world.clock() }));

  app.post('/v1/auth/register', async (req, res) => { limitAuth(req); res.set('Cache-Control','no-store').status(201).json(await auth.register(req.body || {})); auth.wakeMailer(); });
  app.post('/v1/auth/login', async (req, res) => { limitAuth(req); res.set('Cache-Control','no-store').json(await auth.login(req.body?.username, req.body?.password, req.body?.timezone)); });
  app.post('/v1/auth/logout', needAuth, async (req, res) => { await auth.logout(req.account.sessionId); res.json({ ok: true }); });

  app.get('/v1/finance', needGame, async (req, res) => {
    res.json(await cashHistory(world.pool, world.worldId, req.account.holdingId));
  });

  app.get('/v1/finance/transactions', needGame, async (req, res) => {
    const { mode = 'all', flow = 'all' } = req.query;
    const days = Number(req.query.days ?? 1);
    const cursorMs = req.query.ms === undefined ? null : Number(req.query.ms);
    const cursorSeq = req.query.seq === undefined ? null : Number(req.query.seq);
    if (!['all','hand','auto','away'].includes(mode) || !['all','in','out'].includes(flow) ||
        ![-1,1,5,15,30,90].includes(days) || (cursorMs === null) !== (cursorSeq === null) ||
        (cursorMs !== null && (!Number.isSafeInteger(cursorMs) || !Number.isSafeInteger(cursorSeq)))) {
      throw new HttpError(400, 'bad_filters', 'Filtres du journal invalides');
    }
    res.set('Cache-Control', 'no-store').json(await transactions(world.pool, world.worldId, req.account.holdingId,
      { mode, flow, days, cursorMs, cursorSeq }));
  });

  app.get('/v1/sync', needGame, async (req, res) => {
    const after = Number.parseInt(req.query.after ?? '0', 10);
    const update = await world.sync(req.account, Number.isFinite(after) ? after : 0);
    res.json({ ...update, username: req.account.username });
  });

  app.post('/v1/commands', needGame, async (req, res) => {
    if (req.body?.protocol !== PROTOCOL) throw new HttpError(409, 'protocol_incompatible', 'Version du client incompatible');
    const out = await world.submit(req.account, req.body);
    if (out.dropResponse) { req.socket.destroy(); return; }   // panne simulée (tests) : la commande est validée mais la réponse n'arrive jamais
    res.status(out.accepted ? 200 : 200).json(out);
  });

  // Données publiques (site, back-office) : annonces ouvertes du marché, lues dans l'état VALIDÉ en base.
  app.get('/v1/market', async (_req, res) => {
    policy(world,null);
    const r = await world.pool.query(
      `SELECT l.holding_id, l.id AS listing_id, h.name AS seller_name, l.product, l.qty, l.unit_cents, l.expires_tick
         FROM listings l JOIN holdings h ON h.world_id = l.world_id AND h.id = l.holding_id
        WHERE l.world_id = $1 AND l.kind = 'product' ORDER BY l.product, l.unit_cents, l.holding_id, l.id LIMIT 500`, [world.worldId]);
    res.json({ tick: world.tick, listings: r.rows });
  });

  app.use((req, _res, next) => next(new HttpError(404, 'not_found', `${req.method} ${req.path}`)));
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, _next) => {
    if (err instanceof CrashSimulated) { req.socket.destroy(); return; }
    if (err instanceof HttpError) return res.status(err.status).json({ error: err.code, message: err.message });
    if (err?.type === 'entity.parse.failed' || err?.status === 400) return res.status(400).json({ error: 'bad_request', message: 'JSON invalide' });
    if (err?.type === 'entity.too.large') return res.status(413).json({ error: 'too_large', message: 'requête trop volumineuse' });
    log('erreur', err?.stack || String(err));
    return res.status(500).json({ error: 'internal', message: 'erreur interne' });
  });
  return app;
}
