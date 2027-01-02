"use strict";
// Le serveur calcule les lots, les prix et les coûts avec les mêmes règles que le jeu.
// Les vues de la console formatent les unités et les indicateurs dérivés.
const durationLabel=minutes=>{
  const n=Math.round(minutes*60);
  if(!n)return 'Immédiat';
  const d=Math.floor(n/86400),h=Math.floor(n%86400/3600),m=Math.floor(n%3600/60),s=n%60;
  return [d&&d+' j',h&&h+' h',m&&m+' min',s&&s+' s'].filter(Boolean).join(' ');
};
let fabValuation='reference';
const valuationText=()=>fabValuation==='reference'?'Prix de référence publiés.':
  'Cours actuels du monde, '+(fabContext.account?'avec saturation de l’entreprise choisie.':'hors saturation individuelle.');
function profitability(info){
  const before=info.batchBefore,after=info.batchAfter;
  if(!before||!after)return '';
  const measures=[
    ['Durée par lot',v=>durationLabel(v.seconds/60)],
    ['Valeur de sortie',v=>moneyD(v.value)],
    ['Matières consommées',v=>moneyD(v.cost)],
    ['Valeur ajoutée par lot',v=>moneyD(v.margin)],
    ['Valeur ajoutée / h réelle',v=>v.seconds>0?moneyD(v.margin*3600/v.seconds):'—'],
    ['Énergie du lot',v=>num(v.energy/1000,3)],
    ['Marge / point d’énergie',v=>v.energy>0?moneyD(v.margin*1000/v.energy):'—'],
    ['Bâtiment à construire',v=>moneyD(v.building)],
    ['Lots pour couvrir le coût initial',v=>v.margin>0?num(Math.ceil(v.building/v.margin)):'Coût impossible à couvrir']
  ];
  return '<h3 class="fabCap">Rentabilité par lot</h3>'+
    table(['Lot nominal','En vigueur','Projet'],measures.map(([title,format])=>['',title,format(before),format(after)]))+
    '<small>Un lot de chaque version, sans bonus ni équipe. Hors frais, salaires et matériaux de chantier. Le coût initial correspond aux Ducats du niveau 1.</small>';
}
function saleXpTable(info,parts){
  const xp=(s,k)=>num(s[k])+' XP'+(s.fraction?' + '+num(s.fraction)+'/'+num(s.denominator):'');
  return table(['Brut cumulé','En vigueur','Projet'],[['sale_xp','Une vente'],['split_xp',num(parts)+' ventes']].map(([key,title])=>
    ['',title,xp(info.before,key),xp(info.after,key)]));
}
const cadences={
  interval_hours:['Contrat quotidien','h',8760,'Nouveaux contrats et récurrences après la prochaine livraison déjà annoncée.'],
  weekly_hours:['Contrat hebdomadaire','h',8760,'Même portée que le contrat quotidien.'],
  listing_hours:['Durée d’une annonce','h',8760,'Nouvelles annonces standard. Les enchères gardent leur échéance.'],
  max_order_hours:['Durée maximale d’une commande','h',8760,'Prochaines commandes de production.'],
  training_minutes:['Formation','min',525600,'Prochaines formations.'],
  offline_cap_real_hours:['Plafond de rattrapage','h',8760,'Prochains calculs de progression hors connexion.']
};
const extraNames={max_active:'Contrats actifs par société',max_proposals:'Propositions en attente par société',demolition_percent:'Remboursement de démolition',staff_per_company:'Employés par compagnie',sale_xp:'XP gagnée sur les ventes',cents_per_xp_sold:'Tranche brute cumulée',minutes:'Durée',materials:'Matériaux de chantier'};
// Énergie : [intitulé, unité, valeur enregistrée pour une unité affichée, portée].
const powers={
  energy_speed:['Vitesse de recharge','%',10,'Multiplie tout le regain d’énergie de tous les joueurs, bonus et pôles logistiques compris. À 100 %, la vitesse est normale. À 200 %, deux fois plus rapide. À 0 %, plus aucun regain.'],
  energy_cap:['Réserve d’un bâtiment de niveau 1','points',1,'La réserve du joueur additionne celles de ses bâtiments. L’énergie déjà acquise est conservée.'],
  energy_cap_level:['Réserve par niveau supplémentaire','points',1,'S’ajoute à chaque amélioration du bâtiment.'],
  energy_regen:['Recharge d’une ligne','points / h',1000,'Avant la part versée et le coefficient de la filière.'],
  energy_coverage:['Part de la recharge versée à tous','%',10,'Les deux bonus suivants s’y ajoutent.'],
  energy_age_day:['Bonus par jour du monde','%',10,'S’ajoute à la part versée à chaque jour écoulé.'],
  energy_age_max:['Bonus maximal du monde','%',10,'Plafond du bonus précédent.'],
  energy_streak_day:['Bonus par jour de connexion d’affilée','%',10,'S’ajoute à la part versée au joueur assidu.'],
  energy_streak_max:['Bonus maximal de connexion','%',10,'Plafond du bonus précédent.'],
  energy_hour:['Coût d’une heure de production','points',1,'Avant le coefficient de la filière. Chaque recette garde sa durée de référence.'],
  energy_sale_units:['Unités vendues par point d’énergie','unités',1,'Mises en rayon et livraisons de contrat. 0 rend les ventes gratuites.']
};
const powerOf=k=>powers[k]||(k.startsWith('energy:')?['Filière · '+(dict(data.base?.families)[k.slice(7)]||k.slice(7)),'%',10,'Multiplie le coût des lots et la recharge des bâtiments de la filière.']:null);
function energySample(info){
  const a=info.energyBefore,b=info.energyAfter;
  if(!a||!b)return '';
  const points=n=>short(n/1000);
  return '<h3 class="fabCap">Repères d’énergie</h3>'+table(['Sans équipe ni bonus','En vigueur','Projet'],[
    ['Réserve d’un bâtiment de niveau 1',v=>points(v.small)],
    ['Réserve d’un bâtiment de niveau '+b.levels,v=>points(v.large)],
    ['Recharge d’un champ de niveau 1',v=>points(v.regen)+' / h'],
    [num(b.lot_qty)+' unités de blé à produire',v=>points(v.lot*b.lot_qty/v.lot_qty)],
    ['100 unités à vendre',v=>v.sale?points(v.sale):'Gratuit']
  ].map(([title,show])=>['',title,show(a),show(b)]));
}
const refKey=id=>id==='wheat'?'wheat':'price:'+id;
function economicName(key,category){
  if(category==='production')return extraNames[key];
  if(category!=='economy')return;
  if(key.startsWith('price:'))return 'Prix de référence · '+(dict(data.base?.products)[key.slice(6)]||key.slice(6));
  if(key.startsWith('cost:'))return 'Construction · '+(dict(data.base?.buildings)[key.slice(5)]||key.slice(5));
  return powerOf(key)?.[0]||extraNames[key]||cadences[key]?.[0]||ecoInfo[ecoKeys.indexOf(key)]?.[0];
}
function economicCell(k,v){
  if(k==='demolition_percent')return num(v)+' %';
  if(k==='sale_xp')return num(v)+' XP';
  if(k==='max_active'||k==='max_proposals')return num(v)+' par société';
  if(k==='staff_per_company')return num(v)+' par compagnie';
  if(cadences[k])return durationLabel(v*(cadences[k][1]==='min'?1:60));
  const power=powerOf(k);
  if(power)return short(v/power[2])+' '+power[1];
  const index=ecoKeys.indexOf(k);
  return index<0?moneyD(v):valEco(index,v/(index<4?100:1));
}
function priceImpacts(info){
  return info.downstream?.length?`<p class="gold">Valeur modifiée dans ${info.downstream.length} recette${info.downstream.length>1?'s':''}</p><p>${esc(info.downstream.join(' · '))}</p>`:'';
}
let ecoChanges={},ecoRecipe='bakery:bread',ecoProduct='flour',ecoBuilding='bakery',ecoTimer,ecoSeq=0;
function prepareEconomy(){
  ecoChanges={...data.base.economy,...activeValue('world'),...drafts.world?.value};
}
function proposedEconomy(){
  const form=$('#eco');
  return {...ecoChanges,...Object.fromEntries(ecoKeys.map((k,i)=>[k,Math.round(Number(form.elements['v'+i].value)*(i<4?100:1))]))};
}
function ecoField(key,title,unit,min,max,scope,scale=1){
  const online=activeValue('world')[key],edit=ecoChanges[key];
  return `<div class="ecoRule" data-extra="${esc(key)}"><div><b>${esc(title)}</b><small>${esc(scope)}</small></div>
    <div><small>En vigueur</small><strong>${economicCell(key,online)}</strong></div>
    <label>Projet (${unit})<input data-economic="${esc(key)}" data-scale="${scale}" type="number" step="${1/scale}" min="${min/scale}" max="${max/scale}" value="${esc(edit/scale)}" required></label>
    <div class="impact"><small>Après publication</small><span>${economicCell(key,edit)}</span></div></div>`;
}
function priceField(){
  const key=refKey(ecoProduct);
  return key==='wheat'?'<p>La valeur unique du blé se règle dans Marché et commissions.</p>'+B('ecoSection:0','Accéder au prix du blé','arrow'):
    ecoField(key,dict(data.base.products)[ecoProduct],'D / unité',1,1e9,'Prix de référence commun à toutes les recettes. Les offres publiées conservent leur prix.',100);
}
function costField(){
  return ecoField('cost:'+ecoBuilding,dict(data.base.buildings)[ecoBuilding],'D',1,1e9,'Ducats à la construction. Le barème des améliorations s’applique à cette base.',100);
}
function economicSection(index){
  if(index===1)return '<h3 class="fabCap">XP gagnée sur les ventes</h3>'+
    ecoField('sale_xp','XP attribuées','XP',1,1e6,'Au prochain encaissement éligible. Le reliquat acquis est conservé.')+
    ecoField('cents_per_xp_sold','Montant brut cumulé','D',1,1e9,'Avant déduction des frais. Ce réglage ne modifie pas les seuils de niveau.',100)+
    `<div id="xpPreview"></div><div class="wrap">${B('ecoHelp','Choisir une vente et son fractionnement','cash')}</div>`+
    '<h3 class="fabCap">Employés du monde</h3>'+ecoField('staff_per_company','Employés par compagnie','employés',...data.base.economy_ranges.staff_per_company,
      'Limite du monde : ce nombre multiplié par les compagnies fondées. Au-delà, le bureau de recrutement ne propose plus que des employés déjà existants. Les achats de la boutique et les récompenses restent livrés.');
  if(index===3)return ecoField('demolition_percent',extraNames.demolition_percent,'%',...data.base.economy_ranges.demolition_percent,
    'Part des Ducats investis dans le bâtiment et ses niveaux terminés, après remises. Hors terrain, matériaux et accélérations. Les devis ouverts devront être confirmés à nouveau.');
  if(index===4)return ['max_active','max_proposals'].map(key=>ecoField(key,extraNames[key],'par société',...data.base.economy_ranges[key],
    key==='max_active'?'Les contrats déjà actifs continuent. Zéro ferme les nouvelles propositions et acceptations.':
      'Demandes reçues et envoyées réunies. Zéro ferme les nouvelles propositions, sans bloquer les réponses.')).join('')+
    Object.entries(cadences).map(([k,[name,unit,max,scope]])=>ecoField(k,name,unit,1,max,scope)).join('')+
    `<p>Une heure de jeu vaut une heure réelle. Ces réglages s’appliquent après publication. Les échéances déjà promises sont conservées.</p>
    <small>Les minutes par recette et les chantiers par niveau se règlent dans Production.</small>`;
  if(index===5)return `<div class="form">${choose('ecoProduct','Produit',ecoProduct,dict(data.base.products))}
    ${choose('ecoBuilding','Bâtiment de production ou de vente',ecoBuilding,dict(data.base.buildings))}</div>
    <div id="productPrice">${priceField()}</div><div id="buildingCost">${costField()}</div>
    <div class="form">${choose('ecoRecipe','Recette à comparer',ecoRecipe,Object.fromEntries(Object.entries(data.base.production).map(([k,v])=>[k,v.name+' · '+v.site])))}</div>
    <p>Prix de référence, hors fluctuations du marché. Les recettes restent celles en vigueur.</p><div id="ecoProfit"></div>`;
  if(index===6)return [...Object.keys(powers),...data.base.families.map(f=>'energy:'+f.id)].map(k=>{
    const [name,unit,scale,scope]=powerOf(k);
    return ecoField(k,name,unit,...data.base.economy_ranges[k],scope,scale);
  }).join('')+'<div id="energyPreview" aria-live="polite"></div>'+
    '<p>L’énergie d’une production ou d’une vente est prise en entier au lancement. Une annulation rend la part non produite ou invendue.</p>';
  return '';
}
document.addEventListener('input',e=>{
  const el=e.target;
  if(!el.closest('#eco'))return;
  if(el.dataset.economic){
    ecoChanges[el.dataset.economic]=Math.round(el.value*el.dataset.scale);
  }else if(['ecoProduct','ecoBuilding','ecoRecipe'].includes(el.name)){
    const field=el.name==='ecoProduct'?'#productPrice input':'#buildingCost input';
    if(el.name!=='ecoRecipe'&&$(field)&&!$(field).reportValidity()){
      el.value=el.name==='ecoProduct'?ecoProduct:ecoBuilding;
      return;
    }
    if(el.name==='ecoProduct'){ecoProduct=el.value;$('#productPrice').innerHTML=priceField();}
    if(el.name==='ecoBuilding'){ecoBuilding=el.value;$('#buildingCost').innerHTML=costField();}
    if(el.name==='ecoRecipe')ecoRecipe=el.value;
  }else return;
  refreshEco();
});
function refreshProjection(){
  const seq=++ecoSeq;
  clearTimeout(ecoTimer);
  const values=proposedEconomy(),active=activeValue('world');
  for(const el of $$('[data-economic]')){
    const key=el.dataset.economic,row=el.closest('.ecoRule');
    row.classList.toggle('changed',values[key]!==active[key]||!el.validity.valid);
    row.querySelector('.impact span').textContent=el.validity.valid?economicCell(key,values[key]):'Valeur hors limites';
  }
  const xp=$('#xpPreview'),profit=$('#ecoProfit'),power=$('#energyPreview');
  xp.textContent=profit.textContent=power.textContent='Calcul en cours…';
  ecoTimer=setTimeout(async()=>{
    if(!profit.isConnected)return;
    try{
      const {info}=await request('preview',{...worldInput(values),params:{recipe:ecoRecipe,gross:6000,parts:10}});
      if(seq!==ecoSeq||!profit.isConnected)return;
      xp.innerHTML='<small>Exemple avec 60,00 D bruts et un reliquat initial nul.</small>'+saleXpTable(info,10);
      power.innerHTML=energySample(info)+warnings(info);
      profit.innerHTML=profitability(info)+priceImpacts(info)+warnings(info);
    }catch(error){if(seq===ecoSeq)xp.textContent=profit.textContent=power.textContent=error.message;}
  },250);
  return Object.keys(active).filter(key=>!ecoKeys.includes(key)&&values[key]!==active[key]).length;
}

let workKey='work:bakery:1',workEdit=null,workRef,workDirty=false,workSeq=0,workTimer;
const workDefault=key=>({minutes:data.base.works[key].minutes,materials:[]});
const workValue=key=>drafts[key]?.value??record(key)??workDefault(key);
function workRequest(){
  return {category:'production',item:workKey,version:drafts[workKey]?.version??version(workKey),value:workEdit};
}
function workPage(){
  if(workRef!==data.base){
    workRef=data.base;
    workEdit=fabCopy(workValue(workKey));
    workDirty=false;
  }
  const catalog=data.base.works,entry=catalog[workKey],plot=entry.type==='plot';
  const levels=Object.values(catalog).filter(x=>x.type===entry.type);
  const variants=levels.filter(x=>x.target>1),types=Object.fromEntries(Object.values(catalog).map(x=>[x.type,x.name]));
  const targets=Object.fromEntries(variants.map(x=>[x.target,'Niveau '+x.target]));
  const sources=Object.fromEntries(levels.filter(x=>x.target!==entry.target).map(x=>[x.target,'Niveau '+x.target]));
  const materials=workEdit.materials;
  const rows=materials.map((part,i)=>{
    const products=fabList.filter(k=>part.product===k||!materials.some(m=>m.product===k));
    return `<div class="workRow">${fabPic(part.product)}
      ${choose('workMaterial'+i,'Produit',part.product,Object.fromEntries(products.map(k=>[k,findName(k)])))}
      ${fld('workQty'+i,'Unités',part.qty,'number','min="1" max="100000" required')}
      ${icon('workRemove:'+i,'close','Retirer '+findName(part.product))}</div>`;
  }).join('');
  const context=plot?'Niveau de la parcelle':'Niveau du bâtiment';
  return head('Les changements publiés ne concernent que les prochains chantiers. Les chantiers engagés gardent leurs conditions.',B('versions','Historique de production','clock'))+
    tab(['Recettes','Besoins des bâtiments'])+
    `<section class="panel ecoGroup" id="workEditor"><div class="between"><h2>Besoins des bâtiments</h2>${drafts[workKey]||workDirty?tag('Brouillon','gold'):tag('En vigueur')}</div>
    <div class="workGrid">${choose('workType','Bâtiment, service ou terrain',entry.type,types)}
    ${choose('workAction','Action',entry.target===1?'build':'upgrade',plot?{upgrade:'Améliorer'}:{build:'Construire',upgrade:'Améliorer'})}
    ${choose('workTarget',context+' visé',entry.target,entry.target===1?{1:'Niveau 1'}:targets)}
    ${fld('workMinutes','Durée réelle (minutes)',workEdit.minutes,'number',`min="${entry.minutes===0?0:1}" max="525600" required`)}</div>
    <p>Le montant en Ducats vient des tarifs d’Économie. ${plot?'Le terrain conserve un coût en Ducats seuls.':'Ces matériaux sont consommés une seule fois, au lancement. Les intrants des recettes restent distincts.'}</p>
    ${plot?'':`<div class="between"><h3>Matériaux de chantier</h3>${B('workAdd','Ajouter un produit','plus','btn compact')}</div>
    ${rows||'<p class="note">Ducats seuls · aucune ressource consommée.</p>'}
    <div class="wrap">${choose('workSource','Copier les besoins du niveau',Object.keys(sources)[0],sources)}${B('workCopy','Copier les matériaux','case')+B('workClear','Ducats seuls','close')}</div>
    <small>La copie reprend les matériaux du brouillon privé disponible ou, à défaut, la version publiée.</small>`}
    <details class="context"><summary>Propositions de départ à modifier</summary>
      <p>Ces exemples remplacent les matériaux du brouillon sélectionné au niveau 1, sans publication.</p>
      <div class="wrap">${B('workModel:0','Centre de données')+B('workModel:1','Boulangerie')}</div></details>
    <div id="workComparison" aria-live="polite"></div>
    <div class="fn">${B('workCancel','Annuler les changements')+B('workSave','Garder le brouillon')+B('workPublish','Vérifier et publier','check','btn main')}</div></section>`;
}
function workSummary(info){
  const a=info.before,b=info.after;
  const rows=[['','Montant fixe',moneyD(a.fixed),moneyD(b.fixed)],['','Durée',durationLabel(a.minutes),durationLabel(b.minutes)]];
  const materials=new Map([...a.materials,...b.materials].map(m=>[m.product,m]));
  for(const [product,x] of materials){
    const show=u=>{const m=u.materials.find(y=>y.product===product);return m?num(m.qty)+' × '+moneyD(m.unit)+' = '+moneyD(m.qty*m.unit):'—';};
    rows.push(['',esc(x.name),show(a),show(b)]);
  }
  rows.push(['','Valeur des matériaux',moneyD(a.stock),moneyD(b.stock)],['','Coût complet estimé',moneyD(a.total),moneyD(b.total)]);
  return '<h3 class="fabCap">Devis de référence</h3>'+table(['Coût','En vigueur','Projet'],rows)+
    '<small>Cours actuels du monde, hors saturation individuelle, remises et frais. Aucun achat. Les tarifs du marché peuvent varier.</small>'+warnings(info);
}
function previewWork(){
  const zone=$('#workComparison'),seq=++workSeq;
  clearTimeout(workTimer);
  zone.textContent='Calcul en cours…';
  workTimer=setTimeout(async()=>{
    try{
      const {info}=await request('preview',workRequest());
      if(zone.isConnected&&seq===workSeq)zone.innerHTML=workSummary(info);
    }catch(error){if(zone.isConnected&&seq===workSeq)zone.textContent=error.message;}
  },180);
}
async function rememberWork(){
  if(workDirty){await saveDraft(workKey,fabCopy(workEdit));workDirty=false;}
}
async function selectWork(key){
  if(workDirty)await rememberWork();
  workKey=key;
  workEdit=fabCopy(workValue(key));
  render();
}
function workInput(el){
  const k=el.name;
  if(!k||!el.closest('#workEditor'))return;
  const item=data.base.works[workKey];
  if(['workType','workAction','workTarget'].includes(k)){
    const type=k==='workType'?el.value:item.type;
    const target=k==='workTarget'?el.value:(type==='plot'||k==='workAction'&&el.value==='upgrade'?2:1);
    return run(async()=>{try{await selectWork(`work:${type}:${target}`);}catch(err){render();throw err;}});
  }
  if(k==='workMinutes')workEdit.minutes=el.value===''?null:Number(el.value);
  else if(k.startsWith('workQty'))workEdit.materials[Number(k.slice(7))].qty=Number(el.value);
  else if(k.startsWith('workMaterial')){
    workEdit.materials[Number(k.slice(12))].product=el.value;
    workDirty=true;
    return render();
  }else return;
  workDirty=true;
  previewWork();
}
async function workAction(action,i){
  if(action==='workPublish')return review(workRequest());
  if(action==='workSave'){await saveDraft(workKey,fabCopy(workEdit));workDirty=false;return render();}
  if(action==='workCancel'){
    if(drafts[workKey])await saveDraft(workKey,null);
    workDirty=false;
    workEdit=fabCopy(workValue(workKey));
    return render();
  }
  if(action==='workModel'){
    const target=i?'work:bakery:1':'work:datacenter:1';
    if(target!==workKey)await selectWork(target);
    const example=i?{bricks:150,concrete:50,windows:6,doors:3,tiles:80}:{servers:2,network:1};
    workEdit.materials=Object.entries(example).map(([product,qty])=>({product,qty}));
  }
  if(action==='workAdd'){
    const product=fabList.find(k=>!workEdit.materials.some(m=>m.product===k));
    if(!product)return toast('Tous les produits figurent déjà dans ce chantier.');
    workEdit.materials.push({product,qty:1});
  }
  if(action==='workRemove')workEdit.materials.splice(i,1);
  if(action==='workClear')workEdit.materials=[];
  if(action==='workCopy'){
    const source='work:'+data.base.works[workKey].type+':'+$('[name="workSource"]').value;
    workEdit.materials=fabCopy(workValue(source).materials);
  }
  workDirty=true;
  render();
}

function levelOverview(rules,limit,selected){
  const rows=rules.filter(r=>r.t===sub);
  const counters=Array.from({length:limit},(_,i)=>rows.filter(r=>effective(r)===i+1).length);
  return `<section class="panel ecoGroup"><h3>Paliers ${scopeLabel(sub)} · 1 à ${limit}</h3>
    <p>Le décompte tient compte des prérequis. Les cases atténuées indiquent les niveaux sans déblocage.</p>
    <div class="levelMap">${counters.map((n,i)=>`<button type="button" class="${n?'':'noUnlock'}" data-a="pickLevel:${i+1}" aria-pressed="${selected===i+1}" aria-label="Niveau ${i+1}, ${n} déblocages">${i+1}<small>${n||'—'}</small></button>`).join('')}</div>
    ${selected&&!counters[selected-1]?'<p class="gold">Aucun déblocage à ce niveau.</p>':''}</section>`;
}
function unlockImpact(info){
  if(source()!=='unlocks')return warnings(info);
  const affected=levelList().flatMap(rule=>{
    const level=state=>Math.max(state[rule.k],rule.parent?state[rule.parent]:1);
    const a=level(info.prior),b=level(info.proposed);
    return a===b?[]:[['',esc(rule.n),num(a),num(b)]];
  });
  return (affected.length?table(['Niveau effectif','En vigueur','Projet'],affected):'<p>Les prérequis ne changent aucun niveau effectif.</p>')+
    warnings(info)+'<p>Les bâtiments acquis et les affectations en cours sont conservés.</p>';
}
