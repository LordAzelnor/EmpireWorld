import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { fixture } from './helpers/admin.js';
import { LEGAL, providers } from './helpers/pay.js';
import { sleep, waitFor } from './helpers/stack.js';
import { withdrawalEnd } from '../src/payments/index.js';
import { TERMS_VERSION } from '../src/legal.js';

test('délai de rétractation : 14 jours pleins à Paris, prolongé au lundi', () => {
  assert.equal(withdrawalEnd(new Date('2027-01-04T10:00:00Z')).toISOString(), '2027-01-18T23:00:00.000Z');   // lundi + 14 = lundi
  assert.equal(withdrawalEnd(new Date('2027-01-02T23:30:00Z')).toISOString(), '2027-01-18T23:00:00.000Z');   // dimanche à Paris + 14 = dimanche → lundi
  assert.equal(withdrawalEnd(new Date('2027-07-01T10:00:00Z')).toISOString(), '2027-07-15T22:00:00.000Z');   // heure d'été
});

test('achats en euros : vérifiés, livrés une seule fois, remboursés au prorata', async (t) => {
  const pay = await providers(t);
  const f = await fixture(t, 'https://console.test', 3600000, { payments: pay.config });
  const owner = await f.register('patronne'), buyer = await f.register('acheteuse'), other = await f.register('voisin');
  await owner.enroll(await f.provision(owner.id));
  const api = (who, method, path, body) => who.game.http(method, '/v1/shop' + path, body);
  const tokens = async (who = buyer) => { await who.game.sync(); return who.game.state.empire_tokens; };
  const row = async (id) => (await f.sql('SELECT * FROM purchases WHERE id=$1', [id]))[0];
  const reach = (id, state) => waitFor(async () => { const p = await row(id); return p.state === state && p; }, { what: `${id} ${state}`, timeout: 15000 });
  const lots = async (who = buyer) => f.sql('SELECT source,qty,left_qty FROM token_lots WHERE holding_id=$1 ORDER BY id', [who.game.holdingId]);
  const buy = (offer_id, price_cents, extra = {}) => ({ offer_id, price_cents, immediate: true, terms_version: TERMS_VERSION, ...extra });
  const stripe = (event) => pay.post(f.svc, event, f.now);

  await t.test('fermée par défaut, puis ouverte par le propriétaire seul', async () => {
    let shop = await api(buyer, 'GET', '');
    assert.equal(shop.open, false);
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 99))).error, 'sales_closed');
    assert.equal((await owner.request('preview', { category: 'legal', item: 'world', version: 0, value: { ...LEGAL, siret: '' }, params: {} })).status, 400);
    assert.equal((await owner.request('preview', { category: 'sales', item: 'world', version: 0, value: { open: true, countries: ['FR', 'BE'], testers: [] }, params: {} })).status, 400);
    await owner.publish('legal', 'world', LEGAL);
    for (const p of [owner, buyer, other]) assert.equal((await p.game.http('POST', '/v1/account/update', { field: 'terms', value: true, version: TERMS_VERSION })).status, 200);
    await owner.publish('sales', 'world', { open: true, countries: ['FR'], testers: [buyer.id] });
    shop = await api(buyer, 'GET', '');
    assert.deepEqual([shop.open, shop.channels, shop.offers.jetons_80.price_cents, shop.settings.enabled], [true, { stripe: true, google: true }, 99, false]);
    assert.equal(shop.offers.fondateur.once, true);
    assert.equal((await api(other, 'GET', '')).open, false, 'hors production, seuls les testeurs achètent');
  });

  await t.test('majorité, limite, prix et consentement exigés par le serveur', async () => {
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 99))).error, 'purchases_disabled');
    assert.equal((await api(buyer, 'POST', '/settings', { enabled: true, cap_cents: 1000 })).error, 'adult_required');
    assert.equal((await api(buyer, 'POST', '/settings', { enabled: true, adult: true, cap_cents: 50 })).error, 'bad_cap');
    const free = (await api(other, 'POST', '/settings', { enabled: true, adult: true, cap_cents: null })).settings;
    assert.deepEqual([free.enabled, free.cap_cents], [true, null], 'la limite est facultative');
    const first = (await api(other, 'POST', '/settings', { enabled: true, cap_cents: 3000 })).settings;
    assert.deepEqual([first.cap_cents, first.next_cap_from], [3000, null], 'une première limite vaut tout de suite');
    const none = (await api(other, 'POST', '/settings', { enabled: true, cap_cents: null })).settings;
    assert.deepEqual([none.cap_cents, none.next_cap_cents, Boolean(none.next_cap_from)], [3000, null, true], 'retirer la limite attend le mois suivant');
    assert.equal((await api(other, 'POST', '/settings', { enabled: false, cap_cents: 3000 })).settings.next_cap_from, null);
    const s = (await api(buyer, 'POST', '/settings', { enabled: true, adult: true, cap_cents: 2000 })).settings;
    assert.deepEqual([s.enabled, s.adult, s.cap_cents], [true, true, 2000]);
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 1))).error, 'offer_changed');
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 99, { immediate: false }))).error, 'consent_required');
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 99, { terms_version: '2000-01-01' }))).error, 'terms_changed');
    assert.equal((await api(buyer, 'POST', '/checkout', buy('releve_1', 30))).error, 'offer_unavailable');
    const up = (await api(buyer, 'POST', '/settings', { enabled: true, cap_cents: 5000 })).settings;
    assert.deepEqual([up.cap_cents, up.next_cap_cents], [2000, 5000], 'la hausse attend le mois suivant');
    const down = (await api(buyer, 'POST', '/settings', { enabled: true, cap_cents: 1500 })).settings;
    assert.deepEqual([down.cap_cents, down.next_cap_cents], [1500, null], 'la baisse vaut tout de suite');
    assert.equal((await f.sql('SELECT count(*)::int n FROM purchases'))[0].n, 0);
  });

  let first;
  await t.test('aucune commande du client ne crédite une offre en euros', async () => {
    const before = await tokens();
    for (const type of ['BuyPremiumOffer', 'purchase', 'PurchaseCredited']) assert.notEqual((await buyer.game.cmd(type, { offer_id: 'jetons_80', paid: true, price: 99 })).accepted, true);
    assert.equal((await buyer.game.cmd('AdminApply', {})).error, 'bad_type');
    assert.equal(await tokens(), before);
  });

  await t.test('fausse notification refusée, vraie notification doublée créditée une fois', async () => {
    first = await api(buyer, 'POST', '/checkout', buy('jetons_80', 99));
    assert.equal(first.url, 'https://checkout.example/pay');
    const form = pay.sessions.get(first.id).form;
    assert.deepEqual([form['line_items[0][price_data][unit_amount]'], form['line_items[0][price_data][currency]'], form.billing_address_collection, form.mode], ['99', 'eur', 'required', 'payment']);
    const event = pay.paid(first.id);
    assert.equal((await pay.post(f.svc, event, f.now, 'whsec_faux')).status, 400);
    assert.equal((await pay.post(f.svc, event, f.now - 3600000)).status, 400, 'notification rejouée plus tard');
    assert.equal((await stripe({ ...event, id: 'evt_reel', livemode: true })).status, 400);
    assert.equal((await stripe(pay.paid(first.id, 'FR', { payment_status: 'unpaid' }))).outcome, 'pending');
    assert.equal((await stripe(pay.paid(first.id, 'FR', { amount_total: 1 }))).outcome, 'mismatch');
    await sleep(300);
    assert.equal(await tokens(), 0);
    assert.equal((await f.sql("SELECT count(*)::int n FROM payment_failures WHERE channel='stripe'"))[0].n, 3);
    const answers = await Promise.all([stripe(event), stripe(event), stripe({ ...event, id: 'evt_autre' })]);
    assert.ok(answers.every((a) => a.status === 200));
    assert.deepEqual(answers.map((a) => a.outcome).sort(), ['already', 'duplicate', 'paid']);
    await reach(first.id, 'credited');
    assert.equal(await tokens(), 80);
    assert.deepEqual(await lots(), [{ source: 'purchase', qty: 80, left_qty: 80 }]);
    f.svc.mail.wake();
    const letter = await waitFor(() => f.letters.find((m) => m.subject.includes('Confirmation de ton achat')), { what: 'e-mail' });
    for (const text of ['0,99', '80 Jetons', 'Éditeur de test', first.id, 'DROIT DE RÉTRACTATION', 'livraison immédiate']) assert.ok(letter.text.includes(text), text);
  });

  await t.test('jetons les plus anciens d’abord, rétractation au prorata', async () => {
    const gift = await owner.publish('grant', buyer.id, { items: [{ kind: 'tokens', qty: 30 }] });
    assert.equal(gift.state, 'done');
    await buyer.game.sync();
    const offer = { offer_id: 'ducats_1000', price: 25, rewards: [{ type: 'ducats', qty: 1000 }], after_tokens: 85, after_cash: 0 };
    assert.equal((await buyer.game.cmd('BuyPremiumOffer', offer)).accepted, true);
    assert.deepEqual(await lots(), [{ source: 'purchase', qty: 80, left_qty: 55 }, { source: 'gift', qty: 30, left_qty: 30 }]);
    assert.equal((await api(other, 'POST', '/withdraw', { id: first.id })).status, 404, 'achat d’un autre joueur');
    const seen = (await api(buyer, 'GET', '/purchases')).purchases[0];
    assert.deepEqual([seen.withdraw, seen.withdraw_cents, seen.tokens_left], ['auto', 68, 55]);
    pay.down = true;
    const out = await api(buyer, 'POST', '/withdraw', { id: first.id });
    assert.deepEqual([out.state, out.refund_cents, out.tokens], ['refunding', 68, 55]);
    assert.equal((await api(buyer, 'POST', '/withdraw', { id: first.id })).error, 'refund_closed');
    assert.equal(await tokens(), 30, 'les jetons donnés restent');
    await waitFor(async () => (await row(first.id)).attempts > 0, { what: 'remboursement différé' });
    pay.down = false;
    f.now += 120000;
    f.svc.payments.wake();
    await reach(first.id, 'refunded');
    assert.deepEqual(pay.refunds.map((r) => r.amount), [68]);
    assert.equal((await stripe(pay.event('charge.refunded', { payment_intent: 'pi_' + first.id.slice(0, 8), amount_refunded: 68 }))).outcome, 'known');
    assert.equal((await f.sql('SELECT count(*)::int n FROM account_flags WHERE account_id=$1 AND kind<>$2', [buyer.id, 'mismatch']))[0].n, 0);
  });

  await t.test('arrêt entre le paiement et le crédit', async () => {
    const o = await api(buyer, 'POST', '/checkout', buy('jetons_80', 99));
    f.svc.payments.stopped = true;
    assert.equal((await stripe(pay.paid(o.id))).outcome, 'paid');
    assert.equal((await row(o.id)).state, 'paid');
    await f.restart();
    await reach(o.id, 'credited');
    assert.equal(await tokens(), 110);
    await f.restart();
    await sleep(500);
    assert.equal(await tokens(), 110, 'un seul crédit après un autre redémarrage');
    // Remboursé depuis le tableau de bord Stripe après une dépense : seuls les jetons restants de cet achat partent.
    assert.equal((await buyer.game.cmd('BuyPremiumOffer', { offer_id: 'ducats_1000', price: 25, rewards: [{ type: 'ducats', qty: 1000 }], after_tokens: 0, after_cash: 0 })).accepted, true);
    assert.equal((await buyer.game.cmd('BuyPremiumOffer', { offer_id: 'ducats_1000', price: 25, rewards: [{ type: 'ducats', qty: 1000 }], after_tokens: 0, after_cash: 0 })).accepted, true);
    const cash = (await buyer.game.sync()).state.society.cash;
    assert.deepEqual((await lots()).filter((l) => l.left_qty), [{ source: 'purchase', qty: 80, left_qty: 60 }]);
    assert.equal((await stripe(pay.event('charge.dispute.created', { payment_intent: 'pi_' + o.id.slice(0, 8) }))).outcome, 'disputed');
    await reach(o.id, 'disputed');
    assert.equal(await tokens(), 0);
    assert.equal(buyer.game.state.society.cash, cash, 'rien d’autre n’est repris');
    assert.equal((await f.sql("SELECT kind FROM account_flags WHERE account_id=$1 AND purchase_id=$2", [buyer.id, o.id]))[0].kind, 'disputed');
  });

  await t.test('pays exclu : remboursé en entier, jamais crédité', async () => {
    const o = await api(buyer, 'POST', '/checkout', buy('jetons_80', 99));
    assert.equal((await stripe(pay.paid(o.id, 'BE'))).outcome, 'country');
    await reach(o.id, 'refunded');
    assert.equal(pay.refunds.at(-1).amount, 99);
    assert.equal(await tokens(), 0);
  });

  await t.test('Pack Fondateur : trois contenus, une seule fois, équipe pleine en attente', async () => {
    await buyer.game.sync();
    const crew = buyer.game.state.employees.length, cash = buyer.game.state.society.cash;
    const full = Array.from({ length: 200 }, (_, i) => ({ ...buyer.game.state.employees[0], id: 500000 + i }));
    await f.svc.stop();
    const { rawQuery } = await import('./helpers/stack.js');
    await rawQuery(f.db.url, "UPDATE holdings SET extra=jsonb_set(extra,'{employees}',(extra->'employees')||$2::jsonb) WHERE id=$1", [buyer.game.holdingId, JSON.stringify(full)]);
    await f.start();
    const o = await api(buyer, 'POST', '/checkout', buy('fondateur', 499));
    assert.equal((await stripe(pay.paid(o.id))).outcome, 'paid');
    await waitFor(async () => (await row(o.id)).blocked === 'employee_cap_reached', { what: 'achat en attente' });
    assert.equal(await tokens(), 0);
    assert.ok(buyer.game.state.admin_notices.some((n) => n.title === 'Achat en attente'));
    await f.svc.stop();
    await rawQuery(f.db.url, "UPDATE holdings SET extra=jsonb_set(extra,'{employees}',(SELECT jsonb_agg(e) FROM jsonb_array_elements(extra->'employees') e WHERE (e->>'id')::bigint NOT BETWEEN 500000 AND 500199)) WHERE id=$1", [buyer.game.holdingId]);
    f.now += 120000;
    await f.start();
    await reach(o.id, 'credited');
    assert.equal(await tokens(), 50);
    assert.equal(buyer.game.state.society.cash, cash + 200000);
    assert.equal(buyer.game.state.employees.length, crew + 1);
    const elise = buyer.game.state.employees.find((e) => e.name === 'Élise Moreau');
    assert.equal(elise.spec, 'manufacturing');
    assert.equal((await api(buyer, 'POST', '/checkout', buy('fondateur', 499))).error, 'already_bought');
    assert.equal((await api(buyer, 'GET', '')).offers.fondateur.sold_out, true);
    assert.equal((await api(buyer, 'POST', '/withdraw', { id: o.id })).state, 'refund_requested', 'montant à fixer par l’éditeur');
    assert.equal(await tokens(), 50);
  });

  await t.test('Google Play : vérifié, crédité, consommé, annulé', async () => {
    assert.equal((await api(buyer, 'POST', '/settings', { enabled: true, cap_cents: 1500 })).status, 200);
    const start = () => api(buyer, 'POST', '/google/start', buy('jetons_80', 99));
    const o = await start();
    assert.equal((await api(buyer, 'POST', '/google/confirm', { token: 'jeton-inconnu' })).error, 'purchase_unverified');
    pay.play('jeton-achat-1', o.id, 'jetons_1200');
    assert.equal((await api(buyer, 'POST', '/google/confirm', { token: 'jeton-achat-1' })).error, 'purchase_unknown', 'produit différent de la commande');
    pay.play('jeton-achat-1', o.id, 'jetons_80', 'PENDING');
    assert.equal((await api(buyer, 'POST', '/google/confirm', { token: 'jeton-achat-1' })).state, 'pending');
    assert.equal(await tokens(), 50);
    pay.play('jeton-achat-1', o.id, 'jetons_80');
    assert.equal((await api(other, 'POST', '/google/confirm', { token: 'jeton-achat-1' })).error, 'purchase_unknown');
    f.now += 360000;
    f.svc.payments.wake();   // l'achat en attente est relu sans le jeu
    await reach(o.id, 'credited');
    assert.equal(await tokens(), 130);
    await waitFor(() => pay.consumed.length === 1, { what: 'achat consommé' });
    assert.equal((await api(buyer, 'POST', '/google/confirm', { token: 'jeton-achat-1' })).state, 'credited');
    assert.equal(await tokens(), 130);
    pay.voided.push({ purchaseToken: 'jeton-achat-1', voidedReason: 7 });
    f.svc.payments.voidedAt = 0;
    f.svc.payments.wake();
    await reach(o.id, 'disputed');
    assert.equal(await tokens(), 50);
    const partial = await start();
    pay.play('jeton-achat-2', partial.id, 'jetons_80');
    await api(buyer, 'POST', '/google/confirm', { token: 'jeton-achat-2' });
    await reach(partial.id, 'credited');
    assert.equal((await api(buyer, 'POST', '/withdraw', { id: partial.id })).state, 'refunding');
    await reach(partial.id, 'refunded');
    assert.deepEqual(pay.ordersRefunded, ['GPA.jeton-achat-2'], 'remboursement intégral par l’API');
  });

  await t.test('limite mensuelle vérifiée par le serveur', async () => {
    const s = (await api(buyer, 'GET', '')).settings;
    assert.ok(s.spent_cents > 0 && s.spent_cents + 1199 > 1500);
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_1200', 1199))).error, 'cap_reached');
    const both = await Promise.all([api(buyer, 'POST', '/checkout', buy('jetons_550', 599)), api(buyer, 'POST', '/checkout', buy('jetons_550', 599))]);
    assert.ok(both.filter((r) => r.id).length <= 1, 'deux commandes simultanées ne dépassent pas la limite');
    assert.equal((await api(buyer, 'POST', '/settings', { enabled: false })).settings.enabled, false);
    assert.equal((await api(buyer, 'POST', '/checkout', buy('jetons_80', 99))).error, 'purchases_disabled');
  });

  await t.test('solde et registre toujours égaux', async () => {
    const rows = await f.sql("SELECT coalesce((h.extra->>'empire_tokens')::bigint,0) balance,(SELECT coalesce(sum(left_qty),0)::bigint FROM token_lots l WHERE l.holding_id=h.id) held FROM holdings h");
    for (const r of rows) assert.equal(r.held, r.balance);
    assert.ok(crypto.randomUUID());
  });
});
