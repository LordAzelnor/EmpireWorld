import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fixture } from './helpers/admin.js';
import { LEGAL, providers } from './helpers/pay.js';
import { Player, assertOk, newId, purchaseQuote, rawQuery, waitFor } from './helpers/stack.js';
import { TERMS_VERSION } from '../src/legal.js';
import { purge } from '../src/retention.js';

const DAY = 86400000;

test('EW-070 · supprimer un compte sans rien prendre aux autres', { timeout: 240000 }, async (t) => {
  const folder = await mkdtemp(path.join(tmpdir(), 'ew-suppressions-')), registry = path.join(folder, 'prive', 'suppressions.jsonl');
  const pay = await providers(t);
  const f = await fixture(t, 'https://console.test', 150000, { payments: pay.config, deletionsFile: registry });
  t.after(() => rm(folder, { recursive: true, force: true }));
  // Par la liaison du serveur : le monde n'en garde qu'une, en ouvrir une seconde peut couper l'une ou l'autre.
  const { ids: [p1, p2, q] } = await f.svc.world.link.request('pick_parcels', { family: 'agriculture', count: 3, skip: [], owned: 0 });
  const owner = await f.register('patronne'), a = await f.register('Partante'), b = await f.register('Voisin'), c = await f.register('Temoin');
  await owner.enroll(await f.provision(owner.id));
  const lines = () => readFileSync(registry, 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  const form = async (launch, method, url, body) => {
    const res = await fetch(f.svc.base + '/v1/account/form' + url, { method, headers: { authorization: 'Bearer ' + launch, 'content-type': 'application/json' }, body: body && JSON.stringify(body) });
    return { status: res.status, ...(await res.json()) };
  };
  const open = async (login) => (await a.game.http('POST', '/v1/account/open', { login, password: 'motdepasse-test' })).launch;
  const act = (body) => owner.request('act', { reason: 'Recette automatique', ...body });
  const requests = async () => (await owner.request('data/requests')).requests;
  const step = async (n) => { f.svc.world.epochMs -= n * f.svc.world.tickMs; await f.svc.world.catchUp(); };
  const say = (who, channel, body) => who.game.http('POST', '/v1/chat/' + channel, { body, send_id: newId() });
  const deals = async (who) => { await who.game.sync(); return who.game.state.society.deals ?? []; };
  const sale = (pid) => Object.values(c.game.state.world_sales).find((s) => s.pid === pid);
  const own = async (who, pid, rank) => {
    assertOk(await who.game.cmd('AcquireParcel', purchaseQuote(pid, rank)), 'parcelle');
    assertOk(await who.game.cmd('BuildBuilding', { parcel_id: pid, building_id: 'field_wheat' }), 'champ');
    await who.game.sync();
  };
  const sell = async (who, pid) => {
    const st = who.game.state, field = st.buildings.find((x) => x.parcel_id === pid);
    const seal = ['resale-v2', pid, st.parcel_development[pid].epoch, st.society.sale_seq ?? 0, { level: 1, pads: [], sites: [[field.type, 0, 1]] }, st.employees.filter((e) => e.assigned === field.id).map((e) => e.id), 1000, 24];
    assertOk(await who.game.cmd('PublishParcelSale', { parcel_id: pid, price_cents: 50000, confirmed: true, quote: createHash('sha256').update(JSON.stringify(seal)).digest('hex') }), 'vente aux enchères');
  };
  const bid = async (who, pid) => {
    await c.game.sync();
    const s = sale(pid);
    assertOk(await who.game.cmd('BidParcelSale', { sale_id: s.id, version: s.version, parcel_id: pid, last_bid_cents: 0, minimum_cents: s.start, bid_cents: s.start, pricing: 2 }), 'mise');
  };

  await t.test('une vraie vie de joueur', async () => {
    await own(a, p1, 1); await own(b, q, 1); await own(a, p2, 2);
    const st = a.game.state;
    assertOk(await a.game.cmd('AssignEmployee', { employee_id: 1000000, building_id: st.buildings.find((x) => x.parcel_id === p1).id }), 'employé');
    assertOk(await a.game.cmd('StartProduction', { parcel_id: p1, line: 0, recipe: 0, count: 240 }), 'production');
    for (let i = 0; i < 12 && a.game.stock('wheat') < 12; i++) { await step(2); await a.game.sync(); }
    assert.ok(a.game.stock('wheat') >= 12, 'récolte');
    assertOk(await a.game.cmd('ListProduct', { product: 'wheat', qty: 3, unit_cents: 95 }), 'annonce');
    const deal = { product: 'wheat', qty: 1, unit_cents: 95 };
    assertOk(await a.game.cmd('ProposeDeal', { ...deal, partner_id: b.game.holdingId, role: 'seller', recurrence: 'weekly' }), 'contrat');
    assertOk(await b.game.cmd('AnswerDeal', { id: (await deals(b)).find((d) => d.peer_id === a.game.holdingId).id, accept: true }), 'contrat accepté');
    assertOk(await a.game.cmd('ProposeDeal', { ...deal, partner_id: c.game.holdingId, role: 'seller', recurrence: 'once' }), 'proposition');
    await sell(a, p2); await sell(b, q);
    b.free = (await b.game.sync(), b.game.cash); a.free = (await a.game.sync(), a.game.cash);
    await bid(b, p2); await bid(a, q);
    await b.game.sync(); assert.equal(b.game.cash, b.free - 50000, 'la mise de Voisin est réservée');
    const { relations: [r] } = await a.game.http('POST', '/v1/friends', { peer: b.game.holdingId, action: 'request' });
    await b.game.http('POST', '/v1/friends', { peer: a.game.holdingId, action: 'accept', id: r.id });
    assert.equal((await say(a, 'global', 'Bonjour @Voisin')).status, 200);
    assert.equal((await say(a, b.game.holdingId, 'privé de Partante')).status, 200);
    assert.equal((await say(b, 'global', 'Merci @Partante')).status, 200);
    // Un achat en euros, livré.
    await owner.publish('legal', 'world', LEGAL);
    for (const p of [owner, a, b, c]) await p.game.http('POST', '/v1/account/update', { field: 'terms', value: true, version: TERMS_VERSION });
    await owner.publish('sales', 'world', { open: true, countries: ['FR'], testers: [a.id] });
    assert.equal((await a.game.http('POST', '/v1/shop/settings', { enabled: true, adult: true, cap_cents: 2000 })).status, 200);
    const order = await a.game.http('POST', '/v1/shop/checkout', { offer_id: 'jetons_80', price_cents: 99, immediate: true, terms_version: TERMS_VERSION });
    a.purchase = (await f.sql('SELECT id FROM purchases'))[0].id;
    assert.ok(order.url, JSON.stringify(order));
    // Un paiement encore en route retient la suppression.
    a.pay = () => pay.post(f.svc, pay.paid(a.purchase), f.now);
  });

  await t.test('demande : avertissement, e-mail, annulation par le joueur et par l’assistance', async () => {
    const launch = await open('partante');
    assert.equal((await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'faux' })).error, 'current_password');
    assert.deepEqual((await form(launch, 'GET', '/deletion')).due_ms, null);
    const made = await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'motdepasse-test' });
    assert.equal(made.due_ms, f.now + 7 * DAY);
    assert.equal((await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'motdepasse-test' })).due_ms, made.due_ms, 'une seconde demande ne repousse rien');
    await waitFor(() => f.letters.find((m) => m.subject.startsWith('Empire World · Ton compte sera supprimé le')), { what: 'e-mail de demande' });
    assert.equal((await a.game.http('GET', '/v1/account')).deletion_ms, made.due_ms);
    assert.equal((await a.game.sync()).status, 200, 'le compte se joue pendant les 7 jours');
    assert.equal((await form(launch, 'POST', '/deletion/cancel', {})).ok, true);
    assert.equal((await form(launch, 'POST', '/deletion/cancel', {})).error, 'deletion_closed');
    assert.equal((await a.game.http('GET', '/v1/account')).deletion_ms, null);
    await waitFor(() => f.letters.find((m) => m.subject.includes('Suppression annulée')), { what: 'e-mail d’annulation' });

    await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'motdepasse-test' });
    const [r] = (await requests()).filter((x) => !x.completed_at);
    assert.equal(+new Date(r.due_at), f.now + 7 * DAY);
    assert.equal((await act({ act: 'answer', request: r.id, answer: 'Réponse.' })).error, 'deletion_open', 'répondre ne ferme pas une suppression');
    assert.equal((await act({ act: 'deletion_cancel', account: a.id })).ok, true);
    assert.equal((await act({ act: 'deletion_cancel', account: a.id })).status, 409);
    assert.equal((await requests()).some((x) => !x.completed_at), false);
    const ownerForm = (await owner.game.http('POST', '/v1/account/open', { login: 'patronne', password: 'motdepasse-test' })).launch;
    assert.equal((await form(ownerForm, 'POST', '/rights', { kind: 'erasure', current: 'motdepasse-test' })).error, 'admin_account');
    assert.deepEqual(lines().map((l) => l.quoi), ['demande', 'annulation', 'demande', 'annulation']);
    assert.doesNotMatch(readFileSync(registry, 'utf8'), /partante/i, 'aucune donnée personnelle dans le registre');
  });

  const copy = f.db.url.replace(/\/empire$/, '/avant');
  await t.test('exécution : engagements rendus, données effacées, preuves gardées', async () => {
    assert.equal((await a.pay()).status, 200);
    await waitFor(async () => (await f.sql('SELECT state FROM purchases'))[0].state === 'credited', { what: 'achat livré' });
    await a.game.sync(); assert.equal(a.game.state.empire_tokens, 80);
    // La base telle qu'une sauvegarde d'avant la demande la rendrait.
    await f.svc.stop();
    await rawQuery(f.db.url.replace(/\/empire$/, '/postgres'), 'CREATE DATABASE avant TEMPLATE empire');
    await f.start();
    const launch = await open('partante'), warned = await form(launch, 'GET', '/deletion');
    assert.deepEqual([warned.tokens, warned.refundable], [80, 1]);
    await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'motdepasse-test' });
    await f.svc.deletions.sweep();
    assert.equal((await a.game.sync()).status, 200, 'rien avant l’échéance');
    f.now += 7 * DAY + 1000;
    await f.sql("UPDATE purchases SET state='refunding',refund_cents=0 WHERE id=$1", [a.purchase]);
    await f.svc.deletions.sweep();
    assert.equal((await requests()).find((x) => !x.completed_at).waiting, 'paiement');
    assert.equal((await f.sql('SELECT deleted_at FROM accounts WHERE id=$1', [a.id]))[0].deleted_at, null, 'un remboursement en cours se termine d’abord');
    await f.sql("UPDATE purchases SET state='credited',refund_cents=NULL WHERE id=$1", [a.purchase]);
    await a.game.connectWs();
    const closed = once(a.game.ws, 'close');
    await f.svc.deletions.sweep();
    await closed;

    // Voisin et Temoin retrouvent exactement ce qui leur appartient.
    await b.game.sync(); await c.game.sync();
    assert.equal(b.game.cash, b.free, 'la mise réservée est rendue');
    const contract = (await deals(b)).find((d) => d.peer_id === a.game.holdingId);
    assert.deepEqual([contract.status, contract.end_reason, contract.partner], ['ended', 'account_removed', 'Joueur supprimé']);
    assert.ok((await deals(c)).filter((d) => d.peer_id === a.game.holdingId).every((d) => d.status === 'ended'));
    assert.equal(sale(p2), undefined, 'sa vente est annulée');
    assert.deepEqual([sale(q).bid, sale(q).count], [0, 0], 'la vente de Voisin continue sans son offre');
    await bid(c, q);
    assert.deepEqual((await b.game.http('GET', '/v1/friends')).relations, []);
    assert.equal(Object.values(b.game.state.world_owners ?? {}).some((o) => o.holding_id === a.game.holdingId), false);

    // Il ne reste rien de lui, sauf ses messages sans nom et sa preuve d'achat.
    const [account] = await f.sql('SELECT * FROM accounts WHERE id=$1', [a.id]);
    assert.deepEqual([account.username, account.password_hash, account.marketing], ['Joueur supprimé', '-', false]);
    for (const table of ['account_emails', 'sessions', 'marketing_choices', 'terms_acceptances', 'purchase_settings']) assert.equal((await f.sql(`SELECT 1 FROM ${table} WHERE account_id=$1`, [a.id])).length, 0, table);
    for (const table of ['parcel_owners', 'enterprises', 'stocks', 'listings', 'cash_entries', 'daily_cash', 'events', 'commands', 'unread_chat_mentions', 'deadlines']) assert.equal((await f.sql(`SELECT 1 FROM ${table} WHERE holding_id=$1`, [a.game.holdingId])).length, 0, table);
    const [h] = await f.sql('SELECT * FROM holdings WHERE id=$1', [a.game.holdingId]);
    assert.deepEqual([h.name, h.registration_name, h.founded, h.avatar, h.extra.employees?.length ?? 0, h.extra.empire_tokens ?? 0], ['', '', false, null, 0, 0]);
    assert.doesNotMatch(JSON.stringify([h, account]), /partante/i);
    const free = await f.sql('SELECT employee FROM free_employees');
    assert.deepEqual(free.map((r) => [r.employee.name, r.employee.assigned]), [['Marc Lefèvre', 0]], 'son employé attend au bureau');
    const [proof] = await f.sql('SELECT p.state,d.proof,l.left_qty FROM purchases p JOIN account_deletions d USING(account_id) JOIN token_lots l ON l.purchase_id=p.id WHERE d.completed_at IS NOT NULL');
    assert.deepEqual([proof.state, proof.proof, proof.left_qty], ['credited', { username: 'Partante', email: 'partante@example.test' }, 0]);
    const talk = (await b.game.http('GET', '/v1/chat/global')).messages.find((m) => m.body === 'Bonjour @Voisin');
    assert.deepEqual([talk.author_name, talk.author_username], ['Joueur supprimé', 'Joueur supprimé']);
    assert.equal((await b.game.http('GET', '/v1/chat/' + a.game.holdingId)).messages[0].body, 'privé de Partante');
    assert.equal((await say(b, a.game.holdingId, 'tu es là ?')).status, 404);
    assert.equal((await b.game.http('POST', '/v1/friends', { peer: a.game.holdingId, action: 'request' })).status, 404);
    assert.equal((await b.game.cmd('ProposeDeal', { partner_id: a.game.holdingId, role: 'buyer', product: 'wheat', qty: 1, unit_cents: 95, recurrence: 'once' })).accepted, false);
    await waitFor(() => f.letters.find((m) => m.to === 'partante@example.test' && m.subject.includes('Ton compte est supprimé')), { what: 'e-mail de fin' });
    for (const login of ['partante', 'partante@example.test', '#' + a.id]) assert.equal((await b.game.http('POST', '/v1/account/open', { login, password: 'motdepasse-test' })).error, 'bad_credentials');
    assert.equal((await owner.request('data/players')).users.some((u) => u.id === a.id), false);
    assert.equal((await requests()).filter((x) => x.kind === 'erasure' && !x.completed_at).length, 0);
    // Le monde continue, redémarre, et la parcelle est de nouveau à prendre.
    await step(2); await f.restart(); await step(1); await c.game.sync();
    assertOk(await c.game.cmd('AcquireParcel', purchaseQuote(p1, 1)), 'parcelle rendue au monde');
    assert.deepEqual(lines().slice(-2).map((l) => l.quoi), ['demande', 'suppression']);
  });

  await t.test('restauration d’une sauvegarde d’avant : la suppression est rejouée', async () => {
    // Le même pseudo et la même adresse servent à un nouveau compte : il ne doit pas être touché.
    const again = await f.register('Partante');
    const count = lines().length;
    await f.svc.stop();
    await rawQuery(f.db.url.replace(/\/empire$/, '/postgres'), 'ALTER DATABASE empire RENAME TO apres');
    await rawQuery(copy.replace(/\/avant$/, '/postgres'), 'ALTER DATABASE avant RENAME TO empire');
    await f.start();
    assert.equal((await f.sql("SELECT count(*)::int n FROM accounts WHERE username='Partante' AND id=$1", [again.id]))[0].n, 0, 'le nouveau compte n’existait pas dans la copie');
    await waitFor(async () => (await f.sql('SELECT deleted_at FROM accounts WHERE id=$1', [a.id]))[0].deleted_at, { what: 'suppression rejouée' });
    await b.game.login(); await b.game.sync();
    assert.equal(b.game.cash, b.free);
    assert.equal((await f.sql('SELECT count(*)::int n FROM parcel_owners WHERE holding_id=$1', [a.game.holdingId]))[0].n, 0);
    assert.equal(lines().length, count + 1, 'la reprise est notée une fois');
    await f.restart(); await f.svc.deletions.sweep();
    assert.equal(lines().length, count + 1, 'un second démarrage ne refait rien');
  });

  await t.test('conservation : 12 mois pour les messages et les journaux, 10 ans pour les preuves', async () => {
    assert.equal((await say(b, 'global', 'message récent')).status, 200);
    const [m] = await f.sql("SELECT id::text FROM chat_messages WHERE body='Merci @Partante'");
    const [{ id: report }] = await f.sql(`INSERT INTO admin_reports(world_id,reporter,subject,reason,evidence,created_at) VALUES(1,$1,$2,'essai',$3,now()) RETURNING id`, [c.id, b.id, new Date(f.now - 400 * DAY).toISOString() + ' · ancien']);
    await f.sql("UPDATE chat_messages SET created_at=now()-interval '13 months' WHERE id=$1", [m.id]);
    await f.sql("UPDATE commands SET created_at=now()-interval '13 months' WHERE holding_id=$1", [b.game.holdingId]);
    await f.sql("UPDATE events SET created_at=now()-interval '13 months' WHERE holding_id=$1", [b.game.holdingId]);
    // Journal d'administration : une vieille écriture, sa copie dans les demandes, et les récentes du test.
    const request = randomUUID();
    await f.sql("INSERT INTO admin_log(world_id,author,action,target,reason,result,reference,at) VALUES(1,$1,'adjust','Partante','ancien','ok',$2,now()-interval '13 months')", [owner.id, request]);
    await f.sql("INSERT INTO admin_requests(id,world_id,author,revision,payload,digest,expires_at,created_at,state) VALUES($1,1,$2,1,'{}','x',now()-interval '13 months',now()-interval '13 months','done')", [request, owner.id]);
    const kept = async (table) => (await f.sql(`SELECT count(*)::int AS n FROM ${table}`))[0].n;
    const before = [await kept('admin_log'), await kept('admin_requests')];
    assert.ok(before[0] > 1 && before[1] > 1, 'des écritures récentes existent');
    await assert.rejects(f.sql("UPDATE admin_log SET reason='' WHERE reference=$1", [request]), /immuable/, 'même ancienne, une écriture ne se modifie pas');
    await assert.rejects(f.sql('DELETE FROM admin_log'), /immuable/, 'une écriture récente ne s’efface pas');
    await purge(f.svc.pool, new Date());
    assert.deepEqual([await kept('admin_log'), await kept('admin_requests')], [before[0] - 1, before[1] - 1], 'seules les anciennes partent');
    assert.equal((await f.sql('SELECT 1 FROM admin_log WHERE reference=$1', [request])).length, 0);
    const bodies = (await b.game.http('GET', '/v1/chat/global')).messages.map((x) => x.body);
    assert.deepEqual([bodies.includes('Merci @Partante'), bodies.includes('message récent')], [false, true]);
    assert.equal((await f.sql('SELECT evidence FROM admin_reports WHERE id=$1', [report]))[0].evidence, '');
    for (const table of ['commands', 'events']) assert.equal((await f.sql(`SELECT 1 FROM ${table} WHERE holding_id=$1`, [b.game.holdingId])).length, 0, table);
    assert.equal((await b.game.sync(-1)).status, 200);
    assert.equal((await f.sql('SELECT 1 FROM purchases')).length, 1);
    await purge(f.svc.pool, new Date(Date.now() + 3660 * DAY));
    assert.equal((await f.sql('SELECT 1 FROM purchases')).length, 0);
    assert.equal(await kept('admin_log'), before[0] - 1, 'une horloge en avance n’efface pas le journal récent');
    assert.equal((await f.sql('SELECT 1 FROM account_deletions WHERE proof IS NOT NULL')).length, 0);
  });
});
