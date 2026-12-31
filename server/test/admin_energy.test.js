import test from 'node:test';
import assert from 'node:assert/strict';
import {fixture} from './helpers/admin.js';
import {roles} from '../src/admin/access.js';
import {purchaseQuote} from './helpers/stack.js';

const ok=async p=>{const r=await p;assert.ok(r.accepted,r.reason||r.message||r.error);return r;};
const why='Contrôle de recette';

test('Énergie · débit au lancement, prorata et administration',async t=>{
  const f=await fixture(t),owner=await f.register('ReserveProprio'),helper=await f.register('ReserveDelegue'),player=await f.register('ReserveJoueur');
  await owner.enroll(await f.provision(owner.id));
  const state=async()=>(await player.game.sync(0)).state;
  const pool=async()=>(await state()).energy_pool;
  const adjust=(expected,amount,direction='credit')=>({currency:'energy',amount,direction,expected});

  // Sans bâtiment, la société n'a pas de réserve : rien à ajuster.
  assert.equal((await owner.request('preview',{category:'adjust',item:player.id,version:0,value:adjust(0,1000)})).status,422);

  const parcel=(await f.svc.world.link.request('pick_parcels',{count:6})).ids[0];
  await ok(player.game.cmd('AcquireParcel',purchaseQuote(parcel)));
  await ok(player.game.cmd('BuildBuilding',{parcel_id:parcel,building_id:'field_wheat'}));
  const building=(await state()).buildings[0].id;
  await ok(player.game.cmd('AssignEmployee',{employee_id:1000000,building_id:building}));
  const cap=100000,line={parcel_id:parcel,building_id:building,line:0};
  assert.equal(await pool(),cap);

  await t.test('lancement et arrêt sur la base réelle',async()=>{
    const start=await ok(player.game.cmd('StartProduction',{...line,recipe:0,count:100},'energie-lancement'));
    const due=start.events[0].payload.energy;
    assert.ok(due>30000,'coût du lot entier');
    assert.equal(await pool(),cap-due);
    // Même commande renvoyée après une coupure : un seul débit.
    assert.equal((await player.game.cmd('StartProduction',{...line,recipe:0,count:100},'energie-lancement')).replayed,true);
    assert.equal(await pool(),cap-due);
    await f.restart();
    assert.equal((await state()).buildings[0].lines[0].queue[0].energy_paid,due);
    const order=(await state()).buildings[0].lines[0].queue[0];
    const stop=await ok(player.game.cmd('RemoveOrder',{...line,index:0}));
    assert.equal(stop.events[0].payload.energy_back,Math.floor(due*order.left/order.qty0));
    assert.equal(await pool(),cap-due+stop.events[0].payload.energy_back);
  });

  await t.test('énergie d’un joueur : ajout, retrait, plafond et journal',async()=>{
    const before=await pool();
    await owner.publish('adjust',player.id,adjust(before,before,'debit'));
    assert.equal(await pool(),0);
    assert.equal((await player.game.cmd('StartProduction',{...line,recipe:0,count:100})).reason,'no_energy');
    const p=await owner.prepare('adjust',player.id,adjust(0,12500));
    assert.deepEqual([p.info.before,p.info.after],[0,12500]);
    assert.equal((await owner.post('publish',p.body)).state,'done');
    assert.ok((await owner.post('publish',p.body)).replayed);
    assert.equal(await pool(),12500);
    const over=await owner.request('preview',{category:'adjust',item:player.id,version:0,value:adjust(12500,cap)});
    assert.equal(over.status,422);
    const [log]=await f.sql('SELECT effect,result FROM admin_log WHERE reference=$1',[p.body.id]);
    assert.equal(log.result,'ok');assert.equal(log.effect.value.currency,'energy');
    const profile=await owner.get('data/players?account='+player.id);
    assert.deepEqual([profile.energy,profile.energy_capacity],[12500,cap]);
  });

  await t.test('droit et plafond quotidien d’un délégué',async()=>{
    const rights={permissions:[...roles.admin.defaults],limits:{ducats:0,tokens:0},approval:false};
    await helper.enroll(await f.invite(owner,helper,'admin',rights));
    const now=await pool();
    const ask=(n)=>helper.request('preview',{category:'adjust',item:player.id,version:0,value:adjust(now,n)});
    assert.equal((await ask(1000)).status,403);
    await owner.post('team',{action:'edit',account:helper.id,role:'admin',permissions:[...rights.permissions,'energy'],limits:{ducats:0,tokens:0,energy:5000},approval:false,reason:why});
    f.now+=61000;await helper.enroll();await owner.enroll();
    const big=await helper.prepare('adjust',player.id,adjust(now,5001));
    assert.equal((await helper.request('publish',big.body)).error,'limit');
    await helper.publish('adjust',player.id,adjust(now,5000));
    assert.equal(await pool(),now+5000);
    const more=await helper.prepare('adjust',player.id,adjust(now+5000,1));
    assert.equal((await helper.request('publish',more.body)).error,'limit');
    assert.equal((await owner.request('team',{action:'edit',account:helper.id,role:'admin',permissions:rights.permissions,limits:{ducats:0,tokens:0,energy:-1},approval:false,reason:why})).status,400);
  });

  await t.test('réglages publiés, appliqués, relus puis rétablis',async()=>{
    const {base}=await owner.get('data/economy'),current=base.economy;
    assert.equal(current.energy_cap,100);assert.equal(current.energy_sale_units,10);assert.equal(current.energy_speed,1000);
    for(const [key,value] of [['energy_cap',0],['energy_hour',0],['energy_coverage',-1],['energy:agriculture',99],['energy_regen',1.5],['energy_speed',10001],['energy:inconnue',1000]]){
      const r=await owner.request('preview',{category:'economy',item:'world',version:0,value:{...current,[key]:value}});
      assert.ok([400,422].includes(r.status),key+' '+r.status);
    }
    const plan={...current,energy_cap:250,'energy:agriculture':2000,energy_sale_units:20,energy_speed:3000};
    const p=await owner.prepare('economy','world',plan);
    assert.equal(p.info.energyBefore.lot,40000);assert.equal(p.info.energyAfter.lot,80000);
    assert.equal(p.info.energyAfter.small,250000);
    // Vitesse triplée, et filière doublée par le même projet.
    assert.equal(p.info.energyAfter.regen,p.info.energyBefore.regen*6);
    await owner.post('publish',p.body);
    await owner.publish('adjust',player.id,adjust(await pool(),200000-await pool()));
    const start=await ok(player.game.cmd('StartProduction',{...line,recipe:0,count:100,recipe_revision:1}));
    assert.ok(start.events[0].payload.energy>60000,'coût publié appliqué');
    await f.restart();
    assert.equal((await owner.get('data/economy')).records[0].value.energy_cap,250);
    assert.equal((await owner.get('data/economy')).records[0].value.energy_speed,3000);
    // Une publication antérieure à ces réglages reste valable et garde les valeurs du jeu.
    const old=Object.fromEntries(Object.entries(current).filter(([k])=>!k.startsWith('energy_')&&!k.startsWith('energy:')));
    await f.sql(`INSERT INTO admin_versions(world_id,category,item,version,value,author,reviewer,at,reference)
      SELECT world_id,category,item,version+1,$1,author,reviewer,at,gen_random_uuid() FROM admin_versions WHERE category='economy' AND item='world'`,[old]);
    await f.restart();
    const again=await owner.get('data/economy');
    const next=await owner.prepare('economy','world',{...again.records[0].value,sale_xp:2},again.records[0].version);
    assert.equal(next.info.energyBefore.small,cap);
    assert.equal(next.info.energyAfter.lot,40000);
  });
});
