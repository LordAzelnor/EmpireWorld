import test from 'node:test';
import assert from 'node:assert/strict';
import {fixture,Admin} from './helpers/admin.js';
import {roles,provision} from '../src/admin/access.js';
import {waitFor} from './helpers/stack.js';
const denied=async p=>{const r=await p;assert.ok([400,401,403,404,409,422,503].includes(r.status),'refus attendu, reçu '+r.status);return r;};
const why='Contrôle de recette';
const day=86400000;
const expectStatus=async(p,code)=>assert.equal((await p).status,code);
test('EW-056 • droits et monde persistant',async t=>{
  const f=await fixture(t), sql=f.sql;
  const [o,a,m,g,x,y]=await Array.from(['Proprietaire','Delegue','Moderation','Animation','AliceTest','BetaTest']).reduce(async(p,n)=>[...await p,await f.register(n)],Promise.resolve([]));
  const admin={permissions:[...roles.admin.defaults,'ducats','economy'],limits:{ducats:500,tokens:0},approval:false};
  const edit=(overrides={})=>o.post('team',{action:'edit',account:a.id,role:'admin',...admin,...overrides,reason:why});
  const all=[o,a,m,g,x,y];
  const renew=async(...people)=>{f.now+=61000;for(const p of people)await p.enroll();};
  let proof,codes;
  await t.test('A02 · propriétaire unique et persistant',async()=>{
    await expectStatus(o.request('me'),404);
    for(const bad of ['','01','-1','90071992547409939999','9999999'])await assert.rejects(f.provision(bad));
    const jobs=await Promise.allSettled([f.provision(o.id),f.provision(o.id)]);
    assert.equal(jobs.filter(j=>j.status==='fulfilled').length,1);
    proof=jobs.find(j=>j.status==='fulfilled').value;
    await f.restart();await assert.rejects(f.provision(x.id));
  });
  await t.test('A03 · isolation, CSRF, expiration et rejeu',async()=>{
    await denied(x.request('auth/login',{username:x.name,password:'motdepasse-test'}));
    await denied(x.request('me',null,{authorization:'Bearer '+x.game.token}));
    const r=await o.login(proof);o.secret=r.secret;
    await denied(o.request('export/history'));await denied(o.request('data/players'));
    await denied(o.request('auth/verify',{code:o.code()},{origin:'https://test.invalid'}));
    await denied(o.request('auth/verify',{code:o.code()},{'x-csrf-token':'wrong'}));
    codes=(await o.post('auth/verify',{code:o.code()})).codes;
    assert.equal(codes.length,10);
    const clone=new Admin(f,o);await clone.login();
    await denied(clone.request('auth/verify',{code:o.code()}));
    f.now+=16*60000;assert.equal((await o.request('me')).status,200);await renew(o);
  });
  await t.test('A04 · invitations vérifiées et renouvelées',async()=>{
    const first=await f.invite(o,a,'admin',admin);
    await denied(x.request('auth/login',{username:x.name,invitation:first,password:'motdepasse-test'}));
    const without=await a.request('auth/login',{username:a.name,password:'motdepasse-test'});
    assert.equal(without.error,'invitation');
    f.now+=day+1;
    const late=await a.request('auth/login',{username:a.name,invitation:first,password:'motdepasse-test'});
    assert.equal(late.status,401);assert.match(late.message,/a expiré/);
    // Sans le bon mot de passe, rien n'est révélé sur l'invitation.
    const stranger=await a.request('auth/login',{username:a.name,invitation:first,password:'mauvais-mot'});
    assert.equal(stranger.error,'credentials');
    await renew(o);
    const next=await f.invite(o,a,'admin',{action:'reissue',...admin});
    assert.notEqual(first,next);
    const clone=new Admin(f,a),r=await clone.login(next);
    clone.secret=r.secret;
    await a.enroll(next);await denied(clone.request('auth/verify',{code:clone.code()}));
    await m.enroll(await f.invite(o,m,'moderator'));await g.enroll(await f.invite(o,g,'animator'));
  });
  await t.test('A05 · matrice des rôles et propriétaire protégé',async()=>{
    for(const [client,role] of [[a,'admin'],[m,'moderator'],[g,'animator']]){
      const r=await client.get('me');
      assert.deepEqual(r.actor.permissions.sort(),[...(role==='admin'?admin.permissions:roles[role].defaults)].sort());
      await denied(client.request('data/team'));await denied(client.request('data/config'));
      await denied(client.request('preview',{category:'moderation',item:o.id,version:0,value:{action:'ban',message:'test'}}));
    }
    await denied(g.request('data/players'));await denied(m.request('data/production'));
    await denied(o.request('team',{action:'revoke',account:o.id,reason:why}));
  });
  const credit=(expected,amount,currency='ducats',direction='credit')=>({currency,amount,direction,expected});
  const getCash=async p=>{await p.game.sync();return p.game.cash;};
  await t.test('A08 · soldes exacts et identifiant unique',async()=>{
    const before=await getCash(x);
    const p=await o.prepare('adjust',x.id,credit(before,120));
    assert.equal((await o.post('publish',p.body)).state,'done');
    assert.ok((await o.post('publish',p.body)).replayed);
    assert.equal(await getCash(x),before+120);
    await o.publish('adjust',x.id,credit(before+120,120,'ducats','debit'));
    assert.equal(await getCash(x),before);
    await denied(o.request('preview',{category:'adjust',item:x.id,version:0,value:credit(before,before+1,'ducats','debit')}));
    assert.ok((await sql("SELECT * FROM cash_entries WHERE holding_id=$1",[x.game.holdingId])).length>=2);
  });
  await t.test('A09 · plafond brut sous concurrence et jour UTC',async()=>{
    const ps=await Promise.all([x,y].map(async p=>a.prepare('adjust',p.id,credit(await getCash(p),300))));
    assert.deepEqual((await Promise.all(ps.map(p=>a.request('publish',p.body)))).map(x=>x.status).sort(),[200,409]);
    await denied(a.request('preview',{category:'adjust',item:x.id,version:0,value:credit(0,1,'tokens')}));
    await edit({permissions:[...admin.permissions,'tokens']});await renew(a);
    const zero=await a.prepare('adjust',x.id,credit((await x.game.sync()).state.empire_tokens,1,'tokens'));
    assert.equal((await a.request('publish',zero.body)).error,'limit');
    const offer={tab:'Packs',currency:'tokens',price:1,name:'Lot monétaire',rewards:[{type:'ducats',qty:900}]};
    const mission={title:'Atelier',text:'Produire',objective:'produce',level:1,qty:1,items:[{kind:'tokens',qty:2}]};
    for(const [section,value] of [['shop',offer],['missions',mission]]){
      const p=await a.prepare(section,'indirect',value);
      assert.equal(p.approval,true);
      assert.equal((await a.post('publish',p.body)).state,'pending');
      assert.ok(!(await x.game.sync()).state.published?.some(r=>r.item==='indirect'));
    }
    await edit();f.now+=day;await renew(o,a,m,g);
    await a.publish('adjust',y.id,credit(await getCash(y),500));
  });
  const campaign={name:'Récompense de recette',items:[{kind:'ducats',qty:50}],scope:'account',account:x.id,active:true,budget:2};
  const decide=(r,approve=true)=>o.post('decision',{id:r.id,digest:r.digest,approve,reason:why});
  const lookup=async id=>(await o.get('me')).requests.find(x=>x.id===id);
  await t.test('A10 · accord, refus, altération, expiration',async()=>{
    for(const action of ['approve','refuse','expire']){
      const r=await g.publish('rewards',action,campaign);
      assert.equal(r.state,'pending');
      const p=await lookup(r.id);
      await denied(g.request('decision',{...p,approve:true,reason:why}));
      await denied(o.request('decision',{id:p.id,digest:'fake',approve:true,reason:why}));
      if(action==='expire'){f.now+=day;await renew(o,a,m,g);}
      else assert.equal((await decide(p,action==='approve')).state,action==='approve'?'done':'refused');
      await denied(o.request('decision',{id:p.id,digest:p.digest,approve:true,reason:why}));
    }
  });
  await t.test('A11 · commission et brouillon',async()=>{
    const {base}=await o.get('data/economy');
    const proposed={...base.economy,seller:300};
    const p=await o.prepare('economy','world',proposed);
    assert.equal(p.info.before.credit,99000);assert.equal(p.info.after.credit,97000);
    await o.post('draft',p.body);
    assert.equal((await a.get('data/economy')).drafts.length,0);
    assert.equal((await o.get('data/economy')).records.length,0);
    await o.post('publish',p.body);
    assert.equal((await x.game.sync()).state.published.find(x=>x.category==='economy').value.seller,300);
    await o.publish('economy','world',{},1,{},0);
  });
  const prod=await o.get('data/production'), recipes=prod.base.production;
  const bread='bakery:bread',base=recipes[bread],change={...base,inputs:[{product:'flour',qty:90}]};
  const simulate=async(units,previous=0,v=base)=> (await o.prepare('production',bread,v,0,{units,previous,stock:{flour:45}})).info.after;
  await t.test('A23 · catalogue sans doublon',()=>{
    assert.equal(Object.keys(recipes).length,87);assert.equal(new Set(Object.values(recipes).map(x=>x.out)).size,82);
    assert.ok(Object.values(recipes).some(x=>x.inputs.some(i=>i.product==='flour')));
  });
  await t.test('A24 · brouillons indépendants',async()=>{
    await o.post('draft',{category:'production',item:bread,value:change,version:0});
    const v={...base,inputs:[],hours:2,qty:100};
    const p=await simulate(100,0,v),live=await simulate(120);
    assert.equal(p.cycle,live.cycle);assert.notEqual(p.duration,live.duration);
    const list=await o.get('data/production');assert.equal(list.records.length,0);assert.equal(list.drafts[0].value.inputs[0].qty,90);
    const draft={category:'production',item:bread,version:0};
    let changed=list.drafts[0].changed;
    for(const inputs of [[...base.inputs,{product:'wheat',qty:2}],[{product:'wheat',qty:2}],[]]){
      ({changed}=await o.post('draft',{...draft,value:{...v,inputs},changed}));
      assert.deepEqual((await o.get('data/production')).drafts[0].value.inputs,inputs);
    }
    await o.post('draft',{...draft,value:null,changed});
    assert.equal((await o.get('data/production')).drafts.length,0);
  });
  await t.test('A25 · arrondis par commande',async()=>{
    for(const [n,p,expected] of [[1,0,1],[120,0,80],[121,0,81],[1,120,1]])assert.equal((await simulate(n,p)).inputs[0].qty,expected);
    assert.equal((await simulate(121,0,change)).inputs[0].missing,46);
  });
  await t.test('A26 · refus de dépendances invalides',async()=>{
    for(const [item,patch] of [[bread,{qty:0}],[bread,{qty:1e11}],[bread,{inputs:[...base.inputs,...base.inputs]}],[bread,{inputs:[{product:'bread',qty:1}]}],['field_wheat:wheat',{inputs:[{product:'bread',qty:1}]}]])
      await denied(o.request('preview',{category:'production',item,version:0,value:{...recipes[item],...patch}}));
  });
  await t.test('A12 · collision et redémarrage',async()=>{
    const variants=Object.keys(recipes).filter(k=>k.endsWith(':vegetables'));assert.equal(variants.length,3);
    const key=variants[0],value={...recipes[key],hours:8};
    const p=await o.prepare('production',key,value),other=await o.prepare('production',key,{...value,hours:7});
    assert.deepEqual((await Promise.all([p,other].map(r=>o.request('publish',r.body)))).map(x=>x.status).sort(),[200,409]);
    await f.restart();
    const r=await o.get('data/production');
    assert.equal(r.records.length,1);assert.equal((await x.game.sync()).state.published.find(x=>x.item===key).value.hours,r.records[0].value.hours);
  });
  await t.test('A28 · délégation explicite et retrait',async()=>{
    await denied(a.request('data/production'));await denied(a.request('preview',{category:'production',item:bread,value:change,version:0}));
    await edit({permissions:[...admin.permissions,'production'],approval:true});await renew(a);
    const key='field_wheat:wheat';
    const allowed=await a.publish('production',key,{...recipes[key],hours:recipes[key].hours+1});
    const accepted=await lookup(allowed.id);
    assert.equal((await decide(accepted)).state,'done');
    assert.equal((await x.game.sync()).state.published.find(x=>x.item===key).value.hours,recipes[key].hours+1);
    const r=await a.publish('production',bread,change);
    const p=await lookup(r.id);assert.equal(p.state,'pending');
    const wid=f.svc.world.worldId;
    try{f.svc.world.worldId=2;await denied(a.request('data/production'));}finally{f.svc.world.worldId=wid;}
    await edit();await denied(o.request('decision',{id:p.id,digest:p.digest,reason:why,approve:true}));
    await renew(a);await denied(a.request('data/production'));
  });
  await t.test('A29 · panne, reprise et restauration',async()=>{
    await x.game.connectWs();
    const seen=()=>x.game.updates.flatMap(message=>message.events.filter(e=>e.type==='RulesPublished'&&e.payload.category==='production')).length;
    const before=seen();
    const p=await o.prepare('production',bread,change);
    f.svc.world.hooks={beforeCommit(){throw Error('échec simulé');}};
    try{await denied(o.request('publish',p.body));}finally{f.svc.world.hooks=null;}
    assert.ok(!(await o.get('data/production')).records.some(x=>x.item===bread));
    assert.equal(seen(),before);
    await o.post('publish',p.body);
    await waitFor(()=>seen()===before+1);
    assert.equal(x.game.state.published.find(x=>x.item===bread).value.inputs[0].qty,90);
    await o.publish('production',bread,{},1,{},0);
    await waitFor(()=>seen()===before+2);
    assert.equal(x.game.state.published.find(x=>x.item===bread).value.inputs[0].qty,80);
    x.game.closeWs();
    assert.equal((await o.get('data/production')).records.find(x=>x.item===bread).value.inputs[0].qty,80);
    assert.ok((await o.get('data/history?result=restored')).rows.length>=1);
  });
});
