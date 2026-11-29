import { test } from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, freePort, Player, newId, waitFor } from './helpers/stack.js';

test('MP, non-lus, confidentialité, reprise et deux mondes sur la même base', async (t) => {
  const db = await startDb();
  const hosts = [], gateways = [], players = [];
  t.after(async () => {
    players.forEach(p => p.closeWs());
    for (const svc of gateways) await svc.stop();
    for (const host of hosts) await host.stop();
    await db.stop();
  });
  async function service(config = {}) {
    const host = await startGodot(await freePort());
    hosts.push(host);
    const svc = await startNode(db.url, host.port, { tickMs: 150000, ...config });
    gateways.push(svc);
    return svc;
  }
  let svc = await service({ fault: 'drop_response:ChatSend' });
  const other = await service({ worldId: 2, worldCode: 'ailleurs' });
  async function connect(p) {
    await p.connectWs();
    p.frames = [];
    p.ws.on('message', bytes => p.frames.push(JSON.parse(bytes.toString())));
  }
  async function join(server, name) {
    const p = new Player(server.base, name);
    players.push(p);
    await p.register();
    await connect(p);
    return p;
  }
  const A = await join(svc, 'Alpha'), B = await join(svc, 'Bravo'), C = await join(svc, 'Charlie');
  const D = await join(other, 'Delta');
  const url = peer => '/v1/chat/' + (peer?.holdingId ?? 'global');
  const post = (p, peer, body, key = newId()) => p.http('POST', url(peer), { body, send_id: key });
  const history = (p, peer, query = '') => p.http('GET', url(peer) + query);
  const inbox = p => p.http('GET', '/v1/chat/inbox');
  const read = (p, peer, ids) => p.http('POST', url(peer) + '/read', { ids });
  const seen = (p, body) => p.frames.some(f => f.type === 'chat_message' && f.message.body === body);

  const key = newId(), privateText = 'Rendez-vous privé A–B';
  await assert.rejects(post(A, B, privateText, key));
  const retry = await post(A, B, privateText, key);
  assert.equal(retry.replayed, true);
  await waitFor(() => seen(B, privateText));
  assert.equal((await history(B, A)).messages.length, 1);
  assert.equal((await post(A, C, privateText, key)).status, 409);
  const [two, three] = await Promise.all([post(A, B, 'Deuxième'), post(C, B, 'Troisième')]);
  assert.equal((await inbox(B)).total, 3);
  assert.equal((await inbox(B)).total, 3);
  assert.deepEqual((await inbox(B)).threads.map(r => r.unread).sort(), [1, 2]);
  await read(B, A, [retry.message.id, two.message.id, three.message.id]);
  assert.equal((await inbox(B)).total, 1);
  await read(B, C, [three.message.id]);
  assert.equal((await inbox(B)).total, 0);
  assert.equal((await history(C, A)).messages.length, 0);
  assert.equal(JSON.stringify(await C.sync(0)).includes(privateText), false);
  await post(B, A, 'Réponse');
  await waitFor(() => seen(A, 'Réponse'));
  assert.deepEqual((await history(B, A)).messages, (await history(A, B)).messages);
  assert.equal((await inbox(A)).threads.length, 1);
  await post(A, null, 'Bonjour au monde');
  await waitFor(() => seen(C, 'Bonjour au monde'));
  assert.equal((await inbox(B)).total, 0);
  assert.equal(seen(C, privateText), false);
  assert.equal(seen(D, 'Bonjour au monde'), false);
  assert.equal((await history(D, null)).messages.length, 0);
  assert.equal((await history(D, A)).status, 404);

  B.closeWs();
  const offline = await post(A, B, 'Pour ton retour');
  await connect(B);
  assert.equal((await inbox(B)).total, 1);
  assert.equal((await history(B, A)).messages.at(-1).id, offline.message.id);
  await read(B, A, [offline.message.id]);
  for (const p of [A, B, C]) p.closeWs();
  await svc.stop();
  gateways.splice(gateways.indexOf(svc), 1);
  svc = await startNode(db.url, hosts[0].port);
  gateways.push(svc);
  for (const p of [A, B, C]) { p.base = svc.base; await connect(p); }
  assert.equal((await inbox(B)).total, 0);
  assert.equal((await history(B, A)).messages.length, 4);
  assert.equal((await history(C, null)).messages[0].body, 'Bonjour au monde');
  assert.equal((await post(A, null, '   ')).status, 400);
  assert.equal((await post(A, null, 'é'.repeat(501))).status, 400);
  const burst = await Promise.all(Array.from({ length: 10 }, () => post(B, null, 'Bonjour')));
  assert.ok(burst.some(r => r.status === 429));
  assert.equal((await new Player(svc.base, '').http('GET', url(null))).status, 401);

  // Fixture antérieure au redémarrage, suffisamment longue pour obliger deux pages.
  await svc.pool.query(`INSERT INTO chat_messages(world_id,author_id,recipient_id,send_id,body)
    SELECT 1,$1,$2,'fixture-'||n,'page '||n FROM generate_series(1,38) n`, [A.holdingId, B.holdingId]);
  assert.equal((await history(B, A, '?before=1&after=1')).status, 400);
  assert.equal((await history(B, A, '?after=0')).messages[0].id, retry.message.id);
  const last = await history(B, A);
  const first = await history(B, A, '?before=' + last.messages[0].id);
  assert.equal(last.more, true);
  assert.equal(first.more, false);
  assert.equal(new Set([...first.messages, ...last.messages].map(m => m.id)).size, 42);
  assert.deepEqual((await history(B, A, '?after=' + first.messages.at(-1).id)).messages, last.messages);
  const logout = B.ws;
  await B.http('POST', '/v1/auth/logout', {});
  await waitFor(() => logout.readyState === logout.CLOSED);
});
