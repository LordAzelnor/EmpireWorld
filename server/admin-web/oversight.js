"use strict";
const statusPlayer=p=>['suspend','ban'].includes(p.status)?'Suspendus':p.online?'En ligne':'Hors ligne';
const moneyD=v=>v==null?'—':money(v/100);
// Soldes d’un joueur : centimes de Ducats, Jetons entiers, millièmes de point d’énergie.
const wealth=(kind,n)=>kind==='ducats'?moneyD(n):kind==='energy'?short(n/1000)+' points':num(n)+' JE';
const moderator=()=>me.actor.role==='moderator';
const showTreasury=p=>!moderator()&&p.cash_cents!=null&&p.tokens!=null;
function dashboard(){
  const {days,now,series,stats:s,regions,regionNames,events,calendar}=data;
  const cutoff=+new Date(now)-days*86400000;
  const keys=['accounts','online','ducats','tokens'],set=series.filter(x=>+new Date(x.at)>cutoff);
  const old=series.filter(x=>+new Date(x.at)<=cutoff);
  const val=(k,v)=>['ducats','sales'].includes(k)?moneyD(v):num(v);
  const titles=['Joueurs inscrits','Joueurs en ligne','Ducats en circulation','Jetons d’Empire'];
  const metrics=keys.map((k,i)=>{
    const y=old.at(-1),v=y&&+new Date(y.at)>=cutoff-3600000?Number(y.stats[k]):0;
    const delta=v?(Number(s[k])-v)*100/v:null,values=set.map(x=>+x.stats[k]);
    const spark=values.length>1?smooth(values,102,42,0,0,Math.max(...values,1)):'';
    const color=['blue','green','gold','purple'][i];
    return `<button class="metric" data-a="metric:${i}"><span class="row">${tile(['users','pulse','coin','store'][i],color)}${titles[i]}</span><div class="big">${val(k,s[k])}</div><small class="${delta<0?'red':'mint'}">${delta===null?'Historique insuffisant':(delta<0?'↘ ':'↗ ')+num(Math.abs(delta),1)+' %'}</small><svg class="spark" viewBox="0 0 104 45" preserveAspectRatio="none" style="color:var(--${color})"><path d="${spark}" stroke="currentColor" fill="none" stroke-width="2"/></svg></button>`;
  }).join('');
  const key=['active','registrations','sales',...keys][metric],measures=['Joueurs actifs','Inscriptions','Ventes en ducats',...titles];
  const values=series.filter(x=>x.stats[key]!=null);
  const scale=['ducats','sales'].includes(key)?100:1;
  const step=Math.ceil(Math.max(1,...values.map(x=>Number(x.stats[key])))/(4*scale));
  const max=4*step*scale;
  const chart=[set,old].map((items,j)=>{
    let prev=0;
    return items.filter(x=>x.stats[key]!=null).map(x=>{
      const at=+new Date(x.at),dx=65+500*(at-cutoff+j*days*86400000)/(days*86400000),dy=195-165*x.stats[key]/max;
      const path=prev&&at-prev.at<=3600000?`<path d="M${prev.dx} ${prev.dy} L${dx} ${dy}" stroke="currentColor" stroke-width="2" ${j?'stroke-dasharray="5 6"':''}/>`:'';
      prev={dx,dy,at};return `<g color="${j?'#6995cb':'#f1cd8d'}">${path}<circle cx="${dx}" cy="${dy}" r="2" fill="currentColor"><title>${time(at)} · ${val(key,x.stats[key])}</title></circle></g>`;
    }).join('');
  }).join('');
  const graph=`<div class="legend"><span><i></i>Période actuelle</span><span><i></i>Période précédente</span></div><div class="chart">${values.length?`<svg viewBox="0 0 580 220">${arr(5,i=>`<path d="M65 ${30+i*41.25}h500" stroke="#304058"/><text x="0" y="${32+i*41.25}" fill="#9fafc3" font-size="10">${num((4-i)*step)}</text>`).join('')}${chart}</svg>`:empty('Historique indisponible')}</div>${old.some(x=>x.stats[key]!=null)?'':'<small>Période précédente indisponible</small>'}`;
  const region=regions[area]||regions[0],total=sum(regions,x=>x.total);
  const map=`<div class="map"><img src="/map.svg" alt="Carte des parcelles">${regions.map((r,i)=>`<button class="pin ${region===r?'sel':''}" style="top:${50-r.lat/1.8}%;left:${50+r.lon/3.6}%" title="${esc(regionNames[r.region])} · ${r.total}" data-a="area:${i}"><i style="width:${6+20*r.total/total}px;aspect-ratio:1"></i></button>`).join('')}</div>${region?`<div class="mapfoot"><div class="between"><b>${esc(regionNames[region.region])}</b>${B('region:'+regions.indexOf(region),num(region.total)+(Number(region.total)===1?' parcelle ':' parcelles ')+I('right'),'','link')}</div>${bar(region.total*100/total)}</div>`:empty('Aucune parcelle détenue')}`;
  return head('Vue d’ensemble de ton empire · '+time(now),tab(['24 h','7 j','30 j','90 j'],[1,7,30,90].indexOf(period),'period')+B('export','Exporter','export'))+
    `<div class="metrics">${metrics}</div><div class="grid">${panel('Activité du jeu',graph,`<select id="measure" class="compact" aria-label="Indicateur">${opts(measures,measures[metric])}</select>`)}
    ${panel('Parcelles par région',map,icon('definitions','globe','Définition des données'))}</div>
    <div class="grid">${panel('Activité récente',events.slice(0,4).map((x,i)=>line('activity:'+i,tile('pulse'),gameEventLabel(x.kind),time(x.at),num(x.total))).join('')||empty(),link('activity'))}
    ${panel('À venir',calendar.filter(x=>Date.parse(x.start)>=Date.parse(now)).slice(0,4).map(x=>line('go:'+sections.indexOf(x.category),tile('date'),x.name,time(x.start))).join('')||empty('Aucune publication programmée'),allow('events')?link('agenda','Calendrier'):'')}</div>`;
}
function players(company=false){
  const families=dict(data.families), choices=company?['Tous les secteurs',...Object.values(families)]:['Tous les joueurs','En ligne','Hors ligne','Suspendus',...Object.values(data.regionNames)];
  const rows=data.users.filter(p=>match([p.id,p.username,p.name,families[p.family]])&&(!filter||statusPlayer(p)===filter||p.family===filter||families[p.family]===filter||p.regions?.some(x=>x===filter||data.regionNames[x]===filter)));
  return head(company?'Consulte les parcelles et les productions de chaque entreprise.':'Consulte les profils, les soldes et les sanctions.',B('export','Exporter','export'))+
    panel('',tools('Pseudo, entreprise ou identifiant…',choices)+pages(rows,l=>table(company?['Entreprise','Dirigeant','Secteur','Parcelles','Bâtiments','']:['Joueur','Entreprise','Niveau',...(moderator()?[]:['Ducats','Jetons']),'Statut',''],l.map(p=>{
      const user=who({n:p.username,pic:p.avatar||0,id:p.id}),name=esc(p.name||'—');
      return company?['company:'+p.id,'<b>'+name+'</b>',user,esc(families[p.family]||'—'),p.parcels,p.buildings,I('right')]:['player:'+p.id,user,name,p.level,...(moderator()?[]:[moneyD(p.cash_cents),p.tokens==null?'—':num(p.tokens)]),tag(statusPlayer(p)),I('right')];
    }))));
}
let profile;
async function player(id,i=0,reuse=false){
  if(!reuse||profile?.user.id!==id)profile=await request('data/players?account='+id);
  const {user:p,stocks,sites,products,employees,parcels=[],buildings,capacity,history=[]}=profile;
  const stock=Object.values(stocks||{}).flatMap(x=>Object.entries(x));
  const family=dict(profile.families||data.families)[p.family]||'';
  const region=(profile.regionNames||data.regionNames)?.[p.regions?.[0]]||'';
  const canAct=!p.protected&&p.id!==me.actor.id;
  const adjust=canAct&&['ducats','tokens','energy'].some(allow)?B('adjust','Ajuster le solde','coin','btn main'):'';
  const mod=canAct&&allow('moderation')?B('sanction:'+id,'Gérer les sanctions','shield'):'';
  const gift=canAct&&allow('rewards')?B('give:'+id,'Offrir','gift'):'';
  const message=canAct&&allow('news')?B('message:'+id,'Message','announce'):'';
  if(i==='company'){
    const list=parcels.map((plot,j)=>{
      const local=profile.parcel_development?.[plot.parcel_id];
      const details=['Parcelle n° '+plot.parcel_id,local?'Niv. '+local.level:'',plot.rank?'Rang '+plot.rank:''].filter(Boolean).join(' · ');
      const active=buildings?.filter(b=>b.parcel_id===plot.parcel_id).some(b=>b.lines?.some(l=>l.running));
      return line('plot:'+j,tile('map'),plot.name,details,active?tag('En activité'):I('right'));
    }).join('');
    return modal(p.name||'Entreprise',line('player:'+id,ava(p.avatar||0),p.username,family)+(list||empty('Aucune parcelle'))+(buildings?.length?buildingSummary(profile,buildings):''));
  }
  const metrics=showTreasury(p)?'<div class="two">'+kpi('Ducats',coin()+' '+num(p.cash_cents/100,2))+kpi('Jetons d’Empire',coin(true)+' '+num(p.tokens))+
    kpi('Énergie',num(profile.energy/1000)+(profile.energy_capacity?' / '+num(profile.energy_capacity/1000):''))+kpi('Expérience',num(p.xp)+' XP')+'</div>':'';
  const labels=['Aperçu',...(moderator()?[]:['Inventaire','Historique']),...(allow('moderation')?['Modération',...(profile.account?['Compte']:[])]:[])];
  const body=[
    metrics+line('company:'+id,tile('office'),p.name||'Entreprise non fondée',num(p.parcels)+(Number(p.parcels)>1?' parcelles':' parcelle')+(family?' · '+family:''))+
      '<div class="cardactions">'+adjust+gift+message+'</div>',
    ...(moderator()?[]:[
      `<h3>Stock commun · ${num(sum(stock,x=>x[1]))}${capacity!=null?' / '+num(capacity):''}</h3>`+
      table(['Produit','Quantité'],stock.map(([k,n])=>['',esc(dict(products)[k]||k),num(n)]))+
      table(['Employé','Rang','Formation'],(employees||[]).map(e=>['',esc(e.name),esc(e.rarity||e.rank),e.train_level??1]))+
      '<h3>Skins de parcelle</h3>'+(profile.skins?.length?table(['Skin','État'],profile.skins.map(x=>['',esc(x.name),x.worn?'Utilisé':'Acheté'])):'<p>Aucun</p>')+
      '<div class="cardactions">'+gift+'</div>',
      '<p>Compte créé le '+time(p.created_at)+'</p>'+table(['Date','Action','Heure du monde'],history.map(e=>['',time(e.created_at),esc(gameEventLabel(e.kind)),e.tick]))
    ]),
    '<div class="pad">Compte · '+(p.status==='ban'?'Banni':p.status==='suspend'?'Suspendu':'Actif')+'<br>Tchat · '+(p.status==='mute'?'Restreint':'Autorisé')+'</div><div class="cardactions">'+mod+message+'</div>',
    ...(profile.account?[accountPanel(p,canAct)]:[])
  ];
  modal('Fiche joueur',`<div class="between"><div class="row">${ava(p.avatar||0)}<div><h2>${esc(p.username)}</h2><small>#${id} · ${region?esc(region)+' · ':''}Niv. ${p.level}</small></div></div>${tag(statusPlayer(p))}</div>`+
    tab(labels,i,'profile')+body[i],true);
}
function adjustment(compensation){
  const p=profile.user;
  const kinds=['ducats','tokens',...(profile.energy_capacity?['energy']:[])].filter(allow);
  const currencies=Object.fromEntries(kinds.map(k=>[k,titleFor(k)]));
  modal('Ajuster le solde',form(`<div class="wide note">${compensation?'Compensation de '+esc(compensation)+'<br>':''}${esc(p.username)} · #${p.id} · ${esc(me.world)} · ${moneyD(p.cash_cents)} · ${num(p.tokens)} JE${profile.energy_capacity?' · '+short(profile.energy/1000)+' / '+num(profile.energy_capacity/1000)+' d’énergie':''}</div>`+
    choose('currency','Solde','',{'':'Choisir…',...currencies})+choose('direction','Sens','',{'':'Choisir…',credit:'Ajouter',debit:'Retirer'})+F('amount','Montant positif',1,.01,1e10,.01),'Vérifier'),false,d=>{
      if(!d.currency||!d.direction)throw Error('Choisis le solde et le sens.');
      const [scale,expected]={ducats:[100,p.cash_cents],tokens:[1,p.tokens],energy:[1000,profile.energy]}[d.currency];
      return review({category:'adjust',item:p.id,version:0,value:{...d,amount:scale===1?d.amount:Math.round(d.amount*scale),expected,compensation}});
    });
}
function market(){
  const products=dict(data.products),prices=dict(data.products,x=>x.base_price_cents);
  const offers=data.listings.filter(x=>match([x.username,x.id,products[x.product],x.employee.name])&&(!filter||filter===(x.product?'Marchandises':'Employés')));
  const sales=data.sales.filter(s=>match([s.listing_id,s.buyer,s.seller]));
  return head('Consulte les annonces du monde et les ventes conclues.',(allow('economy')?B('go:3','Régler les commissions','cash'):'')+icon('export','export','Exporter'))+
    stats([['En vente',data.listings.length],['Ventes conclues',data.sales.length],['Volume échangé',moneyD(sum(data.sales,s=>s.gross))],['Commission vendeur',data.seller==null?'—':num(data.seller/100,2)+' %']])+
    panel('',tools('Produit, vendeur ou n°…',sub?[]:['Tous les types','Marchandises','Employés'],tab(['Annonces','Ventes']))+
    (sub?pages(sales,l=>table(['Annonce','Acheteur','Vendeur','Quantité','Brut','Net'],l.map(x=>['sale:'+data.sales.indexOf(x),x.listing_id,x.buyer,x.seller,x.qty,moneyD(x.gross),moneyD(x.gross-x.seller_fee)]))):
    pages(offers,l=>table(['Produit','Vendeur','Quantité','Prix / u.','Écart au cours','Statut',''],l.map(x=>{
      const price=prices[x.product];
      return ['listing:'+data.listings.indexOf(x),esc(products[x.product]||x.employee.name),allow('players')?who({n:x.username,pic:x.avatar||0,id:x.account}):esc(x.username),x.qty+' / '+x.qty0,moneyD(x.unit_cents),price?num((x.unit_cents/price-1)*100,1)+' %':'—',tag('En vente'),I('right')];
    })))));
}
const actionTitles={'account.username':'Pseudo modifié','account.company':'Compagnie renommée','account.logout':'Sessions fermées','account.link':'Lien envoyé','purchases.off':'Achats coupés','purchases.refund':'Remboursement','purchases.refunded':'Remboursement fait','purchases.refund_refused':'Rétractation refusée','purchases.retry':'Achat relancé','purchases.flag':'Signalement classé','requests.answer':'Réponse à une demande','requests.export':'Données exportées','messages.remove':'Message retiré','messages.restore':'Message rétabli','owner.init':'Premier accès','owner.recover':'Réinitialisation du propriétaire','mfa.enroll':'Double authentification activée','mfa.recovery':'Code de secours utilisé','team.invite':'Invitation','team.reissue':'Invitation renouvelée','team.revoke':'Accès retiré','team.disconnect':'Fermeture de sessions','team.edit':'Délégation modifiée','invite.decline':'Invitation refusée','rewards.deliver':'Distribution','news.deliver':'Envoi','verify':'Connexion','logout':'Déconnexion','reauth':'Réauthentification','export':'Export','schedule':'Calendrier','refusal':'Refus','ok':'Réussi','denied':'Refusé','restored':'Restauré'};
const actionLabel=k=>actionTitles[k]||(k?.startsWith('access.')?'Tentative refusée':titleFor(k));
function historyPage(){
  const fields=Object.entries({start:'Du (UTC)',end:'Au (exclu, UTC)',author:'Auteur'}).map(([k,t])=>fld(k,t,logFilters[k]||'',k==='start'||k==='end'?'date':'text','optional')).join('');
  const options=Object.fromEntries([...new Set([...sections,'adjust','grant','daily',...Object.keys(actionTitles),...data.rows.map(x=>x.action)])].filter(k=>!['ok','denied','restored'].includes(k)).map(k=>[k,actionLabel(k)]));
  const controls=`<form id="filters"><div class="tools"><input type="search" aria-label="Recherche dans le journal" name="search" value="${esc(logFilters.search||'')}" placeholder="Action, motif, cible ou référence…">
    ${choose('category','',logFilters.category||'',{'':'Toutes les rubriques',...options})}
    <button class="btn main">Filtrer</button>${B('filters','Filtres','search','btn compact')}</div>
    <div id="moreFilters" class="tools" ${logFilters.start||logFilters.end||logFilters.author||logFilters.result?'':'hidden'}>${fields}
    ${choose('result','Résultat',logFilters.result||'',{'':'Tous',ok:'Réussi',restored:'Restauré',pending:'En attente',denied:'Accès refusé',refused:'Décision négative'})}
    ${fld('world','Monde',me.world,'text','readonly')}${B('clearFilters','Effacer')}</div></form>`;
  return head(allow('history')?'Journal administratif · '+esc(me.world):'Mes interventions · '+esc(me.world),B('export','Exporter','export'))+
    panel('',controls+pages(data.rows,l=>table(['Date','Auteur','Rubrique','Action','Résultat',''],l.map(x=>['log:'+data.rows.indexOf(x),ts(x.at),esc(x.username||'Système'),tag(actionLabel(x.action),'blue'),esc(x.reason||('Compte #'+x.target)),tag(actionLabel(x.result),x.result==='denied'?'red':'green'),I('right')]))));
}
function logDetail(r,i){
  const who=r.username||'Système';
  const details=table(['Champ','Valeur'],[['Monde',me.world],['Date',time(r.at)],['Auteur',who+(r.author?' · #'+r.author:'')],['Cible',r.target],['Motif',r.reason||'—'],['Décision',actionLabel(r.result)],['Approbateur',r.reviewer?'#'+r.reviewer:'—'],['Référence',r.reference]].map(([k,v])=>['',k,esc(v)]));
  const button=r.action==='adjust'&&r.result==='ok'&&allow(r.effect?.value?.currency)?B('compensate:'+i,'Mouvement compensatoire'):'';
  const change=r.action==='adjust'&&r.effect?.value?diff({proposed:r.effect.value,before:r.prior,after:r.effect.after},'adjust',r.target):
    (r.prior!=null||r.effect!=null?table(['Avant','Après'],[['',detail(r.prior),detail(r.effect)]]):'');
  modal(actionLabel(r.action),details+change+button,true);
}
function buildingSummary(p,list=[]){
  const names=dict(p.sites);
  return table(['Bâtiment','Niveau','Lignes','État'],list.map(b=>{
    const orders=(b.lines||[]).flatMap(l=>l.queue||[]);
    const state=b.upgrade_left?'Travaux en cours':orders.length?(b.lines.some(l=>l.running)?'Production':'En pause'):'Disponible';
    return ['plot:'+p.parcels.findIndex(x=>x.parcel_id===b.parcel_id),esc(names[b.type]||b.type),b.level,b.lines?.length||0,state];
  }));
}
function plotInfo(plot){
  if(!plot)return;
  const details=profile.parcel_development?.[plot.parcel_id],names=dict(profile.sites),services={management:'Gestion',logistics:'Logistique',warehouse:'Entrepôt'};
  const serviceRows=Object.entries(details?.services||{}).map(([k,v])=>['',esc(services[k]||k),v.level,v.upgrade_left?'Travaux':'En service']);
  const list=(profile.buildings||[]).filter(b=>b.parcel_id===plot.parcel_id);
  const production=list.flatMap(b=>(b.lines||[]).map((l,i)=>['',esc(names[b.type]||b.type),i+1,l.running?'Active':l.queue?.length?'En pause':'Disponible',num(l.queue?.length||0),num(sum(l.queue||[],o=>o.left))]));
  modal(plot.name,`<p>Parcelle n° ${plot.parcel_id} · ${esc(profile.regionNames?.[plot.region]||plot.region)} · Niveau ${details?.level||1}</p><h3>Services locaux</h3>${table(['Service','Niveau','État'],serviceRows)}
    <h3>Production</h3>${table(['Bâtiment','Ligne','État','Commandes','Restant'],production)}${B('company:'+profile.user.id,'Entreprise','left')}`,true);
}
const gameEvents={
  AdminNotice:'Notification administrative',AdministrationChanged:'Intervention administrative',RulesPublished:'Publication de règles',
  AvatarChanged:'Changement de portrait',BuildingBuilt:'Construction',BuildingUpgraded:'Amélioration terminée',
  CashChanged:'Mouvement de ducats',CheckedIn:'Connexion',DailyClaimed:'Récompense quotidienne reçue',
  DealDelivered:'Livraison d’un contrat',DealEnded:'Fin de contrat',DealSkipped:'Livraison reportée',DealUpdated:'Mise à jour de contrat',
  EmployeeAssigned:'Affectation d’un employé',EmployeeDismissed:'Départ d’un employé',EmployeeHired:'Embauche',
  EmployeeReleased:'Employé rendu au bureau',EmployeeRehired:'Employé repris au bureau',
  GameReset:'Réinitialisation de partie',JuniorRecruited:'Recrutement de débutant',LandAuctionsChanged:'Actualisation des enchères',
  LandBidPlaced:'Enchère déposée',LandBidReleased:'Enchère libérée',LevelUp:'Montée de niveau',
  ListingBought:'Achat au marché',ListingCancelled:'Retrait du marché',ListingCreated:'Mise en vente',ListingExpired:'Annonce expirée',
  ListingRelisted:'Remise en vente',ListingSold:'Vente au marché',ManagerAssigned:'Affectation d’un manager',
  MarketTick:'Actualisation du marché',MissionClaimed:'Récompense de mission reçue',ParcelAcquired:'Achat de parcelle',
  ParcelCeded:'Cession de parcelle',ParcelOwnerChanged:'Changement de propriétaire',ParcelUpgraded:'Amélioration de parcelle',
  PremiumOfferBought:'Achat en boutique',PurchaseCredited:'Achat en euros livré',ProductSold:'Vente de marchandises',ProductionDone:'Production terminée',
  ProductionOrderDone:'Commande terminée',ProductionQueued:'Commande programmée',PublicListingRemoved:'Retrait d’annonce',
  PublicListingUpserted:'Mise à jour d’annonce',RecruitRevealSeen:'Présentation d’une recrue',RecruitmentRenewed:'Nouvelles recrues',
  RemoteSynced:'Synchronisation',RenameSociety:'Changement de nom d’entreprise',SaleCancelled:'Vente annulée',
  SaleDone:'Vente conclue',SaleStarted:'Vente démarrée',SocietyFounded:'Création d’entreprise',
  SocietyRenamed:'Changement de nom d’entreprise',TaskAccelerated:'Accélération',TrainingDone:'Formation terminée',
  TrainingStarted:'Formation démarrée',UpgradeStarted:'Amélioration démarrée',WagesPaid:'Versement des salaires',XpGained:'Gain d’expérience'
};
const gameEventLabel=code=>gameEvents[code]||'Autre activité du monde';
