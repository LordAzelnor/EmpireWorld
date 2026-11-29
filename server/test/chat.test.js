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
  for (const p of [A, B]) {
    assert.equal((await p.cmd('FoundSociety', { name: 'Ma société', family: 'agriculture' })).accepted, true);
    assert.equal((await p.sync(-1)).username, p.name);
  }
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
  assert.equal(retry.message.is_own, true);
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
  const privateA = (await history(A, B)).messages;
  assert.deepEqual((await history(B, A)).messages, privateA.map(m => ({ ...m, is_own: !m.is_own })));
  assert.deepEqual(privateA.map(m => m.is_own), [true, true, false]);
  assert.equal((await inbox(A)).threads.length, 1);
  for (const [author, body] of [[A, 'Bonjour au monde'], [B, 'Bonjour de Bravo']]) {
    const sent = await post(author, null, body);
    assert.equal(sent.message.is_own, true);
    assert.equal(sent.message.author_name, 'Ma société');
    assert.equal(sent.message.author_username, author.name);
    for (const viewer of [A, B, C]) {
      await waitFor(() => seen(viewer, body));
      const live = viewer.frames.find(f => f.message?.id === sent.message.id).message;
      const saved = (await history(viewer, null)).messages.find(m => m.id === sent.message.id);
      for (const message of [live, saved]) {
        assert.equal(message.author_id, author.holdingId);
        assert.equal(message.author_username, author.name);
        assert.equal(message.is_own, viewer === author);
      }
    }
  }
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
  // Le répertoire suit les sessions WSS du monde. Deux onglets ne constituent qu'un joueur.
  const list = async p => (await p.http('GET', '/v1/chat/online')).players;
  const unread = async p => (await p.http('GET', '/v1/chat/mentions')).unread;
  const tab = new Player(svc.base, B.name);
  players.push(tab);
  await tab.login();
  await connect(tab);
  assert.deepEqual(await list(A), ['Bravo', 'Charlie']);
  assert.deepEqual(await list(D), []);
  C.closeWs();
  await waitFor(async () => !(await list(A)).includes('Charlie'));
  await connect(C);
  const mentioned = await post(C, null, '@Alpha et @bravo, salut @BRAVO. @Delta');
  await waitFor(() => B.frames.some(f => f.message?.id === mentioned.message.id && f.message.mention_unread));
  assert.ok(await unread(A));
  assert.ok(await unread(B));
  assert.equal(await unread(C), false);
  assert.equal(await unread(D), false);
  assert.equal((await history(B, null)).messages.at(-1).mention_unread, true);
  assert.equal((await history(C, null)).messages.at(-1).mention_unread, false);
  // La lecture de A conserve la mention de B. Le deuxième onglet de B la lit pour son compte.
  await read(A, null, [mentioned.message.id]);
  assert.equal(await unread(A), false);
  assert.equal(await unread(B), true);
  await read(tab, null, [mentioned.message.id]);
  await waitFor(() => B.frames.some(f => f.type === 'chat_mentions_read' && f.ids.includes(mentioned.message.id)));
  assert.equal(await unread(B), false);
  await post(C, null, 'adresse@Bravo.example et @BravoPlus');
  await post(C, B, 'Privé @Alpha');
  assert.equal(await unread(B), false);
  assert.equal(await unread(A), false);
  const againKey = newId();
  const again = await post(C, null, '@Bravo.', againKey);
  B.closeWs();
  await connect(B);
  assert.equal(await unread(B), true);
  await read(B, null, [again.message.id]);
  assert.equal((await post(C, null, '@Bravo.', againKey)).replayed, true);
  assert.equal(await unread(B), false);
  const logout = B.ws;
  await B.http('POST', '/v1/auth/logout', {});
  await waitFor(() => logout.readyState === logout.CLOSED);
});
