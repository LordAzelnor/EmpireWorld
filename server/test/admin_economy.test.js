import test from 'node:test';
import assert from 'node:assert/strict';
import {fixture} from './helpers/admin.js';

test('EW-066 · publications économiques et chantiers sur un monde isolé',async t=>{
  const f=await fixture(t,undefined,3600000),owner=await f.register('RecetteEconomie'),player=await f.register('JoueurEconomie');
  await owner.enroll(await f.provision(owner.id));
  const {base}=await owner.get('data/economy');
  const current=base.economy;
  const preview=async(value,params={},version=0)=>(await owner.prepare('economy','world',value,version,params)).info;
  const reject=async(category,item,value,version=0)=>{
    const r=await owner.request('preview',{category,item,value,version});
    assert.ok([400,422].includes(r.status),r.message||item);
  };
  assert.equal(current.cents_per_xp_sold,1000);
  assert.equal(current.sale_xp,1);
  assert.equal(Object.keys(current).filter(k=>k.startsWith('price:')).length,base.products.length-1);
  assert.equal(Object.keys(current).filter(k=>k.startsWith('cost:')).length,base.buildings.length);
  for(const parts of [1,2,10]){
    const {after}=await preview(current,{wheat:100,parts});
    assert.equal(after.credit,5940);
    assert.equal(after.sale_xp,6);
    assert.equal(after.split_xp,6);
  }
  for(const key of ['wheat','cents_per_xp_sold','sale_xp','cost:bakery','price:glass','price:inconnu','price:wheat']){
    await reject('economy','world',{...current,[key]:0});
  }
  const plan={...current,'price:flour':110,'cost:bakery':300000,sale_xp:3,cents_per_xp_sold:2000,listing_hours:48,training_minutes:45};
  const p=await preview(plan,{recipe:'bakery:bread',gross:6000,parts:10});
  assert.equal(p.batchBefore.margin,2320);
  assert.equal(p.batchAfter.cost,8800);
  assert.equal(p.batchAfter.building,300000);
  assert.equal(p.after.sale_xp,9);
  assert.ok(p.downstream.length>1);
  await owner.publish('economy','world',plan);
  const old=Object.fromEntries(['buyer','seller','capital','wheat','duration','energy','land','upgrade','wages','xp','storage','boost'].map(k=>[k,current[k]]));
  assert.equal((await preview(old,{},1)).proposed['price:flour'],110);
  const prod=await owner.get('data/production');
  const recipes=prod.base.production;
  for(const key of ['bakery:bread','field_wheat:wheat',Object.keys(recipes).find(k=>k.endsWith(':glass'))]){
    const base=recipes[key], plan={minutes:10,qty:base.qty,inputs:base.inputs};
    const {info}=await owner.prepare('production',key,plan);
    assert.equal(info.before.energy,info.after.energy);
    assert.ok(info.after.duration<info.before.duration);
    if(key==='field_wheat:wheat')assert.equal(info.after.seconds,600);
    if(key==='bakery:bread')assert.equal(info.after.seconds,720);
    const now=await owner.prepare('production',key,plan,0,{current:true});
    assert.ok(now.info.batchAfter.value>0);
  }
  const item='work:bakery:1';
  const need={minutes:25,materials:[{product:'bricks',qty:150},{product:'concrete',qty:50},{product:'windows',qty:6},{product:'doors',qty:3},{product:'tiles',qty:80}]};
  const work=await owner.prepare('production',item,need);
  assert.equal(work.info.after.fixed,300000);
  assert.equal(work.info.after.total,300000+work.info.after.stock);
  assert.equal(work.info.after.materials.length,5);
  await owner.post('draft',work.body);
  assert.equal((await owner.get('data/production')).drafts[0].value.materials.length,5);
  for(const materials of [[{product:'bread',qty:1}],[need.materials[0],need.materials[0]],[{product:'test',qty:1}],[{product:'bread',qty:.5}]]){
    await reject('production',item,{...need,materials});
  }
  for(const key of ['work:field_wheat:1','work:bakery:11','work:plot:1','work:plot:2','work:bad:1']){
    await reject('production',key,need);
  }
  await owner.post('publish',work.body);
  const live=await player.game.sync();
  assert.ok(live.state.published.find(x=>x.category==='works'&&x.item===item));
  await f.restart();
  assert.deepEqual((await owner.get('data/production')).records.find(r=>r.item===item).value,need);
  await owner.publish('production',item,{},1,{},0);
  const restored=(await owner.get('data/production')).records.find(r=>r.item===item);
  assert.equal(restored.value.materials.length,0);
  assert.equal(restored.value.minutes,0);
  await owner.publish('economy','world',{},1,{},0);
  assert.equal((await owner.get('data/economy')).records[0].value['price:flour'],97);
});
