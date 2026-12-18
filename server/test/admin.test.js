import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {fixture} from './helpers/admin.js';

test('EW-056 • administration locale',async t=>{
  const f=await fixture(t);
  const owner=await f.register('Proprietaire');
  const player=await f.register('JoueurAlpha');
  const code=await f.provision(owner.id);
  await owner.enroll(code);
  const me=await owner.get('me');
  assert.equal(me.actor.role,'owner');
  for(const name of ['production','unlocks','economy','shop','staff','missions','events','daily','rewards','stats','history','players','players?account='+player.id,'team','news','moderation','market','config']){
    const r=await owner.get('data/'+name);
    if(name==='production'){
      const data=r.base.production;
      const item='bakery:bread';
      const batch=(await owner.prepare('production',item,data[item],0,{units:120})).info.after;
      assert.deepEqual([batch.inputs[0].qty,batch.duration,batch.energy],[80,4000,52000]);
      assert.equal(Object.keys(data).length,87);
      const csv=process.env.EW056_CATALOGUE_CSV;
      if(csv){
        const lines=fs.readFileSync(csv,'utf8').trim().split(/\r?\n/).slice(1);
        assert.equal(lines.length,Object.keys(data).length);
        const keys=new Set();
        for(const row of lines){
          const fields=row.split(';');
          const key=fields[7]+':'+fields[6],recipe=data[key];
          assert.ok(!keys.has(key)&&recipe,key);keys.add(key);
          const input=fields[8].replace(/^"|"$/g,'').replaceAll('""','"');
          assert.deepEqual([recipe.name,recipe.site,recipe.qty,recipe.hours,recipe.inputs],[fields[0],fields[1],+fields[3],+fields[4],JSON.parse(input)],key);
        }
        console.log('A23 · comparaison de toutes les variantes avec le CSV du kit',keys.size);
      }
    }
    if(name==='players')assert.ok(r.users.some(x=>x.id===player.id&&x.founded));
    if(name==='economy')assert.equal(r.base.economy.wheat,60);
    if(name==='unlocks')assert.equal(Object.keys(r.base.unlocks).length,118);
    if(name==='daily')assert.ok(!r.base.daily.flatMap(x=>x.items).some(x=>x.kind==='pack'));
    if(name==='staff')assert.ok(r.employees.every(x=>Number.isSafeInteger(x.wage)));
  }
  assert.equal((await player.game.cmd('AdminApply',{})).status,400);
  const marker='=FORMULE';
  await owner.post('team',{action:'invite',reason:marker,role:'moderator',account:player.id,permissions:['players'],limits:{ducats:0,tokens:0}});
  const csv=(await owner.get('export/history?search=FORMULE')).content;
  assert.ok(csv.includes("'=FORMULE"));assert.ok(!csv.includes('owner.init'));
  await assert.rejects(f.sql("DELETE FROM admin_log WHERE action='team.invite'"),/immuable/);
});
