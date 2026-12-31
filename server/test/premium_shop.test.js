import { test } from 'node:test';
import assert from 'node:assert/strict';
import { freePort, startDb, startGodot, startNode, Player, assertOk, newId, rawQuery, waitFor } from './helpers/stack.js';

test('boutique en ligne : achat en jetons unique, rejeu après redémarrage et inventaire privé', async () => {
  const db = await startDb();
  const port = await freePort();
  let godot, service;
  async function restart() {
    await service?.stop();
    await godot?.stop();
    godot = await startGodot(port);
    service = await startNode(db.url, port, { tickMs: 60000 });
  }
  async function login(name) {
    const player = new Player(service.base, name);
    await player.login();
    await player.sync();
    return player;
  }
  try {
    await restart();
    let buyer = new Player(service.base, 'boutiquetest');
    await buyer.register();
    assertOk(await buyer.cmd('FoundSociety', { name: 'Les Ateliers', family: 'agriculture' }));
    const other = new Player(service.base, 'voisinboutique');
    await other.register();
    assertOk(await other.cmd('FoundSociety', { name: 'La Verrerie', family: 'agriculture' }));
    // Sans textes publiés, ni clé de paiement, ni relais SMTP : on joue, on dépense ses jetons, l'euro reste fermé.
    const shop = await buyer.http('GET', '/v1/shop');
    assert.deepEqual([shop.status, shop.open, shop.settings.enabled], [200, false, false]);
    for (const [path, body, error] of [['checkout', { offer_id: 'jetons_80', price_cents: 99, immediate: true }, 'sales_closed'], ['google/start', { offer_id: 'jetons_80', price_cents: 99, immediate: true }, 'sales_closed']]) {
      const refused = await buyer.http('POST', '/v1/shop/' + path, body);
      assert.equal(refused.error, error, path);
    }
    for (const page of ['cgu', 'cgv', 'mentions', 'confidentialite']) assert.match(await (await buyer.http('GET', '/v1/legal/' + page, undefined, { raw: true })).text(), /Brouillon/);
    await waitFor(async () => (await buyer.http('GET', '/v1/status')).status === 200, { what: 'aucune alerte sans paiement' });
    const rewards = [{ type: 'recruit', qty: 3, allowed: ['E','D','C','B'] }];
    const payload = { offer_id: 'releve_3', price: 75, weights: {E:22,D:22,C:15,B:7}, rewards, after_tokens: 45 };
    assert.equal((await buyer.cmd('BuyPremiumOffer', payload)).reason, 'insufficient_tokens');
    for (const id of ['fondateur', 'bourse_imperiale', 'atelier_art_deco']) {
      assert.equal((await buyer.cmd('BuyPremiumOffer', {offer_id: id, paid: true})).reason, 'offer_unavailable');
    }

    // Compte de recette possédant déjà le skin EW-027 et un chantier du siège.
    assertOk(await buyer.cmd('AcquireParcel', {parcel_id:46,rank:1,price_cents:71493}));
    await rawQuery(db.url, "UPDATE holdings SET extra = extra || $1::jsonb WHERE id = $2",
      [JSON.stringify({ empire_tokens: 120, owned_skins: ['atelier_art_deco'] }), buyer.holdingId]);
    const plotId = 46;
    await rawQuery(db.url, "UPDATE holdings SET extra=jsonb_set(jsonb_set(extra,'{parcel_development,46,level}','3'),'{parcel_development,46,services,warehouse}',$1::jsonb) WHERE id=$2",
      [JSON.stringify({slot:0, level:1, upgrade_left:23, upgrade_to:2}), buyer.holdingId]);
    await restart();
    buyer = await login('boutiquetest');
    const initialTeam = buyer.state.employees.length;
    const initialCash = buyer.cash;
    payload.after_cash = initialCash;
    assert.equal((await buyer.cmd('BuyPremiumOffer', {...payload, price: 1})).reason, 'offer_changed');
    assert.equal((await buyer.cmd('BuyPremiumOffer', {...payload, weights: {B:1}})).reason, 'offer_changed');
    const command = { command_id: newId(), type: 'BuyPremiumOffer', payload };
    const purchase = () => buyer.http('POST', '/v1/commands', command);
    const results = await Promise.all([purchase(), purchase()]);
    assert.ok(results.every(r => r.accepted), JSON.stringify(results));
    assert.deepEqual(results.map(r => r.replayed).sort(), [false, true]);
    const recruits = results[0].events.find(e => e.type === 'PremiumOfferBought').payload.recruits;
    assert.equal(new Set(recruits.map(e => e.id)).size, 3);
    assert.ok(recruits.every(e => rewards[0].allowed.includes(e.rarity)));
    assert.deepEqual(results[0].events, results[1].events);

    const conversion = {offer_id: 'ducats_1000', rewards: [{type: 'ducats', qty: 1000}], price: 25,
      after_tokens: 20, after_cash: initialCash + 100000};
    assertOk(await buyer.cmd('BuyPremiumOffer', conversion));
    const boost = {target: {kind:'hq', epoch:buyer.state.parcel_development[plotId].epoch, id:plotId, level:2, hq_kind:'warehouse'}, mode:'finish',
      finished:true, units:0, after_ms:0, price:5, after_tokens:15};
    const boostId = newId();
    const completion = await buyer.cmd('AccelerateTask', boost, boostId);
    assertOk(completion);
    assert.ok(completion.events.some(e => e.type === 'HqUpgraded'));
    assert.equal((await buyer.cmd('AccelerateTask', boost)).reason, 'task_gone');
    await restart();
    buyer = await login('boutiquetest');
    const replay = await purchase();
    assert.equal(replay.replayed, true);
    assert.deepEqual(replay.events, results[0].events);
    assert.equal((await buyer.cmd('AccelerateTask', boost, boostId)).replayed, true);
    assert.equal(buyer.state.empire_tokens, 15);
    assert.equal(buyer.cash, initialCash + 100000);
    assert.equal(buyer.state.parcel_development[plotId].services.warehouse.level, 2);
    assert.equal(buyer.state.employees.length, initialTeam + 3);
    for (const emp of recruits) {
      assert.equal(buyer.state.employees.find(e => e.id === emp.id)?.name, emp.name);
    }
    assert.deepEqual(buyer.state.owned_skins, ['atelier_art_deco']);
    const neighbour = await login('voisinboutique');
    assert.equal(neighbour.state.empire_tokens, 0);
    assert.deepEqual(neighbour.state.owned_skins, []);
    const receiptId = results[0].events.find(e => e.type === 'PremiumOfferBought').payload.receipt_id;
    const pending = buyer.state.society.unseen_recruits[receiptId];
    assert.deepEqual(pending.map(e => [e.id, e.name, e.rarity, e.skills]), recruits.map(e => [e.id, e.name, e.rarity, e.skills]));
    assert.equal(neighbour.state.society.unseen_recruits?.[receiptId], undefined);
    assertOk(await buyer.cmd('RecruitRevealSeen', {receipt_id: receiptId}));
    assertOk(await buyer.cmd('RecruitRevealSeen', {receipt_id: receiptId}));
    await buyer.sync();
    assert.equal(buyer.state.society.unseen_recruits[receiptId], undefined);
    assert.equal(buyer.state.employees.length, initialTeam + 3);
    assert.equal(buyer.state.empire_tokens, 15);
    const events = await rawQuery(db.url, "SELECT kind, count(*)::int AS n FROM events WHERE kind IN ('PremiumOfferBought','TaskAccelerated') GROUP BY kind ORDER BY kind");
    assert.deepEqual(events, [{kind:'PremiumOfferBought', n:2}, {kind:'TaskAccelerated', n:1}]);
  } finally {
    await service?.stop();
    await godot?.stop();
    await db.stop();
  }
});
