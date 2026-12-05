import { test } from 'node:test';
import assert from 'node:assert/strict';
import { freePort, startDb, startGodot, startNode, Player, assertOk, newId, rawQuery } from './helpers/stack.js';

test('boutique en ligne : achat en jetons unique, rejeu après redémarrage et inventaire privé', async () => {
  const db = await startDb();
  const port = await freePort();
  let godot, service;
  async function restart() {
    await service?.stop();
    await godot?.stop();
    godot = await startGodot(port);
    service = await startNode(db.url, port);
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
    const payload = { offer_id: 'atelier_art_deco', price: 90 };
    assert.equal((await buyer.cmd('BuyPremiumOffer', payload)).reason, 'insufficient_tokens');
    assert.equal((await buyer.cmd('BuyPremiumOffer', {offer_id: 'fondateur', price: 499, paid: true})).reason, 'offer_unavailable');

    // Crédit de recette injecté dans la base privée avant le rechargement du monde.
    await rawQuery(db.url, "UPDATE holdings SET extra = jsonb_set(extra, '{empire_tokens}', '120') WHERE id = $1", [buyer.holdingId]);
    await restart();
    buyer = await login('boutiquetest');
    assert.equal(buyer.state.empire_tokens, 120);
    const command = { command_id: newId(), type: 'BuyPremiumOffer', payload };
    const purchase = () => buyer.http('POST', '/v1/commands', command);
    const results = await Promise.all([purchase(), purchase()]);
    assert.ok(results.every(r => r.accepted));
    assert.deepEqual(results.map(r => r.replayed).sort(), [false, true]);
    assert.equal((await buyer.cmd('BuyPremiumOffer', payload)).reason, 'skin_owned');
    await restart();
    buyer = await login('boutiquetest');
    assert.equal((await purchase()).replayed, true);
    assert.equal(buyer.state.empire_tokens, 30);
    assert.deepEqual(buyer.state.owned_skins, ['atelier_art_deco']);
    const neighbour = await login('voisinboutique');
    assert.equal(neighbour.state.empire_tokens, 0);
    assert.deepEqual(neighbour.state.owned_skins, []);
    const events = await rawQuery(db.url, "SELECT count(*)::int AS n FROM events WHERE kind = 'PremiumOfferBought'");
    assert.equal(events[0].n, 1);
  } finally {
    await service?.stop();
    await godot?.stop();
    await db.stop();
  }
});
