import test from 'node:test';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import { GODOT_BIN, PROJECT, purchaseQuote, startDb, startGodot, startNode, freePort, Player, assertOk, newId } from './helpers/stack.js';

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
  const sameSession = await same.login();
  assert.deepEqual((await history(same)).points,[]);
  assertOk(await same.cmd('FoundSociety',{name:'Autre',family:'agriculture'}),'fondation autre monde');
  assert.equal((await history(same)).points.length,1);
  assert.equal((await history(b)).points.length,1);
  const book = (p, query='') => p.http('GET','/v1/finance/transactions?days=90'+query);
  const own = await book(a);
  const sale = own.entries.find(x => x.reason==='Vente au marché');
  assert.equal(sale.details.gross, 1200);
  assert.equal(sale.details.fees, 12);
  assert.equal(sale.net, 1188);
  assert.equal(sale.after_cents - sale.before_cents, sale.net);
  assert.equal(own.entries.filter(x => x.reason==='Acquisition foncière').length,1);
  assert.ok(!own.entries.some(x => x.reason==='Achat au marché'));
  const purchase = (await book(b)).entries.find(x => x.reason==='Achat au marché');
  assert.equal(purchase.net, -(purchase.details.gross+purchase.details.fees));
  const outgoing = await book(a,'&flow=out');
  assert.equal(outgoing.income, own.income);
  assert.equal(outgoing.expenses, own.expenses);
  assert.ok(outgoing.entries.every(x=>x.net<0));
  const wagesTx = (await book(a,'&mode=away')).entries.find(x=>x.reason==='Salaires');
  assert.equal(wagesTx.net, -wages.payload.total);
  assert.ok(wagesTx.details.employees[0].name);
  assert.equal((await book(a,'&mode=auto')).entries.filter(x=>x.seq===wagesTx.seq).length,1);
  assert.equal((await book(same)).entries.length,1);
  await svc.world.mutex.run(() => svc.world.reloadAll());
  assert.deepEqual((await book(a)).entries,own.entries);

  // Frontières UTC et pagination du journal, sur la société du monde isolé.
  const midnight = Date.parse(new Date().toISOString().slice(0,10)+'T00:00:00Z');
  await other.pool.query(`INSERT INTO cash_entries(world_id,holding_id,seq,at_ms,mode,reason,source,net,before_cents,after_cents,details)
    SELECT 2,$1,100+i,$2::bigint-1,'auto','Vente en rayon','Recette',100,i*100,(i+1)*100,'{}' FROM generate_series(0,59) i`,[sameSession.holding_id,midnight]);
  const yesterday = '/v1/finance/transactions?days=-1&mode=auto';
  const page1 = await same.http('GET',yesterday);
  assert.equal(page1.entries.length,50);
  assert.equal(page1.income,6000);
  assert.ok(page1.more);
  const last = page1.entries.at(-1);
  const page2 = await same.http('GET',yesterday+'&ms='+last.at_ms+'&seq='+last.seq);
  assert.equal(page2.entries.length,10);
  assert.ok(!page2.more);
  assert.equal(page2.income,page1.income);
  assert.equal(new Set([...page1.entries,...page2.entries].map(x=>x.seq)).size,60);
  assert.equal((await same.http('GET','/v1/finance/transactions?days=1&mode=auto')).income,0);
  const justOut = await same.http('GET',yesterday+'&flow=out');
  assert.deepEqual(justOut.entries,[]);
  assert.equal(justOut.income,page1.income);
  // Écran Finance du vrai client, sur ce monde : sans fenêtre à chaque passage, en trois tailles avec FINANCE_CAPTURE_DIR.
  const captures = process.env.FINANCE_CAPTURE_DIR;
  for (const size of captures ? ['844x390','640x320','1440x810'] : ['844x390']) {
    const data = await mkdtemp(path.join(tmpdir(),'empire-finance-ui-'));
    t.after(() => rm(data,{recursive:true,force:true}));
    const args = ['--path',PROJECT,'--resolution',size,...(captures ? ['--rendering-method','gl_compatibility'] : ['--headless']),
      '--script','res://empire/tests/run_finance_tests.gd','--','--server',svc.base,'--user',a.name,'--password','motdepasse-test'];
    if (captures) {
      const dir = path.join(captures,size);
      await mkdir(dir,{recursive:true});
      args.push('--capture-dir',dir);
    }
    const { stdout, stderr } = await promisify(execFile)(GODOT_BIN,args,{timeout:60000,env:{...process.env,XDG_DATA_HOME:data,APPDATA:data,LOCALAPPDATA:data}});
    assert.doesNotMatch(stdout+stderr,/SCRIPT ERROR|ÉCHEC/);
    assert.match(stdout,/EW-005 .* 0 échec/);
    t.diagnostic(stdout.split('\n').find(line => line.startsWith('EW-005')).trim());
  }
  // EW-070 : le client vient de licencier son employé depuis la fiche.
  if (!captures) assert.equal((await svc.pool.query('SELECT 1 FROM free_employees WHERE world_id=1')).rowCount,1);
});
