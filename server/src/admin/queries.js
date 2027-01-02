import { regionNames } from '../atlas.js';
import { audit,can,id,requireRight,fail,session,reason } from './access.js';
import { current,shown,active,normalize,validKey,versioned,permit,nowOf,keyFor,reference } from './content.js';
import { catalogue } from './operations.js';
import { tx } from '../db.js';
import { accountSheet, isActionSection, purchaseRows, readActionSection } from './actions.js';
import { DOCUMENTS, LEGAL_FIELDS, missingLegal, termsVersion } from '../legal.js';

const conflict=()=>fail(409,'conflict','Version ou brouillon plus récent disponible. Rechargez la fiche.');
// Classer une preuve ne change jamais la sanction active de la personne signalée.
export async function dismissReport(w,req){
  return tx(w.pool,async c=>{
    const author=await session(c,w,req,'active',true);
    requireRight(author,'moderation');
    const report=id(req.body.report), why=reason(req.body.reason);
    const result=await c.query(`UPDATE admin_reports SET resolution='dismiss',resolved_at=$3
      WHERE world_id=$1 AND id=$2 AND resolved_at IS NULL AND reporter<>$4 AND subject<>$4
      RETURNING subject::text`,[w.worldId,report,nowOf(w),author.id]);
    if(!result.rowCount)fail(409,'report','Signalement absent, déjà traité ou vous concernant.');
    await audit(c,w,author.id,'moderation',result.rows[0].subject,'ok',{reason:why,effect:{report,action:'dismiss'}});
    return {ok:true};
  });
}
export async function saveDraft(w,req){
  const {category,item,version,value,changed}=req.body;
  return tx(w.pool,async c=>{
    const author=await session(c,w,req,'active',true);
    permit(author,category,value);
    validKey(category,item);
    if(!versioned(category)||!Number.isInteger(version)||version<0)conflict();
    if(category==='production'){
      const model=await catalogue(w);
      if(!Object.hasOwn(model.production,item)&&!Object.hasOwn(model.works??{},item))fail(400,'unknown','Recette ou chantier inexistant.');
    }
    const res=await c.query('SELECT max(version) v FROM admin_versions WHERE world_id=$1 AND category=$2 AND item=$3',[w.worldId,category,item]);
    if(value!==null&&(res.rows[0].v??0)!==version)conflict();
    const contents=['production','economy'].includes(category)&&value!==null?await normalize(w,author,await current(c,w.worldId),category,item,value):value;
    const args=[w.worldId,author.id,category,item,version,contents,nowOf(w),changed||null];
    if(value===null){
      const deleted=await c.query('DELETE FROM admin_drafts WHERE world_id=$1 AND author=$2 AND category=$3 AND item=$4 AND version=$5 AND ($6::timestamptz IS NULL OR changed=$6)',[...args.slice(0,5),changed||null]);
      if(changed&&!deleted.rowCount)conflict();
      return {deleted:true};
    }
    const r=await c.query(`INSERT INTO admin_drafts(world_id,author,category,item,version,value,changed) VALUES($1,$2,$3,$4,$5,$6,$7)
      ON CONFLICT(world_id,author,category,item) DO UPDATE SET value=$6,version=$5,changed=greatest(admin_drafts.changed+interval '1 millisecond',$7)
      WHERE admin_drafts.changed=$8 RETURNING changed`,args);
    if(!r.rowCount)conflict();
    return r.rows[0];
  });
}
const priced=(p,v)=>({...p,base_price_cents:v[p.id==='wheat'?'wheat':'price:'+p.id]??p.base_price_cents});
async function content(w,a,k,services){
  permit(a,k);
  const b=await catalogue(w), map=await current(w.pool,w.worldId), result={base:{},records:[],versions:[]};
  const all=category=>[...map.values()].filter(r=>r.category===category).map(r=>({...r,value:shown(r.value)}));
  result.records=all(k);
  const refs={
    production:['production','products','families','buildings','works'],economy:['economy','economy_ranges','families','products','buildings','production'],unlocks:['unlocks','families','levels','buildings','rarities','plot_max_level'],
    shop:['shop','traits','skins'],events:['families'],staff:['families','traits','employees'],missions:['missions','products','levels'],
    rewards:['products','levels'],daily:['products','retention'],news:['levels']
  };
  for(const name of refs[k]||[])result.base[name]=b[name];
  if(k==='economy'){
    for(const row of result.records)row.value={...b.economy,...row.value};
    result.base.production=Object.fromEntries(Object.entries(b.production).map(([key,v])=>[key,{...v,...map.get('production|'+key)?.value}]));
  }
  if(k==='production'){
    const active=map.get('economy|world')?.value??b.economy;
    result.base.products=b.products.map(p=>priced(p,active));
  }
  if(k==='unlocks')result.base.buildings=b.buildings.map(({id,name,family,unlock_level})=>({id,name,family,unlock_level}));
  if(['daily','rewards','missions'].includes(k)){
    const shop=new Map(b.shop.map(x=>[x.id,x]));
    for(const r of all('shop'))shop.set(r.item,r.value);
    result.base.packs=[...shop.values()].filter(x=>!x.archived&&x.active!==false&&x.rewards.length===1&&x.rewards[0].type==='recruit')
      .map(x=>({id:x.id,name:x.name,qty:x.rewards[0].qty}));
    result.base.staff=all('staff').filter(x=>!x.value.archived).map(({item,value:v})=>({id:item,name:v.name,portrait:v.portrait,rank:v.rank}));
    if(k==='daily')result.base.daily=Array.from({length:7},(_,i)=>reference(b,k,String(i+1)));
  }
  if(k==='economy')result.summary=(await w.pool.query(`SELECT sum(cash_cents) cash, avg(cash_cents) mean,
    percentile_cont(0.5) WITHIN GROUP (ORDER BY cash_cents) median,sum((extra->>'empire_tokens')::bigint) tokens,
    count(*) FILTER(WHERE founded)::int companies,
    (sum(jsonb_array_length(COALESCE(extra->'employees','[]')))+(SELECT count(*) FROM listings WHERE world_id=$1 AND kind='employee'))::int hired,
    (SELECT count(*) FROM free_employees WHERE world_id=$1)::int free
    FROM holdings WHERE world_id=$1`,[w.worldId])).rows[0];
  if(['config','sales','legal'].includes(k))result.base[k]=reference(b,k,'world');
  if(k==='sales')Object.assign(result,{missing:services.payments.readiness(),live:services.payments.live,
    channels:{stripe:services.payments.stripe.problem,google:services.payments.google.problem},offers:await services.payments.offers()});
  if(k==='legal')Object.assign(result,{fields:LEGAL_FIELDS,documents:DOCUMENTS,version:termsVersion(w),missing:missingLegal(map.get('legal|world')?.value),
    origin:w.config.publicOrigin,accepted:(await w.pool.query('SELECT count(*)::int n FROM terms_acceptances WHERE version=$1',[termsVersion(w)])).rows[0].n});
  const sql=async(q,args=[w.worldId,k])=>(await w.pool.query(q,args)).rows;
  result.drafts=await sql('SELECT item,value,changed,version FROM admin_drafts WHERE world_id=$1 AND category=$2 AND author=$3',[w.worldId,k,a.id]);
  result.versions=await sql('SELECT item,version,at,author::text,reviewer::text,reference FROM admin_versions WHERE world_id=$1 AND category=$2 ORDER BY at DESC,version DESC');
  if(['rewards','news'].includes(k))result.deliveries=await sql(`SELECT item,occurrence,count(result)::int delivered,count(*) FILTER(WHERE result IS NULL)::int blocked,
    max(payload->>'blocked') FILTER(WHERE result IS NULL) reason FROM admin_deliveries WHERE world_id=$1 AND category=$2 GROUP BY item,occurrence ORDER BY occurrence DESC`);
  if(k==='moderation')result.reports=await sql(`SELECT r.id::text,r.subject::text,a.username,h.avatar,r.reason,r.evidence,r.created_at,r.resolution,r.resolved_at FROM admin_reports r
    JOIN accounts a ON a.id=r.subject JOIN holdings h ON h.account_id=r.subject AND h.world_id=r.world_id
    WHERE r.world_id=$1 ORDER BY r.created_at DESC`,[w.worldId]);
  if(k==='shop')result.sales=await sql(`SELECT tick,created_at,payload->>'offer_id' offer,(payload->>'paid_tokens')::bigint paid
    FROM events WHERE world_id=$1 AND kind='PremiumOfferBought' ORDER BY seq DESC`,[w.worldId]);
  if(k==='staff'){
    const staff=await w.mutex.run(()=>w.link.request('admin_staff'));
    if(!staff.ok)fail(503,'staff','Le personnel du monde est indisponible.');
    result.employees=staff.employees.map(x=>can(a,'players')?x:{...x,company:'Joueur du monde'});
  }
  if(k==='missions')result.progress=await sql(`SELECT pair.key id,count(*)::int started,sum((pair.value->>'count')::int) total,
    count(*) FILTER(WHERE (pair.value->>'count')::int >= (pair.value->'mission'->>'qty')::int)::int finished
    FROM holdings h CROSS JOIN LATERAL jsonb_each(extra->'society'->'mission_progress') pair WHERE world_id=$1 GROUP BY pair.key`,[w.worldId]);
  return result;
}
export async function readSection(w,req,services={}){
  const a=req.actor,k=req.params.section, q=req.query, now=nowOf(w),wid=w.worldId;
  const sql=async(query,args=[wid])=>(await w.pool.query(query,args)).rows;
  const search=String(q.search||'').slice(0,100);
  if(isActionSection(k))return readActionSection(w,a,k,search);
  if(k==='stats'){
    requireRight(a,'stats');
    const days=[1,7,30,90].includes(+q.days)?+q.days:7;
    const since=new Date(+now-2*days*86400000);
    const [stats]=await sql(`SELECT count(*)::int accounts,coalesce(sum(cash_cents),0)::text ducats,coalesce(sum((extra->>'empire_tokens')::bigint),0)::text tokens,
      count(*) FILTER(WHERE a.created_at >= $2)::integer joined FROM holdings h JOIN accounts a ON h.account_id=a.id WHERE world_id=$1 AND h.removed_at IS NULL`,[wid,new Date(+now-days*86400000)]);
    stats.online=Object.keys(w.onlineSince()).length;
    const series=await sql('SELECT at, stats FROM admin_metrics WHERE world_id=$1 AND at>=$2 AND at<=$3 ORDER BY at',[wid,since,now]);
    const regions=await sql('SELECT region,count(*)::int total,avg(longitude) lon,avg(latitude) lat FROM world_parcels JOIN parcel_owners USING(world_id,parcel_id) WHERE world_id=$1 GROUP BY region ORDER BY total DESC');
    const events=await sql('SELECT kind,count(*)::int total,max(created_at) at FROM events WHERE world_id=$1 AND created_at BETWEEN $2 AND $3 GROUP BY kind ORDER BY at DESC',[wid,new Date(+now-days*86400000),now]);
    const calendar=[...w.content.values()].filter(r=>can(a,r.category)&&r.value.start).map(r=>({name:r.value.name||r.value.title,start:r.value.start,end:r.value.end,category:r.category}));
    return {days,now,stats,series,regions,regionNames,events,calendar};
  }
  if(k==='players'||k==='companies'){
    requireRight(a,'players');
    const users=await sql(`SELECT h.id::text holding,h.account_id::text id,a.username,h.avatar,a.created_at,h.founded,h.name,h.level,h.xp,h.cash_cents,
      coalesce((h.extra->>'empire_tokens')::bigint,0) tokens,h.updated_at,count(p.parcel_id)::int parcels, jsonb_array_length(h.extra->'buildings') buildings,
      (SELECT family FROM enterprises WHERE world_id=h.world_id AND holding_id=h.id ORDER BY id LIMIT 1) family,
      (SELECT array_agg(DISTINCT region) FROM parcel_owners JOIN world_parcels USING(world_id,parcel_id) WHERE world_id=h.world_id AND holding_id=h.id) regions
      FROM holdings h JOIN accounts a ON a.id=h.account_id LEFT JOIN parcel_owners p ON p.holding_id=h.id AND p.world_id=h.world_id
      WHERE h.world_id=$1 AND h.removed_at IS NULL AND (a.username ILIKE $2 OR a.id::text=$3 OR h.name ILIKE $2) AND ($4::bigint IS NULL OR a.id=$4)
      GROUP BY h.world_id,h.id,a.id ORDER BY h.id`,[wid,'%'+search+'%',search,q.account?id(q.account):null]);
    const online=w.onlineSince();
    for(const p of users){
      p.online=!!online[p.holding];
      const sanction=w.content.get(keyFor('moderation',p.id))?.value;
      if(sanction&&active(sanction,now))p.status=sanction.action;
      if(a.role==='moderator'){delete p.cash_cents;delete p.tokens;delete p.xp;}
    }
    if(!q.account)return {users:users.filter(p=>!q.filter||[p.family,...(p.regions||[]),p.online?'En ligne':'Hors ligne',['suspend','ban'].includes(p.status)?'Suspendus':''].includes(q.filter)),families:(await catalogue(w)).families,regionNames};
    const p=users[0];
    if(!p)fail(404,'missing','Joueur absent.');
    const view=await w.mutex.run(()=>w.link.request('view',{holding_id:p.holding}));
    if(!view.ok)fail(503,'view','État du joueur indisponible.');
    const s=view.state;
    const parcels=await sql('SELECT parcel_id,name,region FROM world_parcels JOIN parcel_owners USING(world_id,parcel_id) WHERE world_id=$1 AND holding_id=$2',[wid,p.holding]);
    const base=await catalogue(w);
    const profile={user:p,parcels,regionNames,families:base.families,sites:base.buildings.map(({id,name})=>({id,name}))};
    if(can(a,'moderation')||can(a,'requests')||can(a,'purchases'))profile.account=await accountSheet(w,a,p.id);
    if(a.role==='moderator')return {...profile,buildings:(s.buildings||[]).map(({id,type,level,parcel_id})=>({id,type,level,parcel_id})),history:[]};
    const history=await sql('SELECT kind,created_at,tick FROM events WHERE world_id=$1 AND holding_id=$2 ORDER BY seq DESC LIMIT 100',[wid,p.holding]);
    return {...profile,buildings:s.buildings,employees:s.employees,stocks:s.stocks,energy:s.energy_ready?s.energy_pool:s.energy_capacity,energy_capacity:s.energy_capacity,
      capacity:s.storage_capacity,parcel_development:s.parcel_development,history,products:base.products,
      skins:base.skins.filter(x=>s.owned_skins?.includes(x.id)).map(x=>({name:x.name,worn:Object.values(s.parcel_development ?? {}).some(plot=>plot.skin===x.id)}))};
  }
  if(k==='market'){
    requireRight(a,k);
    const base=await catalogue(w),economy=w.content.get('economy|world')?.value??base.economy;
    return {seller:economy.seller,listings:await sql(`SELECT l.*,h.avatar,h.account_id::text account,a.username FROM listings l JOIN holdings h ON h.world_id=l.world_id AND h.id=l.holding_id JOIN accounts a ON a.id=h.account_id WHERE l.world_id=$1 ORDER BY l.expires_tick`),
      sales:await sql('SELECT * FROM goods_settlements WHERE world_id=$1 ORDER BY listing_id DESC'),products:base.products.map(p=>priced(p,economy))};
  }
  if(k==='team'){
    requireRight(a,k);
    const members=await sql(`SELECT m.account_id::text id,u.username,(SELECT avatar FROM holdings WHERE account_id=m.account_id AND world_id=$1) avatar,m.status,m.role,m.permissions,m.limits,m.approval,m.last_seen,m.expires_at,m.otp IS NOT NULL enrolled,
      (SELECT count(*) FROM admin_sessions s WHERE s.account_id=m.account_id AND s.world_id=$1 AND s.expires_at>$2 AND stage='active') sessions
      FROM admin_members m JOIN accounts u ON u.id=m.account_id WHERE world_id=$1 OR world_id IS NULL ORDER BY m.account_id`,[wid,now]);
    return {members,budgets:await sql('SELECT author::text,currency,spent FROM admin_budgets WHERE day=$1 AND author IN (SELECT account_id FROM admin_members WHERE world_id=$2)',[now.toISOString().slice(0,10),wid])};
  }
  if(k==='history'){
    const rows=await sql(`SELECT l.*,l.author::text author,l.reviewer::text reviewer,l.id::text id,a.username FROM admin_log l LEFT JOIN accounts a ON a.id=l.author
      WHERE l.world_id=$1 AND ($2::bigint IS NULL OR author=$2) AND ($3::timestamptz IS NULL OR at>=$3)
      AND ($4::timestamptz IS NULL OR at<$4) AND ($5='' OR action=$5) AND ($6='' OR result=$6)
      AND ($7='' OR target ILIKE $7 OR reference ILIKE $7 OR action ILIKE $7 OR reason ILIKE $7) AND ($8='' OR username ILIKE $8 OR author::text=$8)
      ORDER BY l.at DESC,l.id DESC`,[wid,can(a,k)?null:a.id,q.start||null,q.end||null,q.category||'',q.result||'',search?'%'+search+'%':'',q.author||'']);
    if(!can(a,k)){
      for(const row of rows){
        const permission=row.action==='adjust'?row.effect?.value?.currency:['daily','grant'].includes(row.action)?'rewards':row.action.split('.')[0];
        if(!can(a,permission)){delete row.effect;delete row.prior;}
      }
    }
    return {rows};
  }
  return content(w,a,k,services);
}
export async function exportCsv(w,req){
  const k=req.params.section;
  if(!['stats','history','players','companies','market','purchases'].includes(k))fail(403,'denied','Export indisponible.');
  const result=await readSection(w,req);
  let rows=k==='purchases'?await purchaseRows(w):result.rows||result.users||result.listings||[...result.series.filter(x=>+x.at>=+result.now-result.days*86400000).map(x=>({at:x.at,...x.stats})),{at:result.now,...result.stats}];
  if(k==='market'){
    const {view,search='',filter}=req.query;
    const contains=list=>list.some(v=>String(v??'').normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().includes(String(search).normalize('NFD').replace(/\p{M}/gu,'').toLowerCase()));
    rows=view==='sales'?result.sales.filter(x=>contains([x.listing_id,x.buyer,x.seller])):
      result.listings.filter(x=>(!filter||filter===(x.product?'Marchandises':'Employés'))&&contains([x.username,x.id,result.products.find(p=>p.id===x.product)?.name,x.employee?.name]));
  }
  const keys=Array.from(new Set(rows.flatMap(r=>Object.keys(r))));
  const cell=v=>{
    const s=v instanceof Date?v.toISOString():v&&typeof v==='object'?JSON.stringify(v):String(v??'');
    return '"'+(/^\s*[=+@-]|^[\t\r\n]/.test(s)?"'":'')+s.replaceAll('"','""')+'"';
  };
  await audit(w.pool,w,req.actor.id,'export',k);
  return '\uFEFF'+[keys,...rows.map(r=>keys.map(key=>r[key]))].map(r=>r.map(cell).join(';')).join('\r\n');
}
