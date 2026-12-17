import test from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, freePort, Player, waitFor } from './helpers/stack.js';

test('EW-053 · relations privées, consentement et concurrence', {timeout: 180000}, async t => {
  const db = await startDb();
  const services = [], hosts = [], players = [];
  t.after(async () => {
    for (const p of players) p.closeWs();
    for (const s of services) await s.stop();
    for (const h of hosts) await h.stop();
    await db.stop();
  });
  async function service(config) {
    const h = await startGodot(await freePort());
    hosts.push(h);
    const s = await startNode(db.url, h.port, {tickMs: 180000, ...config});
    services.push(s);
    return s;
  }
  async function join(s, name) {
    const p = new Player(s.base, name);
    players.push(p);
    await p.register();
    assert.equal((await p.cmd('FoundSociety',{name,family:'agriculture'})).accepted,true);
    await p.connectWs();
    p.signals=0;
    p.ws.on('message', raw => { if (JSON.parse(raw).type==='friends_changed') p.signals++; });
    return p;
  }
  const s = await service({});
  const migration = await s.pool.query(
    'SELECT migration_name FROM _prisma_migrations WHERE migration_name=$1 AND finished_at IS NOT NULL',
    ['0018_amis']);
  assert.equal(migration.rowCount, 1);
  t.diagnostic('0018_amis appliquée une seule fois sur la base de recette');
  const a = await join(s, 'Amicalpha'), b = await join(s, 'Amibravo'), c = await join(s,'Amicharlie');
  const get = async p => (await p.http('GET','/v1/friends')).relations;
  const act = (p, other, action, id) => p.http('POST','/v1/friends',{peer:other.holdingId,action,id});
  assert.equal((await new Player(s.base,'Inconnu').http('GET','/v1/friends')).status,401);
  assert.equal((await act(a,a,'request')).status,400);
  const added=await act(a,b,'request');
  assert.equal(added.status,200,JSON.stringify(added));
  const id=added.relations[0].id;
  assert.deepEqual(await get(a),[{id,peer:b.holdingId,state:'sent'}]);
  assert.deepEqual(await get(b),[{id,peer:a.holdingId,state:'received'}]);
  await waitFor(()=>a.signals>0 && b.signals>0);
  assert.equal(c.signals,0);
  assert.deepEqual(await get(c),[]);
  assert.equal((await act(c,b,'accept',id)).status,409);
  assert.equal((await act(a,b,'accept',id)).status,409);
  assert.equal((await act(b,a,'cancel',id)).status,409);
  await Promise.all([act(a,b,'request'),act(b,a,'request')]);
  assert.deepEqual(await get(b),[{id,peer:a.holdingId,state:'received'}]);
  assert.equal((await act(b,a,'decline',id)).status,200);
  assert.deepEqual(await get(a),[]);
  const again=(await act(a,b,'request')).relations[0].id;
  assert.notEqual(id,again);
  assert.equal((await act(b,a,'accept',id)).status,409);
  await act(a,b,'cancel',again);
  assert.deepEqual(await get(b),[]);
  await Promise.all([act(a,b,'request'),act(b,a,'request')]);
  const rows=await get(a);
  assert.equal(rows.length,1);
  const [recipient,sender]=rows[0].state==='sent'?[b,a]:[a,b];
  assert.equal((await act(recipient,sender,'accept',rows[0].id)).status,200);
  assert.equal((await get(a))[0].state,'friends');
  assert.equal((await get(b))[0].state,'friends');
  const current = {id:rows[0].id, peer:b.holdingId, state:'friends'};
  assert.deepEqual((await act(a,b,'request')).relations, [current], 'une seconde demande garde la même amitié');
  assert.equal((await act(c,b,'remove',current.id)).status,409);
  a.closeWs();
  const resumed = new Player(s.base, a.name);
  players.push(resumed);
  assert.equal((await resumed.login()).status,200);
  await resumed.connectWs();
  assert.deepEqual(await get(resumed), [current], 'lien conservé après reconnexion');
  assert.equal((await act(sender,recipient,'cancel',rows[0].id)).status,409);
  assert.equal((await act(resumed,b,'remove',rows[0].id)).status,200);
  assert.deepEqual(await get(b),[]);
  const elsewhere = await service({worldId:2,worldCode:'ailleurs'});
  const d=await join(elsewhere,'Amidelta');
  assert.equal((await act(a,d,'request')).status,404);
  assert.deepEqual(await get(d),[]);
});
