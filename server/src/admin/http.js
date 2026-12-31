import express from 'express';
import { fileURLToPath } from 'node:url';
import { audit, can, closeRequests, csrfForRequest, digest, fail, identity, keepCookie, publicActor, roles, session, team } from './access.js';
import { preview, publish } from './operations.js';
import { readSection, saveDraft, exportCsv, dismissReport } from './queries.js';
import { act, accountExport } from './actions.js';
import { HttpError } from '../world.js';

const dir=relative=>fileURLToPath(new URL(relative,import.meta.url));

function visibleRequest(actor,r){
  if(actor.role==='owner')return r;
  const {id,author,username,created_at,expires_at,category,state}=r;
  const permission=category==='adjust'?r.info?.proposed?.currency:
    ['grant','daily'].includes(category)?'rewards':category;
  // L'auteur retrouve le statut de sa demande, même après un changement de délégation.
  if(!can(actor,permission))return {id,author,username,created_at,expires_at,category,state};
  const {digest:_,...details}=r;
  return details;
}

export function attachAdmin(app,w,services={}){
  if(!w.config.adminOrigin)return;
  const url=new URL(w.config.adminOrigin);
  // Les cookies sont liés à un nom d'hôte et non à un port.
  const key=Buffer.from(w.config.adminKey||'','base64');
  if(url.origin!==w.config.adminOrigin||url.protocol!=='https:'||url.hostname===new URL(w.config.publicOrigin).hostname||
     !w.config.adminEnvironment?.trim()||key.length!==32||key.toString('base64')!==w.config.adminKey)
    throw Error('Configuration administrative incomplète ou origine non isolée.');
  const router=express.Router(), attempts=new Map();
  app.use((req,res,next)=>{
    if(req.headers.host?.toLowerCase()!==url.host)return next();
    res.set({'Content-Security-Policy':"default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'; object-src 'none'",
      'X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','Cache-Control':'private, no-store',
      'Cross-Origin-Resource-Policy':'same-origin','Cross-Origin-Opener-Policy':'same-origin','X-Frame-Options':'DENY'});
    const site=req.headers['sec-fetch-site'];
    if(!req.secure||(site&&!['same-origin','none'].includes(site))||
      (req.method!=='GET'||req.headers.origin)&&req.headers.origin!==url.origin)return res.sendStatus(403);
    return router(req,res,next);
  });
  const rows=async(sql,args)=>(await w.pool.query(sql,args)).rows;
  router.use(async(req,res,next)=>{
    if(!(await rows("SELECT 1 FROM admin_members WHERE role='owner'")).length)return res.sendStatus(404);
    if(req.method!=='GET'&&(req.method!=='POST'||!req.is('application/json')))return res.sendStatus(415);
    next();
  });
  router.use(express.json({limit:'80kb',inflate:false}));
  router.use((req,res,next)=>{
    if(req.method==='POST'&&(!req.body||Array.isArray(req.body)))fail(400,'validation','Objet attendu.');
    next();
  });
  router.post('/api/auth/:action',async(req,res)=>{
    const now=+w.config.accountNow();
    for(const [key,r] of attempts)if(r.until<=now)attempts.delete(key);
    const name=typeof req.body.username==='string'?req.body.username.trim().toLowerCase().slice(0,80):'';
    const limited=['ip:'+req.ip,req.params.action==='login'?'name:'+name:'token:'+digest(csrfForRequest(req)).toString('hex')];
    for(const key of limited){
      const r=attempts.get(key)??{n:0,until:now+60000};
      attempts.set(key,r);
      if(++r.n>(key.startsWith('ip:')?30:6))fail(429,'rate','Trop de tentatives. Patientez une minute.');
    }
    await identity(w,req,res);
  });
  router.use('/api',async(req,res,next)=>{ req.actor=await session(w.pool,w,req);next(); });
  router.get('/api/me',async(req,res)=>{
    const a=req.actor, now=w.config.accountNow();
    keepCookie(req,res);
    await closeRequests(w.pool,w);
    const requests=await rows(`SELECT r.id,r.author::text,u.username,r.digest,r.created_at,r.expires_at,
      CASE WHEN r.state='pending' AND expires_at<=$3 THEN 'expired' ELSE r.state END state,r.decision,
      r.payload->'info' info,r.payload->'input'->>'category' category,r.payload->'input'->>'item' item,r.payload->'input'->>'reason' reason
      FROM admin_requests r JOIN accounts u ON u.id=r.author WHERE r.world_id=$1 AND ($2::bigint IS NULL OR author=$2)
      AND (state!='done' OR reviewer IS NOT NULL) ORDER BY (state='pending' AND expires_at>$3) DESC,created_at DESC LIMIT 100`,
      [w.worldId,a.role==='owner'?null:a.id,now]);
    res.json({actor:publicActor(a),csrf:csrfForRequest(req),world:w.config.worldCode,worldId:w.worldId,
      name:w.content.get('config|world')?.value.name,environment:w.config.adminEnvironment,now,verified:a.verified_at,
      roles:a.role==='owner'?roles:undefined,requests:requests.map(r=>visibleRequest(a,r))});
  });
  router.get('/api/data/:section',async(req,res)=>res.json(await readSection(w,req,services)));
  router.get('/api/export/account',async(req,res)=>res.attachment('compte-'+String(req.query.account).replace(/\D/g,'')+'.json').type('application/json').send(await accountExport(w,req)));
  router.get('/api/export/:section',async(req,res)=>res.attachment('empire.csv').type('text/csv').send(await exportCsv(w,req)));
  router.post('/api/team',async(req,res)=>res.json(await team(w,req)));
  router.post('/api/draft',async(req,res)=>res.json(await saveDraft(w,req)));
  router.post('/api/preview',async(req,res)=>res.json(await preview(w,req.actor,req.body)));
  router.post('/api/publish',async(req,res)=>res.json(await publish(w,req)));
  router.post('/api/act',async(req,res)=>res.json(await act(w,req,services)));
  router.post('/api/dismiss',async(req,res)=>res.json(await dismissReport(w,req)));
  router.post('/api/decision',async(req,res)=>res.json(await publish(w,req,true)));
  router.use('/fonts',express.static(dir('../../../empire/fonts')));
  router.use('/art',express.static(dir('../../../empire/atlas/boutique')));
  router.use('/products',express.static(dir('../../../empire/atlas/produits_decors/produits')));
  router.use('/money',express.static(dir('../../../empire/atlas/monnaies')));
  router.get('/avatars.webp',(req,res)=>res.sendFile(dir('../../../empire/assets/avatars_atlas.webp')));
  router.get('/people.webp',(req,res)=>res.sendFile(dir('../../../empire/assets/employees_atlas.webp')));
  router.use(express.static(dir('../../admin-web')));
  router.use((req,res)=>res.sendStatus(404));
  router.use(async(e,req,res,_next)=>{
    const known=e instanceof HttpError;
    if(!known)w.log('administration',e.code??e.name);
    const status=known?e.status:e.type==='entity.too.large'?413:e.type==='entity.parse.failed'?400:500;
    const actor=req.actor?.id??req.auditAccount;
    if(status!==429)await audit(w.pool,w,actor,nullSafeAction(req),actor||'session','denied',{reason:known?e.code:String(status)}).catch(()=>{});
    res.status(status).json({error:known?e.code:'invalid',message:known?e.message:'Requête non aboutie.'});
  });
}
function nullSafeAction(req){
  const action=req.params?.action;
  const part=['login','logout','verify'].includes(action)?action:req.route?.path??'unknown';
  return 'access.'+part;
}
