import crypto from 'node:crypto';
import { current, publicRules, keyFor, nowOf, active, shown } from './content.js';
import { execute } from './operations.js';
import { audit, can } from './access.js';
import { canonical, HttpError } from '../world.js';

export function policy(w,account,mode='game'){
  const config=w.content?.get('config|world')?.value;
  if(config?.maintenance)throw new HttpError(503,'maintenance',config.message||'Monde en maintenance.');
  if(mode==='register'&&config?.join===false)throw new HttpError(403,'registration_closed','Inscriptions fermées.');
  const sanction=w.content?.get(keyFor('moderation',String(account)))?.value;
  const action=sanction&&active(sanction,nowOf(w))?sanction.action:null;
  if(['suspend','ban'].includes(action))throw new HttpError(403,'suspended',sanction.message);
  if(mode==='chat'&&(config?.chat===false||action==='mute'))throw new HttpError(403,'chat_closed','Tchat désactivé ou accès restreint.');
}
export async function initializeContent(world) {
  setContent(world,await current(world.pool,world.worldId));
  world.enforcePolicy=()=>{
    for(const client of world.clients){
      if(client.refuseOld())continue;
      try{policy(world,client.accountId,'chat');}
      catch(e){if(e.code!=='chat_closed')client.invalidate();}
    }
  };
  const records=publicRules(world.content,world.tickMs===3600000 ? new Date(world.ruleCursorMs) : nowOf(world));
  world.ruleSignature=canonical(records);
  return records;
}
async function liveAuthor(c,w,r) {
  const {rows:[actor]}=await c.query('SELECT m.* FROM admin_members m JOIN account_emails e ON e.account_id=m.account_id AND e.confirmed WHERE m.account_id=$1 FOR SHARE OF m',[r.author]);
  if(!actor||actor.status!=='active'||actor.revision!==r.value.revision||actor.world_id!=null&&actor.world_id!==w.worldId||!can(actor,r.category))
    throw new HttpError(403,'revoked','Délégation inactive.');
}
async function deliver(w,r,occurrence,hid){
  const v=r.value, now=nowOf(w), args=[w.worldId,r.category,r.item,occurrence,hid];
  const prev=(await w.pool.query(`SELECT result,version,payload FROM admin_deliveries WHERE world_id=$1 AND category=$2 AND item=$3 AND occurrence=$4 AND holding_id=$5`,args)).rows[0];
  if(prev?.result)return;
  const value=prev?.payload??shown(v);
  // Les droits sont acquis pour un lot précis, même si le contenu a changé depuis.
  const source=prev?{...r,author:value.author,reviewer:value.reviewer,value:{revision:value.revision}}:r;
  const {rows:[account]}=await w.pool.query(`SELECT h.account_id::text id,m.role FROM holdings h LEFT JOIN admin_members m
    ON h.account_id=m.account_id WHERE h.world_id=$1 AND h.id=$2 AND h.founded`,[w.worldId,hid]);
  if(!account||account.role==='owner'||account.id===source.author)return false;
  if(r.category==='news'&&value.channel==='chat'){
    try{policy(w,account?.id,'chat');}catch{return false;}
  }
  const version=prev?.version??r.version;
  const ref=crypto.randomUUID();
  const entry={category:r.category==='news'?'news':'grant',item:r.item,value:shown(value),version};
  const notice={type:'AdminNotice',holding_id:Number(hid),payload:{title:value.name,channel:value.channel||'notification',body:value.body||'Vos récompenses ont été attribuées.',reference:ref}};
  await liveAuthor(w.pool,w,source);
  try{
    await execute(w,{entry,holding_id:hid},ref,async(c,result)=>{
      await liveAuthor(c,w,source);
      const accepted=await c.query(`INSERT INTO admin_deliveries(world_id,category,item,occurrence,holding_id,version,at,payload,result)
        VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) ON CONFLICT(world_id,category,item,occurrence,holding_id)
        DO UPDATE SET result=EXCLUDED.result,at=EXCLUDED.at WHERE admin_deliveries.result IS NULL`,
        [...args,version,now,value,result]);
      if(!accepted.rowCount)throw new HttpError(409,'claimed','Déjà distribué.');
      await audit(c,w,source.author,r.category+'.deliver',hid,'ok',{reference:ref,effect:{item:r.item,version,occurrence},reviewer:source.reviewer});
    },[notice]);
  }catch(e){
    if(['warehouse_full','employee_cap_reached','no_building'].includes(e.message)){
      if(prev){
        await w.pool.query(`UPDATE admin_deliveries SET at=$6,payload=payload||$7::jsonb
          WHERE world_id=$1 AND category=$2 AND item=$3 AND occurrence=$4 AND holding_id=$5 AND result IS NULL`,
          [...args,now,{blocked:e.message,waitingVersion:w.versions.get(Number(hid))}]);
        return false;
      }
      const payload={...value,blocked:e.message,waitingVersion:w.versions.get(Number(hid)),author:r.author,revision:v.revision,reviewer:r.reviewer};
      const reasons={warehouse_full:'Libère de la place dans ton entrepôt.',employee_cap_reached:'Libère des postes dans ton équipe.',no_building:'Construis ton premier bâtiment.'};
      notice.payload.body='Cadeau en attente. '+reasons[e.message]+' Le lot sera attribué automatiquement.';
      await execute(w,{entry:{category:'news',item:r.item,value:{},version},holding_id:hid},ref,async c=>{
        await liveAuthor(c,w,source);
        await c.query(`INSERT INTO admin_deliveries(world_id,category,item,occurrence,holding_id,version,at,payload)
          VALUES($1,$2,$3,$4,$5,$6,$7,$8)`,[...args,version,now,payload]);
        await audit(c,w,r.author,'rewards.waiting',hid,'blocked',{reference:ref,reason:e.message,effect:{item:r.item,version,occurrence}});
      },[notice]);
      return false;
    }
    throw e;
  }
}
// Appelé sous le verrou du monde, aussi pendant la reprise hors connexion.
export async function projectAt(w,now){
  let records=publicRules(w.content,now);
  if(canonical(records)===w.ruleSignature)return;
  // Une révocation peut avoir précédé l'échéance depuis le dernier contrôle périodique.
  if(records.some(x=>x.value.active&&w.content.get(keyFor(x.category,x.item)).value.revision)){
    setContent(w,await current(w.pool,w.worldId));
    records=publicRules(w.content,now);
    if(canonical(records)===w.ruleSignature)return;
  }
  const ref=crypto.randomUUID();
  await execute(w,{entry:{category:'config',item:'clock',version:0,value:{}},records},ref,async c=>{
    for(const entry of records){
      const source=w.content.get(keyFor(entry.category,entry.item));
      if(source.value.revision&&entry.value.active)await liveAuthor(c,w,source);
    }
    await audit(c,w,null,'schedule','world','ok',{reference:ref,effect:{effective:now,active:records.filter(x=>['shop','events','missions'].includes(x.category))
      .map(x=>({item:x.item,category:x.category,version:x.version,active:x.value.active!==false}))}});
  });
}

// Un arrêt du service peut traverser le début, la fin ou une nouvelle occurrence.
// Découper uniquement les tranches qui contiennent une frontière de calendrier.
export async function nextBatch(w,until){
  const steps=Math.min(24,until-w.tick);
  if(!w.timed)return steps;
  const start=w.epochMs+(w.tick+1)*w.tickMs;
  await projectAt(w,new Date(start));
  let count=steps;
  for(const {category,value:v} of w.content.values()){
    if(!['events','missions','shop'].includes(category)||!v.active||v.archived)continue;
    const boundaries=[Date.parse(v.start),Date.parse(v.end)];
    if(category==='missions'&&['daily','weekly'].includes(v.repeat)&&start>=boundaries[0]){
      const interval=v.repeat==='daily'?86400000:604800000;
      boundaries.push(boundaries[0]+interval*(1+Math.floor((start-boundaries[0])/interval)));
    }
    for(const ms of boundaries)if(ms>start)count=Math.min(count,Math.ceil((ms-start)/w.tickMs));
  }
  return count;
}

// Repérer la prochaine frontière UTC sans parcourir les sociétés. Une
// mission récurrente peut changer d’occurrence entre deux heures de jeu.
export function nextBoundary(w, from) {
  let next = Infinity;
  if (!w.timed || w.tickMs !== 3600000) return next;
  for (const {category,value:v} of w.content.values()) {
    if (!['events','missions','shop'].includes(category) || v.active===false || v.archived) continue;
    const start = Date.parse(v.start), end = Date.parse(v.end);
    if (start>from) next = Math.min(next,start);
    if (end>from) next = Math.min(next,end);
    if (category==='missions' && ['daily','weekly'].includes(v.repeat) && start<=from && !(end<=from)) {
      const interval = v.repeat==='daily' ? 86400000 : 604800000;
      next = Math.min(next,start+(1+Math.floor((from-start)/interval))*interval);
    }
  }
  return next;
}

export function setContent(w,map){
  w.content=map;
  w.timed=[...map.values()].some(r=>['shop','missions','events'].includes(r.category)&&(r.value.start||r.value.end));
  w.nextBoundaryMs=nextBoundary(w,w.ruleCursorMs);
}

async function jobs(w){
  const now=nowOf(w);
  if([...w.content.values()].some(r=>r.value.revision))setContent(w,await current(w.pool,w.worldId));
  if(w.timed)await projectAt(w,now);
  let quota=32;
  const targets=[...w.content.values()].filter(r=>['rewards','news'].includes(r.category));
  if(!targets.length)return;
  // Récupérer d'abord les droits restés en attente, sans les réattribuer ni les recalculer.
  const waiting=(await w.pool.query(`SELECT category,item,occurrence,holding_id::text hid,at,payload->>'waitingVersion' ver
    FROM admin_deliveries WHERE world_id=$1 AND result IS NULL ORDER BY at`,[w.worldId])).rows;
  for(const job of waiting){
    const row=w.content.get(keyFor(job.category,job.item));
    if(+job.ver===w.versions.get(Number(job.hid))&&+now-+job.at<60000)continue;
    if(quota<24)break;
    try{await deliver(w,row,job.occurrence,job.hid);quota--;}catch(e){if(e.code!=='revoked')throw e;}
  }
  const offset=(w.jobOffset||0)%targets.length;
  w.jobOffset=offset+1;
  for(const row of targets.slice(offset).concat(targets.slice(0,offset))){
    const v=row.value;
    if(!v.active||v.archived||!v.recipients?.length)continue;
    const start=Date.parse(v.start??row.at.toISOString()), last=Math.min(+now,v.end?Date.parse(v.end)-1:Infinity);
    if(start>last||row.category==='news'&&v.end&&+now>=Date.parse(v.end))continue;
    const interval=v.repeat==='weekly'?604800000:v.repeat==='daily'?86400000:Infinity;
    const count=1+Math.floor((last-start)/interval);
    const delivered=(await w.pool.query(`SELECT occurrence,holding_id::text hid FROM admin_deliveries
      WHERE world_id=$1 AND category=$2 AND item=$3`,[w.worldId,row.category,row.item])).rows;
    const reserved=new Set(delivered.map(x=>x.occurrence+'|'+x.hid));
    for(let i=0;i<count;i++){
      const occurrence=Number.isFinite(interval)?new Date(start+i*interval).toISOString().slice(0,10):'once';
      for(const hid of v.recipients){
        if(reserved.has(occurrence+'|'+hid))continue;
        if(row.category==='rewards'&&reserved.size>=v.budget)break;
        try{
          if(--quota<0)return;
          await deliver(w,row,occurrence,hid);
          reserved.add(occurrence+'|'+hid);
        }catch(e){if(e.code==='revoked')break;throw e;}
      }
    }
  }
}
export async function refresh(w){
  if(w.stopped||w.recovering||w.refreshing)return;
  w.refreshing=true;
  try {
    await w.mutex.run(async()=>{
      if(w.stopped||w.recovering)return;
      if(w.tickMs===3600000 && w.nextBoundaryMs<=Date.now())await w.advanceLocked(Date.now());
      if(w.content.size)await jobs(w);
      if(!w.config.adminOrigin||+nowOf(w)<(w.nextMetric||0))return;
      const hour=Math.floor(+nowOf(w)/3600000)*3600000;
      const at=new Date(hour), start=new Date(hour-3600000);
      await w.pool.query(`INSERT INTO admin_metrics(world_id,at,stats)
        SELECT $1,$2,jsonb_build_object('accounts',count(*),'online',$3::int,
          'ducats',coalesce(sum(cash_cents),0)::text,'tokens',coalesce(sum((extra->>'empire_tokens')::bigint),0)::text,
          'registrations',count(*) FILTER(WHERE a.created_at >= $4 AND a.created_at < $2),
          'active',(SELECT count(DISTINCT holding_id) FROM commands WHERE world_id=$1 AND accepted AND created_at >= $4 AND created_at < $2),
          'sales',(SELECT coalesce(sum(s.gross),0)::text FROM goods_settlements s JOIN commands c USING(world_id,account_id,command_id)
            WHERE c.world_id=$1 AND c.created_at >= $4 AND c.created_at < $2))
        FROM holdings h JOIN accounts a ON h.account_id=a.id WHERE world_id=$1 AND h.removed_at IS NULL ON CONFLICT DO NOTHING`,[w.worldId,at,Object.keys(w.onlineSince()).length,start]);
      w.nextMetric=hour+3600000;
    });
  }finally{w.refreshing=false;}
}
