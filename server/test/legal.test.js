import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { fixture } from './helpers/admin.js';
import { LEGAL, providers } from './helpers/pay.js';
import { Player, waitFor } from './helpers/stack.js';
import { TERMS_VERSION } from '../src/legal.js';
import { readFileSync } from 'node:fs';

test('textes légaux, acceptation, demandes et interventions sur un compte', async (t) => {
  const pay = await providers(t);
  const f = await fixture(t, 'https://console.test', 3600000, { payments: pay.config });
  const owner = await f.register('patronne'), player = await f.register('joueuse'), other = await f.register('voisin');
  await owner.enroll(await f.provision(owner.id));
  const act = (body) => owner.request('act', { reason: 'Motif de recette', ...body });
  const read = (section, query = '') => owner.request(`data/${section}${query}`);
  const page = async (doc) => { const r = await fetch(`${f.svc.base}/v1/legal/${doc}`); return { status: r.status, type: r.headers.get('content-type'), text: await r.text() }; };
  const open = (login, password) => player.game.http('POST', '/v1/account/open', { login, password });
  const form = async (launch, method, path, body) => {
    const r = await fetch(`${f.svc.base}/v1/account/form${path}`, { method, headers: { authorization: `Bearer ${launch}`, 'content-type': 'application/json' }, body: body && JSON.stringify(body) });
    return { status: r.status, ...(await r.json()) };
  };

  await t.test('pages publiques, sans compte, marquées brouillon', async () => {
    for (const doc of ['cgu', 'cgv', 'mentions', 'confidentialite']) {
      const p = await page(doc);
      assert.equal(p.status, 200);
      assert.match(p.type, /text\/html/);
      assert.match(p.text, /Brouillon en attente de relecture/);
    }
    assert.equal((await page('autre')).status, 404);
    const cgv = (await page('cgv')).text;
    // Mêmes chances que l'écran du jeu, recalculées ici depuis les données.
    const { rarities } = JSON.parse(readFileSync(new URL('../../empire/data/employees.json', import.meta.url)));
    const pool = rarities.filter((r) => ['E', 'D', 'C', 'B'].includes(r.id)), total = pool.reduce((n, r) => n + r.weight, 0);
    const best = (pool.find((r) => r.id === 'B').weight * 100 / total).toLocaleString('fr-FR', { maximumFractionDigits: 2 });
    for (const text of ['Pack Fondateur : 4,99', '1 employé au hasard, rang C', '80 Jetons', `rang B ${best}`, 'médiateur', 'Me rétracter']) assert.ok(cgv.includes(text), text);
    assert.match((await page('mentions')).text, /À compléter par l’éditeur/);
    assert.doesNotMatch((await page('confidentialite')).text, /Neon|provisoire/);
  });

  await t.test('inscription refusée sans acceptation', async () => {
    const fresh = new Player(f.svc.base, 'nouvelle');
    const body = { username: 'nouvelle', password: 'motdepasse-test', email: 'nouvelle@example.test', company_name: 'Nouvelle' };
    assert.equal((await fresh.http('POST', '/v1/auth/register', body)).error, 'terms_required');
    assert.equal((await fresh.http('POST', '/v1/auth/register', { ...body, terms: true, terms_version: '2000-01-01' })).error, 'terms_changed');
    assert.equal((await f.sql("SELECT count(*)::int n FROM accounts WHERE username='nouvelle'"))[0].n, 0);
    const [kept] = await f.sql('SELECT version,minimum_age FROM terms_acceptances WHERE account_id=$1', [player.id]);
    assert.deepEqual(kept, { version: `${TERMS_VERSION}-brouillon`, minimum_age: 16 });
  });

  await t.test('publication : les comptes existants acceptent avant de jouer', async () => {
    await player.game.connectWs();
    await owner.publish('legal', 'world', LEGAL);
    assert.doesNotMatch((await page('cgu')).text, /Brouillon|À compléter/);
    assert.match((await page('mentions')).text, /Éditeur de test/);
    const refused = await player.game.sync();
    assert.deepEqual([refused.status, refused.error], [403, 'verification_required']);
    player.game.closeWs();
    const again = await new Player(f.svc.base, 'joueuse').login();
    assert.deepEqual([again.account.blocked, again.account.terms_required], [true, true]);
    const session = await player.game.http('POST', '/v1/account/forms', { mode: 'verify' });
    const poll = () => player.game.http('POST', '/v1/account/poll', { poll: session.poll });
    assert.equal((await poll()).done, false, 'une adresse confirmée ne suffit plus');
    assert.equal((await form(session.launch, 'POST', '/finish', {})).error, 'verification_required');
    assert.equal((await form(session.launch, 'POST', '/update', { field: 'username', value: 'autre' })).error, 'verification_required');
    const view = await form(session.launch, 'GET', '');
    assert.equal(view.terms.version, TERMS_VERSION);
    assert.equal((await form(session.launch, 'POST', '/update', { field: 'terms', value: false, version: TERMS_VERSION })).error, 'terms_required');
    assert.equal((await form(session.launch, 'POST', '/update', { field: 'terms', value: true, version: TERMS_VERSION })).blocked, false);
    assert.equal((await poll()).done, true);
    assert.equal((await player.game.sync()).status, 200);
    assert.equal((await f.sql('SELECT count(*)::int n FROM terms_acceptances WHERE account_id=$1', [player.id]))[0].n, 2);
    for (const p of [other, owner]) await p.game.http('POST', '/v1/account/update', { field: 'terms', value: true, version: TERMS_VERSION });
  });

  await t.test('suppression demandée depuis la page publique, annulée par l’assistance', async () => {
    assert.equal((await open('joueuse', 'faux-mot-de-passe')).error, 'bad_credentials');
    assert.equal((await open('personne', 'motdepasse-test')).error, 'bad_credentials');
    const { launch } = await open('joueuse@example.test', 'motdepasse-test');
    assert.ok(launch);
    assert.equal((await form(launch, 'POST', '/rights', { kind: 'erasure', current: 'faux' })).error, 'current_password');
    const made = await form(launch, 'POST', '/rights', { kind: 'erasure', details: 'Merci', current: 'motdepasse-test' });
    assert.ok(made.reference);
    await waitFor(() => f.letters.find((m) => m.subject.includes('Ton compte sera supprimé le')), { what: 'e-mail de demande' });
    assert.deepEqual((await form(launch, 'GET', '/purchases')).purchases, []);
    assert.equal((await form(launch, 'POST', '/finish', { logout: true })).status, 200);
    assert.equal((await form(launch, 'GET', '')).status, 401);
    const [r] = (await read('requests')).requests;
    assert.deepEqual([r.kind, r.username, r.address, r.completed_at], ['erasure', 'joueuse', 'joueuse@example.test', null]);
    assert.equal((await player.game.sync()).status, 200, 'le compte reste ouvert tant que la demande n’est pas traitée');
    const data = await owner.request(`export/account?account=${player.id}`);
    assert.deepEqual([data.compte.username, data.adresses[0].address], ['joueuse', 'joueuse@example.test']);
    assert.doesNotMatch(JSON.stringify(data), /scrypt|token_hash/);
    assert.equal((await act({ act: 'deletion_cancel', account: player.id })).ok, true);
    const again = await open('joueuse', 'motdepasse-test');
    assert.ok((await form(again.launch, 'POST', '/rights', { kind: 'access', details: 'Mes données' })).reference);
    const access = (await read('requests')).requests.find((x) => x.kind === 'access');
    assert.equal((await act({ act: 'answer', request: access.id, answer: 'Réponse de recette.' })).ok, true);
    assert.equal((await act({ act: 'answer', request: access.id, answer: 'Réponse de recette.' })).status, 409);
    await waitFor(() => f.letters.find((m) => m.text?.includes('Réponse de recette.')), { what: 'réponse' });
  });

  await t.test('interventions sur un compte : noms, sessions, lien, messages', async () => {
    assert.equal((await act({ act: 'username', account: player.id, value: 'x' })).error, 'bad_username');
    assert.equal((await act({ act: 'username', account: player.id, value: 'voisin' })).error, 'username_taken');
    assert.equal((await act({ act: 'username', account: owner.id, value: 'autre' })).error, 'protected');
    assert.equal((await act({ act: 'username', account: player.id, value: 'renommee' })).ok, true);
    assert.equal((await act({ act: 'company', account: player.id, value: 'Atelier neutre' })).ok, true);
    const state = (await player.game.sync(-1)).state;
    assert.equal(state.society.name, 'Atelier neutre');
    assert.ok(state.admin_notices.some((n) => n.title === 'Nom de compagnie modifié'));

    const sent = await player.game.http('POST', '/v1/chat/global', { body: 'message à retirer', send_id: 'recette-0001' });
    assert.equal(sent.status, 200);
    const [m] = (await read('messages', '?search=retirer')).messages;
    assert.equal((await act({ act: 'message_remove', message: m.id })).ok, true);
    assert.equal((await other.game.http('GET', '/v1/chat/global')).messages.some((x) => x.body === 'message à retirer'), false);
    assert.ok((await read('messages')).messages.find((x) => x.id === m.id).removed_at);
    assert.equal((await act({ act: 'message_restore', message: m.id })).ok, true);
    assert.equal((await other.game.http('GET', '/v1/chat/global')).messages.some((x) => x.body === 'message à retirer'), true);

    assert.equal((await act({ act: 'link', account: player.id, kind: 'reset' })).ok, true);
    await waitFor(() => f.letters.find((x) => x.subject.startsWith('Réinitialise') && x.to === 'joueuse@example.test'), { what: 'lien de réinitialisation' });
    await player.game.connectWs();
    const closed = once(player.game.ws, 'close');
    assert.equal((await act({ act: 'logout', account: player.id })).ok, true);
    assert.equal((await closed)[0], 4401);
    assert.equal((await player.game.sync()).status, 401);
    const sheet = (await read('players', `?account=${player.id}`)).account;
    assert.deepEqual([sheet.sessions, sheet.terms.length, sheet.emails[0].address], [0, 2, 'joueuse@example.test']);
    const actions = (await read('history')).rows.map((r) => r.action);
    for (const a of ['account.username', 'account.company', 'account.logout', 'account.link', 'messages.remove', 'requests.answer', 'requests.deletion_cancel', 'requests.export']) assert.ok(actions.includes(a), a);
  });

  await t.test('état du service et réglages de vente', async () => {
    const s = await read('status');
    assert.deepEqual([s.godot, s.moving, s.smtp, s.queue.service], [true, true, true, 0]);
    const sales = await read('sales');
    assert.deepEqual([sales.missing, sales.base.sales.countries, sales.channels], [['Vente fermée dans l’administration.'], ['FR'], { stripe: '', google: '' }]);
    assert.equal(sales.offers.length, 5);
    assert.equal((await read('legal')).version, TERMS_VERSION);
  });

  await t.test('droits : un modérateur ne voit ni achats ni demandes', async () => {
    const mod = await f.register('moderatrice');
    await f.sql("INSERT INTO admin_members(account_id,role,permissions,limits,approval,status,world_id) VALUES($1,'moderator','{stats,players,moderation}','{\"ducats\":0,\"tokens\":0,\"energy\":0}',true,'enroll',$2)", [mod.id, f.svc.world.worldId]);
    for (const section of ['purchases', 'requests', 'status', 'sales', 'legal']) assert.equal((await mod.request(`data/${section}`)).status, 401);
    assert.equal((await mod.request('act', { act: 'logout', account: player.id, reason: 'essai' })).status, 401);
  });
});
