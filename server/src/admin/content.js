import { isDeepStrictEqual } from 'node:util';
import { fail, id, requireRight } from './access.js';
import { LEGAL_FIELDS } from '../legal.js';
import { serverBuild } from '../client_version.js';

const bad=(message='Paramètres invalides.')=>fail(400,'validation',message);
const text=(s,n=120)=>typeof s==='string' && s.trim() && s.length<=n && !/[\x00-\x08\x0b-\x1f]/.test(s)?s.trim():bad('Texte manquant ou trop long.');
const num=(n,max=100000,min=1)=>Number.isSafeInteger(n)&&n>=min&&n<=max?n:bad('Quantité entière attendue de '+min+' à '+max+'.');
const choice=(s,options)=>options.includes(s)?s:bad('Option indisponible.');
const obj=x=>x&&typeof x==='object'&&!Array.isArray(x)?x:bad();
const bool=x=>typeof x==='boolean'?x:bad();
const date=s=>!s?null:typeof s==='string'&&Number.isFinite(Date.parse(s))?new Date(s).toISOString():bad('Date invalide.');
export const categories=['shop','staff','missions','daily','rewards','events','economy','unlocks','production','news','moderation','config','market','adjust','grant','sales','legal'];
export const versioned=k=>!['adjust','market','grant'].includes(k);
export const keyFor=(category,item)=>category+'|'+item;
export const nowOf=w=>w.config.accountNow();
export function permit(a,category,v={}) {
  choice(category,categories);
  const action=category==='adjust'?choice(v?.currency,['ducats','tokens','energy']):['daily','grant'].includes(category)?'rewards':category;
  requireRight(a,action);
}
export function active(v,now){
  return v.active!==false&&!v.archived&&(!v.start||Date.parse(v.start)<=+now)&&(!v.end||Date.parse(v.end)>+now);
}
export async function current(c,wid) {
  const {rows}=await c.query(`SELECT DISTINCT ON(category,item) category,item,version,value,author::text,reviewer::text,at,reference,
    (m.status='active' AND e.confirmed AND (m.world_id IS NULL OR m.world_id=$1) AND m.revision=(v.value->>'revision')::int) eligible
    FROM admin_versions v JOIN admin_members m ON m.account_id=v.author LEFT JOIN account_emails e ON e.account_id=m.account_id
    WHERE v.world_id=$1 ORDER BY category,item,version DESC`,[wid]);
  for(const r of rows){
    if(r.value.revision!=null&&!r.eligible)r.value={...r.value,active:false};
    delete r.eligible;
  }
  return new Map(rows.map(r=>[keyFor(r.category,r.item),r]));
}
// Retire les éléments internes de la distribution avant toute présentation ou révision.
export function shown(value){
  if(!value)return value;
  const {recipients,revision,...data}=value;
  return data;
}
export function publicRules(map,now) {
  const result=[];
  for(const {category,item,version,value:v} of map.values()){
    if(!['economy','production','unlocks','daily','shop','missions','events'].includes(category)) continue;
    const {recipients,scope,budget,revision, ...value}=v;
    if(['missions','events','shop'].includes(category)){
      value.active=active(v,now);
      if(!value.active && (v.archived||!v.start||Date.parse(v.start)<=+now)) {
        result.push({category,item,version,value:{active:false}});continue;
      }
      if(!value.active) continue;
      if(category==='missions'&&v.repeat!=='once'){
        const count=Math.floor((+now-Date.parse(v.start))/(v.repeat==='weekly'?604800000:86400000));
        value.id=item+'_'+count;
      }
    }
    // Les clients précédant EW-066 ignorent les travaux plutôt que de les lire comme recettes.
    result.push({category:category==='production'&&item.startsWith('work:')?'works':category,item,version,value});
  }
  return result.sort((a,b)=>keyFor(a.category,a.item).localeCompare(keyFor(b.category,b.item)));
}
export function reference(base,category,item) {
  if(category==='production'&&Object.hasOwn(base.works??{},item)){
    const x=base.works[item];
    return {minutes:x.minutes,materials:[]};
  }
  if(category==='production'&&Object.hasOwn(base.production,item)) return base.production[item];
  if(['economy','unlocks'].includes(category))return base[category];
  if(['missions','shop'].includes(category))return base[category].find(x=>x.id===item);
  if(category==='daily'){
    const r=base.retention, i=Number(item)-1;
    return {items:[{kind:'ducats',qty:r.daily_cash_cents[i]},{kind:'xp',qty:r.daily_xp[i]},...(r.energy_refill_days.includes(i+1)?[{kind:'full',qty:1}]:[])]};
  }
  if(category==='sales')return {open:false,countries:['FR'],testers:[]};
  if(category==='legal')return {...Object.fromEntries(Object.keys(LEGAL_FIELDS).map(k=>[k,''])),published:false};
  if(category==='config')return {name:base.code,chat:true,join:true,maintenance:false,message:'',min_client:0};
  return null;
}
export function validKey(category,item) {
  if(typeof item!=='string'||!/^[a-zA-Z0-9][a-zA-Z0-9:_-]{0,80}$/.test(item)||
    (['economy','unlocks','config','sales','legal'].includes(category)&&item!=='world')||
    (category==='daily'&&!/^[1-7]$/.test(item))) bad('Identifiant de contenu invalide.');
  return item;
}
function schedule(v){
  const start=date(v.start), end=date(v.end);
  if(start&&end&&start>=end)bad('La fin doit suivre le début.');
  return {start,end,active:bool(v.active??true),archived:bool(v.archived??false)};
}
function frequency(v,s){
  const repeat=choice(v.repeat??'once',['once','daily','weekly']);
  if(repeat!=='once'&&(!s.start||!s.end||Date.parse(s.end)-Date.parse(s.start)>366*86400000))bad('Fixez une période de 366 jours maximum.');
  return repeat;
}
function giftItems(base,map,list,previous,restoring){
  if(!Array.isArray(list)||!list.length||list.length>24)bad('Ajoutez de 1 à 24 bonus.');
  const seen=new Set();
  return list.map(x=>{
    const kind=choice(obj(x).kind,['tokens','ducats','xp','energy','full','boost','resource','pack','person']);
    const key=kind+':'+(['person','pack'].includes(kind)?x.ref:kind==='resource'?x.product:'');
    if(seen.has(key)||kind==='full'&&seen.has('energy:')||kind==='energy'&&seen.has('full:'))bad('Bonus en double ou recharge incompatible.');
    seen.add(key);
    if(kind==='full')return {kind,qty:1};
    if(kind==='resource')return {kind,product:choice(x.product,base.products.map(p=>p.id)),qty:num(x.qty)};
    if(kind==='boost')return {kind,qty:num(x.qty,100),hours:num(x.hours,720)};
    if(['person','pack'].includes(kind)){
      const type=kind==='person'?'staff':'shop', ref=validKey(type,x.ref);
      const old=previous?.items?.find(i=>i.kind===kind&&i.ref===ref);
      if(restoring)return x;
      if(old&&!x.replace)return old;
      const record=map.get(keyFor(type,ref)), model=record?.value??reference(base,type,ref);
      if(!model||model.archived||model.active===false)bad('Modèle ou offre indisponible.');
      const pin={kind,ref,version:record?.version??0};
      if(kind==='person')return {...pin,qty:1,model};
      const packageItem=model.rewards?.find(r=>r.type==='recruit');
      if(!packageItem||model.rewards.length!==1)bad('Ce pack ne contient pas uniquement des recrues.');
      return {...pin,qty:packageItem.qty,allowed:packageItem.allowed,name:model.name};
    }
    return {kind,qty:num(x.qty,kind==='ducats'?1000000000:1000000)};
  });
}
export async function normalize(world,a,map,category,item,raw,restoring=false){
  const v=obj(raw), b=world.catalog;
  permit(a,category,v);validKey(category,item);
  const old=map.get(keyFor(category,item))?.value??reference(b,category,item);
  const items=()=>giftItems(b,map,v.items,old,restoring);
  const family=()=>choice(v.family,b.families.map(x=>x.id));
  const scope=()=>({scope:choice(v.scope||'all',['account','online','all','level']),account:v.scope==='account'?id(v.account):null,level:v.scope==='level'?num(v.level,b.levels.max_level):1});
  switch(category){
    case 'adjust': return {currency:v.currency,direction:choice(v.direction,['credit','debit']),amount:num(v.amount,1e12),expected:num(v.expected,Number.MAX_SAFE_INTEGER,0),compensation:v.compensation?text(v.compensation,64):null};
    case 'market': return {listing:num(v.listing,Number.MAX_SAFE_INTEGER)};
    case 'grant': return {items:items()};
    case 'config': return {name:text(v.name,64),message:v.message?text(v.message,400):'',join:bool(v.join),chat:bool(v.chat),maintenance:bool(v.maintenance),min_client:num(v.min_client??0,serverBuild,0)};
    case 'sales': {
      if(!Array.isArray(v.countries)||v.countries.length>60||v.countries.some(c=>!/^[A-Z]{2}$/.test(c)))bad('Pays : codes à deux lettres, par exemple FR.');
      // Les tirages payants y sont traités comme un jeu d'argent.
      if(v.countries.includes('BE'))bad('La Belgique est exclue de la vente.');
      if(!Array.isArray(v.testers)||v.testers.length>100)bad();
      return {open:bool(v.open),countries:[...new Set(v.countries)],testers:[...new Set(v.testers.map(id))]};
    }
    case 'legal': {
      const out=Object.fromEntries(Object.keys(LEGAL_FIELDS).map(k=>[k,v[k]?text(v[k],1200):'']));
      if(bool(v.published)&&Object.entries(LEGAL_FIELDS).some(([k,[,needed]])=>needed&&!out[k]))bad('Complète tous les champs avant de publier les textes.');
      return {...out,published:v.published};
    }
    case 'moderation': return {action:choice(v.action,['warn','mute','suspend','ban','lift']),message:text(v.message,400),end:['mute','suspend'].includes(v.action)?date(v.end):null,report:v.report?id(v.report):null};
    case 'production': {
      if(item.startsWith('work:')){
        const job=Object.hasOwn(b.works??{},item)&&b.works[item];
        if(!job||!Array.isArray(v.materials)||v.materials.length>b.products.length)bad('Chantier ou matériaux hors catalogue.');
        if(job.type==='plot'&&v.materials.length)bad('Le terrain conserve son tarif en Ducats.');
        if(new Set(v.materials.map(m=>m?.product)).size!==v.materials.length)bad('Matériau en double.');
        return {minutes:num(v.minutes,525600,job.minutes===0?0:1),
          materials:v.materials.map(m=>({product:choice(obj(m).product,b.products.map(p=>p.id)),qty:num(m.qty)}))};
      }
      if(!Object.hasOwn(b.production,item)||!Array.isArray(v.inputs)||v.inputs.length>b.products.length)bad('Recette ou intrants hors catalogue.');
      if(v.inputs.some(i=>i?.product===b.production[item].out))bad('Un produit ne peut pas être son propre intrant.');
      if(new Set(v.inputs.map(i=>i?.product)).size!==v.inputs.length)bad('Un intrant est présent en double.');
      // « hours » est la base énergétique des anciennes publications. Les nouvelles
      // durées ne changent que le temps de production. Une restauration reprend la base historique.
      const energySource=restoring?v:old;
      const energyHours=num(energySource.energy_hours??energySource.hours,1000);
      const duration=Object.hasOwn(v,'minutes')?{minutes:num(v.minutes,60000),hours:energyHours}:{hours:num(v.hours,1000)};
      // Ancien éditeur en heures. Conserver la durée envoyée et la base énergétique séparément.
      if(duration.hours!==energyHours)duration.energy_hours=energyHours;
      return {qty:num(v.qty),...duration,inputs:v.inputs.map(x=>({product:choice(obj(x).product,b.products.map(p=>p.id)),qty:num(x.qty)}))};
    }
    case 'economy': case 'unlocks': {
      if(Object.keys(v).some(k=>!Object.hasOwn(b[category],k)))bad('Réglage hors catalogue.');
      const legacy=['buyer','seller','capital','wheat','duration','energy','land','upgrade','wages','xp','storage','boost'];
      return Object.fromEntries(Object.keys(b[category]).map(k=>{
        // Les versions antérieures ne transportent que les 12 paramètres historiques.
        const optional=category==='economy'&&!legacy.includes(k);
        const value=optional&&!Object.hasOwn(v,k)?(restoring?b.economy[k]:(old[k]??b.economy[k])):v[k];
        const [low,high]=optional?b.economy_ranges[k]:[0,1e9];
        return [k,num(value,high,low)];
      }));
    }
    case 'staff': return {id:item,name:text(v.name,60),family:family(),rank:choice(v.rank,Object.keys(b.traits.ranks)),wage:num(v.wage,1e9),
      portrait:num(v.portrait,99,0),trait:choice(v.trait,Object.keys(b.traits.traits)),job:choice(v.job,b.traits.jobs),pair:num(v.pair,20,0),archived:!!v.archived};
    case 'shop': {
      const offer={id:item,name:text(v.name),tab:choice(v.tab,['Employés','Packs','Ducats','Jetons','Skins']),currency:choice(v.currency,['tokens','eur_cents']),
        price:num(v.base_price??v.price,1e8),discount:num(v.discount??0,99,0),limit:num(v.limit??0,10000,0),...schedule(v)};
      offer.base_price=offer.price;
      offer.price=Math.max(1,Math.round(offer.price*(100-offer.discount)/100));
      if(old?.featured)offer.featured=true;
      if(v.illustration)offer.illustration=choice(v.illustration,b.shop.map(x=>x.illustration).filter(Boolean));
      if(v.portrait!=null)offer.portrait=num(v.portrait,99,0);
      if(!Array.isArray(v.rewards)||!v.rewards.length||v.rewards.length>10)bad('Contenu de l’offre invalide.');
      offer.rewards=v.rewards.map(r=>{
        if(r.type==='recruit'){
          if(!Array.isArray(r.allowed)||!r.allowed.length)bad('Choisissez un rang minimal.');
          const ranks=b.shop.flatMap(o=>o.rewards.flatMap(x=>x.type==='recruit'?x.allowed:[]));
          return {type:'recruit',qty:num(r.qty,3),allowed:[...new Set(r.allowed.map(rank=>choice(rank,ranks)))]};
        }
        if(['ducats','tokens'].includes(r.type))return {type:r.type,qty:num(r.qty,1e6)};
        if(r.type==='skin'&&offer.currency==='tokens')return {type:'skin',qty:1,skin:choice(r.skin,b.skins.map(x=>x.id))};
        if(offer.currency==='eur_cents'&&b.shop.some(o=>o.currency==='eur_cents'&&o.rewards.some(x=>isDeepStrictEqual(x,r))))return r;
        bad('Contenu inconnu.');
      });
      if(offer.rewards.filter(r=>r.type==='recruit').reduce((n,r)=>n+r.qty,0)>3)bad();
      if(offer.rewards[0].type==='recruit')offer.quantity=offer.rewards[0].qty;
      return offer;
    }
    case 'daily':return {items:items()};
    case 'missions':{
      const s=schedule(v);
      if(!['produce','sell'].includes(v.objective)&&v.product)bad('Le filtre produit s’applique à la production et aux ventes.');
      if(item==='first_employee')return {...b.missions.find(x=>x.id===item),...s,title:text(v.title),text:text(v.text,400),repeat:'once'};
      if(Array.from(map.values()).some(x=>x.category==='missions'&&x.item!==item&&
        ((v.repeat&&v.repeat!=='once'&&x.item.startsWith(item+'_'))||(x.value.repeat&&x.value.repeat!=='once'&&item.startsWith(x.item+'_')))))bad('Identifiant de série déjà utilisé.');
      return {id:item,title:text(v.title),text:text(v.text,400),condition:'admin',objective:choice(v.objective,['produce','sell','BuildBuilding','AcquireParcel','TrainEmployee']),
        product:v.product?choice(v.product,b.products.map(x=>x.id)):'',level:num(v.level,b.levels.max_level),qty:num(v.qty,1e7),items:items(),...s,repeat:frequency(v,s)};
    }
    case 'rewards':{
      const s=schedule(v);
      return {name:text(v.name),...scope(),...s,repeat:frequency(v,s),items:items(),budget:num(v.budget,1e7)};
    }
    case 'news':return {name:text(v.name),body:text(v.body,1200),channel:choice(v.channel,['notification','announcement','chat']),...scope(),...schedule(v)};
    case 'events':{
      const s=schedule(v);
      if(!s.start||!s.end)bad('Indiquez les dates de l’événement.');
      const area=v.family==='all'?'all':family();
      for(const row of map.values()){
        const x=row.value;
        if(row.category==='events'&&item!==row.item&&s.active&&!s.archived&&x.active&&!x.archived&&
          [area,x.family].some(f=>f==='all'||area===x.family)&&x.start<s.end&&x.end>s.start)bad('Conflit avec '+x.name);
      }
      return {name:text(v.name),family:area,percent:num(v.percent,100,-90),...s};
    }
    default:bad();
  }
}
export function params(request={}) {
  const p=obj(request);
  return {stock:Object.fromEntries(Object.entries(obj(p.stock??{})).map(([k,v])=>[k,num(v,1e10,0)])),
    ...(p.recipe!=null?{recipe:validKey('production',p.recipe)}:{}),
    ...(p.current!=null?{current:bool(p.current)}:{}),
    ...(p.parts!=null?{parts:num(p.parts,1000)}:{}),
    ...Object.fromEntries(['units','previous','gross','wheat','building_id','line'].filter(k=>k in p).map(k=>[k,num(p[k],k==='gross'?1e10:100000,0)]))};
}
export function money(value){
  const totals={ducats:0,tokens:0};
  if(value.currency&&value.amount)totals[value.currency]=value.amount;
  for(const x of value.items||[]) if(['ducats','tokens'].includes(x.kind))totals[x.kind]+=x.qty;
  for(const x of value.rewards||[]) if(['ducats','tokens'].includes(x.type))totals[x.type]+=x.qty*(x.type==='ducats'?100:1);
  return totals;
}
export function mustReview(actor,category,v){
  if(actor.role==='owner')return false;
  const funds=money(v);
  return (category!=='adjust'&&(funds.ducats||funds.tokens))||
    actor.approval&&['adjust','economy','production','unlocks','shop','rewards','grant','daily','missions','events','moderation','news'].includes(category);
}
