"use strict";
const sections=['stats','players','companies','economy','shop','rewards','missions','events','market','staff','news','moderation','config','history','unlocks','team','production','purchases','requests','sales','legal','status','messages'];
const labels={owner:'Propriétaire',admin:'Administrateur',moderator:'Modérateur',animator:'Animateur',active:'Actif',invited:'Invité',enroll:'Enrôlement',revoked:'Révoqué',done:'Validé',pending:'En attente',cancelled:'Annulé',expired:'Expiré',refused:'Refusé',ducats:'Ducats',tokens:'Jetons d’Empire',energy:'Énergie',daily:'Connexion',adjust:'Ajustement',grant:'Cadeau',skin:'skin de parcelle',...Object.fromEntries(sections.map((key,i)=>[key,names[i]]))};
let me,csrf='',page=0,sub=0,period=7,pg=0,q='',filter='',area=0,metric=0,month=0,timeout,handler,listData=[],data={},drafts={},busy=false,backTo,loadNo=0,logFilters={};
const allow=key=>me?.actor.permissions.includes(key), visible=i=>i===13||allow(i===2?'players':i===22?'moderation':sections[i]);
const norm=x=>String(x??'').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'');
const match=(list,term=q)=>list.some(x=>norm(x).includes(norm(term)));
const pending=()=>me.requests.filter(x=>x.state==='pending'), current=()=>sections[page];
const titleFor=k=>labels[k]||k, time=x=>x?new Date(x).toLocaleString('fr-FR',{timeZone:'UTC'})+' UTC':'—';
const choose=(key,title,value,options,cl='')=>`<label class="${cl}">${esc(title)}<select name="${key}">${Object.entries(options).map(([v,s])=>`<option value="${esc(v)}" ${String(value)===v?'selected':''}>${esc(s)}</option>`).join('')}</select></label>`;
const dict=(items,fn=x=>x.name)=>Object.fromEntries((items||[]).map(x=>[x.id,fn(x)]));
const detail=v=>`<pre>${esc(JSON.stringify(v,null,2))}</pre>`;
function errorUI(e){
  const area=(dlg.open?$('dialog .error'):$('#page .error'));
  if(area){area.textContent=e.message;area.scrollIntoView({block:'nearest'});}
  else if(dlg.open){const node=document.createElement('p');node.className='error';node.textContent=e.message;$('.db').prepend(node);dlg.scrollTop=0;}
  else toast(e.message);
}
async function request(path,body){
  const r=await fetch('/api/'+path,{method:body?'POST':'GET',credentials:'same-origin',headers:body?{'Content-Type':'application/json','X-CSRF-Token':csrf}:{},body:body?JSON.stringify(body):undefined});
  const result=await r.json().catch(()=>({}));
  if(!r.ok){
    if(r.status===401&&me){
      lock();
      throw Error('Ta session a expiré ou a été fermée. Reconnecte-toi pour continuer.');
    }
    throw Object.assign(Error(result.message||'Accès ou service indisponible.'),{code:result.error});
  }
  if(result.csrf)csrf=result.csrf;
  return result;
}
function lock(stage='login',secret=''){
  profile=editing=employeeEditor=editorBase=backTo=returnEditor=null;
  workEdit=null;workRef=null;workDirty=false;ecoChanges={};fabValuation='reference';
  entries=[];staffList=[];fabContext={};fabStocks={};fabChanges={};fabData={};fabCatalog=[];fabDirty=false;fabQuery=fabType=fabGroup='';logFilters={};
  clearTimeout(simTimer);simSeq++;
  loadNo++;me=null;data={};drafts={};if(stage==='login')csrf='';
  document.body.className='locked';dlg.close();dlg.innerHTML='';$('aside').innerHTML='';$('header').innerHTML='';
  const login=stage==='login',enroll=stage==='enroll';
  const fields=login?fld('username','Pseudo Empire World','','text','autocomplete="username"','wide')+
    fld('password','Mot de passe','','password','autocomplete="current-password"','wide')+
    fld('invitation','Code d’invitation ou de premier accès','','password','optional autocomplete="off"','wide')+fld('decline','Refuser cette invitation',false,'check','','wide'):
    (enroll?`<div class="wide note">Ajoute cette clé dans ton application TOTP. Choisis 6 chiffres et 30 secondes.<pre>${esc(secret)}</pre></div>`:'')+
    fld('code',enroll?'Premier code à six chiffres':'Code à six chiffres ou code de secours','','text','autocomplete="one-time-code"','wide');
  root.innerHTML=panel('',`<div class="brand row">${crest}<div><h1>Empire World</h1><small>Administration privée</small></div></div>`+
    form(fields,login?'Se connecter':enroll?'Activer l’accès':'Vérifier','restart').replace(login?B('restart','Annuler'):'~',''));
  root.querySelector('input').focus();
  handler=async body=>{
    const auth=await request(login?'auth/login':'auth/verify',body);
    if(auth.stage==='closed')return lock();
    if(auth.stage!=='active')return lock(auth.stage,auth.secret);
    await enter();
    if(auth.codes)modal('Codes de secours',`<p>Conserve ces codes hors ligne. Chacun fonctionne une seule fois. Cette liste ne sera plus affichée.</p><pre>${auth.codes.join('\n')}</pre>${B('close','J’ai enregistré mes codes','','btn main')}`);
  };
}
async function enter(){
  me=await request('me');
  document.body.className='';
  await navigate(sections.findIndex((_,i)=>visible(i)));
}
function shell(){
  const m=me.actor;
  $('aside').innerHTML=`<div class="brand row"><button data-a="go:${sections.findIndex((_,i)=>visible(i))}">${crest}<span style="text-align:left"><span class="ser">Empire World</span><small>Administration</small></span></button><button id="navclose" data-a="hide" aria-label="Fermer">${I('close')}</button></div><nav>${[[0,1,2,3],[4,5,6,7,16,14],[8,9,10,11,22],[17,18,19,20],[12,15,21,13]].map((g,j)=>{
    const entries=g.filter(visible);
    return entries.length?`<div class="group">${['Pilotage','Contenu du jeu','Gestion','Ventes et droits','Système'][j]}</div>`+entries.map(i=>B('go:'+i,names[i]+(i===15&&pending().length?`<span class="count">${pending().length}</span>`:''),icons[i],page===i?'active':'')).join(''):'';
  }).join('')}</nav><button class="account" data-a="about">${ava(m.avatar||0)}<span><b>${esc(m.username)}</b><small style="display:block">${labels[m.role]}</small></span>${I('gear')}</button>`;
  $('header').innerHTML=`<button class="menu ico" data-a="menu" aria-label="Menu">${I('menu')}</button><button data-a="search" class="search" aria-label="Rechercher">${I('search')}<span>Rechercher un joueur, une rubrique…</span><span class="key">Ctrl K</span></button><div class="grow"></div><button class="env" data-a="about" title="${esc(me.name||me.world)}"><i class="dot live"></i><span>${esc(me.name||me.world)}</span> ${I('down')}</button><button class="tag" style="--t:var(--gold)" data-a="about">${esc(me.environment)}</button><button class="ico ${pending().length?'bell':''}" data-a="bell" aria-label="Notifications">${I('bell')}</button>`;
}
const source=()=>page===5&&sub===1?'daily':current();
const query=()=>new URLSearchParams(page===0?{days:period}:page===13?logFilters:page===8?{view:sub?'sales':'listings',search:q,filter}:page===1||page===2?{search:q,filter:Object.entries({...data.regionNames,...dict(data.families)}).find(([,v])=>v===filter)?.[0]||filter}:{}).toString();
async function navigate(index,tabIndex=0,keep=false){
  if(!visible(index))return;
  dlg.close();dlg.innerHTML='';document.body.classList.remove('open');
  if(!keep){pg=0;q=filter='';if(index!==13)logFilters={};window.scrollTo(0,0);}
  page=index;sub=tabIndex;const no=++loadNo;
  shell();root.innerHTML=empty('Chargement…');
  try{
    const next=await request('data/'+source()+'?'+query());
    if(no!==loadNo)return;
    data=next;drafts=Object.fromEntries((data.drafts||[]).map(d=>[d.item,d]));
    render();
  }catch(e){if(no===loadNo)root.innerHTML=panel('Chargement interrompu',esc(e.message)+' '+B('reload','Réessayer'));}
}
function render(){
  const f=document.activeElement, key=f?.id,pos=f?.selectionStart;
  root.innerHTML=[dashboard,players,()=>players(true),economy,contentPage,rewardsPage,contentPage,contentPage,market,staffPage,contentPage,moderation,configPage,historyPage,unlockPage,teamPage,productionPage,purchasesPage,requestsPage,salesPage,legalPage,statusPage,messagesPage][page]();
  if(key&&document.getElementById(key)){const el=document.getElementById(key);el.focus({preventScroll:true});if(pos!=null)el.setSelectionRange(pos,pos);}
  if(page===16)simulate();if(page===3)simulateEco();
}
async function done(message='Modification enregistrée'){
  me=await request('me');await navigate(page,sub,true);toast(message);
}
function values(el){
  const d=Object.fromEntries(new FormData(el));
  for(const f of el.elements){if(!f.name)continue;if(f.type==='checkbox')d[f.name]=f.checked;if(f.type==='number')d[f.name]=Number(f.value);}
  return d;
}
async function sensitive(path,body){
  const r=await request(path,body);
  if(returnEditor&&body.category==='staff'){
    const prev=returnEditor;returnEditor=null;
    editing=prev.editing;editorBase=prev.editorBase;
    if(r.state==='done'){
      const d=await request('data/'+(editing.category==='grant'?'rewards':editing.category));
      editorBase.staff=d.base.staff;
      editing.value.items.push({kind:'person',ref:prev.item,qty:1});
    }
    paintEditor();return;
  }
  if(body.category==='production')fabDirty=false;
  await done(r.state==='pending'?'Demande transmise au propriétaire':'Opération enregistrée');
}
function version(item,key=source(),state=data){
  return state.records?.find(x=>x.category===key&&x.item===item)?.version||0;
}
const record=item=>data.records?.find(r=>r.item===item)?.value;
const activeValue=item=>record(item)??data.base[source()];
const warnings=info=>(info.warnings||[]).map(w=>'<p class="gold">'+esc(w)+'</p>').join('');
const changeNames={...Object.fromEntries(['Dénomination','Niveau minimal','Taux (%)','Cadence','Catégorie','Monde','Destinataires','Plafond de lots','Prix de base','Prix net','Promotion','Plafond par joueur','Statut','Archivé','Début','Fin','Fréquence','Produit','Objectif','Quantité','Titre','Description','Rang','Portrait','Trait','Bonus métier','Salaire journalier','Spécialité','Gains','Illustration','Corps du message','Canal','Identifiant','Joueur','Version','Répartition'].map((v,i)=>[['name','level','percent','cadence','tab','world','scope','budget','base_price','price','discount','limit','active','archived','start','end','repeat','product','objective','quantity','title','text','rank','portrait','trait','job','wage','family','rewards','illustration','body','channel','id','account','version','pair'][i],v]))};
function diffCell(k,v,d,category){
  if(v==null||v==='')return '—';
  if(typeof v==='boolean')return v?'Oui':'Non';
  if(Array.isArray(v)&&v.every(x=>typeof x==='string'))return esc(v.join(', '))||'—';
  if(category==='economy')return economicCell(k,v);
  if(k==='minutes')return durationLabel(v);
  if(k==='materials')return v.map(x=>num(x.qty)+' × '+esc(dict(data.base?.products)[x.product]||x.product)).join('<br>')||'Ducats seuls';
  if(k==='inputs')return v.map(x=>num(x.qty)+' × '+esc(dict(data.base?.products)[x.product]||x.product)).join('<br>')||'Sans intrant';
  if(k==='items')return '<div class="prizes">'+chips(v,editorBase||data.base||{})+'</div>';
  if(k==='rewards')return esc(descOf({rewards:v}));
  if(k==='wage')return moneyD(v);
  if(k==='price'||k==='base_price')return d.currency==='eur_cents'?num(v/100,2)+' €':num(v)+' JE';
  if(k==='start'||k==='end')return time(v);
  if(k==='currency')return esc(titleFor(v));
  if(typeof v==='object')return detail(v);
  return esc(({scope:{all:'Tous',level:'Selon le niveau',account:'Un compte',online:'En ligne'},action:sanctionNames,repeat:cycles,channel:channels,objective:objectives,job:jobNames})[k]?.[v]??v);
}
function diff(info,category,item){
  const v=info.proposed,old=info.prior;
  const heading=info.name?`<p>${esc(info.name)} · #${esc(item)} · ${esc(me.world)}</p>`:'';
  if(category==='adjust'){
    const amount=n=>wealth(v.currency,n);
    return heading+table(['Devise','Avant','Mouvement','Après'],[['',titleFor(v.currency),amount(info.before),(v.direction==='debit'?'−':'+')+amount(v.amount),amount(info.after)]])+(v.compensation?'<p>Compensation de '+esc(v.compensation)+'</p>':'');
  }
  const lines=Object.keys(v).filter(k=>JSON.stringify(v[k])!==JSON.stringify(old?.[k])).map(k=>{
    const rule=category==='unlocks'&&source()==='unlocks'?levelList().find(r=>r.k===k):null;
    return ['',esc(rule?.n||economicName(k,category)||fieldNames[k]||changeNames[k]||k),diffCell(k,old?.[k],old,category),diffCell(k,v[k],v,category)];
  });
  const costs=info.beneficiaries!=null?`<p>${info.beneficiaries} bénéficiaires · ${info.occurrences} envoi(s) · ${moneyD(info.cost.ducats)} · ${num(info.cost.tokens)} JE</p>`:'';
  const tableDiff=lines.length?table(['Paramètre','En vigueur','Proposition'],lines):empty('Valeurs inchangées');
  const at=v.start?'À partir du '+time(v.start):'Dès confirmation de la publication';
  let impact='';
  if(category==='production'&&item.startsWith('work:'))impact=workSummary(info);
  else if(category==='production'){
    const recipe=data.base?.production?.[item];
    impact=profitability(info)+`<p>${esc(recipe?fabTitle(recipe):item)} · Prix v${info.priceVersion}</p>${warnings(info)}`+
      table(['Simulation','En vigueur','Projet'],[['Heures de jeu','duration',n=>num(n/1000,3)],['Temps réel','seconds',n=>num(n,2)+' s'],['Énergie','energy',n=>num(n/1000,3)],['Coût matière','cost',moneyD],['Valeur','value',moneyD],['Marge matière','margin',moneyD]].map(([label,key,format])=>['',label,format(info.before[key]),format(info.after[key])]))+
      (info.downstream?.length?'<p>Utilisé par '+esc(info.downstream.join(', '))+'</p>':'')+
      '<p>Seules les nouvelles commandes utiliseront cette recette. Les commandes en cours et en pause gardent leur version initiale.</p>';
  }
  if(category==='unlocks')impact=unlockImpact(info);
  if(category==='economy')impact=energySample(info)+profitability(info)+priceImpacts(info)+saleXpTable(info,10)+warnings(info)+table(['Vente de référence','Avant','Après'],['gross','debit','credit'].map((k,i)=>['',['Brut','Achat','Vendeur'][i],moneyD(info.before[k]),moneyD(info.after[k])]));
  if(category==='market')impact='<p>Le reliquat de cette annonce sera restitué au vendeur.</p>'+detail(info.before);
  if(category==='news')impact=panel(v.name,'<p>'+esc(v.body)+'</p>');
  return heading+costs+tableDiff+impact+'<p class="note">'+at+' · '+esc(me.world)+'</p>';
}
async function review(input,back){
  input=structuredClone(input);
  const {info,until,seal,approval}=await request('preview',input);
  if(info.after?.error)throw Error(info.after.error);
  const id=crypto.randomUUID();
  backTo=back;
  modal((input.restore!=null?'Restaurer · ':'Vérifier · ')+titleFor(input.category),form(`<div class="wide"><p>${esc(me.world)} · ${esc(input.item)} · version ${input.version}</p>${diff(info,input.category,input.item)}</div>`+fld('reason','Motif','','text','minlength="3"','wide'),approval?'Demander l’accord':'Confirmer',back?'back':'close'),true,async d=>sensitive('publish',{...input,until,seal,id,reason:d.reason}));
}
function versions(category=source()){
  modal('Historique · '+titleFor(category),data.versions.map((x,i)=>line('restore:'+i,tile('clock'),x.item+' · v'+x.version,time(x.at)+' · Auteur #'+x.author+(x.reviewer?' · Accord #'+x.reviewer:''),'Comparer et restaurer')).join('')||empty('Aucune version publiée.'));
}
async function saveDraft(item,value){
  const d=drafts[item];
  const r=await request('draft',{item,category:source(),version:d?.version??version(item),value,changed:d?.changed});
  if(value===null)delete drafts[item];else drafts[item]={item,value,version:d?.version??version(item),changed:r.changed};
  toast(value===null?'Modifications annulées':'Brouillon privé enregistré');
}
function modalSearch(){
  modal('Rechercher','<input id="find" type="search" placeholder="Joueur ou rubrique…" aria-label="Rechercher"><div id="found"></div>');
  const input=$('#find');input.focus();input.oninput=async()=>{
    const s=input.value,el=$('#found');
    el.innerHTML=names.map((n,i)=>visible(i)&&match([n],s)?line('go:'+i,tile(icons[i]),n,'Rubrique'):'').join('');
    if(s&&allow('players'))try{
      const r=await request('data/players?search='+encodeURIComponent(s));
      if(input.value===s)el.innerHTML+=r.users.slice(0,10).map(p=>line('player:'+p.id,ava(p.avatar||0),p.username,p.name)).join('');
    }catch(e){errorUI(e);}
  };input.oninput();
}
