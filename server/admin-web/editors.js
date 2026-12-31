"use strict";
const fieldNames={name:'Nom',message:'Message',chat:'Tchat',join:'Inscriptions',maintenance:'Maintenance',min_client:'Version minimale du jeu',hours:'Heures',inputs:'Intrants',qty:'Quantité',items:'Bonus',target:'Cible',action:'Action',currency:'Devise',direction:'Sens',amount:'Quantité',expected:'Solde initial',...Object.fromEntries(ecoKeys.map((k,i)=>[k,ecoInfo[i][0]]))};
const bonusNames={pack:'Pack d’employés',person:'Employé',ducats:'Ducats',tokens:'Jetons',resource:'Ressource',xp:'XP',energy:'Énergie',full:'Énergie pleine',boost:'Bonus de production'};
const cycles={once:'Une fois',daily:'Chaque jour',weekly:'Chaque semaine'};
const channels={notification:'Notification',announcement:'Annonce',chat:'Tchat'};
const states=['Actif','Programmé','Suspendu','Terminé','Archivé','Brouillon'];
const objectives={produce:'Produire',sell:'Vendre',BuildBuilding:'Construire',AcquireParcel:'Acquérir une parcelle',TrainEmployee:'Former un employé'};
let entries=[],editing,employeeEditor,editorBase;
const randomKey=()=>crypto.randomUUID();
const pickOne=a=>a[crypto.getRandomValues(new Uint32Array(1))[0]%a.length];
const valueDate=x=>x?new Date(x).toISOString().slice(0,16):'';
const utc=x=>x?new Date(x+'Z').toISOString():null;
const stateOf=x=>x.draft?'Brouillon':x.archived?'Archivé':x.active===false?'Suspendu':Date.parse(x.end)<=Date.now()?'Terminé':Date.parse(x.start)>Date.now()?'Programmé':'Actif';
const itemsOf=(type=source())=>{
  const all=new Map((Array.isArray(data.base[type])?data.base[type]:[]).map(x=>[x.id,{...x,active:true}]));
  data.records.forEach(r=>all.set(r.item,{...r.value,id:r.item}));
  for(const d of Object.values(drafts))all.set(d.item,{...d.value,id:d.item,draft:true});
  return [...all.values()];
};
function benefit(x,b=data.base){
  const prefix=x.kind==='ducats'?moneyD(x.qty):x.kind==='full'?'Énergie pleine':x.kind==='boost'?'+'+x.qty+' % · '+x.hours+' h':x.kind==='person'?x.model?.name||dict(b.staff)[x.ref]:x.kind==='pack'?(x.name||dict(b.packs)[x.ref]||'Pack')+' ×'+(x.qty||b.packs?.find(p=>p.id===x.ref)?.qty||1):num(x.qty)+' '+(x.kind==='resource'?(dict(b.products)[x.product]||x.product):bonusNames[x.kind]);
  return prefix||'Référence absente';
}
function bonusIcon(x,b=data.base){
  if(x.kind==='person')return ava((x.model||b.staff?.find(p=>p.id===x.ref))?.portrait||0,true);
  if(x.kind==='resource')return fabPic(x.product);
  if(x.kind==='pack')return '<span class="miniArt"><span class="pack" style="display:inline-block"></span></span>';
  return ['ducats','tokens'].includes(x.kind)?coin(x.kind==='tokens'):I(x.kind==='xp'?'flag':'pulse');
}
const chips=(items,b=data.base)=>items.map(x=>`<span class="rewardChip ${['pack','person'].includes(x.kind)?'special':''}">${bonusIcon(x,b)}<span>${esc(benefit(x,b))}</span></span>`).join('');
const shopRanks=b=>[...new Set(b.shop.flatMap(x=>x.rewards.flatMap(r=>r.type==='recruit'?r.allowed:[])))].sort((a,b)=>b.localeCompare(a));
function offerArt(x){
  const rec=x.rewards?.find(r=>r.type==='recruit');
  if(rec)return `<div class="pack" style="background-position:${rec.allowed[0]==='C'?100:rec.allowed[0]==='D'?50:0}% center"></div>`;
  const skin=x.rewards?.find(r=>r.type==='skin')?.skin;
  if(skin)return `<img alt="" src="/art/skin_${encodeURIComponent(skin)}.webp">`;
  return `<img alt="" src="${x.illustration?'/art/'+encodeURIComponent(x.illustration.split('/').pop()):x.tab==='Ducats'?'/money/ducat.png':'/money/jeton_empire.png'}">`;
}
const descOf=x=>x.body||x.text||(x.rewards?x.rewards.map(r=>r.type==='recruit'?r.qty+' employé'+(r.qty>1?'s':'')+' · Rang '+r.allowed[0]+' minimum':r.qty+' '+(r.type==='employee'?'employée':titleFor(r.type))).join(' · '):x.items?cycles[x.repeat||'once']+' · '+(x.scope==='account'?'Compte #'+x.account:x.scope==='level'?'Dès le niveau '+x.level:'Tous les joueurs'):'Production · '+(dict(data.base.families)[x.family]||'Toutes les filières')+' · '+x.percent+' %');
function card(x,preview=false){
  const t=source(),shop=t==='shop',st=stateOf(x),i=entries.indexOf(x),sales=data.sales?.filter(r=>r.offer===x.id),delivered=data.deliveries?.filter(r=>r.item===x.id),progress=data.progress?.find(r=>r.id===x.id);
  return `<article class="panel offer">${shop?`<div class="art">${offerArt(x)}${tag(st)}</div>`:''}<div class="body">${!shop?`<div class="between">${tile(icons[page],t==='missions'?'blue':'gold')}${tag(st)}</div>`:''}<h2>${esc(x.name||x.title)}${shop&&x.quantity?' ×'+esc(x.quantity):''}</h2><p class="desc">${esc(descOf(x))}</p>
  ${shop?`<div class="between"><b class="gold">${x.currency==='tokens'?num(x.price)+' JE':num(x.price/100,2)+' €'} ${x.discount?'− '+esc(x.discount)+' %':''}</b><small>${sales.length} ventes</small></div>`:`<small>${x.start?time(x.start):'Maintenant'}${x.end?' – '+time(x.end):''}${x.channel?' · '+channels[x.channel]:''}</small>`}
  ${x.items?'<div class="prizes">'+chips(x.items)+'</div>':''}
  ${t==='missions'?`<small>${cycles[x.repeat||'once']} · Niv. ${esc(x.level||1)}+ · ${progress?.finished||0} réussites</small>`:''}
  ${delivered?`<small>${sum(delivered,r=>r.delivered)} attributions · ${sum(delivered,r=>r.blocked)} en attente</small>`:''}
  ${preview?'':`<div class="between separate">${B('edit:'+i,'Modifier','edit','btn compact')}${B('toggle:'+i,x.active===false?'Activer':'Suspendre','','btn compact')}${icon('more:'+i,'down','Autres actions')}</div>`}</div></article>`;
}
function contentPage(){
  const t=source(),shop=t==='shop';
  const help={shop:'Gère les packs, les quantités et les prix. Les paiements en euros restent désactivés.',rewards:'Programme les distributions et règle les sept jours de connexion.',events:'Planifie les bonus temporaires du monde.',missions:'Configure les objectifs et les gains des joueurs.',news:'Prépare les messages et annonces du monde.'};
  const tabs=shop?['Toutes',...new Set(['Employés','Ducats','Packs','Jetons','Skins'])]:t==='rewards'?['Distributions','Connexion quotidienne']:t==='events'?['Événements','Calendrier']:[];
  entries=itemsOf();
  const list=entries.filter(x=>match([x.name,x.title,descOf(x)])&&(!filter||stateOf(x)===filter)&&(!shop||!sub||x.tab===tabs[sub]));
  let h=head(help[t],action('create',({shop:'Créer une offre',missions:'Créer une mission',rewards:'Créer une récompense',events:'Créer un événement',news:'Nouvelle annonce'})[t]));
  if(shop)h+=stats([['Offres actives',entries.filter(x=>stateOf(x)==='Actif').length],['Ventes enregistrées',num(data.sales.length)],['Jetons dépensés',num(sum(data.sales,x=>x.paid??0))],['Offres en promotion',entries.filter(x=>x.discount).length]]);
  if(sub&&t==='events')return h+tools('',[],tab(tabs))+calendar();
  return h+tools('Rechercher…',['Tous les statuts',...states],(tabs.length?tab(tabs):'')+icon('versions','clock','Versions publiées'))+pages(list,l=>l.length?`<div class="${shop?'four':'three'}">${l.map(x=>card(x)).join('')}</div>`:empty(),shop?12:9);
}
function calendar(){
  const now=new Date(),start=new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()+month)),offset=(start.getUTCDay()+6)%7;
  return panel(start.toLocaleDateString('fr-FR',{month:'long',year:'numeric',timeZone:'UTC'})+' · UTC',`<div class="month">${arr(42,i=>{
    const d=+start+(i-offset)*86400000;
    return `<div><b>${new Date(d).getUTCDate()}</b>${entries.map((x,j)=>Date.parse(x.start)<d+86400000&&Date.parse(x.end)>d?B('more:'+j,esc(x.name),'','link'):'').join('')}</div>`;
  }).join('')}</div>`,icon('month:-1','left','Mois précédent')+icon('month:1','right','Mois suivant'));
}
function moreItem(x){
  const i=entries.indexOf(x),list=data.deliveries?.filter(r=>r.item===x.id);
  modal('Aperçu · '+(x.name||x.title),card(x,true)+
    (list?table(['Occurrence','Attribués','En attente','Motif'],list.map(r=>['',esc(r.occurrence),r.delivered,r.blocked,esc(r.reason)])):'')+
    (data.sales?table(['Vente','Jetons payés'],data.sales.filter(r=>r.offer===x.id).map(r=>['',time(r.created_at),r.paid??'Non enregistré'])):'')+
    '<div class="fn">'+B('edit:'+i,'Modifier')+B('copy:'+i,'Dupliquer')+B('archive:'+i,'Archiver')+(source()==='events'?B('finish:'+i,'Terminer'):'')+B('versions','Historique','clock')+'</div>');
}
const dayItems=i=>(drafts[i]?.value||record(String(i))||data.base.daily[i-1]).items;
function rewardsPage(){
  if(!sub)return contentPage();
  return head('Choisis les cadeaux de chaque jour. Plusieurs bonus peuvent se cumuler.',B('previewDaily','Aperçu joueur','gift','btn main'))+tools('',[],tab(['Distributions','Connexion quotidienne']))+
  panel('Les 7 jours de connexion',arr(7,i=>`<button class="dailyRow" data-a="daily:${i+1}"><strong class="gold">Jour ${i+1}</strong><span class="prizes">${chips(dayItems(i+1))}</span><span class="row">${I('edit')}<span>Modifier</span></span></button>`).join(''),allow('staff')?B('go:9','Employés','users','btn compact'):'');
}
function prizeField(x,i){
  const b=editorBase,kind=x.kind,ref=kind==='pack'||kind==='person';
  const options=ref?dict(kind==='pack'?b.packs:b.staff):dict(b.products);
  if(ref&&x.ref&&x.version!=null)options[x.ref]=(x.name||x.model?.name||options[x.ref]||x.ref)+' · v'+x.version;
  const control=ref||kind==='resource'?choose('ref'+i,bonusNames[kind],x.ref||x.product,options):'';
  const qty=ref||kind==='full'?'':F('qty'+i,bonusNames[kind],kind==='ducats'?x.qty/100:x.qty,kind==='ducats'?.01:1,1e7,kind==='ducats'?.01:1);
  return `<div class="prizeField"><span class="prizeIcon">${bonusIcon(x,b)}</span><div class="prizeOptions">${control+qty}${kind==='full'?'Recharge complète':kind==='boost'?F('hours'+i,'Heures de jeu',x.hours,1,720):ref?fld('replace'+i,'Actualiser la version',!!x.replace,'check'):''}</div>${icon('remove:'+i,'close','Retirer le bonus')}</div>`;
}
function gifts(){
  const a=editing.value.items,day=editing.category==='daily'?+editing.item:0;
  return `<div class="wide"><div class="between"><b>Bonus${day?' du jour':''}</b>${day>1?B('previousGifts','Copier le jour '+(day-1),'clock','btn compact'):''}</div><div class="dayFields">${a.map(prizeField).join('')||empty('Ajoute un premier bonus.')}</div></div>
  <div class="wide"><b>Ajouter un bonus</b><div class="wrap rewardBtns">${Object.entries(bonusNames).filter(([k])=>['pack','person','resource'].includes(k)||!a.some(x=>x.kind===k||['energy','full'].includes(k)&&['energy','full'].includes(x.kind))).map(([k,t])=>B('addPrize:'+k,t,'plus','btn compact'+(k==='pack'?' main':''))).join('')}</div>
  ${allow('staff')?B('nestedHire','Créer un employé à offrir','add','link'):''}</div>
  <div class="pad wide"><small>Aperçu joueur</small><div class="prizes" id="dayPreview">${chips(a,editorBase)}</div></div>`;
}
function readEditor(){
  const d=values($('dialog form')),x=editing.value,t=editing.category;
  const items=x.items?.map((v,i)=>{
    const y={...v};
    if('qty'+i in d)y.qty=y.kind==='ducats'?Math.round(d['qty'+i]*100):d['qty'+i];
    if(y.kind==='resource')y.product=d['ref'+i];
    if(['pack','person'].includes(y.kind)){
      if(y.ref!==d['ref'+i]){delete y.model;delete y.name;delete y.qty;delete y.allowed;delete y.version;}
      y.ref=d['ref'+i];y.replace=d['replace'+i];
    }
    if(y.kind==='boost')y.hours=d['hours'+i];
    return y;
  });
  const val={...x,...Object.fromEntries(Object.entries(d).filter(([k])=>!(/^(qty|ref|hours|replace)\d+$/.test(k))))};
  if(items)val.items=items;
  if('start' in d){val.start=utc(d.start);val.end=utc(d.end);}
  if(t==='shop'){
    val.base_price=Math.round(d.base_price*(d.currency==='tokens'?1:100));val.price=Math.round(val.base_price*(100-d.discount)/100);
    const ranks=shopRanks(editorBase);
    if(d.content==='skin')val.rewards=[{type:'skin',qty:1,skin:d.skin}];
    else if(d.content!=='original')val.rewards=[d.content==='recruit'?{type:'recruit',qty:d.quantity,allowed:ranks.slice(ranks.indexOf(d.rank))}:{type:d.content,qty:d.quantity}];
    delete val.skin;
  }
  editing.value=val;
  return val;
}
function prizeAction(a,k){
  const x=readEditor(),b=editorBase;
  if(a==='remove')x.items.splice(+k,1);
  if(a==='previousGifts')x.items=structuredClone(dayItems(+editing.item-1));
  if(a==='addPrize'){
    const item={kind:k,qty:k==='ducats'?100:1};
    if(k==='pack'||k==='person'){
      const model=(k==='pack'?b.packs:b.staff).find(m=>!x.items.some(v=>v.kind===k&&v.ref===m.id));
      if(!model)throw Error('Aucun autre modèle disponible. Crée-le avant de l’ajouter.');
      item.ref=model.id;
    }
    if(k==='resource'){
      item.product=b.products.find(p=>!x.items.some(v=>v.product===p.id))?.id;
      if(!item.product)throw Error('Tous les produits du catalogue ont déjà été ajoutés.');
    }
    if(k==='boost')item.hours=24;
    x.items.push(item);
  }
  paintEditor();
}
function editItem(x={},copy=false){
  const item=copy||!x.id?randomKey():x.id;
  const value=structuredClone(x);
  if(copy){delete value.archived;value.active=false;}
  if(['rewards','missions'].includes(source())&&item!=='first_employee')value.items??=[];
  editing={category:source(),item,version:drafts[item]?.version??version(item),value};editorBase=data.base;paintEditor();
}
async function extraEditor(category,account){
  const d=await request('data/'+(category==='grant'?'rewards':'news'));
  editorBase=d.base;
  editing={category,item:category==='grant'?account:randomKey(),version:0,value:category==='grant'?{items:[]}:{scope:'account',account}};
  paintEditor();
}
function paintEditor(){
  const {category:t,item,value:x}=editing,b=editorBase,isDay=t==='daily',shop=t==='shop',isMission=t==='missions',isNews=t==='news',isGrant=t==='grant';
  let s='';
  if(!isDay&&!isGrant){
    s+=fld(isMission?'title':'name',isMission||isNews?'Titre':'Nom',x.name||x.title||'','text','','wide');
    if(shop){
      const gift=x.rewards?.[0],k=gift?.type,ranks=shopRanks(b);
      const original=x.rewards?.length>1||k==='employee';
      s+=fld('tab','Catégorie',x.tab||'Employés',['Employés','Ducats','Jetons','Packs','Skins'])+choose('currency','Devise',x.currency||'tokens',{tokens:'Jetons',eur_cents:'Euro · paiement désactivé'})+
       F('base_price','Prix avant remise',(x.base_price||x.price||1)/(x.currency==='eur_cents'?100:1),.01,1e8,.01)+F('discount','Remise (%)',x.discount||0,0,99)+F('limit','Plafond par joueur (0 = illimité)',x.limit||0,0,10000)+
       choose('illustration','Illustration',x.illustration||'',{'':'Automatique',...Object.fromEntries(b.shop.filter(y=>y.illustration).map(y=>[y.illustration,y.name]))})+
       choose('content','Contenu',original?'original':k||'recruit',{...(original?{original:'Pack existant'}:{}),recruit:'Employés',ducats:'Ducats',tokens:'Jetons',skin:'Skin de parcelle'})+
       choose('skin','Skin',gift?.skin||b.skins[0].id,dict(b.skins))+
       F('quantity','Quantité',gift?.qty||1)+fld('rank','Rang minimal garanti',gift?.allowed?.[0]||'E',ranks)+F('portrait','Portrait',x.portrait??0,0,99);
    }
    if(t==='events')s+=choose('family','Filière',x.family||'all',{all:'Toutes',...dict(b.families)})+F('percent','Cadence (%)',x.percent??10,-90,100);
    if(isNews)s+=fld('body','Message',x.body||'','area','','wide')+choose('channel','Canal',x.channel,channels);
    if(isMission){
      s+=fld('text','Description',x.text||'','area','','wide');
      if(item!=='first_employee')s+=choose('objective','Objectif',x.objective,objectives)+choose('product','Produit (production ou vente)',x.product||'',{'':'Tous',...dict(b.products)})+F('qty','Quantité',x.qty||1,1,1e7)+F('level','Niveau',x.level||1,1,b.levels.max_level);
      else s+='<p class="wide note">Premier bâtiment · une recrue selon la règle du jeu.</p>';
    }
    if(t==='rewards'||isNews)s+=choose('scope','Destinataires',x.scope,{all:'Tout le monde',account:'Un joueur',level:'Niveau minimum',online:'En ligne'})+fld('account','Identifiant du joueur',x.account||'','text','optional')+F('level','Niveau minimum',x.level||1,1,b.levels.max_level);
    if(t==='rewards')s+=F('budget','Maximum de lots',x.budget||1,1,1e7);
    if((isMission&&item!=='first_employee')||t==='rewards')s+=choose('repeat','Fréquence',x.repeat,cycles);
    s+=fld('start','Début (UTC)',valueDate(x.start),'datetime-local','optional')+fld('end','Fin (UTC)',valueDate(x.end),'datetime-local','optional')+fld('active','Actif',x.active!==false,'check');
  }
  if(x.items)s+=gifts();
  if(!isGrant&&t===source())s+='<div class="wide">'+B('keep','Garder le brouillon','clock')+(drafts[item]?B('deleteDraft','Supprimer le brouillon'):'')+'</div>';
  const title=({shop:'Offre',events:'Événement',missions:'Mission',news:'Publication',rewards:'Récompense'})[t]||titleFor(t);
  modal(isDay?'Connexion quotidienne · Jour '+item:isGrant?'Offrir · #'+item:title+(x.id?' · modification':' · création'),form(s,isDay?'Enregistrer le jour':'Vérifier et publier'),true,()=>{
    readEditor();return review(editing,paintEditor);
  });
  const editor=$('dialog form');
  function conditionalFields(){
    const f=editor.elements;
    if(f.scope){
      f.account.closest('label').hidden=f.scope.value!=='account';
      f.account.required=f.scope.value==='account';
      f.level.closest('label').hidden=f.scope.value!=='level';
    }
    if(f.objective&&f.product){
      const usesProduct=['produce','sell'].includes(f.objective.value);
      f.product.closest('label').hidden=!usesProduct;
      if(!usesProduct)f.product.value='';
    }
    if(f.content){
      f.rank.closest('label').hidden=f.content.value!=='recruit';
      f.skin.closest('label').hidden=f.content.value!=='skin';
      for(const field of [f.illustration,f.portrait])field.closest('label').hidden=f.content.value==='skin';
      f.quantity.closest('label').hidden=['original','skin'].includes(f.content.value);
      f.quantity.disabled=['original','skin'].includes(f.content.value);
      f.quantity.max=f.content.value==='recruit'?3:1e6;
      f.base_price.min=f.base_price.step=f.currency.value==='tokens'?1:.01;
    }
  }
  conditionalFields();
  editor.oninput=()=>{
    conditionalFields();
    if(x.items)$('#dayPreview').innerHTML=chips(readEditor().items,b);
  };
}
