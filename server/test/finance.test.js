import test from 'node:test';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { purchaseQuote, startDb, startGodot, startNode, freePort, Player, assertOk, newId } from './helpers/stack.js';

test('EW-005 · clôtures réelles, vente, salaire hors connexion, rejeu et frontière de monde', async t => {
  const db = await startDb(), engine = await startGodot(await freePort()), engine2 = await startGodot(await freePort());
  const svc = await startNode(db.url, engine.port, {tickMs:3600000});
  const other = await startNode(db.url, engine2.port, {tickMs:3600000,worldId:2,worldCode:'ailleurs'});
  t.after(async () => { await other.stop(); await svc.stop(); await engine2.stop(); await engine.stop(); await db.stop(); });
  const a = new Player(svc.base, 'BudgetA'), b = new Player(svc.base, 'BudgetB');
  const history = p => p.http('GET','/v1/finance');
  assert.equal((await history(a)).status,401);
  for (const p of [a,b]) {
    await p.register();
    assert.deepEqual((await history(p)).points, []);
    assertOk(await p.cmd('FoundSociety',{name:p.name,family:'agriculture'}),'fondation');
  }
  await a.sync();
  const first = await history(a), initial = a.cash;
  assert.equal(first.points.length,1);
  assert.equal(first.points[0].cents,initial);
  const moveDay = async (days) => svc.pool.query('UPDATE daily_cash SET day=day-$1::int WHERE world_id=1 AND holding_id=$2 AND day=$3::date',[days,a.holdingId,first.since]);
  // Vieillir les observations entre les vraies commandes, sans attendre 91 jours.
  await moveDay(91);
  const buyId = newId(), payload = purchaseQuote(46);
  assertOk(await a.cmd('AcquireParcel',payload,buyId),'achat');
  assert.ok((await a.cmd('AcquireParcel',payload,buyId)).replayed);
  await a.sync();
  assert.equal(a.cash,initial-payload.price_cents);
  await moveDay(14);
  let report = await history(a);
  assert.equal(report.points.length,90);
  assert.equal(report.points[0].opening_cents,initial);
  assert.equal(report.points.at(-15).cents,a.cash);
  assert.equal(report.points.at(-14).cents,a.cash,'journée sans mouvement');
  // Un stock initial de test approvisionne le marché. L’annonce et son règlement sont réels.
  const eid = a.state.enterprises[0].id;
  await svc.pool.query("INSERT INTO stocks(world_id,holding_id,enterprise_id,product,qty) VALUES(1,$1,$2,'wheat',12)",[a.holdingId,eid]);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  assertOk(await a.cmd('ListProduct',{product:'wheat',qty:10,unit_cents:120}),'annonce');
  await b.sync();
  assertOk(await b.cmd('BuyListing',{listing_id:b.state.foreign_listings[0].id,qty:10}),'vente');
  await a.sync(); await b.sync();
  assert.equal(a.cash,initial-payload.price_cents+1188);
  assert.equal((await history(b)).points.at(-1).cents,b.cash);
  await moveDay(4);
  const before = a.cash;
  await a.http('POST','/v1/auth/logout',{});
  // Le serveur règle 24 heures de jeu sans que A soit connecté.
  svc.world.epochMs -= 24 * svc.world.tickMs;
  await svc.world.catchUp();
  await a.login(); await a.sync(-1);
  const wages = (await svc.pool.query("SELECT payload FROM events WHERE world_id=1 AND holding_id=$1 AND kind='WagesPaid' ORDER BY seq DESC LIMIT 1",[a.holdingId])).rows[0];
  assert.ok(wages);
  assert.equal(a.cash,before-wages.payload.total);
  report = await history(a);
  for (const days of [5,15,30,90]) {
    const window = report.points.slice(-days);
    assert.equal(window.length,days);
    assert.equal(window.at(-1).cents,a.cash);
    assert.equal(window[0].opening_cents,days===5 ? initial-payload.price_cents : initial);
  }
  assert.deepEqual((await a.http('GET','/v1/finance?holding_id='+b.holdingId+'&world_id=2')).points,report.points);
  const same = new Player(other.base,a.name);
  await same.login();
  assert.deepEqual((await history(same)).points,[]);
  assertOk(await same.cmd('FoundSociety',{name:'Autre',family:'agriculture'}),'fondation autre monde');
  assert.equal((await history(same)).points.length,1);
  assert.equal((await history(b)).points.length,1);
  if (process.env.FINANCE_CAPTURE_DIR) {
    const project = fileURLToPath(new URL('../../', import.meta.url));
    for (const size of ['844x390','640x320','1440x900']) {
      const dir = path.join(process.env.FINANCE_CAPTURE_DIR,size);
      await mkdir(dir,{recursive:true});
      const data = await mkdtemp(path.join(tmpdir(),'empire-finance-ui-'));
      const { stdout } = await promisify(execFile)(process.env.GODOT_BIN || 'godot', [
        '--path',project,'--rendering-method','gl_compatibility','--resolution',size,
        '--script','empire/tests/run_finance_tests.gd','--','--server',svc.base,
        '--user',a.name,'--password','motdepasse-test','--capture-dir',dir,
      ],{timeout:50000,env:{...process.env,XDG_DATA_HOME:data}});
      assert.match(stdout,/0 échec/);
      t.diagnostic(stdout.split('\n').find(line => line.startsWith('EW-005')));
    }
  }
});
