import test from 'node:test';
import assert from 'node:assert/strict';
import {fixture} from './helpers/admin.js';
import {refresh} from '../src/admin/schedule.js';
import {Player,purchaseQuote,waitFor} from './helpers/stack.js';

const day=86400000;
const ok=async p=>{const r=await p;assert.ok(r.accepted,r.reason||r.message||r.error);return r;};
const load=async p=>(await p.game.sync(0)).state;
const count=async(f,item)=>(await f.sql('SELECT count(result)::int n FROM admin_deliveries WHERE item=$1',[item]))[0].n;
const resource=(qty,product='wheat')=>({kind:'resource',product,qty});
async function build(f,p){
  const parcel=(await f.svc.world.link.request('pick_parcels',{count:6})).ids.find(i=>!f.plots.includes(i));
  f.plots.push(parcel);
  await ok(p.game.cmd('AcquireParcel',purchaseQuote(parcel)));
  await ok(p.game.cmd('BuildBuilding',{parcel_id:parcel,building_id:'field_wheat'}));
  const b=(await load(p)).buildings[0];
  await ok(p.game.cmd('AssignEmployee',{employee_id:1000000,building_id:b.id}));
  return {parcel_id:parcel,building_id:b.id,line:0,recipe:0,count:100};
}
async function seedYesterday(f,p,streak){
  // État de départ d'un joueur existant sur la base de test uniquement.
  const yesterday=new Date(Date.now()-day).toISOString().slice(0,10);
  const society={streak,last_checkin:yesterday,last_claim:yesterday};
  await f.sql(`UPDATE holdings SET level=3, extra=jsonb_set(extra,'{society}',(extra->'society')||$2::jsonb) WHERE account_id=$1`,[p.id,society]);
}
async function environment(t){
  const f=await fixture(t);f.plots=[];
  const owner=await f.register('Administrateur');
  await owner.enroll(await f.provision(owner.id));
  const first=await f.register('AlphaIndustries'),second=await f.register('BetaIndustries');
  const give=(p,items)=>owner.publish('grant',p.id,{items});
  return {f,o:owner,x:first,y:second,give,timer:()=>refresh(f.svc.world)};
}

test('EW-056 • droits acquis, calendrier et campagnes',async t=>{
  const {f,o,x,y,give,timer}=await environment(t);
  const iso=delta=>new Date(f.now+delta).toISOString();
  const staff={name:'Élodie Marchand',portrait:41,rank:'B',family:'agriculture',wage:510,trait:'methodical',job:'cadence',pair:0};
  const pack={tab:'Employés',currency:'tokens',price:100,name:'Trois spécialistes',rewards:[{type:'recruit',allowed:['D','C','B'],qty:3}]};
  const bundle=[{kind:'person',ref:'expert'},{kind:'pack',ref:'trio'},{kind:'xp',qty:17},{kind:'full'},resource(5)];
  await build(f,x);await build(f,y);
  await seedYesterday(f,x,6);await seedYesterday(f,y,6);await f.restart();
  await t.test('A13 · attribution du jour 7 et pack épinglé',async()=>{
    await o.publish('staff','expert',staff);
    await o.publish('shop','trio',pack);
    const p=await o.prepare('daily','7',{items:bundle});
    assert.equal(p.info.proposed.items[1].qty,3);assert.equal(p.info.proposed.items[0].model.rank,'B');
    await o.post('publish',p.body);
    for(const user of [x,y])await ok(user.game.cmd('CheckIn'));
    const before=await load(x);
    assert.equal(before.society.streak,7);
    const a=await ok(x.game.cmd('ClaimDaily',{},'recette-lot-sept'));
    const receipt=await ok(x.game.cmd('ClaimDaily',{},'recette-lot-sept'));
    assert.equal(receipt.replayed,true);assert.deepEqual(a.events,receipt.events);
    const after=await load(x),newTeam=after.employees.slice(before.employees.length);
    assert.equal(newTeam.length,4);assert.equal(new Set(newTeam.map(e=>e.id)).size,4);
    assert.equal(newTeam[0].name,staff.name);assert.equal(newTeam[0].talent.job_pct,14);
    assert.equal(newTeam[0].talent.trait_pct,6);
    assert.ok(newTeam.slice(1).every(e=>['D','C','B'].includes(e.rarity)));
    assert.equal(after.society.xp,before.society.xp+17);
    assert.ok(after.energy_pool>=before.energy_pool);
    await f.restart();assert.deepEqual((await load(x)).employees,after.employees);
  });
  await t.test('A14 · stock saturé, changement de modèle, coupure et deux appareils',async()=>{
    const initial=await load(y);
    await give(y,[resource(initial.storage_capacity-y.game.stock('wheat'))]);
    assert.equal((await y.game.cmd('ClaimDaily')).reason,'warehouse_full');
    const frozen={name:'Réserve',scope:'account',account:y.id,budget:1,items:[resource(2)]};
    await o.publish('rewards','attente',frozen);
    await timer();
    assert.equal(await count(f,'attente'),0);
    assert.equal((await f.sql("SELECT version FROM admin_deliveries WHERE item='attente' AND result IS NULL"))[0].version,1);
    await o.publish('rewards','attente',{...frozen,items:[resource(20)],active:false},1);
    await o.publish('staff','expert',{...staff,name:'Nouvelle Identité'},1);
    await o.publish('daily','7',{items:[{kind:'tokens',qty:4}]},1);
    await f.restart();
    const reconnect=new Player(f.svc.base,y.name);await reconnect.login();
    await ok(y.game.cmd('ListProduct',{product:'wheat',qty:10,unit_cents:50}));
    const listing=(await load(x)).foreign_listings.find(z=>z.product==='wheat');
    await ok(x.game.cmd('BuyListing',{listing_id:listing.id,qty:10}));
    const attempts=await Promise.all([y.game.cmd('ClaimDaily'),reconnect.cmd('ClaimDaily')]);
    assert.equal(attempts.filter(r=>r.accepted).length,1,attempts.map(x=>x.reason).join(','));
    const team=(await load(y)).employees;
    assert.equal(team.length,initial.employees.length+4);
    assert.equal(team.at(-4).name,staff.name);
    await f.restart();
    assert.deepEqual((await load(y)).employees,team);
    assert.equal((await y.game.cmd('ClaimDaily')).reason,'already_claimed');
    await timer();await timer();await load(y);
    assert.equal(await count(f,'attente'),1);
    assert.equal(y.game.stock('wheat'),initial.storage_capacity-10+5+2);
  });
  await t.test('A15 · campagne, panne au deuxième bénéficiaire et reprise hebdomadaire',async()=>{
    const c={name:'Semaine',repeat:'weekly',start:iso(-60000),end:iso(day*10),scope:'all',items:[{kind:'tokens',qty:3}],budget:4};
    const p=await o.prepare('rewards','hebdo',c);
    assert.equal(p.info.beneficiaries,2);assert.equal(p.info.cost.tokens,'12');
    await o.post('publish',p.body);
    const before=await Promise.all([x,y].map(async p=>(await load(p)).empire_tokens));
    let calls=0;
    f.svc.world.hooks={beforeCommit(){if(++calls===2)throw Error('test interruption');}};
    try{await assert.rejects(timer());}finally{f.svc.world.hooks=null;}
    assert.equal(await count(f,'hebdo'),1);
    await f.restart();await timer();await timer();
    assert.equal(await count(f,'hebdo'),2);
    f.now+=7*day;await timer();await timer();assert.equal(await count(f,'hebdo'),4);
    for(const [i,p] of [x,y].entries())assert.equal((await load(p)).empire_tokens,before[i]+6);
    await o.enroll();
  });
  await t.test('A16 · activation et fin de mission, événement et offre avec reprise',async()=>{
    const dates={start:iso(60000),end:iso(180000)};
    const mission={title:'Marchand',text:'Vendre du blé',objective:'sell',product:'wheat',qty:1,level:1,items:[{kind:'xp',qty:5}]};
    const event={name:'Semaine agricole',family:'agriculture',percent:25};
    for(const [k,v] of [['missions',mission],['events',event],['shop',{...pack,price:25,limit:1,rewards:[{type:'ducats',qty:1000}]}]]){
      await o.publish(k,'fete',{...v,...dates});
    }
    const selected=async()=>((await load(x)).published||[]).filter(r=>r.item==='fete'&&r.value.active);
    assert.equal((await selected()).length,0);
    f.now+=65000;await timer();assert.equal((await selected()).length,3);
    const conflict=await o.request('preview',{category:'events',item:'conflit',version:0,value:{...event,...dates}});
    assert.equal(conflict.status,400);
    await f.restart();assert.equal((await selected()).length,3);
    const buyer=await f.register('NouvelAcheteur');
    await give(buyer,[{kind:'tokens',qty:80}]);
    const purchase={offer_id:'fete',price:25,rewards:[{type:'ducats',qty:1000}]};
    const amount=(await load(buyer)).society.cash;
    await ok(buyer.game.cmd('BuyPremiumOffer',purchase));
    assert.equal((await buyer.game.cmd('BuyPremiumOffer',purchase)).reason,'offer_unavailable');
    const bought=await load(buyer);
    assert.deepEqual([bought.society.cash,bought.empire_tokens],[amount+100000,55]);
    assert.equal((await o.get('data/shop')).sales[0].paid,25);
    await ok(x.game.cmd('ListProduct',{product:'wheat',qty:1,unit_cents:100}));
    const listing=(await load(buyer)).foreign_listings.find(z=>z.product==='wheat');
    await ok(buyer.game.cmd('BuyListing',{listing_id:listing.id,qty:1}));
    const xp=(await load(x)).society.xp;
    const claim={mission_id:'fete'};
    await ok(x.game.cmd('ClaimMission',claim));
    assert.equal((await load(x)).society.xp,xp+5);
    assert.equal((await x.game.cmd('ClaimMission',claim)).reason,'already_claimed');
    f.now+=125000;await timer();assert.equal((await selected()).length,0);
    assert.equal((await x.game.cmd('BuyPremiumOffer',purchase)).reason,'offer_unavailable');
    await f.restart();assert.equal((await selected()).length,0);
  });
});
test('EW-056 • progression, communication, reprise et ventes',async t=>{
  const {f,o,x,y,give,timer}=await environment(t);
  const wx=await build(f,x),wy=await build(f,y);
  await t.test('A17 · seuils des trois vues et conservation',async()=>{
    const base=(await o.get('data/unlocks')).base;
    assert.equal(Object.keys(base.unlocks).length,118);
    const v={...base.unlocks,'family:extraction':9};
    const before=await load(x);
    await o.publish('unlocks','world',v);
    assert.equal((await load(x)).published.find(r=>r.category==='unlocks').value['family:extraction'],9);
    assert.deepEqual(x.game.state.buildings,before.buildings);
    const b=await o.request('preview',{category:'unlocks',item:'world',version:1,value:{...v,'site:1':2}});
    assert.equal(b.status,422);
    await o.publish('unlocks','world',{},1,{},0);
  });
  await t.test('A18/A08 · achat concurrent d’un reliquat et ajustement du vendeur',async()=>{
    await give(x,[resource(20)]);
    const before=await load(x),cash=before.society.cash;
    await ok(x.game.cmd('ListProduct',{product:'wheat',qty:20,unit_cents:100}));
    const lid=(await load(y)).foreign_listings.find(l=>l.product==='wheat').id;
    const buy=n=>y.game.cmd('BuyListing',{listing_id:lid,qty:n});
    const p=await o.prepare('adjust',x.id,{currency:'ducats',expected:cash,direction:'credit',amount:150});
    const [sale,change]=await Promise.all([buy(4),o.request('publish',p.body)]);await ok(sale);
    assert.ok([200,409].includes(change.status));
    const listing=(await o.get('data/market')).listings.find(x=>x.product==='wheat').id;
    const action=await o.prepare('market',x.id,{listing});
    const [purchase,cancel]=await Promise.all([buy(3),o.request('publish',action.body)]);
    if(cancel.status===409)await o.publish('market',x.id,{listing});
    else assert.equal(cancel.status,200);
    await load(x);await load(y);
    const sold=purchase.accepted?7:4;
    assert.equal(y.game.stock('wheat'),sold);assert.equal(x.game.stock('wheat'),20-sold);
    assert.equal(x.game.cash,cash+sold*99+(change.status===200?150:0));
    const finance=await x.game.http('GET','/v1/finance/transactions');
    assert.equal(finance.entries[0].after_cents,x.game.cash);
    assert.equal((await o.get('data/market')).listings.length,0);
  });
  await t.test('A19 · restrictions, signalement, notification ciblée et maintenance',async()=>{
    const direct=await x.game.http('POST','/v1/chat/'+y.game.holdingId,{send_id:'recette-prive-056',body:'Message joint à la preuve'});
    assert.equal(direct.status,200);
    const evidence={holding:x.game.holdingId,message_id:direct.message.id,reason:'Signalement de recette'};
    // Même le compte de jeu du propriétaire ne peut pas joindre un MP reçu par un tiers.
    assert.equal((await o.game.http('POST','/v1/reports',evidence)).status,404);
    const r=await y.game.http('POST','/v1/reports',evidence);
    assert.equal(r.status,201);
    await o.publish('moderation',x.id,{action:'mute',end:new Date(f.now+60000).toISOString(),message:'Tchat restreint',report:r.id});
    const second=await y.game.http('POST','/v1/reports',{holding:x.game.holdingId,reason:'Complément de recette'});
    const dismissal={report:second.id,reason:'Signalement déjà traité'};
    const reports=(await o.get('data/moderation')).reports;
    assert.equal(second.status,201);
    assert.ok(reports.find(z=>z.id===r.id).evidence.endsWith(direct.message.body));
    assert.equal(reports.find(z=>z.id===second.id).evidence,'');
    const report=reports.find(z=>z.id===second.id);
    assert.equal(report.subject,x.id);
    assert.equal(report.avatar,(await f.sql('SELECT avatar FROM holdings WHERE account_id=$1',[x.id]))[0].avatar);
    await o.post('dismiss',dismissal);
    assert.equal((await o.request('dismiss',dismissal)).status,409);
    const chat=()=>x.game.http('POST','/v1/chat/global',{send_id:'recette-signalement',body:'Bonjour'});
    assert.equal((await chat()).status,403);
    await o.publish('moderation',x.id,{action:'lift',message:'Accès rétabli'},1);
    assert.ok((await chat()).status<300);
    await x.game.connectWs();
    await o.publish('news','prive',{name:'Information',channel:'notification',body:'Annonce ciblée',scope:'account',account:x.id});
    await timer();await timer();
    await waitFor(()=>x.game.events.some(e=>e.type==='AdminNotice'&&e.payload.title==='Information'));
    const read=async p=>(await load(p)).admin_notices?.filter(n=>n.title==='Information').length||0;
    assert.equal(await read(x),1);assert.equal(await read(y),0);
    const config={name:'Recette',join:false,chat:false,maintenance:true,message:'Maintenance'};
    await o.publish('config','world',config);
    assert.equal((await x.game.sync()).status,503);
    await waitFor(()=>x.game.ws.readyState===3);
    await o.publish('config','world',{},1,{},0);
    assert.equal((await x.game.sync()).status,200);
  });
  await t.test('A21 · déconnexion entre commit et confirmation',async()=>{
    const before=(await load(y)).society.cash;
    const p=await o.prepare('adjust',y.id,{currency:'ducats',expected:before,direction:'credit',amount:87});
    const world=f.svc.world,original=world.link.request.bind(world.link);
    let broken=false;
    world.link.request=async(op,...args)=>{
      if(op==='confirm'&&!broken){broken=true;world.link.close();throw Error('coupure');}
      return original(op,...args);
    };
    try{assert.equal((await o.request('publish',p.body)).status,503);}finally{world.link.request=original;}
    await waitFor(()=>world.link.up&&!world.recovering);
    assert.ok((await o.post('publish',p.body)).replayed);
    assert.equal((await load(y)).society.cash,before+87);
    assert.equal((await f.sql("SELECT * FROM admin_log WHERE reference=$1",[p.body.id])).length,1);
  });
  await t.test('A27 · files engagées et périmées, redémarrage',async()=>{
    await ok(x.game.cmd('StartProduction',wx));await ok(y.game.cmd('StartProduction',wy));
    // Ancienne sauvegarde, une ligne sans équipe et une ligne active.
    await f.sql(`UPDATE holdings SET extra=jsonb_set(jsonb_set(extra,'{employees,0,assigned}','0'),
      '{buildings,0,lines,0,queue,0}',(extra#>'{buildings,0,lines,0,queue,0}')-'recipe_snapshot'-'recipe_revision') WHERE account_id=$1`,[y.id]);
    await f.restart();
    const key='field_wheat:wheat',recipe=(await o.get('data/production')).base.production[key];
    await o.publish('production',key,{...recipe,qty:99,hours:7});
    await f.restart();
    for(const p of [x,y]){
      const head=(await load(p)).buildings[0].lines[0].queue[0];
      assert.equal(head.recipe_snapshot.outputs[0].qty,recipe.qty);assert.equal(head.recipe_revision,0);
    }
    assert.equal((await x.game.cmd('StartProduction',wx)).reason,'recipe_changed');
    await ok(y.game.cmd('AssignEmployee',{employee_id:1000000,building_id:wy.building_id}));
    const world=f.svc.world;
    world.epochMs-=world.tickMs*24;await world.catchUp();
    for(const p of [x,y]){await load(p);assert.ok(p.game.stock('wheat')>=100);}
    await ok(y.game.cmd('StartProduction',{...wy,recipe_revision:1}));
    assert.equal((await load(y)).buildings[0].lines[0].queue[0].recipe_snapshot.outputs[0].qty,99);
  });
});
