"use strict";
// Ventes et droits : achats, demandes des joueurs, réglages de vente, textes légaux, messages, état du service.
const euros=c=>num(c/100,2)+' €';
const purchaseStates={created:['En attente de paiement','gold'],expired:['Abandonné','mut'],failed:['Échoué','mut'],paid:['À livrer','gold'],credited:['Livré','green'],refund_requested:['Rétractation à traiter','red'],refunding:['Remboursement en cours','gold'],refunded:['Remboursé','blue'],disputed:['Litige','red']};
const channelNames={stripe:'Stripe · web',google:'Google Play'},refundReasons={withdrawal:'Rétractation',admin:'Décision de l’éditeur',country:'Pays hors de la zone de vente',already_bought:'Offre déjà achetée une fois'};
const lotNames={opening:'Solde d’avant les achats',gift:'Donnés',purchase:'Achetés'},requestKinds={access:'Accès aux données',rectification:'Rectification',erasure:'Suppression du compte'};
const stateTag=p=>p.claim?tag('À reprendre','red'):p.refund_manual&&p.state==='refunding'?tag('À rembourser à la main','red'):p.blocked&&p.state==='paid'?tag('Équipe complète','gold'):tag(...(purchaseStates[p.state]||[p.state]));
const toHandle=p=>p.state==='refund_requested'||p.state==='refunding'||p.state==='paid'||p.claim;
const why=(label='Motif')=>fld('reason',label,'','text','minlength="3"','wide');
Object.assign(changeNames,{open:'Vente ouverte',countries:'Pays de vente',testers:'Comptes testeurs',published:'Textes publiés'});
let purchaseList=[];
function purchasesPage(){
  const {purchases:all,flags}=data,open=flags.filter(f=>!f.resolved_at),todo=all.filter(toHandle);
  const list=(sub===1?todo:all).filter(p=>match([p.username,p.account,p.name,p.id,p.payment,p.reference])&&(!filter||purchaseStates[p.state][0]===filter));
  const done=all.filter(p=>p.credited_at&&!p.test===data.live);
  purchaseList=all;
  return head('Achats en euros, remboursements et comptes signalés.'+(data.live?'':' Ce serveur est en mode test.'),B('go:19','Réglages de vente','gear')+B('export','Exporter','export'))+
    stats([['Achats livrés',done.length],['Encaissé',euros(sum(done,p=>p.price_cents))],['Remboursé',euros(sum(done.filter(p=>['refunding','refunded'].includes(p.state)),p=>p.refund_cents||0))],['À traiter',todo.length+open.length]])+
    panel('',tools(sub===2?'':'Joueur, offre ou référence…',sub===2?[]:['Tous les états',...Object.values(purchaseStates).map(x=>x[0])],tab(['Tous','À traiter ('+todo.length+')','Comptes signalés ('+open.length+')']))+
    (sub===2?pages(flags,l=>l.map(f=>line('flag:'+flags.indexOf(f),f.avatar!=null?ava(f.avatar):tile('shield','red'),f.username+' · '+f.detail,ts(f.at)+(f.resolution?' · '+f.resolution:''),tag(f.resolved_at?'Traité':'En attente'))).join('')||empty('Aucun compte signalé.')):
    pages(list,l=>table(['Date','Joueur','Offre','Prix','État',''],l.map(p=>['purchase:'+all.indexOf(p),ts(p.created_at),who({n:p.username,pic:p.avatar||0,id:p.account}),esc(p.name)+'<br><small>'+channelNames[p.channel]+(p.test?' · essai':'')+'</small>',euros(p.price_cents),stateTag(p),I('right')])))));
}
function purchaseDetail(p){
  if(!p)return;
  const facts=[['Joueur',p.username+' · #'+p.account],['Contenu',p.rewards.map(r=>num(r.qty)+' '+({tokens:'jetons',ducats:'ducats',recruit:'employé rang '+r.allowed?.join(', ')}[r.type]??r.type)).join(' + ')],['Prix payé',euros(p.price_cents)],['Paiement',channelNames[p.channel]+(p.test?' · essai':'')],['Pays',p.country||'—'],
    ['Commandé',time(p.created_at)],['Payé',time(p.paid_at)],['Livré',time(p.credited_at)],...(p.channel==='google'?[['Consommé',time(p.consumed_at)]]:[]),['Livraison immédiate demandée',time(p.immediate_at)],['Conditions acceptées',p.terms_version],
    ['Jetons restants',p.tokens?num(p.left_qty)+' sur '+num(p.tokens):'—'],...(p.refund_cents!=null?[['Remboursement',euros(p.refund_cents)+' · '+(refundReasons[p.refund_reason]||'Prestataire')+' · '+time(p.refund_at)]]:[]),
    ['Référence',p.id],['Référence du prestataire',p.payment||'—'],...(p.last_error?[['Dernière erreur',p.last_error+' · '+p.attempts+' essai(s)']]:[]),...(p.blocked&&p.state==='paid'?[['En attente',({employee_cap_reached:'Équipe complète',warehouse_full:'Entrepôt plein'})[p.blocked]||p.blocked]]:[])];
  const i=purchaseList.indexOf(p),manual=p.refund_manual&&p.state==='refunding';
  const actions=[!p.claim&&['paid','credited','refund_requested'].includes(p.state)?B('buyRefund:'+i,'Rembourser','cash','btn'+(p.state==='refund_requested'?' main':'')):'',p.state==='refund_requested'?B('buyRefuse:'+i,'Refuser la demande'):'',
    manual?B('buyDone:'+i,'Remboursement fait','check','btn main'):'',!manual&&(p.claim||['paid','refunding'].includes(p.state)||p.channel==='google'&&p.credited_at&&!p.consumed_at)?B('buyRetry:'+i,'Relancer','clock'):'',B('player:'+p.account,'Fiche du joueur','users')].join('');
  modal(p.name+' · '+euros(p.price_cents),`<div class="between">${stateTag(p)}</div>`+(manual?`<p class="note">Google Play n’accepte par son service qu’un remboursement intégral. Rembourse ${euros(p.refund_cents)} dans la Play Console (commande ${esc(p.payment)}), puis marque-le comme fait.</p>`:'')+
    (p.state==='refund_requested'?'<p class="note">Cette offre contient autre chose que des jetons : fixe le montant. Réponse due dans les 14 jours suivant la demande du '+time(p.refund_at)+'.</p>':'')+
    table(['Information','Valeur'],facts.map(([k,v])=>['',k,esc(v)]))+'<div class="fn">'+actions+'</div>',true);
}
function buyAction(a,i){
  const p=purchaseList[i],only=p.rewards.every(r=>r.type==='tokens');
  if(a==='buyRefund'){
    const share=!p.credited_at?p.price_cents:only?Math.round(p.price_cents*p.left_qty/p.tokens):null;
    return modal('Rembourser · '+p.name,form(`<div class="wide note">${esc(p.username)} · payé ${euros(p.price_cents)}.<br>Les ${num(p.left_qty)} jetons restants de cet achat sont repris. Le reste de la partie n’est pas touché.${share!=null?'<br>Part non utilisée : '+euros(share)+'.':''}${p.channel==='google'?'<br>Google Play : un montant partiel se rembourse à la main dans la Play Console.':''}</div>`+
      fld('euros','Montant remboursé (€)',share!=null?(share/100).toFixed(2):'','number',`min="0" max="${p.price_cents/100}" step="0.01"`,'wide')+why('Motif, envoyé au joueur'),'Rembourser'),false,d=>sensitive('act',{act:'refund',purchase:p.id,cents:Math.round(d.euros*100),reason:d.reason}));
  }
  const [title,text,act,label]={buyRefuse:['Refuser la demande','Ta réponse est envoyée par e-mail au joueur. Vérifie que le refus est légalement possible.','refund_drop','Réponse au joueur'],buyDone:['Remboursement fait','Confirme seulement après avoir remboursé '+euros(p.refund_cents||0)+' dans la Play Console.','refund_done','Motif ou référence'],buyRetry:['Relancer','L’étape en attente est reprise tout de suite. Rien n’est livré ni remboursé deux fois.','retry','Motif']}[a];
  modal(title,form(`<div class="wide note">${esc(text)}</div>`+why(label),'Confirmer'),false,d=>sensitive('act',{act,purchase:p.id,reason:d.reason}));
}
function flagDetail(f){
  modal('Compte signalé',line('player:'+f.account,ava(f.avatar||0),f.username,ts(f.at))+'<p class="pad">'+esc(f.detail)+'</p>'+(f.resolved_at?'<p class="pad">'+esc(f.resolution)+' · '+time(f.resolved_at)+'</p>':
    form(why('Décision prise'),'Classer')),false,d=>sensitive('act',{act:'flag',flag:f.id,reason:d.reason}));
}
function requestsPage(){
  const open=data.requests.filter(r=>!r.completed_at),list=(sub?data.requests.filter(r=>r.completed_at):open).filter(r=>match([r.username,r.address,requestKinds[r.kind],r.id]));
  return head('Accès, rectification et suppression demandés par les joueurs. Réponds dans le mois.')+
    panel('',tools('Joueur, adresse ou numéro…',[],tab(['En attente ('+open.length+')','Traitées']))+pages(list,l=>l.map(r=>{
      const days=Math.floor((Date.now()-Date.parse(r.created_at))/86400000);
      return line('demand:'+data.requests.indexOf(r),r.avatar!=null?ava(r.avatar):tile('users'),requestKinds[r.kind]+' · '+(r.username||'Compte supprimé')+(r.due_at?' · '+(r.waiting?'en attente':'le '+ts(r.due_at)):''),'N° '+r.id+' · '+ts(r.created_at)+(r.details?' · '+r.details:''),tag(r.completed_at?'Traitée':days?days+' j':'Aujourd’hui',r.completed_at?'green':days>=21?'red':'gold'));
    }).join('')||empty('Aucune demande.')));
}
function requestSheet(r){
  const info=(r.account?line('player:'+r.account,ava(r.avatar||0),r.username,r.address||'Aucune adresse'):'')+'<p class="pad">'+esc(r.details||'Aucune précision.')+'</p>'+
    (r.account?'<div class="cardactions">'+B('dataExport:'+r.account,'Télécharger les données du compte','export')+'</div>':'');
  if(r.completed_at)return modal(requestKinds[r.kind]+' · n° '+r.id,info+'<p class="pad">'+esc(r.answer||'')+'</p><p class="pad">'+time(r.completed_at)+'</p>');
  if(r.due_at)return modal(requestKinds[r.kind]+' · n° '+r.id,info+'<p class="note">'+(r.waiting==='paiement'?'La suppression attend la fin d’un paiement ou d’un remboursement. Traite-le dans Achats.':r.waiting?'La suppression attend le retrait de son accès à l’administration.':'Suppression automatique le '+time(r.due_at)+'.')+' Le joueur peut l’annuler lui-même jusque-là.</p>'+
    (Date.parse(r.due_at)>Date.now()?form(why(),'Annuler la suppression'):''),true,d=>sensitive('act',{act:'deletion_cancel',account:r.account,reason:d.reason}));
  modal(requestKinds[r.kind]+' · n° '+r.id,info+
    form('<label class="wide">Réponse envoyée par e-mail<textarea name="answer" rows="5" minlength="3" maxlength="4000" required></textarea></label>','Répondre et clore'),true,d=>sensitive('act',{act:'answer',request:r.id,answer:d.answer}));
}
function salesPage(){
  const v=activeValue('world'),missing=data.missing;
  const channel=(name,problem)=>line('noop',tile(problem?'close':'check',problem?'red':'green'),name,problem||'Configuré sur le serveur',tag(problem?'Absent':data.live?'Réel':'Test',problem?'mut':data.live?'green':'gold'));
  return head('La vente ouvre seulement quand rien ne manque. Les clés se saisissent sur le serveur, jamais ici.',B('go:17','Voir les achats','coin'))+`<div class="two">${panel('Vente en euros',`<form class="form" id="sales">${fld('open','Ouvrir la vente',v.open,'check','','wide')}
    ${fld('countries','Pays de vente (codes à deux lettres, séparés par une virgule)',v.countries.join(', '),'text','optional','wide')}${fld('testers','Comptes testeurs (identifiants, séparés par une virgule)',v.testers.join(', '),'text','optional','wide')}
    <small class="wide">La Belgique est exclue. Hors production, seuls les testeurs peuvent commander. Déclare aussi les pays dans la Play Console.</small><div class="fn wide"><button class="btn main">Vérifier</button></div></form>`)}
    <div class="stack">${panel('Ce qui manque',missing.length?missing.map(m=>`<p class="pad">${esc(m)}</p>`).join('')+(data.missing.some(m=>m.startsWith('Textes'))&&allow('legal')?B('go:20','Compléter les textes','edit'):''):'<p class="pad">Rien. La vente est ouverte'+(data.live?'':' aux testeurs')+'.</p>')}
    ${panel('Moyens de paiement',channel('Stripe · web',data.channels.stripe)+channel('Google Play',data.channels.google))}</div></div>`+
    panel('Offres en euros',table(['Offre','Identifiant du produit Google Play','Prix','Achats par compte'],data.offers.map(o=>['',esc(o.name),esc(o.id),euros(o.price),o.limit||'Sans limite'])),allow('shop')?B('go:4','Modifier','edit','link'):'')+panel('Versions',versionList());
}
function legalPage(){
  const v=activeValue('world');
  Object.assign(changeNames,Object.fromEntries(Object.entries(data.fields).map(([k,[t]])=>[k,t])));
  const long=['address','host','mediator','processors','transfers','vat'];
  return head('Brouillons à faire relire par un juriste avant publication. Ces champs remplissent les quatre textes.',tag(v.published?'Publiés':'Brouillons',v.published?'green':'gold'))+
    `<div class="two">${panel('Éditeur et conservation',`<form class="form" id="legal">${Object.entries(data.fields).map(([k,[t]])=>long.includes(k)||k.startsWith('keep_')?`<label class="wide">${esc(t)}<textarea name="${k}" rows="2" maxlength="1200">${esc(v[k])}</textarea></label>`:`<label>${esc(t)}<input name="${k}" value="${esc(v[k])}" maxlength="300"></label>`).join('')}
    ${fld('published','Publier les textes relus',v.published,'check','','wide')}<small class="wide">À la publication, chaque joueur doit accepter les conditions avant de reprendre sa partie. Ces informations deviennent publiques.</small><div class="fn wide"><button class="btn main">Vérifier</button></div></form>`)}
    <div class="stack">${panel('Textes publics',Object.entries(data.documents).map(([k,t])=>`<a class="line" target="_blank" rel="noopener" href="${esc(data.origin)}/v1/legal/${k}">${tile('globe')}<span class="grow"><b>${esc(t)}</b><small>${esc(data.origin)}/v1/legal/${k}</small></span>${I('right')}</a>`).join('')+`<p class="pad">Version ${esc(data.version)} · acceptée par ${num(data.accepted)} compte(s)</p>`)}
    ${panel('Page de suppression de compte','<p class="pad">Adresse à déclarer dans la Play Console :<br>'+esc(data.origin)+'/v1/account/ui/?action=supprimer</p>')}${data.missing.length?panel('À compléter','<p class="pad">'+esc(data.missing.join(', '))+'</p>'):''}${panel('Versions',versionList())}</div></div>`;
}
const alertNames={world:'Le monde n’avance plus',payments:'Paiement en échec',mail:'E-mails bloqués',backup:'Sauvegarde en retard'};
function statusPage(){
  const s=data,q=s.queue,p=s.pay,age=t=>t?Math.round((Date.now()-Date.parse(t))/3600000)+' h':'—';
  const row=(ok,name,text)=>line('noop',tile(ok?'check':'close',ok?'green':'red'),name,text,tag(ok?'Normal':'À voir',ok?'green':'red'));
  const backupOk=s.backup&&Date.now()-Date.parse(s.backup)<30*3600000;
  return head('Version '+esc(s.version)+' · '+esc(s.build)+' · démarré il y a '+num(s.uptime/3600,1)+' h',B('reload','Actualiser','clock'))+
    stats([['Heure du monde',num(s.tick)],['Joueurs en ligne',num(s.online)],['Comptes',num(s.db.accounts)],['Base de données',num(s.db.size/1048576,0)+' Mo']])+
    `<div class="two">${panel('Contrôles',row(s.moving,'Le monde avance',s.recovering?'Reprise en cours':s.late_minutes?'Retard de '+num(s.late_minutes)+' min':'À l’heure')+row(s.godot,'Moteur du jeu',s.godot?'Connecté':'Injoignable')+
      row(s.smtp&&!q.blocked_since,'E-mails',s.smtp?num(q.confirmations+q.resets+q.service)+' en file'+(q.blocked_since?' · bloqués depuis '+time(q.blocked_since):''):'Relais SMTP absent')+
      row(!p.failures&&!p.errors,'Paiements',num(p.waiting)+' à livrer · '+num(p.refunding)+' à rembourser · '+num(p.failures)+' notification(s) refusée(s) en 24 h')+
      row(backupOk,'Sauvegarde',s.backup_watched?'Dernière il y a '+age(s.backup):'Suivi non configuré sur ce serveur')+
      row(s.registry,'Registre des suppressions',s.registry?'Relu après une restauration':'DELETIONS_FILE absent : une restauration ferait revenir les comptes supprimés'))}
    ${panel('Alertes envoyées par e-mail',s.alerts.map(a=>`<p class="pad"><b>${esc(alertNames[a.kind]||a.kind)}</b> ${tag(a.closed_at?'Rétabli':'En cours',a.closed_at?'green':'red')}<br>${esc(a.detail)}<br><small>${time(a.opened_at)}${a.closed_at?' → '+time(a.closed_at):''}</small></p>`).join('')||empty('Aucune.'))}${panel('Notifications de paiement refusées',s.failures.map(f=>`<p class="pad"><b>${esc(channelNames[f.channel]||f.channel)}</b> · ${esc(f.reason)}<br><small>${time(f.at)}</small></p>`).join('')||empty('Aucune.'))}</div>`;
}
function messagesPage(){
  const list=data.messages.filter(m=>match([m.body,m.username])&&(!filter||(filter==='Retirés')===!!m.removed_at));
  return head('Tchat général, 500 derniers messages. Les messages privés ne sont visibles que joints à un signalement.')+
    panel('',tools('Message ou joueur…',['Tous les messages','Visibles','Retirés'])+pages(list,l=>l.map(m=>line('message1:'+m.id,ava(m.avatar||0),m.body,m.username+' · '+ts(m.created_at)+(m.removed_by?' · retiré par '+m.removed_by:''),m.removed_at?tag('Retiré','red'):I('right'))).join('')||empty('Aucun message.'),12));
}
function messageSheet(m){
  const done=!!m.removed_at;
  modal(done?'Message retiré':'Message',line('player:'+m.account,ava(m.avatar||0),m.username,time(m.created_at))+'<p class="pad">'+esc(m.body)+'</p>'+(allow('moderation')?'<div class="cardactions">'+B('sanction:'+m.account,'Sanctionner','shield')+'</div>':'')+
    form(why(),done?'Rétablir le message':'Retirer le message'),false,d=>sensitive('act',{act:done?'message_restore':'message_remove',message:m.id,reason:d.reason}));
}
/** Onglet « Compte » de la fiche joueur. */
function accountPanel(p,canAct){
  const a=profile.account,mail=(a.emails||[]).map(e=>e.address+(e.confirmed?' (confirmée)':' (à confirmer)')).join(', '),s=a.settings;
  const facts=[['Sessions ouvertes',num(a.sessions)],...(a.emails?[['Adresse',mail||'—']]:[]),['Conditions acceptées',a.terms[0]?a.terms[0].version+' · '+time(a.terms[0].accepted_at):'Aucune'],
    ...(a.purchases?[['Achats',s?.enabled?'Activés · '+(s.cap_cents==null?'aucune limite':'limite '+euros(s.cap_cents)+' par mois')+(s.next_cap_from?' puis '+(s.next_cap_cents==null?'aucune':euros(s.next_cap_cents)):''):'Désactivés'],['Jetons',(a.lots||[]).map(l=>num(l.left_qty)+' '+lotNames[l.source].toLowerCase()).join(' · ')||'0']]:[])];
  const actions=canAct?[allow('moderation')?B('acc:username','Renommer le joueur','edit')+B('acc:company','Renommer la compagnie','office')+B('acc:logout','Fermer ses sessions','lock'):'',allow('requests')?B('acc:link','Envoyer un lien','announce')+B('dataExport:'+p.id,'Exporter ses données','export'):'',s?.enabled&&allow('purchases')?B('acc:purchases_off','Couper les achats','close'):''].join(''):'';
  const bought=(a.purchases||[]).map((x,i)=>line('accPurchase:'+i,tile('coin'),x.name+' · '+euros(x.price_cents),ts(x.created_at)+' · '+channelNames[x.channel],stateTag(x))).join('');
  return table(['Compte',''],facts.map(([k,v])=>['',k,esc(v)]))+'<div class="cardactions">'+actions+'</div>'+(a.purchases?'<h3>Achats en euros</h3>'+(bought||empty('Aucun achat.')):'');
}
function accountAction(kind){
  const p=profile.user,rename=['username','company'].includes(kind);
  const text={username:'Le joueur se connecte ensuite avec ce pseudo.',company:'Le nouveau nom et le motif sont annoncés au joueur.',logout:'Le joueur est déconnecté partout. Son mot de passe ne change pas.',link:'Le lien part à l’adresse du compte. Tu ne vois jamais le lien.',purchases_off:'Le joueur pourra les réactiver lui-même dans la boutique.'}[kind];
  const title={username:'Renommer le joueur',company:'Renommer la compagnie',logout:'Fermer ses sessions',link:'Envoyer un lien',purchases_off:'Couper les achats'}[kind];
  modal(title+' · '+p.username,form(`<div class="wide note">${esc(text)}</div>`+(rename?fld('value',kind==='username'?'Nouveau pseudo':'Nouveau nom',kind==='username'?p.username:p.name,'text','','wide'):'')+
    (kind==='link'?choose('kind','Lien','reset',{reset:'Nouveau mot de passe',confirm:'Confirmation de l’adresse'},'wide'):'')+why(),'Confirmer'),false,d=>sensitive('act',{act:kind,account:p.id,value:d.value,kind:d.kind,reason:d.reason}));
}
const splitList=s=>String(s||'').split(/[\s,;]+/).filter(Boolean);
function businessForm(el,d){
  const value=el.id==='sales'?{open:d.open,countries:splitList(d.countries.toUpperCase()),testers:splitList(d.testers)}:d;
  return review({category:el.id,item:'world',version:version('world'),value});
}
async function businessAction(a,k){
  const i=+k;
  if(a==='purchase')return purchaseDetail(purchaseList[i]);
  if(a==='accPurchase'){purchaseList=profile.account.purchases;return purchaseDetail(purchaseList[i]);}
  if(a.startsWith('buy'))return buyAction(a,i);
  if(a==='flag')return flagDetail(data.flags[i]);
  if(a==='demand')return requestSheet(data.requests[i]);
  if(a==='message1')return messageSheet(data.messages.find(m=>m.id===k));
  if(a==='acc')return accountAction(k);
  if(a==='dataExport'){
    const r=await fetch('/api/export/account?account='+encodeURIComponent(k));
    if(!r.ok)throw Error('Export refusé.');
    const el=document.createElement('a');el.download='compte-'+k+'.json';el.href=URL.createObjectURL(await r.blob());el.click();setTimeout(()=>URL.revokeObjectURL(el.href),5000);
  }
}
