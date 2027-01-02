import test from 'node:test';
import assert from 'node:assert/strict';
import {fixture} from './helpers/admin.js';
import {createHash} from 'node:crypto';
import {purchaseQuote,waitFor} from './helpers/stack.js';

const ok=async p=>{const r=await p;assert.ok(r.accepted,r.reason||r.message||r.error);return r;};

test('Skins de parcelle · jetons donnés par l’administration, achat, pose, visiteurs et offre modifiable',async t=>{
  const f=await fixture(t),owner=await f.register('SkinProprio'),player=await f.register('SkinJoueur'),guest=await f.register('SkinVisiteur');
  await owner.enroll(await f.provision(owner.id));
  const state=async who=>(await who.game.sync(0)).state;
  const buy=async(skin,price)=>player.game.cmd('BuyPremiumOffer',{offer_id:'skin_'+skin,price,weights:{},rewards:[{type:'skin',qty:1,skin}],
    after_tokens:(await state(player)).empire_tokens-price,after_cash:player.game.cash});
  const [parcel,other]=(await f.svc.world.link.request('pick_parcels',{count:6})).ids;
  await ok(player.game.cmd('AcquireParcel',purchaseQuote(parcel)));
  const appearance=async skin=>{
    const plot=(await state(player)).parcel_development[parcel];
    return {skin,parcel_id:parcel,epoch:plot.epoch,previous:plot.skin??''};
  };
  const apply=async skin=>player.game.cmd('ChooseSkin',await appearance(skin));
  const all=async skin=>{
    const current=await state(player);
    const titles=Object.keys(current.owners).map(Number).sort((a,b)=>a-b).map(id=>{
      const plot=current.parcel_development[id];
      return [id,plot.epoch,plot.skin??''].join('/');
    });
    return {skin,scope:'all',holdings:createHash('sha256').update(titles.join('|')).digest('hex')};
  };

  await t.test('l’ajustement de jetons suffit pour essayer un skin',async()=>{
    assert.equal((await buy('hiver',200)).reason,'insufficient_tokens');
    await owner.publish('adjust',player.id,{currency:'tokens',amount:1000,direction:'credit',expected:0});
    assert.equal((await state(player)).empire_tokens,1000);
    assert.equal((await buy('hiver',100)).reason,'offer_changed');
    const attempts=await Promise.all([buy('hiver',200),buy('hiver',200)]);
    assert.equal(attempts.filter(r=>r.accepted).length,1);
    assert.equal(attempts.find(r=>!r.accepted).reason,'skin_owned');
    assert.equal((await buy('hiver',200)).reason,'skin_owned');
    const s=await state(player);
    assert.deepEqual([s.empire_tokens,s.owned_skins],[800,['hiver']]);
  });

  await t.test('pose, vue des visiteurs et redémarrage',async()=>{
    const seen=async()=>(await state(guest)).world_owners[parcel].display.skin;
    assert.equal(await seen(),undefined);
    assert.equal((await player.game.cmd('ChooseSkin',{skin:'palais_dore'})).reason,'skin_missing');
    assert.equal((await player.game.cmd('ChooseSkin',{skin:'hiver'})).reason,'skin_scope_changed');
    assert.equal((await guest.game.cmd('ChooseSkin',{skin:'',parcel_id:parcel,epoch:1,previous:''})).reason,'not_owner');
    const req=await appearance('hiver');
    await guest.game.connectWs();
    await ok(player.game.cmd('ChooseSkin',req));
    await waitFor(()=>guest.game.state.world_owners[parcel].display.skin==='hiver',{what:'mise à jour de la parcelle visitée'});
    guest.game.closeWs();
    assert.equal((await player.game.cmd('ChooseSkin',req)).reason,'skin_scope_changed');
    assert.equal(await seen(),'hiver');
    await f.restart({engine:true});
    assert.equal(await seen(),'hiver');
    assert.deepEqual((await state(guest)).owned_skins,[]);
    const profile=await owner.get('data/players?account='+player.id);
    assert.deepEqual(profile.skins,[{name:'Hiver enchanté',worn:true}]);
  });

  await t.test('portée collective, acquisition et exception après reprise',async()=>{
    const stale=await all('hiver');
    await ok(player.game.cmd('AcquireParcel',purchaseQuote(other,2)));
    assert.equal((await state(guest)).world_owners[other].display.skin,undefined);
    assert.equal((await player.game.cmd('ChooseSkin',stale)).reason,'skin_scope_changed');
    const req=await all('hiver');
    const response=await ok(player.game.cmd('ChooseSkin',req));
    await ok(apply(''));
    await f.restart({engine:true});
    const replay=await ok(player.game.cmd('ChooseSkin',req,response.sentId));
    assert.equal(replay.replayed,true);
    const view=(await state(guest)).world_owners;
    assert.equal(view[other].display.skin,'hiver');
    assert.equal(view[parcel].display.skin,undefined);
    assert.deepEqual((await state(player)).owned_skins,['hiver']);
  });

  await t.test('prix, période et nouvelle offre depuis l’administration',async()=>{
    const {base}=await owner.get('data/shop'),offer=id=>base.shop.find(x=>x.id===id);
    assert.deepEqual(base.skins.map(x=>x.id),['palais_dore','station_orbitale','hiver','cerisiers']);
    await owner.publish('shop','skin_palais_dore',{...offer('skin_palais_dore'),base_price:400,discount:50});
    assert.equal((await buy('palais_dore',350)).reason,'offer_changed');
    await ok(buy('palais_dore',200));
    // Hors saison : plus en vente, mais toujours utilisable par ceux qui l'ont.
    await owner.publish('shop','skin_hiver',{...offer('skin_hiver'),active:false});
    assert.equal((await buy('hiver',200)).reason,'offer_unavailable');
    await ok(apply(''));
    await ok(apply('hiver'));
    const extra={...offer('skin_cerisiers'),name:'Printemps',base_price:90};
    const bad=value=>owner.request('preview',{category:'shop',item:'printemps',version:0,value});
    assert.equal((await bad({...extra,rewards:[{type:'skin',qty:1,skin:'inconnu'}]})).status,400);
    assert.equal((await bad({...extra,currency:'eur_cents'})).status,400);
    await owner.publish('shop','printemps',extra);
    await ok(player.game.cmd('BuyPremiumOffer',{offer_id:'printemps',price:90,weights:{},rewards:extra.rewards,after_tokens:510,after_cash:player.game.cash}));
    assert.deepEqual((await state(player)).owned_skins,['hiver','palais_dore','cerisiers']);
  });
});
