// Scénario « Reconnexion » : coupure après la validation d'un achat et avant la réponse ; rejeu du même command_id, y compris après redémarrage.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { purchaseQuote, freePort, startDb, startGodot, startNode, crashNode, pickParcels, Player, waitFor, rawQuery, setupProducer, assertOk, newId } from './helpers/stack.js';

let db, godot, parcels, gport;
before(async () => {
  db = await startDb();
  gport = await freePort();
  godot = await startGodot(gport);
  parcels = await pickParcels(godot.port, 'agriculture', 6);
});
after(async () => { await godot?.stop(); await db?.stop(); });

async function seller(svc, name, parcel, qty = 10) {
  const S = new Player(svc.base, name); await S.register();
  await setupProducer(S, `Soc-${name}`, parcel);
  await waitFor(async () => { await S.sync(); return S.stock('wheat') >= qty; }, { what: `stock de ${name}`, timeout: 40000 });
  assertOk(await S.cmd('ListProduct', { product: 'wheat', qty, unit_cents: 120 }), 'annonce');
  return S;
}
async function buyer(svc, name, parcel) {
  const B = new Player(svc.base, name); await B.register();
  assertOk(await B.cmd('FoundSociety', { name: `Soc-${name}`, family: 'agriculture' }), 'fondation');
  assertOk(await B.cmd('AcquireParcel', purchaseQuote(parcel)), 'parcelle');
  await B.sync();
  return B;
}
const count = async (sql, p = []) => (await rawQuery(db.url, sql, p))[0].n;

test('réseau coupé après validation : le rejeu du même command_id restitue le résultat d\'origine, une seule livraison', async () => {
  const svc = await startNode(db.url, godot.port, { fault: 'drop_response:BuyListing' });
  try {
    const S = await seller(svc, 'sonia', parcels[0]);
    const B = await buyer(svc, 'bastien', parcels[1]);
    await B.connectWs();
    const cursor0 = B.cursor;
    const [sCash0, bCash0] = [(await S.sync(), S.cash), B.cash];
    const lid = B.state.foreign_listings[0].id;
    const id = newId();
    await assert.rejects(() => B.http('POST', '/v1/commands', { command_id: id, type: 'BuyListing', payload: { listing_id: lid, qty: 10 } }), 'la réponse n\'arrive jamais');
    // Côté base : l'achat est bien validé, une seule fois
    assert.equal(await count("SELECT count(*)::int AS n FROM events WHERE kind='ListingBought'"), 1);
    assert.equal((await rawQuery(db.url, "SELECT cash_cents FROM holdings WHERE name = 'Soc-bastien'"))[0].cash_cents, bCash0 - 1212);
    // Même command_id rejoué
    const again = await B.http('POST', '/v1/commands', { command_id: id, type: 'BuyListing', payload: { listing_id: lid, qty: 10 } });
    assert.equal(again.accepted, true); assert.equal(again.replayed, true);
    const stored = (await rawQuery(db.url, "SELECT result FROM commands WHERE command_id = $1", [id]))[0].result;
    assert.deepEqual(again.events, stored.events, 'résultat d\'origine restitué à l\'identique');
    assert.equal(await count("SELECT count(*)::int AS n FROM events WHERE kind='ListingBought'"), 1, 'une seule livraison');
    assert.equal((await rawQuery(db.url, "SELECT cash_cents FROM holdings WHERE name = 'Soc-bastien'"))[0].cash_cents, bCash0 - 1212, 'un seul débit');
    await S.sync();
    assert.equal(S.cash, sCash0 + 1188, 'un seul crédit');
    // Même identifiant, contenu différent : conflit
    const conflict = await B.http('POST', '/v1/commands', { command_id: id, type: 'BuyListing', payload: { listing_id: lid, qty: 9 } });
    assert.equal(conflict.status, 409); assert.equal(conflict.error, 'command_conflict');
    // La reconnexion restitue les événements manqués depuis le dernier curseur
    const missed = await B.sync(cursor0);
    assert.ok(missed.events.some((e) => e.type === 'ListingBought'), 'événement manqué restitué');
    assert.equal(missed.reset, false);
    assert.equal(B.stock('wheat'), 10, 'et l\'état à jour : le stock est là');
    B.closeWs();
  } finally { await svc.stop(); }
});

test('panne entre la validation SQL et la diffusion WSS, puis redémarrage COMPLET (service + serveur de jeu) : un seul débit, un seul crédit, une seule livraison', async () => {
  const ref = {};
  let svc = await startNode(db.url, godot.port, { fault: 'crash_after_commit:BuyListing', onCrash: async () => crashNode(ref.svc) });
  ref.svc = svc;
  const S = await seller(svc, 'serge', parcels[2], 10);
  const B = await buyer(svc, 'berthe', parcels[3]);
  await B.connectWs();
  const cursor0 = B.cursor;
  assert.equal(B.state.empire_tokens, 0, 'un nouveau joueur commence sans jetons');
  const lid = B.state.foreign_listings.find((l) => l.seller_name === 'Soc-serge').id;
  const bCash0 = B.cash;
  const sCash = (await S.sync(), S.cash);
  const id = newId();
  await assert.rejects(() => B.http('POST', '/v1/commands', { command_id: id, type: 'BuyListing', payload: { listing_id: lid, qty: 10 } }), 'le processus est mort avant de répondre');
  assert.equal(B.updates.length, 1, 'rien n\'a été diffusé en WSS (seule la mise à jour d\'accueil est arrivée)');
  B.closeWs();
  // Tout redémarre : le monde est rechargé depuis la base
  await godot.stop();
  // Soldes privés sauvegardés avant le redémarrage : compte crédité et ancien compte sans ce champ.
  await rawQuery(db.url, "UPDATE holdings SET extra = jsonb_set(extra, '{empire_tokens}', '37') WHERE id = $1", [B.holdingId]);
  await rawQuery(db.url, "UPDATE holdings SET extra = extra - 'empire_tokens' WHERE id = $1", [S.holdingId]);
  const godot2 = await startGodot(gport);
  godot.stop = godot2.stop;
  svc = await startNode(db.url, godot2.port);
  try {
    const B2 = new Player(svc.base, 'berthe'); await B2.login(); B2.cursor = cursor0;
    await B2.connectWs();   // reconnexion : « après » = dernier curseur connu
    const upd = B2.updates[0];
    assert.ok(upd.events.some((e) => e.type === 'ListingBought'), 'événement manqué restitué à la reconnexion');
    assert.equal(B2.stock('wheat'), 10, 'livraison présente dans l\'état restitué');
    assert.equal(B2.cash, bCash0 - 1212);
    assert.equal(B2.state.empire_tokens, 37, 'solde autoritaire chargé à la reconnexion WSS');
    const again = await B2.http('POST', '/v1/commands', { command_id: id, type: 'BuyListing', payload: { listing_id: lid, qty: 10 } });
    assert.equal(again.replayed, true); assert.equal(again.accepted, true, 'résultat d\'origine, même après redémarrage');
    await B2.sync();
    assert.equal(B2.cash, bCash0 - 1212, 'un seul débit'); assert.equal(B2.stock('wheat'), 10, 'une seule livraison');
    const S2 = new Player(svc.base, 'serge'); await S2.login(); await S2.sync();
    assert.equal(S2.cash, sCash + 1188, 'un seul crédit');
    assert.equal(S2.state.empire_tokens, 0, 'ancien compte sans jetons');
    assert.equal(await count("SELECT count(*)::int AS n FROM events WHERE kind='ListingBought'"), 2, 'deux achats au total dans ce fichier de tests (un par scénario), jamais deux pour la même commande');
    assert.equal(await count("SELECT count(*)::int AS n FROM commands WHERE command_id = $1", [id]), 1);
    B2.closeWs();
  } finally { await svc.stop(); }
});
