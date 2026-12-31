import crypto from 'node:crypto';
import { TOTP, Secret } from 'otpauth';
import { verifyPassword } from '../auth.js';
import { tx } from '../db.js';
import { HttpError } from '../world.js';
import { mailTransport } from '../mail.js';

const defaults = {
  admin: ['stats','players','moderation','shop','staff','missions','rewards','events','news'],
  moderator: ['stats','players','moderation'],
  animator: ['stats','missions','rewards','events','news']
};
const options = { admin:['ducats','tokens','energy','economy','production','unlocks'], moderator:['news'], animator:['staff'] };
export const roles = Object.fromEntries(Object.keys(defaults).map(role=>[role,{defaults:defaults[role],options:options[role]}]));
const permissions = [...new Set([...Object.values(defaults).flat(),...Object.values(options).flat(),'market','team','config','approve','history','purchases','requests','sales','legal','status'])];
export const random = () => crypto.randomBytes(32).toString('base64url');
export const digest = value => crypto.createHash('sha256').update(String(value)).digest();
// Le code transmis hors session cesse aussi de fonctionner si l'adresse vérifiée change.
const inviteData = (account,address,code) => JSON.stringify([account,address,code]);
export const fail = (status,code,message) => { throw new HttpError(status,code,message); };
const denied = () => fail(403,'denied','Accès refusé.');
const invalid = () => fail(401,'credentials','Identifiants ou justificatif invalides ou expirés.');
export function id(value) {
  if(typeof value !== 'string'||!(/^[1-9]\d{0,18}$/).test(value)||BigInt(value)>9223372036854775807n) fail(400,'id','Identifiant invalide.');
  return value;
}
export function reason(value) {
  if(typeof value!=='string'||value.trim().length<3||value.length>500) fail(400,'reason','Indiquez un motif de 3 à 500 caractères.');
  return value.trim();
}
export const can = (actor,action) => permissions.includes(action) && (actor.role==='owner'||(Object.hasOwn(roles,actor.role) &&
  [...defaults[actor.role],...options[actor.role]].includes(action) && actor.permissions.includes(action)));
export function requireRight(actor,action) { if(!can(actor,action)) denied(); }
export function publicActor(a) {
  return {id:a.id,avatar:a.avatar,username:a.username,role:a.role,permissions:permissions.filter(k=>can(a,k)),limits:a.limits,approval:a.approval};
}
export function audit(c,world,author,action,target,result='ok',detail={}) {
  return c.query(`INSERT INTO admin_log(world_id,author,action,target,result,reference,at,prior,effect,reason,reviewer)
    VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,[world.worldId,author,action,String(target),result,
    detail.reference??crypto.randomUUID(),world.config.accountNow(),detail.prior,detail.effect,detail.reason??'',detail.reviewer]);
}
export async function provision(pool,world,account,recover=false) {
  id(account);
  return tx(pool,async c=>{
    const verified=await c.query('SELECT address FROM account_emails WHERE account_id=$1 AND confirmed FOR UPDATE',[account]);
    if(!verified.rowCount) denied();
    const proof=random(), until=new Date(+world.config.accountNow()+86400000);
    const hash=digest(inviteData(account,verified.rows[0].address,proof));
    if(recover){
      const changed=await c.query(`UPDATE admin_members SET otp=NULL,recovery='{}',last_step=-1,status='enroll',revision=revision+1,
        invite_hash=$2,expires_at=$3 WHERE account_id=$1 AND role='owner'`,[account,hash,until]);
      if(!changed.rowCount) denied();
      await revoke(c,world,account);
    }else{
      await c.query(`INSERT INTO admin_members(account_id,role,status,invite_hash,expires_at) VALUES($1,'owner','enroll',$2,$3)`,[account,hash,until]);
    }
    await audit(c,world,account,recover?'owner.recover':'owner.init',account);
    return proof;
  });
}
// Une demande échue reste refusée par le chemin d'approbation même avant le balayage.
// La transition et son entrée de journal ne peuvent être écrites qu'ensemble.
export async function closeRequests(c,world,account=null) {
  await c.query(`WITH closed AS (
    UPDATE admin_requests SET state=CASE WHEN expires_at<=$2 THEN 'expired' ELSE 'cancelled' END
      WHERE state='pending' AND (($3::bigint IS NULL AND world_id=$1 AND expires_at<=$2) OR author=$3)
      RETURNING world_id,author,id,state,payload->'input'->>'item' AS target
    ) INSERT INTO admin_log(world_id,author,action,target,result,reference,at,reason)
    SELECT world_id,author,'request.'||state,target,state,id::text,$2,
      CASE WHEN state='expired' THEN 'Délai de validation dépassé' ELSE 'Délégation ou accès modifié' END FROM closed`,
    [world.worldId,world.config.accountNow(),account]);
}
async function revoke(c,world,account) {
  await c.query('DELETE FROM admin_sessions WHERE account_id=$1',[account]);
  await closeRequests(c,world,account);
}
function cipher(config,account,data,decrypt=false) {
  const key=Buffer.from(config.adminKey,'base64'), iv=decrypt?data.subarray(0,12):crypto.randomBytes(12);
  const a=(decrypt?crypto.createDecipheriv:crypto.createCipheriv)('aes-256-gcm',key,iv);
  a.setAAD(Buffer.from('EW-admin:'+account));
  if(decrypt) {
    a.setAuthTag(data.subarray(12,28));
    return Buffer.concat([a.update(data.subarray(28)),a.final()]).toString();
  }
  const encrypted=Buffer.concat([a.update(data),a.final()]);
  return Buffer.concat([iv,a.getAuthTag(),encrypted]);
}
function timeStep(secret,code,now,previous) {
  if(typeof code!=='string'||!/^\d{6}$/.test(code)) invalid();
  const delta=new TOTP({secret}).validate({token:code,window:1,timestamp:+now});
  const step=Math.floor(+now/30000)+delta;
  if(delta===null||step<=previous) invalid();
  return step;
}
export const cookie='__Host-ew-admin';
// La session reste ouverte jusqu'à la déconnexion ou la révocation. 400 jours est le plafond
// des navigateurs pour un cookie : l'échéance est repoussée à chaque utilisation.
const DAY=86400000, SESSION=400*DAY;
export function setCookie(res,token,maxAge) {
  res.cookie(cookie,token,{secure:true,httpOnly:true,sameSite:'strict',path:'/',maxAge});
}
export const keepCookie=(req,res)=>setCookie(res,raw(req),SESSION);
const raw=req=>(req.headers.cookie||'').split(/;\s*/).find(x=>x.startsWith(cookie+'='))?.slice(cookie.length+1)??'';
const tokenOf=req=>digest(raw(req));
const csrfFor=token=>digest('csrf:'+token).toString('base64url');
export const csrfForRequest=req=>csrfFor(raw(req));
const check=(data,hash)=>typeof data==='string' && hash && crypto.timingSafeEqual(digest(data),hash);
const accountColumns='m.*,m.account_id::text id,a.username,(SELECT avatar FROM holdings WHERE account_id=m.account_id AND world_id=$2) avatar,a.password_hash,e.address';
const accountFrom='admin_members m JOIN accounts a ON a.id=m.account_id JOIN account_emails e ON e.account_id=m.account_id AND e.confirmed';
export async function session(c,world,req,stage='active',lock=false) {
  const now=world.config.accountNow(), hash=tokenOf(req);
  const {rows:[a]}=await c.query(`SELECT ${accountColumns},s.stage,s.token,s.secret,s.verified_at,s.csrf,s.credential,s.expires_at AS session_until
    FROM ${accountFrom} JOIN admin_sessions s ON m.account_id=s.account_id AND m.revision=s.revision
    WHERE s.token=$1 AND s.world_id=$2 AND (m.world_id IS NULL OR m.world_id=$2) AND s.expires_at>$3
    AND m.status!='revoked' ${lock?'FOR UPDATE OF m,s':''}`,[hash,world.worldId,now]);
  // Une session active exige la MFA validée à la connexion, jusqu’à la déconnexion ou la révocation.
  if(!a||!check(a.password_hash+'|'+a.address,a.credential)|| (stage && a.stage!==stage)||
    (a.stage==='active'&&(a.status!=='active'||!a.verified_at))) invalid();
  if(req.method!=='GET'&&!check(req.headers['x-csrf-token'],a.csrf)) denied();
  if(a.stage==='active'&&a.session_until-now<SESSION-DAY)
    await c.query('UPDATE admin_sessions SET expires_at=$2 WHERE token=$1',[hash,new Date(+now+SESSION)]);
  // La lecture de l'état de la console ne compte pas comme une activité du membre.
  if(!(req.method==='GET' && /^\/api\/me\/?(?:\?|$)/i.test(req.originalUrl))) {
    const touched=await c.query('UPDATE admin_sessions SET last_seen=greatest(last_seen,$2) WHERE token=$1',[hash,now]);
    if(!touched.rowCount)invalid();
    if(a.stage==='active'&&(!a.last_seen||now-a.last_seen>=60000)){
      await c.query('UPDATE admin_members SET last_seen=greatest(last_seen,$2) WHERE account_id=$1 AND revision=$3',[a.id,now,a.revision]);
    }
  }
  return a;
}
async function rotate(c,world,a,stage,secret=null) {
  const now=world.config.accountNow(), token=random(),csrf=csrfFor(token);
  if(a.token) await c.query('DELETE FROM admin_sessions WHERE token=$1',[a.token]);
  const expires=new Date(+now+(stage==='active'?SESSION:300000));
  await c.query(`INSERT INTO admin_sessions(token,account_id,world_id,revision,csrf,stage,created_at,last_seen,expires_at,verified_at,secret,credential)
    VALUES($1,$2,$3,$4,$5,$6,$7,$7,$8,$9,$10,$11)`,[digest(token),a.id,world.worldId,a.revision,digest(csrf),stage,now,expires,
    stage==='active'?now:null,secret,digest(a.password_hash+'|'+a.address)]);
  return {token,csrf,stage,maxAge:expires-now};
}
async function password(a,pass) {
  const dummy='scrypt$16384$8$1$AAAAAAAAAAAAAAAAAAAAAA==$'+Buffer.alloc(64).toString('base64');
  if(typeof pass!=='string'||pass.length>200||!await verifyPassword(pass,a?.password_hash??dummy)||!a) invalid();
}
export async function identity(world,req,res) {
  const {pool,config}=world, now=config.accountNow(), b=req.body, action=req.params.action;
  const result=await tx(pool,async c=>{
    if(action==='login'){
      if(typeof b.username!=='string'||b.username.length>80)invalid();
      const {rows:[a]}=await c.query(`SELECT ${accountColumns} FROM ${accountFrom}
        WHERE a.username_key=$1 AND (world_id=$2 OR world_id IS NULL) AND m.status!='revoked' FOR UPDATE OF m`,
        [b.username.trim().toLowerCase(),world.worldId]);
      await password(a,b.password);
      req.auditAccount=a.id;
      await c.query(`DELETE FROM admin_sessions WHERE account_id=$1 AND expires_at<=$2`,[a.id,now]);
      // Si la connexion a été interrompue en cours de récupération, exiger un autre code de secours.
      if(a.status==='active'||(a.status==='enroll'&&!a.invite_hash&&a.recovery.length)){
        if(b.decline)invalid();
        return rotate(c,world,a,'mfa');
      }
      // Le mot de passe est déjà vérifié : dire ce qui bloque l'activation ne renseigne pas un inconnu.
      if(+a.expires_at<=+now) fail(401,'invitation','Le code de premier accès a expiré. Il faut en créer un nouveau.');
      if(typeof b.invitation!=='string'||!b.invitation) fail(401,'invitation','Accès pas encore activé. Saisissez le code de premier accès.');
      if(!check(inviteData(a.id,a.address,b.invitation),a.invite_hash)) invalid();
      if(b.decline===true){
        if(a.role==='owner') denied();
        await c.query("UPDATE admin_members SET status='revoked',invite_hash=NULL,revision=revision+1 WHERE account_id=$1",[a.id]);
        await revoke(c,world,a.id);await audit(c,world,a.id,'invite.decline',a.id);
        return {stage:'closed'};
      }
      const secret=new Secret({size:20}).base32;
      return {...await rotate(c,world,a,'enroll',cipher(config,a.id,secret)),secret};
    }
    const a=await session(c,world,req,null,true);
    req.auditAccount=a.id;
    if(action==='logout') {
      await c.query('DELETE FROM admin_sessions WHERE token=$1',[a.token]);
      await audit(c,world,a.id,'logout',a.id);
      return {stage:'closed'};
    }
    if(action!=='verify'||a.stage==='active') denied();
    const enroll=a.stage==='enroll';
    if(enroll&&a.expires_at&&+a.expires_at<=+now) invalid();
    const backup=a.recovery.findIndex(h=>check(b.code,h));
    if(!enroll && backup!==-1) {
      // Un code de secours ouvre uniquement le réenrôlement, jamais la console.
      const secret=new Secret({size:20}).base32;
      await revoke(c,world,a.id);
      await c.query("UPDATE admin_members SET recovery=array_remove(recovery,$2),revision=revision+1,otp=NULL,status='enroll' WHERE account_id=$1",[a.id,a.recovery[backup]]);
      a.revision++;
      await audit(c,world,a.id,'mfa.recovery',a.id);
      return {...await rotate(c,world,a,'enroll',cipher(config,a.id,secret)),secret};
    }
    const otp=enroll?a.secret:a.otp;
    if(!otp)invalid();
    const step=timeStep(cipher(config,a.id,otp,true),b.code,now,enroll?-1:a.last_step);
    const codes=enroll?Array.from({length:10},()=>crypto.randomBytes(12).toString('hex')):undefined;
    if(enroll) {
      await revoke(c,world,a.id);a.revision++;
    }
    await c.query(`UPDATE admin_members SET status='active',otp=$2,last_step=$3,recovery=$4,last_seen=$5,revision=$6,
      invite_hash=NULL,expires_at=NULL WHERE account_id=$1`,[a.id,otp,step,codes?codes.map(digest):a.recovery,now,a.revision]);
    await audit(c,world,a.id,enroll?'mfa.enroll':action,a.id);
    return {...await rotate(c,world,a,'active'),codes};
  });
  const {token,maxAge,...body}=result;
  setCookie(res,token||'',maxAge??0);
  res.json(body);
}

export async function team(world,req) {
  const {config,pool}=world, now=config.accountNow();
  let delivery;
  const answer=await tx(pool,async c=>{
    const a=await session(c,world,req,'active',true);
    requireRight(a,'team');
    const {action,account,role,permissions:grants,limits,approval}=req.body;
    const why=reason(req.body.reason);
    if(id(account)===a.id) denied();
    const {rows:[target]}=await c.query(`SELECT a.username,e.address FROM accounts a LEFT JOIN account_emails e ON e.account_id=a.id AND e.confirmed
      JOIN holdings h ON h.account_id=a.id AND h.world_id=$2 WHERE a.id=$1 FOR UPDATE OF a`,[account,world.worldId]);
    if(!target) denied();
    const {rows:[prev]}=await c.query('SELECT * FROM admin_members WHERE account_id=$1 FOR UPDATE',[account]);
    if(prev&&(prev.role==='owner'||prev.world_id!==world.worldId)) denied();
    if(action==='revoke'||action==='disconnect'){
      if(!prev||prev.status==='revoked') denied();
      await c.query(`UPDATE admin_members SET revision=revision+1,status=CASE WHEN $2 THEN 'revoked' ELSE status END,
        otp=CASE WHEN $2 THEN NULL ELSE otp END,recovery=CASE WHEN $2 THEN '{}' ELSE recovery END,
        invite_hash=CASE WHEN $2 THEN NULL ELSE invite_hash END WHERE account_id=$1`,[account,action==='revoke']);
    }else{
      if(!target.address)denied();
      if(typeof role!=='string'||!Object.hasOwn(roles,role)||!Array.isArray(grants)||!grants.every(p=>can({role,permissions:grants},p))||
        grants.length!==new Set(grants).size||(approval!==undefined&&typeof approval!=='boolean')||
        ![limits?.ducats,limits?.tokens,limits?.energy??0].every(n=>Number.isSafeInteger(n)&&n>=0)) fail(400,'rights','Droits ou plafonds incorrects.');
      const args=[account,role,grants,JSON.stringify({ducats:limits.ducats,tokens:limits.tokens,energy:limits.energy??0}),approval!==false];
      if(action==='edit'&&prev?.status==='active'){
        await c.query('UPDATE admin_members SET role=$2,permissions=$3,limits=$4,approval=$5,revision=revision+1 WHERE account_id=$1',args);
      }else if((action==='invite'&&(!prev||prev.status==='revoked'))||(action==='reissue'&&prev?.status==='invited')){
        const proof=random();
        delivery={to:target.address,proof};
        await c.query(`INSERT INTO admin_members(account_id,role,permissions,limits,approval,status,world_id,invite_hash,expires_at)
          VALUES($1,$2,$3,$4,$5,'invited',$6,$7,$8)
          ON CONFLICT(account_id) DO UPDATE SET role=$2,permissions=$3,limits=$4,approval=$5,status='invited',invite_hash=$7,
          expires_at=$8,revision=admin_members.revision+1,otp=NULL,recovery='{}',last_step=-1`,[...args,world.worldId,digest(inviteData(account,target.address,proof)),new Date(+now+86400000)]);
      }else fail(409,'membership','Ce membre existe déjà ou a changé de statut.');
    }
    await revoke(c,world,account);
    const snapshot=m=>m&&({role:m.role,permissions:m.permissions,limits:m.limits,approval:m.approval,status:m.status});
    await audit(c,world,a.id,'team.'+action,account,'ok',{reason:why,prior:snapshot(prev),effect:snapshot((await c.query('SELECT * FROM admin_members WHERE account_id=$1',[account])).rows[0])});
    return {ok:true};
  });
  if(delivery){
    try{
      await mailTransport(config).sendMail({from:config.mailFrom,to:delivery.to,subject:'Empire World · Invitation à l’administration',
        text:`Connectez-vous sur ${config.adminOrigin}/ avec votre compte vérifié. Saisissez séparément ce code dans les 24 heures pour accepter ou refuser : ${delivery.proof}`});
    }catch{fail(503,'mail','Invitation en attente. Vérifiez le relais puis réémettez le code.');}
  }
  return answer;
}
