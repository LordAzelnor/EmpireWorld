"use strict";
let teamSelection,staffList=[],returnEditor=null;
const jobNames={cadence:'Cadence',energy:'Économie d’énergie'};
function staffPage(){
  const {families,traits}=data.base,groups=dict(families);
  staffList=[...itemsOf(),...data.employees];
  const rows=staffList.filter(x=>(!sub||(sub===1?!x.company:!!x.company))&&match([x.name,x.rank,groups[x.family],x.company||'Modèle',x.trait])&&(!filter||groups[x.family]===filter));
  return head('Crée un modèle à offrir ou consulte les employés des joueurs.',action('hire','Créer un employé'))+
    panel('',tools('Nom, rang ou joueur…',['Tous les métiers',...Object.values(groups)],tab(['Tous','Modèles','Chez les joueurs']))+
    pages(rows,l=>table(['Employé','Métier','Rang','Trait','Bonus métier','Salaire / j',''],l.map(x=>{
      const i=staffList.indexOf(x),t=x.talent||x,pair=traits.ranks[x.rank]?.[x.pair]||[t.job_pct,t.trait_pct];
      return ['employee:'+i,`<div class="row">${ava(x.portrait||0,true)}<div><b>${esc(x.name)}</b><br>${x.company?'<small>'+esc(x.company)+'</small>':tag(x.archived?'Archivé':'Modèle','purple')}</div></div>`,esc(groups[x.family]),tag(x.rank,'gold'),esc(traits.traits[t.trait]?.name||'—')+' · '+(pair[1]||0)+' %',esc(jobNames[t.job]||'—')+' · '+(pair[0]||0)+' %',x.wage?moneyD(x.wage):'Selon contrat',(!x.company&&!x.archived&&allow('rewards')?B('offerPerson:'+i,'Offrir','gift','btn compact'):'')+icon('employee:'+i,'edit','Fiche')];
    }))));
}
function randomIdentity(b){
  const pool=b.employees,portrait=pickOne(arr(100,i=>i)),gender=pool.portraits.female.includes(portrait)?'female':'male';
  return {portrait,name:pickOne(pool.first_name_gender[gender])+' '+pickOne(pool.last_names)};
}
async function employee(x,nested=false,base=null){
  if(x?.company)return modal(x.name,`<div class="empBanner">${ava(x.portrait||0,true)}<h2>${esc(x.name)} · ${esc(x.rank)}</h2></div>`+detail(x));
  const b=base||(nested?(await request('data/staff')).base:data.base);
  const model=x||{...randomIdentity(b),id:randomKey(),rank:'E',family:b.families[0].id,wage:305,trait:'economical',job:'cadence',pair:0};
  const traits=b.traits;
  function paint(m){
    modal(x?'Modifier un modèle':'Créer un employé',form(`<div class="wide empBanner">
        <button class="face" type="button" id="face" aria-label="Choisir le portrait" data-a="portraits"></button>
        <div class="grow"><h2 id="crewName"></h2><small>Modèle disponible dans les récompenses quotidiennes</small>
          <div class="wrap">${B('portraits','Changer de portrait','','link')+B('generate','Générer une identité','','link')}</div>
        </div></div><div class="wide" hidden id="faceGrid"></div>
      ${fld('name','Nom complet',m.name)}<input type="hidden" name="portrait" value="${Number(m.portrait)}">
      ${choose('family','Spécialité',m.family,dict(b.families))}${fld('rank','Rang',m.rank,Object.keys(traits.ranks))}
      ${F('wage','Salaire de base (D / j)',m.wage/100,.01,1e7,.01)}${choose('trait','Trait',m.trait,Object.fromEntries(Object.entries(traits.traits).map(([k,v])=>[k,v.name])))}
      ${choose('job','Bonus métier',m.job,jobNames)}<div id="pairs" class="wide"></div><div class="wide pad"><div id="employeePreview"></div><small id="applicable"></small></div>${fld('archived','Archiver le modèle',m.archived,'check')}${x&&!x.archived&&allow('rewards')?B('offerPerson:'+staffList.indexOf(x),'Offrir ce modèle','gift'):''}`,'Vérifier le modèle',nested?'returnGifts':'close'),true,async d=>{
        const value={...d,portrait:Number(d.portrait),pair:+d.pair,wage:Math.round(d.wage*100)};
        if(nested)returnEditor={editing,editorBase,item:model.id};
        await review({category:'staff',item:model.id,version:nested?0:version(model.id),value},()=>paint({...m,...value}));
      });
    const f=$('dialog form');
    const sync=()=>{
      const sel=f.elements,allowed=traits.ranks[sel.rank.value];
      const i=+(sel.pair?.value??m.pair);
      if(sel.family.value==='commerce')sel.job.value='cadence';
      sel.job.options[1].disabled=sel.family.value==='commerce';
      $('#pairs').innerHTML=choose('pair','Métier + trait',i,Object.fromEntries(allowed.map(([a,b],n)=>[n,a+' % + '+b+' %'])));
      const v=values(f),pair=allowed[+v.pair],trait=traits.traits[v.trait];
      $('#face').innerHTML=ava(Number(v.portrait),true);
      $('#crewName').textContent=v.name;
      $('#employeePreview').innerHTML=`<div class="wrap">${tag('Rang '+v.rank,'gold')} ${esc(jobNames[v.job])} +${pair[0]} % · ${esc(trait.name)} +${pair[1]} %</div>`;
      $('#applicable').textContent='Métier actif sur affectation compatible. Trait applicable à '+(trait.families.map(k=>dict(b.families)[k]).join(', ')||'son salaire')+'. Plafond cumulé '+traits.max_percent+' %.';
    };
    f.oninput=sync;sync();
    employeeEditor=(a,v)=>{
      if(a==='portraits'){$('#faceGrid').hidden=!$('#faceGrid').hidden;$('#faceGrid').innerHTML='<div class="wrap">'+arr(100,i=>B('portrait:'+i,ava(i,true),'','ico')).join('')+'</div>';return;}
      if(a==='generate'){const z=randomIdentity(b);f.elements.name.value=z.name;f.elements.portrait.value=z.portrait;}
      else f.elements.portrait.value=v;
      $('#faceGrid').hidden=true;
      sync();
    };
  }
  paint(model);
}
function configPage(){
  const x=activeValue('world');
  return head('Les changements concernent le monde '+esc(me.world)+' uniquement.')+`<div class="two">${panel('Monde · '+(me.name||me.world),`<form class="form" id="config">${fld('name','Nom du monde',x.name,'text','','wide')}${fld('join','Accepter les inscriptions',x.join,'check','','wide')}${fld('chat','Activer le tchat général',x.chat,'check','','wide')}${fld('maintenance','Mode maintenance',x.maintenance,'check','','wide')}<label class="wide">Message de maintenance<textarea name="message" maxlength="400">${esc(x.message)}</textarea></label>${fld('min_client','Version minimale du jeu (0 : aucune)',x.min_client??0,'number','min="0"','wide')}<small class="wide">Le numéro est le dernier nombre de la version : 184 pour v0.1.184. Une application plus ancienne doit se mettre à jour pour entrer. Vérifie d’abord que cette version est disponible sur Google Play.</small><div class="fn wide"><button class="btn main">Enregistrer</button></div></form>`)}<div class="stack">${panel('Accès administrateur',line('about',ava(me.actor.avatar||0),me.actor.username,titleFor(me.actor.role))+line('go:15',tile('users'),'Équipe','Gérer les accès'))}${panel('Versions',versionList(),B('worldOrigin','Référence','clock'))}</div></div>`;
}
const sanctionNames={warn:'Avertir',mute:'Restreindre le tchat',suspend:'Suspendre',ban:'Bannir',lift:'Lever la restriction'};
function moderation(){
  const open=data.reports.filter(x=>!x.resolution),list=sub?data.reports.filter(x=>x.resolution):open;
  const sanctions=data.records.filter(r=>!['lift','warn'].includes(r.value.action)&&(!r.value.end||Date.parse(r.value.end)>Date.now()));
  const title=head('Traite les signalements et les restrictions de ce monde.',B('manualSanction','Intervenir','shield','btn main'));
  const controls=tools('',[],tab(['En attente ('+open.length+')','Traités','Sanctions actives']));
  const lines=pages(sub===2?sanctions:list,l=>l.map(r=>sub===2?
    line('sanction:'+r.item,tile('shield'),'#'+r.item+' · '+sanctionNames[r.value.action],r.value.message+' · '+time(r.value.end)):
    line('report:'+data.reports.indexOf(r),r.avatar!=null?ava(r.avatar):tile('shield'),r.reason,r.username+' · '+ts(r.created_at),tag(r.resolution?'Traité':'En attente'))).join('')||empty());
  return title+controls+panel('',lines);
}
async function sanction(account,report){
  const state=page===11?data:await request('data/moderation');
  modal('Modération',form((report?`<div class="wide note">${esc(report.reason)}<br>${esc(report.evidence)} ${esc(report.resolution)}</div>`:'')+fld('account','Identifiant du joueur',account||'','text',account?'readonly':'')+
    choose('action','Décision','warn',sanctionNames)+fld('end','Échéance UTC (restriction, suspension)','','datetime-local','optional','wide')+
    fld('message','Message au joueur et voie de recours','','area','','wide'),'Vérifier'),false,d=>review({category:'moderation',item:d.account,version:version(d.account,'moderation',state),value:{action:d.action,message:d.message,end:utc(d.end),report:report?.resolution?null:report?.id}}));
}
function teamPage(){
  const list=data.members.filter(m=>m.role!=='owner'&&match([m.id,m.username,labels[m.role],labels[m.status]])),o=data.members.find(m=>m.role==='owner');
  return head('Seul le propriétaire peut inviter un membre, changer ses droits ou retirer son accès.',action('teamForm','Ajouter un administrateur'))+
  stats([['Propriétaire',esc(o.username)],['Membres actifs',data.members.filter(m=>m.role!=='owner'&&m.status==='active').length],['Invitations',data.members.filter(m=>m.status==='invited').length],['Double authentification','Obligatoire']])+
  panel('Accès au monde',tools('Pseudo, rôle ou statut…')+`<div class="teamOwner row">${ava(o.avatar||0)}<div class="grow"><b>${esc(o.username)} · toi</b><br><small>Propriétaire unique · tous les droits</small></div>${B('bell',pending().length+' à valider','bell','link')}${tag('Protégé','gold')}${I('lock')}</div>`+
    pages(list,rows=>rows.map(m=>{
      const i=data.members.indexOf(m);
      return `<div class="teamRow"><div class="row">${ava(m.avatar||0)}<div><b>${esc(m.username)}</b><br><small>${labels[m.role]} · #${m.id}</small></div></div>${tag(labels[m.status])}<small>${num(m.sessions)} session(s) · ${m.enrolled?'MFA active':'MFA à activer'}<br>${time(m.last_seen||m.expires_at)}</small><div class="wrap">${B('teamEdit:'+i,m.status==='invited'?'Réémettre':m.status==='revoked'?'Réinviter':'Droits','edit','btn compact')}${icon('teamLogs:'+i,'clock','Historique')}${m.status==='active'?B('disconnect:'+i,'Déconnecter','','btn compact'):''}${m.status!=='revoked'?B('revoke:'+i,'Retirer','','btn danger compact'):''}</div></div>`;
    }).join('')||empty('Aucun autre membre.')))+panel('Plafonds consommés · remise à zéro à 00 h UTC',table(['Identifiant','Solde','Montant'],data.budgets.map(b=>['',b.author,titleFor(b.currency),wealth(b.currency,b.spent)])));
}
function teamForm(m){
  teamSelection=m?.id||'';
  const role=m?.role||'admin';
  modal(m?'Droits de '+m.username:'Ajouter un administrateur',form(
    (m?`<div class="wide row">${ava(m.avatar||0)}<b>${esc(m.username)} · #${m.id}</b></div>`:fld('member','Rechercher un joueur','','search','','wide')+'<div class="wide" id="teamFind"></div>')+
    choose('role','Rôle',role,Object.fromEntries(Object.keys(me.roles).map(k=>[k,labels[k]])))+fld('world','Monde',me.world,'text','readonly')+
    '<div id="teamRights" class="wide"></div>'+F('ducats','Plafond quotidien (D)',(m?.limits.ducats||0)/100,0,1e10,.01)+F('tokens','Plafond quotidien (JE)',m?.limits.tokens||0,0,1e10)+F('energy','Plafond quotidien (points d’énergie)',(m?.limits.energy||0)/1000,0,1e10,.01)+
    fld('approval','Accord du propriétaire pour les opérations sensibles',m?.approval!==false,'check','','wide')+
    fld('reason','Motif','','text','minlength="3"','wide'),m?.status==='active'?'Enregistrer':'Envoyer l’invitation'),true,d=>{
    if(!teamSelection)throw Error('Choisis un joueur dans les résultats.');
    return sensitive('team',{account:teamSelection,action:m?.status==='active'?'edit':m?.status==='invited'?'reissue':'invite',role:d.role,permissions:Object.keys(d).filter(k=>k.startsWith('p-')&&d[k]).map(k=>k.slice(2)),limits:{ducats:Math.round(d.ducats*100),tokens:d.tokens,energy:Math.round(d.energy*1000)},approval:d.approval,reason:d.reason});
  });
  const f=$('dialog form').elements;
  const rights=()=>{
    const r=me.roles[f.role.value];
    for(const currency of ['ducats','tokens','energy']){
      f[currency].disabled=!r.options.includes(currency);
      if(f[currency].disabled)f[currency].value=0;
    }
    $('#teamRights').innerHTML=[...new Set(Object.values(me.roles).flatMap(x=>[...x.defaults,...x.options]))].map(k=>fld('p-'+k,k==='production'?'Recettes de production':titleFor(k),(m?.role===f.role.value?m.permissions:r.defaults).includes(k),'check',[...r.defaults,...r.options].includes(k)?'':'disabled')).join('');
  };
  rights();f.role.onchange=rights;
  if(f.member)f.member.oninput=async()=>{
    teamSelection='';const s=f.member.value;
    try{const r=await request('data/players?search='+encodeURIComponent(s));if(f.member.value===s)$('#teamFind').innerHTML=r.users.slice(0,12).map(x=>B('member:'+x.id,ava(x.avatar||0)+esc(x.username)+' · #'+x.id,'','line')).join('')||empty();}catch(e){errorUI(e);}
  };
}
async function notifications(){
  const reports=allow('moderation')?(await request('data/moderation')).reports.filter(r=>!r.resolution):[];
  const demands=allow('requests')?(await request('data/requests')).requests.filter(r=>!r.completed_at).length:0;
  const buys=allow('purchases')?await request('data/purchases'):null,late=buys?buys.purchases.filter(toHandle).length+buys.flags.filter(f=>!f.resolved_at).length:0;
  const items=(demands?line('go:18',tile('bell'),'Demandes de joueurs',num(demands)+' en attente'):'')+(late?line('go:17',tile('coin'),'Achats à traiter',num(late)+' en attente'):'')+reports.map(r=>line('reported:'+r.id,tile('shield','red'),r.reason,r.username+' · '+ts(r.created_at))).join('')+
    me.requests.map((x,i)=>line('request:'+i,tile('clock'),titleFor(x.category)+(x.item?' · '+x.item:''),x.username+' · '+time(x.created_at),tag(titleFor(x.state)))).join('')+
    (allow('events')?line('agenda',tile('date'),'Calendrier','Consulter les prochaines publications'):'');
  modal('Notifications',items||empty('Aucune demande en attente.'));
}
function requestDetail(i){
  const x=me.requests[i],eligible=allow('approve')&&x.state==='pending';
  if(!x.info)return modal(titleFor(x.category)+' · '+titleFor(x.state),'<p>Détail réservé à une habilitation active.</p>');
  const text=`<div class="wide"><p>${esc(x.username)} · ${time(x.created_at)} · ${esc(me.world)} · ${esc(x.item)}</p><p>${esc(x.reason)} · ${esc(x.decision||'')}</p>${diff(x.info,x.category,x.item)}</div>`;
  modal(titleFor(x.category)+' · '+titleFor(x.state),eligible?form(text+choose('choice','Décision','refuse',{refuse:'Refuser',yes:'Approuver'})+fld('reason','Motif'),'Confirmer'):text,true,d=>sensitive('decision',{id:x.id,digest:x.digest,approve:d.choice==='yes',reason:d.reason}));
}
