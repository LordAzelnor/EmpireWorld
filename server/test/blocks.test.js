import test from 'node:test';
import assert from 'node:assert/strict';
import { startDb, startGodot, startNode, freePort, pickParcels, setupProducer, assertOk, Player, newId, waitFor, sleep } from './helpers/stack.js';

test('EW-070 · bloquer un joueur', { timeout: 180000 }, async (t) => {
  const db = await startDb();
  let host, service; const players = [];
  t.after(async () => { for (const p of players) p.closeWs(); await service?.stop(); await host?.stop(); await db.stop(); });
  host = await startGodot(await freePort());
  const [parcel] = await pickParcels(host.port, 'agriculture', 1);
  service = await startNode(db.url, host.port, { tickMs: 1500 });
  const join = async (name, producer = false) => {
    const p = new Player(service.base, name);
    players.push(p); await p.register();
    if (producer) await setupProducer(p, name, parcel); else assertOk(await p.cmd('FoundSociety', { name, family: 'agriculture' }), 'fondation');
    await p.connectWs();
    p.heard = [];
    p.ws.on('message', (raw) => { const m = JSON.parse(raw); if (m.type !== 'update') p.heard.push(m); });
    return p;
  };
  const a = await join('Alix', true), b = await join('Basile'), c = await join('Chloe');
  const block = (who, whom, on = true) => who.http('POST', '/v1/blocks', { peer: whom.holdingId, block: on });
  const say = (who, channel, body) => who.http('POST', '/v1/chat/' + channel, { body, send_id: newId() });
  const read = async (who, channel) => (await who.http('GET', '/v1/chat/' + channel)).messages.map((m) => m.body);
  const friend = (who, whom, action, id) => who.http('POST', '/v1/friends', { peer: whom.holdingId, action, id });
  const deals = async (p) => { await p.sync(); return p.state.society.deals ?? []; };

  // Avant : amis, messages, un contrat actif et une proposition en attente de chaque côté.
  const id = (await friend(a, b, 'request')).relations[0].id;
  await friend(b, a, 'accept', id);
  assert.equal((await say(b, a.holdingId, 'privé avant')).status, 200);
  assert.equal((await say(b, 'global', 'général avant @Alix')).status, 200);
  assert.equal((await a.http('GET', '/v1/chat/mentions')).unread, true);
  await waitFor(async () => { await a.sync(); return a.stock('wheat') >= 8; }, { timeout: 40000, what: 'récolte' });
  const deal = { product: 'wheat', qty: 1, unit_cents: 95 };
  assertOk(await a.cmd('ProposeDeal', { ...deal, partner_id: b.holdingId, role: 'seller', recurrence: 'weekly' }), 'contrat');
  const offer = (await deals(b)).find((d) => d.peer_id === a.holdingId);
  assertOk(await b.cmd('AnswerDeal', { id: offer.id, accept: true }), 'contrat accepté');
  assertOk(await b.cmd('ProposeDeal', { ...deal, partner_id: a.holdingId, role: 'buyer', recurrence: 'once' }), 'proposition de Basile');
  assertOk(await a.cmd('ProposeDeal', { ...deal, partner_id: b.holdingId, role: 'seller', recurrence: 'once' }), 'proposition d’Alix');

  assert.equal((await new Player(service.base, 'Personne').http('GET', '/v1/blocks')).status, 401);
  assert.equal((await block(a, a)).status, 400);
  assert.equal((await a.http('POST', '/v1/blocks', { peer: 999999, block: true })).status, 404);
  b.heard.length = 0;
  const done = await block(a, b);
  assert.equal(done.status, 200, JSON.stringify(done));
  assert.deepEqual(done.blocked, [{ id: b.holdingId, username: 'Basile', name: 'Basile' }]);
  assert.equal((await block(a, b)).blocked.length, 1, 'bloquer deux fois ne change rien');

  // Messages : ceux d'avant et ceux d'après disparaissent pour Alix, pas pour Chloé.
  assert.deepEqual(await read(a, 'global'), []);
  assert.deepEqual(await read(a, b.holdingId), []);
  assert.deepEqual((await a.http('GET', '/v1/chat/inbox')).threads, []);
  assert.equal((await a.http('GET', '/v1/chat/inbox')).total, 0);
  assert.equal((await a.http('GET', '/v1/chat/mentions')).unread, false);
  a.heard.length = 0; c.heard.length = 0;
  assert.equal((await say(b, 'global', 'général après @Alix')).status, 200);
  await waitFor(() => c.heard.some((m) => m.type === 'chat_message'), { what: 'Chloé lit Basile' });
  await sleep(200);
  assert.equal(a.heard.some((m) => m.type === 'chat_message'), false, 'aucun message en direct');
  assert.equal((await a.http('GET', '/v1/chat/mentions')).unread, false);
  assert.equal((await read(c, 'global')).length, 2);

  // Contact : même réponse que pour un joueur absent, sans jamais dire « bloqué ».
  const absent = await friend(b, { holdingId: 999999 }, 'request');
  for (const refused of [await say(b, a.holdingId, 'privé après'), await friend(b, a, 'request')]) {
    assert.equal(refused.status, 404); assert.equal(refused.message, absent.message); assert.doesNotMatch(JSON.stringify(refused), /bloq|block/i);
  }
  assert.equal((await say(a, b.holdingId, 'à débloquer')).status, 409);
  assert.equal((await friend(a, b, 'request')).status, 409);
  assert.deepEqual((await a.http('GET', '/v1/friends')).relations, []);
  assert.deepEqual((await b.http('GET', '/v1/friends')).relations, []);
  assert.equal(b.heard.some((m) => /block/.test(m.type)), false, 'Basile n’est pas prévenu');
  assert.deepEqual((await b.http('GET', '/v1/blocks')).blocked, []);

  // Contrats : la proposition reçue tombe, l'envoi suivant est refusé, le contrat actif et le reste continuent.
  assertOk(await c.cmd('ProposeDeal', { ...deal, partner_id: a.holdingId, role: 'buyer', recurrence: 'once' }), 'proposition de Chloé');
  const mine = await deals(a), his = await deals(b);
  const between = (list, p, status) => list.filter((d) => d.peer_id === p.holdingId && d.status === status);
  assert.equal(between(mine, b, 'active').length, 1);
  assert.equal(between(his, a, 'active').length, 1);
  assert.deepEqual(between(mine, b, 'proposed').map((d) => d.proposer), ['player'], 'seule la proposition de Basile est annulée');
  assert.equal(between(his, a, 'ended').at(-1).end_reason, 'refused');
  assert.equal(between(mine, c, 'proposed').length, 1);
  const command = newId(), again = { ...deal, partner_id: a.holdingId, role: 'buyer', recurrence: 'once' };
  const refused = await b.cmd('ProposeDeal', again, command);
  assert.equal(refused.accepted, false); assert.equal(refused.reason, 'unknown_partner');
  assert.equal((await b.cmd('ProposeDeal', again, command)).replayed, true);
  assert.equal(between(await deals(a), b, 'proposed').length, 1);

  // Le marché ne change pas. Prix hors de portée des acheteurs simulés, qui prendraient sinon l'annonce à l'heure de jeu suivante (1,5 s ici).
  assertOk(await a.cmd('ListProduct', { enterprise_id: a.state.enterprises[0].id, product: 'wheat', qty: 1, unit_cents: 180 }), 'annonce');
  const { listings } = await b.http('GET', '/v1/market');
  await b.sync();
  assertOk(await b.cmd('BuyListing', { listing_id: b.state.foreign_listings.find((l) => l.product === 'wheat').id, qty: 1, enterprise_id: b.state.enterprises[0].id }), 'achat au marché');
  assert.equal(listings.length, 1);

  // Déblocage : les messages reviennent, pas l'amitié.
  assert.deepEqual((await block(a, b, false)).blocked, []);
  assert.equal((await read(a, 'global')).length, 2);
  assert.deepEqual(await read(a, b.holdingId), ['privé avant']);
  assert.equal((await say(b, a.holdingId, 'privé retrouvé')).status, 200);
  assert.deepEqual((await a.http('GET', '/v1/friends')).relations, []);
  assertOk(await a.cmd('AnswerDeal', { id: between(await deals(a), c, 'proposed')[0].id, accept: false }), 'refus à Chloé');
  assertOk(await b.cmd('ProposeDeal', again), 'proposition après déblocage');
});
