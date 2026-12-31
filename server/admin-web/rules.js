"use strict";
const fabLive=i=>fabStore().live[i]||fabCatalog[i],fabAt=i=>fabStore().draft[i]||fabLive(i),fabCopy=x=>JSON.parse(JSON.stringify(x)),fabTitle=x=>findName(x.out)+' · '+x.site;
function fabResults(){
 let a=fabCatalog.map((x,i)=>i).filter(i=>{let r=fabAt(i);return (!fabGroup||r.family===fabGroup)&&(!fabType||fabType==='draft'&&fabStore().draft[i]||fabType==='raw'&&!r.inputs.length||fabType==='made'&&r.inputs.length||fabType==='updated'&&fabStore().live[i])&&match([fabTitle(r),...r.inputs.map(y=>findName(y.product))],fabQuery)}).sort((i,j)=>fabTitle(fabAt(i)).localeCompare(fabTitle(fabAt(j)),'fr'));
 return `<small>${a.length} recette${a.length!==1?'s':''} · ${new Set(a.map(i=>fabAt(i).out)).size} produits</small><div class="fabScroll">${a.map(i=>{let r=fabAt(i);return `<button type="button" class="fabChoice ${i===fabId?'chosen':''}" data-a="fabOpen:${i}">${fabPic(r.out)}<span class="grow"><b>${esc(findName(r.out))}</b><small>${esc(r.site)}</small></span>${fabStore().draft[i]?tag('Brouillon','gold'):I('right')}</button>`}).join('')||empty('Aucune recette trouvée.')}</div>`
}
function fabSelector(){
 return `<section class="panel fabLibrary"><h2>Catalogue</h2><input id="fabSearch" type="search" placeholder="Produit, bâtiment, intrant…" value="${esc(fabQuery)}" aria-label="Rechercher une recette"><div class="fabFilter"><select aria-label="Filière" id="fabGroup"><option value="">Toutes les filières</option>${[...new Set(fabCatalog.map(x=>x.family))].map(k=>`<option value="${k}" ${k===fabGroup?'selected':''}>${esc(fabData.families[k])}</option>`).join('')}</select><select id="fabType" aria-label="État ou type de recette">${Object.entries({'':'Toutes',raw:'Sans intrant',made:'Avec intrants',draft:'Brouillons',updated:'Modifiées'}).map(([v,t])=>`<option value="${v}" ${fabType===v?'selected':''}>${t}</option>`).join('')}</select></div><div id="fabResults">${fabResults()}</div></section>`
}
function fabPage(){
 let r=fabAt(fabId),d=fabStore(),a=fabCatalog.map((x,i)=>i).filter(i=>fabLive(i).inputs.some(y=>y.product===r.out));
 let intro=head('La publication met à jour les prochaines commandes. Compare le lot et la commande avant de valider.',B('fabHistory','Historique des recettes','clock'));
 return intro+tab(['Recettes','Besoins des bâtiments'])+`<div class="fabGrid">${fabSelector()}<div class="fabDesk"><section class="panel"><div class="between fabHeader"><div class="row">${fabPic(r.out)}<div><h2>${esc(findName(r.out))}</h2><small>${esc(r.site)} · ${esc(fabData.families[r.family])}</small></div></div><span id="fabState">${d.draft[fabId]?tag('Brouillon','gold'):tag('En vigueur')}</span></div>
 <div class="fabBase">${fld('outQty','Unités produites par lot',r.qty,'number','min="1" max="100000" data-fab="qty"')}${fld('minutes','Durée du lot (minutes)',r.minutes??r.hours*60,'number','min="1" max="60000" data-fab="minutes"')}<div class="impact"><small>Énergie du lot</small><b class="gold" id="fabEnergy"></b></div></div>
 <div class="between fabCap"><h3>Intrants par lot</h3>${B('fabAdd','Ajouter un intrant','plus','btn compact')}</div>
 ${r.inputs.length?r.inputs.map((x,i)=>`<div class="fabLine">${fabPic(x.product)}<select aria-label="Intrant ${i+1}" data-fab="product" data-index="${i}">${fabList.filter(k=>k!==r.out&&(k===x.product||!r.inputs.some(v=>v.product===k))).map(k=>`<option value="${k}" ${k===x.product?'selected':''}>${esc(findName(k))}</option>`).join('')}</select><input type="number" aria-label="Quantité par lot · ${esc(findName(x.product))}" min="1" max="100000" data-fab="amount" data-index="${i}" value="${esc(x.qty)}"><small id="fabRatio${i}"></small>${icon('fabDrop:'+i,'close','Retirer '+findName(x.product))}</div>`).join(''):'<p class="pad">Ce produit ne consomme aucune matière première.</p>'}
 <div id="fabError" class="red" role="alert"></div><div class="fn fabActions">${B('fabOrigin','Valeurs du jeu')+B('fabCancel','Annuler les changements')+B('fabPublish','Vérifier et publier','check','btn main')}</div><small>${B('fabSave','Garder le brouillon','','link')} · Seul ton compte le voit, sans effet avant validation.</small></section>
 <section class="panel"><div class="between fabCap"><h2>Simuler une commande</h2>${B('fabBatch','Un lot','case','btn compact')}</div><div class="fabSim"><label>Quantité à produire<input type="number" id="fabUnits" min="1" max="100000" value="${fabUnits}"></label><p class="mut">${fabContext.account?'Rendement du site et de son équipe.':'Rendement nominal, sans équipe ni bonus de parcelle.'} La durée effective tient compte des plafonds du moteur. Seules les commandes futures sont concernées.</p></div><div class="wrap">${choose('fabValuation','Valorisation',fabValuation,{reference:'Prix de référence',current:'Cours actuels'})}</div><div id="fabCompare"></div><details class="context" ${fabContext.account||previous?'open':''}><summary>Reprise et contexte de production</summary><label>Unités déjà produites<input id="previous" type="number" min="0" max="100000" value="${previous}"></label>${allow("players")?contextFields():""}</details></section>
 <section class="panel"><h2>Recettes qui utilisent ce produit</h2><div class="wrap fabRelated">${a.map(i=>B('fabOpen:'+i,esc(fabTitle(fabLive(i))),'arrow','btn compact')).join('')||'<small>Aucune transformation en aval.</small>'}</div>${alternateSources(r)}<div class="catalogBack">${B('fabBack','Retour au catalogue','left')}</div></section></div></div>`
}
function displaySimulation(r,a,b,zone){
 let pickVal=(x,key)=>key==='energy'?num(x.energy,3):key==='hours'?durationLabel(x.hours*60):money(x[key]);
 zone.innerHTML=`<div class="fabBalance"><small>Pour ${num(fabUnits)} × ${esc(findName(r.out))}</small>${['En vigueur','Projet'].map(t=>'<b>'+t+'</b>').join('')}${Object.entries({hours:'Durée effective',energy:'Énergie',cost:'Coût des intrants',worth:'Valeur produite',net:'Marge matière'}).map(([k,title])=>`<span>${title}</span><span>${pickVal(a,k)}</span><b class="${k==='net'&&b.net<0?'red':a[k]!==b[k]?'gold':''}">${pickVal(b,k)}</b>`).join('')}</div>
 <small>${valuationText()} Hors salaires et frais de vente. La marge matière ne préjuge pas du prix de revente.</small>
 <h3 class="fabCap">Besoins pour cette commande</h3>${[...new Set([...b.pairs,...a.pairs].map(x=>x[0]))].map(k=>{let old=a.pairs.find(x=>x[0]===k)?.[1]||0,qty=b.pairs.find(x=>x[0]===k)?.[1]||0;return `<div class="fabNeed">${fabPic(k)}<span><b>${esc(findName(k))}</b><small>${num(old)} → ${num(qty)} unités</small></span><label>Stock simulé<input min="0" max="10000000000" type="number" placeholder="0" value="${fabStocks[k]??''}" data-stock="${k}"></label><strong data-short="${k}" data-qty="${qty}"></strong></div>`}).join('')||'<small>Aucun intrant à prévoir.</small>'}`;
 fabShort()
}
function fabShort(){$$('[data-short]').forEach(x=>{let n=+x.dataset.qty-(fabStocks[x.dataset.short]||0);x.className=n>0?'gold':'mint';x.textContent=n>0?'Manque '+num(n):'Suffisant'})}
function fabUpdateList(reset=false){
 let y=$('.fabScroll')?.scrollTop||0;$('#fabResults').innerHTML=fabResults();$('.fabScroll').scrollTop=reset?0:y
}
const ecoInfo=[
 ['Frais payés par l’acheteur','S’ajoutent au montant de chaque achat sur le marché.','Pour 1 000 D achetés',v=>money(1000+10*v)+' payés'],
 ['Frais retenus au vendeur','Sont déduits de la vente avant le versement au joueur.','Pour 1 000 D vendus',v=>money(1000-10*v)+' reçus'],
 ['Capital de départ','Somme attribuée à chaque nouveau joueur. Les soldes existants restent inchangés.','À la création du compte',v=>money(v)],
 ['Prix de référence du blé','Fixe le repère par unité. Les offres publiées conservent leur prix.','100 unités hors frais',v=>money(100*v)],
 ['Durée de production','Une valeur plus basse raccourcit les prochains cycles.','Lot de 60 minutes',v=>num(round(.6*v),2)+' min'],
 ['Énergie de production','Modifie toute l’énergie prise au lancement d’une production. Les commandes en cours gardent leur coût.','Lot à 40 points',v=>num(round(.4*v),2)+' points'],
 ['Prix d’achat des parcelles','Multiplie le coût des futures acquisitions.','Terrain à 20 000 D',v=>money(200*v)],
 ['Coût des améliorations','Ajuste les prochains travaux sur les parcelles et bâtiments.','Travaux à 5 000 D',v=>money(50*v)],
 ['Salaires des employés','Modifie les charges salariales futures.','Masse salariale de 100 D / j',v=>money(v)+' / j'],
 ['Expérience requise','Une valeur plus haute ralentit le passage de niveau.','Palier de 1 000 XP',v=>num(round(10*v),2)+' XP'],
 ['Capacité des entrepôts','Ajuste la capacité ajoutée au stock commun. Le contenu reste intact.','Entrepôt de 750 unités',v=>num(round(7.5*v),2)+' unités'],
 ['Prix des accélérations','Modifie le coût des accélérations en Jetons d’Empire.','Accélération à 10 jetons',v=>num(round(v/10),2)+' jetons']
],ecoGroups=[['Marché et commissions',[0,1,3]],['Joueurs et progression',[2,9,8]],['Production et stocks',[10]],['Parcelles et travaux',[6,7,11]],['Durées',[4]],['Prix et bâtiments',[]],['Énergie',[5]]];
const valEco=(i,v)=>num(v,Number.isInteger(v)?0:2)+' '+ecoDefs[i][1];
function economy(){
 const S=ecoState(), {cash,mean,median,tokens,companies,hired,free}=data.summary;
 prepareEconomy();
 let top=head('Compare les réglages au monde en vigueur. Les changements prennent effet à la publication, après validation.',B('ecoHelp','Simuler une vente','cash'))+stats([['Ducats en circulation',money(cash/100)],['Solde moyen',money(mean/100)],['Solde médian',money(median/100)],['Jetons en circulation',num(tokens)],['Employés, dont '+num(free)+' au bureau',num(hired+free)+' / '+num(companies*activeValue('world').staff_per_company)]])+tools('',[],tab(['Paramètres','Versions']));
 if(sub)return top+panel('Versions précédentes',versionList());
 return top+`<form id="eco"><div class="wrap econTabs">${ecoGroups.map(([name],j)=>B('ecoSection:'+j,name,'','btn compact')).join('')}</div>${ecoGroups.map(([title,list],j)=>`<section class="panel ecoGroup" id="eg${j}"><h2>${title}</h2>${list.map(i=>{
 let [n,u,base,max]=ecoDefs[i],[name,desc,ex]=ecoInfo[i];
 return `<div class="ecoRule" id="ecoRule${i}"><div><b>${name}</b><small>${desc}</small>${i>3?'<small>100 % = valeur de base</small>':''}</div><div><small>En vigueur</small><strong>${valEco(i,S.eco[i])}</strong></div><div class="row"><label>Nouvelle valeur (${u})<input data-eco="${i}" aria-label="${name} (${u})" name="v${i}" type="number" step="${i<4?.01:1}" min="${i<3?0:i===3?.01:10}" max="${i<2?100:i<4?10000000:500}" required value="${esc((S.draft||S.eco)[i])}"></label>${icon('rollback:'+i,'clock','Reprendre la valeur en vigueur')}</div><div class="impact"><small>${ex}</small><span id="imp${i}"></span></div></div>`}).join('')}${economicSection(j)}</section>`).join('')}<div class="ecoFoot between"><span id="ecoCount" aria-live="polite"></span><div class="wrap">${B('discard','Annuler les changements')+B('saveEco','Garder le brouillon')+B('publishEco','Vérifier et publier','check','btn main')}</div></div></form>`
}
function refreshEco(){const S=ecoState();
 let f=$('#eco');if(!f)return;
 let changes=0;ecoInfo.forEach(([n,d,ex,calc],i)=>{let el=f.elements['v'+i],v=+el.value,before=S.eco[i],diff=before!==v||!el.validity.valid;
 if(diff)changes++;$('#ecoRule'+i).classList.toggle('changed',diff);
 $('#imp'+i).innerHTML=!el.validity.valid?'<b class="red">Valeur hors limites</b>':diff?calc(before)+' → <b class="gold">'+calc(v)+'</b>':calc(before)});
 changes+=refreshProjection();
 $('#ecoCount').textContent=(S.draft?'Brouillon · ':'')+(changes?changes+' réglage'+(changes>1?'s modifiés':' modifié'):'Aucun changement')
}
document.addEventListener('input',e=>{if(e.target.hasAttribute('data-eco'))refreshEco()});
const scopeLabel=t=>['du joueur','de la parcelle','du bâtiment'][t];
function unlockPage(){
 const levelRules=levelList();
 let base=levelRules.filter(r=>r.t===sub),groups=[...new Set(base.map(r=>r.g))],changes=levelRules.filter(r=>ruleVal(r)!==r.l),allowed=lvLimit(sub),l=+chosenLevel<=allowed?+chosenLevel:0;
 let a=base.filter(r=>(!l||effective(r)===l)&&(!filter||r.g===filter)&&match([r.n,r.g,r.desc])).sort((a,b)=>effective(a)-effective(b)||a.n.localeCompare(b.n,'fr'));
 let title=['Gère les catégories, les bâtiments, les rangs de parcelles et les améliorations accessibles au joueur.','Définis à quel niveau chaque emplacement et chaque service deviennent accessibles sur une parcelle.','Définis le niveau du bâtiment nécessaire pour chaque ligne de production et poste supplémentaire.'][sub];
 let levelSelect=`<select aria-label="Niveau de déblocage" id="levelSelect"><option value="0">Tous les niveaux</option>${arr(allowed,i=>`<option value="${i+1}" ${l===i+1?'selected':''}>Niveau ${i+1}</option>`).join('')}</select>`;
 return head(title,B('peekLevel','Simuler un niveau','users','btn main'))+`<div class="between lvlTools">${tab(levelsTabs)}${changes.length?B('restoreLevels','Rétablir les seuils du jeu ('+changes.length+')','clock','btn compact'):''}</div>`+levelOverview(levelRules,allowed,l)+tools('Rechercher un déblocage…',['Toutes les catégories',...groups],levelSelect)+
 panel(a.length+' déblocage'+(a.length!==1?'s':'')+' · niveau '+scopeLabel(sub),a.map((r,i)=>{
 let lv=effective(r),raw=ruleVal(r),prev=i>0?effective(a[i-1]):0;
 return (prev!==lv?`<div class="lvSep">NIVEAU ${lv} <span></span></div>`:'')+`<button data-a="editLevel:${levelRules.indexOf(r)}" class="unlockRow">${tile(r.icon,sub===0?'gold':sub===1?'green':'blue')}<span class="grow"><b>${esc(r.n)}</b><small>${esc(r.g)} · ${esc(r.desc)}${r.parent?' · Seuil propre '+raw+' · Catégorie '+ruleVal(ruleBy(r.parent)):''}</small></span>${raw!==r.l?tag('Modifié','blue'):''}${tag('Niv. '+lv,lv>raw?'gold':'green')}${I('edit')}</button>`
 }).join('')||empty('Aucun déblocage pour cette sélection.'))
}

function alternateSources(r){
  const sources=fabCatalog.flatMap((x,i)=>x.out===r.out&&i!==fabId?[B('fabOpen:'+i,esc(fabTitle(fabLive(i))),'arrow','btn compact')]:[]);
  return sources.length?'<h3>Autres sources</h3><div class="wrap fabRelated">'+sources.join('')+'</div>':'';
}
let fabId=0,fabCatalog=[],fabList=[],fabData={},fabQuery='',fabType='',fabGroup='',fabUnits=120,fabStocks={},previous=0,fabChanges={},simTimer,simSeq=0,fabContext={},fabDirty=false;
const fabStore=()=>fabChanges;
const findName=k=>fabData.goods[k]||k;
const fabPic=k=>`<img class="fabPic" alt="" src="/products/${encodeURIComponent(k)}.svg">`;
function productionPage(){
  const base=data.base;
  if(fabData.ref!==base){
    const selected=fabCatalog[fabId]?.key||'bakery:bread';
    fabCatalog=Object.entries(base.production).map(([key,v])=>({...v,key}));
    fabList=base.products.map(p=>p.id);fabData={ref:base,goods:dict(base.products),families:dict(base.families)};
    fabList.sort((x,y)=>findName(x).localeCompare(findName(y),'fr'));
    fabId=Math.max(0,fabCatalog.findIndex(x=>x.key===selected));
    fabChanges={live:{},draft:{}};
    fabCatalog.forEach((v,i)=>{
      if(record(v.key))fabChanges.live[i]={...v,...record(v.key),key:v.key};
      if(drafts[v.key])fabChanges.draft[i]={...v,...drafts[v.key].value,key:v.key};
    });
  }
  return sub===1?workPage():fabPage();
}
const contextFields=()=>`<div class="wrap">${['account','building_id','line'].map((k,i)=>fld(k,['Identifiant du joueur','Bâtiment','Ligne (depuis 0)'][i],fabContext[k]??'','number','data-context="'+k+'" min="0" optional')).join('')}</div>`;
function fabRequest(){
  const {key,inputs,qty,hours,minutes}=fabAt(fabId);
  return {category:'production',item:key,value:{inputs,qty,minutes:minutes??hours*60},version:drafts[key]?.version??version(key),params:{stock:fabStocks,units:fabUnits,previous,...fabContext,current:fabValuation==='current'}};
}
function simulate(){
  if(sub===1)return previewWork();
  const seq=++simSeq;
  clearTimeout(simTimer);
  const input=fabRequest(),r=fabAt(fabId);
  r.inputs.forEach((v,i)=>$('#fabRatio'+i).textContent=r.qty?'≈ '+num(v.qty/r.qty,3)+' / u.':'—');
  $('#fabState').innerHTML=fabChanges.draft[fabId]?tag('Brouillon','gold'):tag('En vigueur');
  $('#fabEnergy').textContent='…';
  simTimer=setTimeout(async()=>{
    try{
      const {info}=await request('preview',input);
      if(seq!==simSeq||page!==16||!$('#fabCompare'))return;
      if(info.after.error)throw Error(info.after.error);
      const project=v=>({hours:v.seconds/3600,energy:v.energy/1000,worth:v.value/100,net:v.margin/100,cost:v.cost/100,pairs:v.inputs.map(x=>[x.product,x.qty])});
      $('#fabError').textContent='';
      $('#fabEnergy').textContent=num(info.after.cycle/1000,info.after.cycle%1000?3:0)+' points';
      displaySimulation(r,project(info.before),project(info.after),$('#fabCompare'));
      $('#fabCompare').insertAdjacentHTML('beforeend',profitability(info));
      $('#fabCompare').insertAdjacentHTML('beforeend',`<p><small>${esc(me.world)} · Prix v${esc(info.priceVersion??0)} · Recette v${info.version}</small></p>${warnings(info)}`);
    }catch(e){if(seq===simSeq&&$('#fabError')){$('#fabError').textContent=e.message;$('#fabCompare').innerHTML='';$('#fabEnergy').textContent='—';}}
  },150);
}
function fabEdit(){
  fabDirty=true;
  return fabChanges.draft[fabId]??=fabCopy(fabLive(fabId));
}
async function fabAction(a,i){
  const r=fabAt(fabId);
  if(a==='fabHistory')return versions();
  if(a==='fabBack'){$('.fabLibrary').scrollIntoView();$('.fabChoice.chosen')?.focus({preventScroll:true});return;}
  if(a==='fabPublish')return review(fabRequest());
  if(a==='fabOpen'&&fabDirty)await fabAction('fabSave');
  if(a==='fabSave'){await saveDraft(r.key,fabRequest().value);fabDirty=false;return;}
  if(a==='fabOpen'){fabId=i;fabUnits=fabAt(i).qty;previous=0;fabContext={};}
  if(a==='fabAdd'){
    const prices=dict(data.base.products,x=>x.base_price_cents);
    const free=fabList.filter(k=>k!==r.out&&!r.inputs.some(x=>x.product===k));
    const picks=term=>free.filter(k=>match([findName(k)],term))
      .map(k=>line('fabPick:'+fabList.indexOf(k),fabPic(k),findName(k),moneyD(prices[k])+' / u.',I('plus'))).join('')||
      empty(free.length?'Aucun produit trouvé.':'Tous les produits sont déjà utilisés.');
    modal('Choisir un intrant',`<input type="search" id="fabPicker" placeholder="Rechercher un produit…" style="width:100%" aria-label="Produit à ajouter"><div id="fabPicks" class="scroll">${picks('')}</div>`);
    $('#fabPicker').oninput=e=>$('#fabPicks').innerHTML=picks(e.target.value);
    $('#fabPicker').focus();
    return;
  }
  if(a==='fabPick'){
    dlg.close();
    fabEdit().inputs.push({product:fabList[i],qty:1});
  }
  if(a==='fabBatch'){fabUnits=r.qty;previous=0;}
  if(a==='fabDrop'){
    if(r.inputs.length===1)return modal('Retirer le dernier intrant',form('<p class="wide note">Cette recette produira sans matière première. Vérifie que cette modification est volontaire.</p>','Retirer'),false,()=>{dlg.close();return fabAction('fabDropConfirmed',i);});
    fabEdit().inputs.splice(i,1);
  }
  if(a==='fabDropConfirmed')fabEdit().inputs.splice(i,1);
  if(a==='fabOrigin'){fabChanges.draft[fabId]=fabCopy(fabCatalog[fabId]);fabDirty=true;}
  if(a==='fabCancel'){if(drafts[r.key])await saveDraft(r.key,null);delete fabChanges.draft[fabId];fabDirty=false;}
  const y=$('.fabScroll').scrollTop;render();$('.fabScroll').scrollTop=y;
  if(a==='fabOpen'&&innerWidth<=800){$('.fabDesk').scrollIntoView();$('[data-fab="qty"]').focus({preventScroll:true});}
}
function fabInput(el){
  if(sub===1)return workInput(el);
  if(el.name==='fabValuation'){fabValuation=el.value;return simulate();}
  const {fab,index,context,stock}=el.dataset;
  if(el.id==='fabSearch'){fabQuery=el.value;return fabUpdateList(true);}
  if(el.id==='fabType'){fabType=el.value;return fabUpdateList(true);}
  if(el.id==='fabGroup'){fabGroup=el.value;return fabUpdateList(true);}
  if(stock){fabStocks[stock]=+el.value;return fabShort();}
  if(context){if(el.value)fabContext[context]=context==='account'?el.value:+el.value;else delete fabContext[context];}
  else if(el.id==='fabUnits')fabUnits=+el.value;
  else if(el.id==='previous')previous=+el.value;
  else if(fab==='product'){fabEdit().inputs[index].product=el.value;return render();}
  else if(fab==='amount')fabEdit().inputs[index].qty=+el.value;
  else if(fab)fabEdit()[fab]=+el.value;
  else return;
  simulate();
}
const ecoKeys=['buyer','seller','capital','wheat','duration','energy','land','upgrade','wages','xp','storage','boost'];
const ecoDefs=ecoKeys.map((_,i)=>[ecoInfo[i][0],[2,3].includes(i)?'D':'%']);
const round=n=>Math.round(n*100)/100;
function ecoState(){
  const amounts=v=>ecoKeys.map((k,i)=>v[k]/(i<4?100:1));
  return {eco:amounts(activeValue('world')),draft:drafts.world?amounts(drafts.world.value):null};
}
const simulateEco=()=>{if(!sub)refreshEco();};
const versionList=()=>data.versions.map((v,i)=>line('restore:'+i,tile('clock'),v.item+' · v'+v.version,time(v.at),'Comparer')).join('')||empty('Aucune publication.');
function worldInput(value){
  return {category:source(),item:'world',value,version:drafts.world?.version??version('world')};
}
async function economyAction(a,i){
  const formEl=$('#eco');
  if(a==='ecoSection')return $('#eg'+i).scrollIntoView();
  if(a==='rollback'){formEl.elements['v'+i].value=ecoState().eco[i];return refreshEco();}
  if(a==='discard'){await saveDraft('world',null);return render();}
  const value=formEl?proposedEconomy():activeValue('world');
  if(formEl&&!formEl.reportValidity())return;
  if(a==='saveEco'){await saveDraft('world',value);return refreshEco();}
  if(a==='publishEco')return review({...worldInput(value),params:{recipe:ecoRecipe}});
  const calculate=async d=>{
    const params=d.kind==='gross'?{gross:Math.round(d.amount*100)}:{wheat:d.amount};
    params.parts=d.parts;
    const sale=$('#sale'),{info}=await request('preview',{...worldInput(value),params});
    if(!sale.isConnected)return;
    sale.innerHTML=table(['Montant','Actuel','Projet'],['debit','credit','gross'].map((k,i)=>['',['Payé par l’acheteur','Reçu par le vendeur','Vente brute'][i],money(info.before[k]/100),money(info.after[k]/100)]))+saleXpTable(info,d.parts);
  };
  modal('Simuler une vente de blé',form('<p class="wide">Compare les commissions et l’XP cumulée sur le brut, à reliquat initial nul. La simulation utilise le prix de référence du blé.</p>'+
    F('amount','Unités de blé ou montant',100,1,100000)+F('parts','Nombre de ventes fractionnées',10,1,1000)+choose('kind','Simulation','wheat',{wheat:'Quantité de blé',gross:'Montant brut en D'})+
    '<div class="wide" id="sale"></div>','Calculer'),false,calculate);
  const fields=$('dialog form');
  fields.elements.kind.onchange=()=>{fields.elements.amount.min=fields.elements.amount.step=fields.elements.kind.value==='wheat'?1:.01;$('#sale').innerHTML='';};
  fields.elements.amount.oninput=fields.elements.parts.oninput=()=>$('#sale').innerHTML='';
  await calculate(values(fields));
}
let chosenLevel=0;
const levelsTabs=['Joueur','Parcelle','Bâtiment'];
const groupNames={family:'Catégories',building:'Constructions',rarity:'Rangs de parcelle',manager:'Managers',upgrade:'Améliorations',hq:'Siège social',site:'Activités',service:'Services',lines:'Lignes de production',staff_slots:'Postes'};
const lvLimit=t=>t===1?data.base.plot_max_level:t===2?data.base.levels.building.lines.length-1:data.base.levels.max_level;
function levelList(){
  const b=data.base;
  return Object.entries(b.unlocks).map(([k,l])=>{
    const [type,id]=k.split(':'),site=b.buildings.find(x=>x.id===id),family=b.families.find(x=>x.id===id);
    const n=({family:family?.name,building:site?.name,rarity:'Parcelle de rang '+id,manager:'Engager un manager',upgrade:'Bâtiment de niveau '+id,hq:'Siège de niveau '+id,site:'Activité '+id,lines:'Ligne '+id,staff_slots:'Poste '+id,service:({management:'Gestion',warehouse:'Entrepôt',logistics:'Logistique'})[id]})[type]||id;
    return {k,l,n,g:groupNames[type],desc:'Référence · niveau '+l,t:['lines','staff_slots'].includes(type)?2:['site','service'].includes(type)?1:0,icon:type==='building'?'office':'lock',parent:type==='building'?'family:'+site.family:null};
  });
}
const ruleVal=r=>activeValue('world')[r.k],ruleBy=k=>({k}),effective=r=>Math.max(ruleVal(r),r.parent?activeValue('world')[r.parent]:1);
function editLevel(i){
  const list=levelList(),r=list[i],children=list.filter(x=>x.parent===r.k);
  modal(r.n,form(F('level','Niveau requis',ruleVal(r),1,lvLimit(r.t))+'<div>'+tag('Référence · '+r.l)+B('levelBase:'+r.l,'Référence')+'</div><p class="wide">'+esc(r.parent?'Catégorie au niveau '+ruleVal(ruleBy(r.parent))+' · le seuil le plus élevé s’applique.':children.map(x=>x.n).join(' · ')||r.g)+'</p>','Comparer'),false,d=>review(worldInput({...activeValue('world'),[r.k]:d.level}),()=>editLevel(i)));
}
function peekLevel(){
 const levelRules=levelList();
 let base=levelRules.filter(r=>r.t===sub);
 modal('Simulation · '+levelsTabs[sub],`<div class="form">${F('level','Niveau '+scopeLabel(sub),chosenLevel||Math.min(5,lvLimit(sub)),1,lvLimit(sub))}<div class="pad" id="lvSum"></div></div><div id="lvPreview"></div>`,true);
 let input=$('dialog input');input.oninput=()=>{let n=+input.value;if(!input.validity.valid){$('#lvPreview').innerHTML='';$('#lvSum').textContent='Choisis un niveau de 1 à '+lvLimit(sub);return}
 let gained=base.filter(r=>effective(r)===n),next=base.filter(r=>effective(r)>n).sort((a,b)=>effective(a)-effective(b)),past=base.filter(r=>effective(r)<n);
 $('#lvSum').textContent=(gained.length+past.length)+' / '+base.length+' accès disponibles';
 $('#lvPreview').innerHTML=[['Nouveautés du niveau '+n,gained],['Prochain palier',next.filter(r=>effective(r)===effective(next[0]))],['Déjà accessibles',past]].map(([t,list])=>`<h3 class="lvSep">${t}</h3>${list.map(r=>line('editLevel:'+levelRules.indexOf(r),tile(r.icon),r.n,r.g,'Niv. '+effective(r))).join('')||'<small>Aucun élément</small>'}`).join('')};input.oninput()

}