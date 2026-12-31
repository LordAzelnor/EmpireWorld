"use strict";
async function act(button){
  const [a,k]=button.dataset.a.split(':'),i=+k;
  if(a==='restart')return lock();
  if(!me)return;
  if(a==='close'){dlg.close();dlg.innerHTML='';returnEditor=null;return;}
  if(a==='back')return backTo?.();
  if(a==='menu')return document.body.classList.add('open');
  if(a==='hide')return document.body.classList.remove('open');
  if(a==='about')return modal('Empire World',`<div class="empBanner">${ava(me.actor.avatar||0)}<div><h2>${esc(me.actor.username)}</h2>${labels[me.actor.role]} · #${me.actor.id}</div></div><p>${esc(me.environment)} · ${esc(me.world)} · ${esc(me.name)}</p><p>Double authentification activée. Si tu perds ton application, saisis un code de secours à la prochaine connexion.</p><div class="fn">${B('logout','Se déconnecter','','btn main')}</div>`);
  if(a==='logout'){try{await request('auth/logout',{});}finally{lock();}return;}
  if(a==='bell')return notifications();
  if(a==='request')return requestDetail(i);
  if(a==='search')return modalSearch();
  if(a==='go'||a==='tab'){
    clearTimeout(timeout);$('#toast').textContent='';
    if(fabDirty&&page===16)await fabAction('fabSave');
    if(workDirty&&page===16&&sub===1)await rememberWork();
    chosenLevel=0;return navigate(a==='tab'?page:i,a==='tab'?i:0);
  }
  if(a==='reload')return navigate(page,sub,true);
  if(a==='export'){
    const r=await fetch('/api/export/'+current()+'?'+query());
    if(!r.ok)throw Error('Export refusé.');
    const el=document.createElement('a');el.download=current()+'.csv';el.href=URL.createObjectURL(await r.blob());el.click();setTimeout(()=>URL.revokeObjectURL(el.href),5000);return;
  }
  if(a==='prev'||a==='next'){pg+=a==='prev'?-1:1;render();return;}
  if(a==='period'){period=[1,7,30,90][i];return navigate(0);}
  if(a==='metric'){metric=3+i;return render();}
  if(a==='area'){area=i;return render();}
  if(a==='region'){
    if(!allow('players'))return modal('Répartition',table(['Région','Parcelles'],data.regions.map(r=>['',esc(data.regionNames[r.region]),r.total])));
    const regionName=data.regionNames[data.regions[i].region];await navigate(1);filter=regionName;return render();
  }
  if(a==='activity')return modal('Activité du monde',table(['Action','Nombre','Dernier événement'],data.events.map(x=>['',esc(gameEventLabel(x.kind)),x.total,time(x.at)])),true);
  if(a==='definitions')return modal('Origine des données','<p>Comptes rattachés au monde, connexions temps réel distinctes, soldes disponibles et parcelles détenues par région du jeu. Aucune géolocalisation physique.</p><p>Par heure terminée, les joueurs actifs sont les entreprises distinctes ayant mené une action acceptée. Les inscriptions comptent les nouveaux comptes. Les ventes cumulent les montants bruts de marchandises entre joueurs. Les intervalles sans relevé restent vides.</p><p>'+time(data.now)+'</p>');
  if(a==='agenda')return navigate(7,1);
  if(a==='player'||a==='company')return player(k,a==='company'?'company':0);
  if(a==='profile')return player(profile.user.id,i,true);
  if(a==='plot')return plotInfo(profile.parcels[i]);
  if(a==='adjust')return adjustment();
  if(a==='compensate'){const r=data.rows[i];await player(r.target);return adjustment(r.reference);}
  if(a==='give'||a==='message')return extraEditor(a==='give'?'grant':'news',k);
  if(a==='sale'){
    const x=data.sales[i];
    return modal('Transaction · annonce n° '+x.listing_id,
      '<div class="two">'+kpi('Acheteur','#'+x.buyer)+kpi('Vendeur','#'+x.seller)+kpi('Quantité',num(x.qty))+kpi('Montant brut',moneyD(x.gross))+
      kpi('Commission vendeur',moneyD(x.seller_fee))+kpi('Net vendeur',moneyD(x.gross-x.seller_fee))+'</div>');
  }
  if(a==='listing'){
    const x=data.listings[i];
    const title=dict(data.products)[x.product]||x.employee.name;
    return modal('Annonce n° '+x.id,
      (allow('players')?line('player:'+x.account,ava(x.avatar||0),x.username,title):'<p>'+esc(x.username)+' · '+esc(title)+'</p>')+
      '<div class="two">'+kpi('Quantité',num(x.qty))+kpi('Valeur',moneyD(x.qty*x.unit_cents))+'</div>'+
      '<div class="fn">'+B('withdraw:'+i,'Retirer du marché','close','btn danger')+'</div>');
  }
  if(a==='withdraw'){const x=data.listings[i];return review({category:'market',item:x.account,version:0,value:{listing:x.id}});}
  if(a==='log')return logDetail(data.rows[i],i);
  if(a==='filters'){$('#moreFilters').hidden=!$('#moreFilters').hidden;return;}
  if(a==='clearFilters'){logFilters={};return navigate(13);}
  if(a==='pickLevel'){chosenLevel=i;filter=q='';return render();}
  if(a.startsWith('work'))return workAction(a,i);
  if(a.startsWith('fab'))return fabAction(a,i);
  if(['ecoSection','rollback','discard','saveEco','publishEco','ecoHelp'].includes(a))return economyAction(a,i);
  if(a==='versions')return versions();
  if(a==='restore'){
    const x=data.versions[i];
    return review({category:source(),item:x.item,version:version(x.item),restore:x.version});
  }
  if(a==='worldOrigin'||a==='restoreLevels')return review({...worldInput({}),restore:0});
  if(a==='editLevel')return editLevel(i);
  if(a==='peekLevel')return peekLevel();
  if(a==='levelBase'){$('dialog [name=level]').value=i;return;}
  if(a==='month'){month+=i;return render();}
  if(a==='edit'||a==='copy'||a==='create')return editItem(entries[i],a==='copy');
  if(a==='more')return moreItem(entries[i]);
  if(['toggle','archive','finish'].includes(a)){
    const x=entries[i],value=a==='toggle'?{...x,active:x.active===false,archived:false}:a==='archive'?{...x,active:false,archived:true}:{...x,end:new Date().toISOString()};
    return review({category:source(),item:x.id,version:drafts[x.id]?.version??version(x.id),value});
  }
  if(a==='daily'){
    editing={category:'daily',item:k,version:drafts[k]?.version??version(k),value:{items:structuredClone(dayItems(i))}};
    editorBase=data.base;return paintEditor();
  }
  if(a==='previewDaily')return modal('Aperçu joueur',`<div class="dailyHero"><small>EMPIRE WORLD</small><h2>Récompenses quotidiennes</h2><p>Connecte-toi chaque jour pour récupérer tes cadeaux.</p></div>${arr(7,i=>`<div class="dailyRow peek"><strong>Jour ${i+1}</strong><span class="prizes">${chips(dayItems(i+1))}</span></div>`).join('')}`,true);
  if(a==='keep'||a==='deleteDraft'){await saveDraft(editing.item,a==='keep'?readEditor():null);return done();}
  if(['addPrize','remove','previousGifts'].includes(a))return prizeAction(a,k);
  if(a==='nestedHire'){readEditor();return employee(null,true);}
  if(a==='returnGifts'){returnEditor=null;return paintEditor();}
  if(a==='hire'||a==='employee')return employee(staffList[i]);
  if(a==='offerPerson'){
    const x=staffList[i];
    return modal('Offrir · '+x.name,form(fld('account','Identifiant du joueur'),'Vérifier'),false,d=>review({category:'grant',item:d.account,version:0,value:{items:[{kind:'person',ref:x.id}]}}));
  }
  if(['generate','portraits','portrait'].includes(a))return employeeEditor(a,i);
  if(a==='manualSanction'||a==='sanction')return sanction(k);
  if(a==='reported'){
    await navigate(11);
    const index=data.reports.findIndex(r=>r.id===k);
    if(index<0)throw Error('Signalement indisponible.');
    return act({dataset:{a:'report:'+index}});
  }
  if(a==='report'){
    const x=data.reports[i];
    const account=allow('players')?line('player:'+x.subject,ava(x.avatar||0),x.username,ts(x.created_at)):'<p>'+esc(x.username)+' · '+ts(x.created_at)+'</p>';
    const actions=x.resolution?tag(sanctionNames[x.resolution]||'Signalement traité'):
      B('dismiss:'+i,'Classer sans suite')+B('intervene:'+i,'Intervenir','shield','btn main');
    return modal(x.reason,account+'<p class="pad">'+esc(x.evidence||'Aucune pièce jointe.')+'</p><div class="fn">'+actions+'</div>');
  }
  if(a==='intervene'){const x=data.reports[i];return sanction(x.subject,x);}
  if(a==='dismiss'){
    const x=data.reports[i];
    return modal('Classer sans suite',form('<p class="note wide">'+esc(x.reason)+' · '+esc(x.username)+'</p>'+
      fld('reason','Motif','','text','minlength="3"','wide'),'Classer'),false,d=>sensitive('dismiss',{report:x.id,reason:d.reason}));
  }
  if(a==='teamForm'||a==='teamEdit')return teamForm(data.members[i]);
  if(a==='noop')return;
  if(/^(purchase|accPurchase|buy.+|flag|demand|message1|acc|dataExport)$/.test(a))return businessAction(a,k);
  if(a==='member'){teamSelection=k;$('#teamFind').innerHTML=tag(button.textContent);return;}
  if(a==='teamLogs'){logFilters={author:data.members[i].username};return navigate(13);}
  if(a==='disconnect'||a==='revoke'){
    const x=data.members[i];
    modal((a==='revoke'?'Retirer l’accès · ':'Déconnecter · ')+x.username,form('<div class="wide note">Toutes les sessions administratives et demandes en attente de ce membre seront annulées. Le compte de jeu reste intact.</div>'+fld('reason','Motif'),'Confirmer'),false,d=>sensitive('team',{action:a,account:x.id,reason:d.reason}));
  }
}
async function run(fn){
  if(busy)return;
  busy=true;
  const submit=$('dialog[open] [type=submit],dialog[open] button:not([type]),.locked form button:not([type])');
  if(submit)submit.disabled=true;
  const timer=setTimeout(()=>document.body.classList.add('saving'),200);
  try{await fn();}catch(e){errorUI(e);}finally{busy=false;clearTimeout(timer);document.body.classList.remove('saving');if(submit)submit.disabled=false;}
}
document.addEventListener('click',e=>{
  const button=e.target.closest('[data-a]');
  if(button)run(()=>act(button));
});
document.addEventListener('submit',e=>{
  e.preventDefault();
  const el=e.target,d=values(el);
  run(()=>{
    if(el.id==='config')return review(worldInput({...d,min_client:Number(d.min_client)}));
    if(el.id==='sales'||el.id==='legal')return businessForm(el,d);
    if(el.id==='filters'){logFilters=d;return navigate(13);}
    if(el.id==='eco')return economyAction('publishEco');
    if(el.closest('dialog')||!me)return handler(d);
  });
});
document.addEventListener('keydown',e=>{
  if(e.key==='Escape')document.body.classList.remove('open');
  if(me&&(e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='k'){e.preventDefault();modalSearch();}
  if(e.key==='Enter'&&e.target.matches('tr[data-a]'))e.target.click();
});
document.addEventListener('input',e=>{
  if(e.target.closest('dialog'))return;
  const el=e.target;
  if(el.id==='query'){q=el.value;pg=0;render();}
  if(el.id==='filter'){filter=el.selectedIndex?el.value:'';pg=0;render();}
  if(el.id==='levelSelect'){chosenLevel=+el.value;render();}
  if(el.id==='measure'){metric=el.selectedIndex;render();}
  if(page===16)fabInput(el);
});
let lastTouch=Date.now();
for(const name of ['keydown','pointerdown'])document.addEventListener(name,()=>lastTouch=Date.now());
setInterval(async()=>{
  if(!me||busy||document.hidden)return;
  if(Date.now()-lastTouch>=900000)return lock();
  try{
    const r=await request('me');
    if(me&&pending().length!==r.requests.filter(x=>x.state==='pending').length){me=r;shell();}
    else if(me)me=r;
  }catch(e){if(me)errorUI(e);}
},15000);
enter().catch(()=>lock());
