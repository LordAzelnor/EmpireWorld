import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, readdir, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fixture } from './helpers/admin.js';
import { activateProfile, reportService } from '../src/admin/hosting.js';

test('EW-057 · activation explicite, clé persistante et contrôle du service', async t => {
  const f = await fixture(t);
  const { config, pool } = f.svc;
  const folder = await mkdtemp(path.join(tmpdir(), 'ew057-test-'));
  const epoch = (await f.sql('SELECT epoch_ms::text FROM worlds WHERE id=$1', [config.worldId]))[0].epoch_ms;
  const profile = {enabled:true, gameOrigin:config.publicOrigin, adminOrigin:f.origin, environment:'Recette',
    worldId:config.worldId, worldCode:config.worldCode, epochMs:epoch};
  function fresh() {
    return {...config, godot:{...config.godot,testControls:false}, adminOrigin:undefined, adminKey:undefined, adminEnvironment:undefined};
  }
  const enable = (target, flags={}, dir=folder) => activateProfile(pool,target,{...profile,...flags},dir);
  assert.equal(await enable(fresh()), false);
  assert.equal((await readdir(folder)).length, 0);
  const o = await f.register('Titulaire');
  const proof = await f.provision(o.id);
  for (const flags of [{enabled:false},{worldCode:'autre'},{epochMs:'0'},{gameOrigin:'https://ailleurs.test'},{adminOrigin:'http://console.test'}])
    assert.equal(await enable(fresh(),flags),false);
  assert.equal(await enable({...fresh(),adminOrigin:''}),false);
  assert.equal(await enable({...fresh(),http:{...config.http,host:'0.0.0.0'}}),false);
  assert.equal((await readdir(folder)).length,0);
  assert.equal(await enable({...fresh(),godot:{...config.godot,testControls:true}}),false);
  const active = fresh();
  assert.ok(await enable(active));
  const file = path.join(folder, 'admin-mfa.key');
  if (process.platform !== 'win32') assert.equal((await stat(file)).mode & 0o777, 0o600);
  assert.ok((await readFile(file,'utf8')).trim()===active.adminKey);
  config.adminKey = active.adminKey;
  await o.enroll(proof);
  const restarted = fresh();
  assert.ok(await enable(restarted));
  assert.ok(restarted.adminKey === config.adminKey);
  await assert.rejects(enable(fresh(),{},path.join(folder,'vide')));
  await reportService(f.svc);
  const [{result,effect}] = await f.sql("SELECT result,effect FROM admin_log WHERE action='service.admin'");
  assert.equal(result,'ok');
  assert.equal(effect.port,config.http.port);
  assert.deepEqual(effect.pages,[true,true,true]);
  assert.ok(!JSON.stringify(effect).includes(config.adminKey));
  assert.equal((await o.get('me')).actor.role,'owner');
});
