import crypto from 'node:crypto';
import { canonical, HttpError } from '../world.js';
import { tx } from '../db.js';
import { setContent } from './schedule.js';
import { commitBatch } from '../persist.js';
import { session, audit, id, reason, requireRight, fail } from './access.js';
import { current, shown, reference, keyFor, normalize, params, permit, publicRules, versioned, mustReview, money, nowOf } from './content.js';

const hash=value=>crypto.createHash('sha256').update(canonical(value)).digest('hex');
const conflict=()=>fail(409,'conflict','La version a changé. Rechargez les données et vérifiez les différences.');
const uuid=value=>typeof value==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value)?value:fail(400,'uuid','Référence invalide.');
const accessible=(world,a)=>a?.status==='active'&&(a.role==='owner'||a.world_id===world.worldId);
const ranks={owner:4,admin:3,moderator:2,animator:1};
export async function target(w,a,account,c=w.pool){
  const {rows:[t]}=await c.query(`SELECT h.id::text hid,m.role,m.status,a.username FROM holdings h JOIN accounts a ON a.id=h.account_id
    LEFT JOIN admin_members m ON a.id=m.account_id WHERE h.world_id=$1 AND h.account_id=$2`,[w.worldId,id(account)]);
  if(!t||account===a.id||t.status==='active'&&ranks[t.role]>=ranks[a.role]||t.role==='owner')fail(403,'protected','Compte absent ou protégé.');
  return t;
}
export async function catalogue(w) {
  if(!w.catalog){
    const r=await w.link.request('admin_catalog');
    if(!r.ok||!r.catalog)fail(503,'catalog','Catalogue Godot indisponible.');
    w.catalog={...r.catalog,code:w.config.worldCode};
  }
  return w.catalog;
}
export async function recipients(w,v,author,c=w.pool){
  return (await c.query(`SELECT h.id::text hid,h.account_id::text aid FROM holdings h
    LEFT JOIN admin_members m ON h.account_id=m.account_id WHERE h.world_id=$1 AND h.founded
    AND ($2::bigint IS NULL OR h.account_id=$2) AND h.level>=$3
    AND ($4::bigint[] IS NULL OR h.id=ANY($4)) AND COALESCE(m.role,'')<>'owner' AND h.account_id<>$5::bigint ORDER BY h.id`,
  [w.worldId,v.account||null,v.level||1,v.scope==='online'?Object.keys(w.onlineSince()):null,author])).rows;
}
function previewSeal(w,actor,payload,preview,until) {
  return crypto.createHmac('sha256',Buffer.from(w.config.adminKey,'base64'))
    .update(canonical({author:actor.id,revision:actor.revision,world:w.worldId,payload,preview,until})).digest('hex');
}
async function prepare(w,a,body,map) {
  const {category,item,version}=body;
  permit(a,category,body.value);
  const old=map.get(keyFor(category,item));
  if(version!==(old?.version??0))conflict();
  const base=await catalogue(w);
  const existing=shown(old?.value)??reference(base,category,item)??null;
  const prior=category==='economy'?{...base.economy,...existing}:existing;
  let source=body.value;
  if(body.restore!=null){
    if(!versioned(category)||!Number.isInteger(body.restore))conflict();
    source=body.restore===0?reference(base,category,item):(await w.pool.query(`SELECT value FROM admin_versions
      WHERE world_id=$1 AND category=$2 AND item=$3 AND version=$4`,[w.worldId,category,item,body.restore])).rows[0]?.value;
    if(!source)conflict();
  }
  const value=await normalize(w,a,map,category,item,source,body.restore!=null);
  const entry={category,item,value,version:version+1};
  const next=new Map(map);
  if(versioned(category))next.set(keyFor(category,item),entry);
  const request={entry,params:params(body.params)};
  if(Object.keys(request.params.stock).some(k=>!base.products.some(p=>p.id===k)))fail(400,'unknown','Produit absent du catalogue.');
  const now=nowOf(w);
  if(['shop','missions','events'].includes(category)&&a.role!=='owner'&&(Date.parse(value.start)>+now||['daily','weekly'].includes(value.repeat)))entry.value={...value,revision:a.revision};
  if(['production','economy','unlocks','daily','events','shop','missions'].includes(category))request.records=publicRules(next,now);
  let name=null;
  if(['adjust','grant','market','moderation'].includes(category)){
    const recipient=await target(w,a,item);
    name=recipient.username;
    if(category!=='moderation')request.holding_id=recipient.hid;
    if(category==='moderation'&&['mute','suspend'].includes(value.action)&&(!value.end||Date.parse(value.end)<=+now))fail(400,'end','Précisez une échéance future.');
  }
  if(category==='production'&&body.params?.account){
    requireRight(a,'players');
    request.holding_id=(await target(w,a,body.params.account)).hid;
  }
  const sim=await w.link.request('admin_preview',request);
  if(!sim.ok)fail(422,'simulation',sim.error);
  if(category==='adjust'&&sim.before!==value.expected)conflict();
  const info={prior,proposed:value,name,before:sim.before??null,after:sim.after??null,downstream:sim.downstream??[],version};
  if(sim.batch_before){
    info.batchBefore=sim.batch_before;
    info.batchAfter=sim.batch_after;
  }
  if(['production','economy','unlocks'].includes(category))info.warnings=sim.warnings||[];
  if(sim.energy_before){
    info.energyBefore=sim.energy_before;
    info.energyAfter=sim.energy_after;
  }
  if(category==='production'){
    info.priceVersion=map.get('economy|world')?.version??0;
    if(sim.after?.error)fail(422,'simulation',sim.after.error);
  }
  if(category==='adjust'&&value.compensation){
    const original=(await w.pool.query(`SELECT effect FROM admin_log WHERE world_id=$1 AND reference=$2 AND action='adjust' AND target=$3 AND result='ok'`,[w.worldId,uuid(value.compensation),item])).rows[0]?.effect.value;
    if(!original||original.direction===value.direction||original.currency!==value.currency)fail(409,'compensation','Le mouvement d’origine doit concerner le même joueur et la même devise, en sens inverse.');
  }
  if(['rewards','news'].includes(category)){
    if(value.account)await target(w,a,value.account);
    const group=await recipients(w,value,a.id);
    info.beneficiaries=group.length;
    if(value.active&&value.scope==='account'&&!group.length)fail(400,'target','Aucune entreprise éligible.');
    info.audienceHash=hash(group);
    const interval=value.repeat==='daily'?86400000:604800000;
    const runs=category==='news'||value.repeat==='once'?1:Math.ceil((Date.parse(value.end)-Date.parse(value.start))/interval);
    info.occurrences=runs;
    if(value.active&&category==='rewards'&&value.budget<runs*group.length)fail(400,'budget','Budget insuffisant pour les occurrences et bénéficiaires sélectionnés.');
    info.cost=Object.fromEntries(Object.entries(money(value)).map(([k,n])=>[k,String(BigInt(n)*BigInt(group.length*runs))]));
    entry.value={...value,recipients:group.map(g=>g.hid),revision:a.revision};
  }
  if(['missions','daily','shop','grant'].includes(category)){
    info.cost=money(value);
    info.unit=category==='shop'?'par achat':category==='grant'?'par attribution':'par réclamation';
  }
  if(category==='staff'&&value.archived===false&&Array.from(map.values()).some(x=>x.category==='staff'&&x.item!==item&&!x.value.archived&&x.value.name.toLowerCase()===value.name.toLowerCase()))
    fail(409,'duplicate','Un modèle porte déjà ce nom.');
  const payload={category,item,version,value:body.value??null,params:body.params??{},restore:body.restore??null};
  return {payload,info,request,entry,prior,next};
}

export function preview(w,a,body){
  return w.mutex.run(async()=>{
    const {info,payload}=await prepare(w,a,body,await current(w.pool,w.worldId));
    const until=+nowOf(w)+300000;
    return {info,until,seal:previewSeal(w,a,payload,info,until),approval:!!mustReview(a,payload.category,info.proposed)};
  });
}
async function budget(c,w,actor,amounts){
  if(actor.role==='owner')return;
  for(const [currency,n] of Object.entries(amounts)){
    if(!n)continue;
    requireRight(actor,currency);
    const limit=actor.limits[currency]||0;
    const result=await c.query(`INSERT INTO admin_budgets(author,day,currency,spent)
      SELECT $1,$2::date,$3,$4::bigint WHERE $4::bigint<=$5::bigint
      ON CONFLICT(author,day,currency) DO UPDATE SET spent=admin_budgets.spent+EXCLUDED.spent
      WHERE admin_budgets.spent+EXCLUDED.spent <= $5`,[actor.id,nowOf(w).toISOString().slice(0,10),currency,n,limit]);
    if(!result.rowCount)fail(409,'limit','Plafond quotidien dépassé. Remise à zéro à 00 h UTC.');
  }
}

// Le monde est déjà sous mutex. Les écritures et le journal utilisent le même client PostgreSQL.
export async function execute(w,request,reference,save,extraEvents=[],tokenMove=null) {
  if(w.recovering||!w.link.up)fail(503,'offline','Monde en reprise.');
  // Fixer l’instant d’effet avant une publication ou l’octroi d’un bonus.
  // Les transitions calendaires sont déjà découpées par advanceLocked.
  if (w.tickMs===3600000 && request.entry && request.entry.category!=='config') {
    const ids = request.holding_id ? [Number(request.holding_id)] : request.records ? [...w.versions.keys()] : [];
    if (ids.length) await w.advanceLocked(Date.now(),ids);
  }
  let out,committed=false;
  try {
    const {op='admin_apply',...body}=request;
    out=await w.link.request(op,{...body,reference,elapsed_ms:Date.now()-w.epochMs,online_since:w.onlineSince()});
    if(!out.ok)fail(409,'refused',out.error);
    const result=await commitBatch(w.pool,{worldId:w.worldId,rows:out.rows,versions:w.versions,events:[...out.events,...extraEvents],
      deadlines:out.deadlines,tick:out.tick,tokenMove,adminCommit:c=>save(c,out.result),hooks:w.hooks});
    committed=true;
    const confirmed=await w.link.request('confirm',{token:out.token,refresh_deadlines:!!request.records});
    if(!confirmed.ok)throw Error('confirm');
    w.rememberDeadlines?.(confirmed.deadlines ?? out.deadlines);
    for(const [h,v] of result.versions) w.versions.set(h,v);
    w.cursor=result.cursor;
    if(request.records)w.ruleSignature=canonical(request.records);
    await w.broadcast({journal:result.journal,touched:new Set(Object.keys(out.rows).map(Number)),cursor:w.cursor});
    return out.result;
  }catch(e){
    if(out?.token&&!committed)await w.link.request('revert',{token:out.token}).catch(()=>{});
    if(w.link.up&&(out?.token||!out))await w.reloadAfterIncident();
    if(e instanceof HttpError) throw e;
    if(e.code==='23505')conflict();
    fail(503,'persistence','Opération interrompue. Réessayez avec la même référence.');
  }
}
async function actorFor(c,w,author,revision) {
  const {rows:[a]}=await c.query('SELECT m.*,m.account_id::text id FROM admin_members m JOIN account_emails e ON e.account_id=m.account_id AND e.confirmed WHERE m.account_id=$1 FOR UPDATE OF m',[author]);
  if(!accessible(w,a)||a.revision!==revision)fail(403,'revoked','Délégation révoquée ou modifiée.');
  return a;
}
async function checkVersion(c,w,entry){
  if(!versioned(entry.category))return;
  const {rows:[r]}=await c.query('SELECT max(version) v FROM admin_versions WHERE world_id=$1 AND category=$2 AND item=$3',[w.worldId,entry.category,entry.item]);
  if((r.v||0)!==entry.version-1)conflict();
}
export async function publish(w,req,decision=false){
  return w.mutex.run(async()=>{
    const actor=await session(w.pool,w,req), now=nowOf(w);
    if(decision)requireRight(actor,'approve');
    const body=req.body, reference=uuid(body.id), wid=w.worldId;
    const {rows:[prev]}=await w.pool.query('SELECT *,author::text aid FROM admin_requests WHERE id=$1 AND world_id=$2',[reference,wid]);
    const decisionReason=decision?reason(body.reason):null;
    if(decision){
      if(!prev||prev.aid===actor.id||prev.digest!==body.digest||prev.state!=='pending'||+prev.expires_at<=+now)conflict();
      if(body.approve===false){
        return tx(w.pool,async c=>{
          await session(c,w,req,'active',true);
          const changed=await c.query("UPDATE admin_requests SET state='refused',decision=$2,reviewer=$3 WHERE id=$1 AND state='pending'",[reference,decisionReason,actor.id]);
          if(!changed.rowCount)conflict();
          await audit(c,w,prev.aid,'refusal',prev.payload.input.item,'refused',{reference,reviewer:actor.id,reason:decisionReason});
          return {state:'refused'};
        });
      }
      if(body.approve!==true)conflict();
    }else if(prev){
      if(prev.aid!==actor.id||prev.payload.inputHash!==hash(body))conflict();
      permit(actor,prev.payload.input.category,prev.payload.input.value);
      return {id:reference,state:prev.state,result:prev.result,replayed:true};
    }
    const a=decision?await actorFor(w.pool,w,prev.aid,prev.revision):actor;
    const input=decision?prev.payload.input:body;
    const why=reason(input.reason);
    const map=await current(w.pool,wid);
    const {payload,info,request,entry,prior}=await prepare(w,a,input,map);
    const {category,item,value}=entry;
    if(decision){
      if(hash({input,info})!==prev.digest)conflict();
    }else if(input.until<=+now||!Number.isSafeInteger(input.until)||previewSeal(w,a,payload,info,input.until)!==input.seal)conflict();
    const pending=!decision&&mustReview(a,category,value);
    const save=async(c,result)=>{
      const who=await session(c,w,req,'active',true);
      const author=await actorFor(c,w,a.id,a.revision);
      permit(author,category,value);
      if(decision)requireRight(who,'approve');
      if(['moderation','adjust','market','grant'].includes(category))await target(w,author,item,c);
      if(['rewards','news'].includes(category)){
        if(value.account)await target(w,author,value.account,c);
        if(hash(await recipients(w,value,a.id,c))!==info.audienceHash)conflict();
      }
      await checkVersion(c,w,entry);
      if(!decision){
        const saved={...payload,reason:why};
        await c.query(`INSERT INTO admin_requests(id,world_id,author,revision,payload,digest,expires_at,created_at,state,result)
          VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,[reference,wid,a.id,a.revision,{input:saved,info,inputHash:hash(input)},hash({input:saved,info}),
          new Date(+now+86400000),now,pending?'pending':'done',result]);
      }else{
        const r=await c.query(`UPDATE admin_requests SET state='done',reviewer=$2,decision=$3,result=$4
          WHERE id=$1 AND state='pending' AND expires_at>$5 AND digest=$6`,[reference,who.id,decisionReason,result,nowOf(w),prev.digest]);
        if(!r.rowCount)conflict();
      }
      const reviewer=decision?who.id:null;
      if(!pending){
        if(category==='adjust'||!decision)await budget(c,w,author,money(value));
        if(versioned(category)){
          await c.query(`INSERT INTO admin_versions(world_id,category,item,version,value,author,reviewer,at,reference)
            VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)`,[wid,category,item,entry.version,value,a.id,reviewer,now,reference]);
          await c.query('DELETE FROM admin_drafts WHERE world_id=$1 AND author=$2 AND category=$3 AND item=$4 AND version=$5',[wid,a.id,category,item,entry.version-1]);
        }
        if(category==='moderation'&&value.report){
          const r=await c.query('UPDATE admin_reports SET resolution=$3,resolved_at=$4 WHERE world_id=$1 AND id=$2 AND subject=$5 AND resolved_at IS NULL',[wid,value.report,value.action,now,item]);
          if(!r.rowCount)conflict();
        }
      }
      await audit(c,w,a.id,category,item,pending?'pending':input.restore!=null?'restored':'ok',{prior:info.before??prior,effect:{version:entry.version,value:info.proposed,after:info.after},reference,reason:why,reviewer});
    };
    if(pending){
      await tx(w.pool,c=>save(c,null));
      return {id:reference,state:'pending'};
    }
    const extra=[];
    if(category==='moderation'){
      const t=await target(w,a,item);
      extra.push({holding_id:Number(t.hid),type:'AdminNotice',payload:{title:'Modération',body:value.message,reference}});
    }
    const result=await execute(w,request,reference,save,extra);
    if(versioned(category)){
      setContent(w,await current(w.pool,wid));
      w.enforcePolicy();
    }
    return {id:reference,state:'done',result,version:entry.version};
  });
}
