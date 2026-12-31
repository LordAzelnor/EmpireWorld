import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { fixture } from './helpers/admin.js';
import { problems } from '../src/watch.js';
import { serverBuild } from '../src/client_version.js';
import { PROTOCOL } from '../src/http.js';

test('version minimale du jeu et surveillance du service', async (t) => {
  const f = await fixture(t, 'https://console.test', 3600000, { mailTransport: undefined });
  const owner = await f.register('patronne'), player = await f.register('joueuse');
  await owner.enroll(await f.provision(owner.id));
  const config = { name: 'Recette', join: true, chat: true, maintenance: false, message: '' };
  const call = async (path, client, options = {}) => { const r = await fetch(f.svc.base + path, { ...options, headers: { 'content-type': 'application/json', authorization: `Bearer ${player.game.token}`, ...(client === null ? {} : { 'x-empire-client': client }) } }); return { status: r.status, ...(await r.json()) }; };
  const alerts = () => f.sql('SELECT kind,detail,closed_at IS NOT NULL closed FROM service_alerts ORDER BY id');
  const mails = async () => (await f.sql("SELECT subject,address FROM service_mails WHERE subject LIKE '%Alerte%' OR subject LIKE '%Rétabli%' ORDER BY id"));
  const thrice = async () => { for (let i = 0; i < 3; i++) await f.svc.watch.check(); };

  await t.test('sans minimum, toutes les versions entrent', async () => {
    assert.equal((await call('/v1/world', null)).protocol, PROTOCOL);
    assert.equal((await call('/v1/sync', null)).status, 200);
    assert.equal((await owner.request('preview', { category: 'config', item: 'world', version: 0, value: { ...config, min_client: serverBuild + 1 }, params: {} })).status, 400, 'jamais au-dessus de la version servie');
  });

  await t.test('surveillance : incident confirmé, une seule alerte, retour à la normale', async () => {
    await thrice();
    assert.deepEqual(await alerts(), []);
    assert.deepEqual(await call('/v1/status', null).then((s) => [s.status, s.ok, s.problems]), [200, true, []]);
    await f.sql("INSERT INTO payment_failures(channel,reason,at) VALUES('stripe','signature',$1)", [new Date(f.now)]);
    await f.svc.watch.check(); await f.svc.watch.check();
    assert.equal((await alerts()).length, 0, 'deux contrôles ne suffisent pas');
    await thrice();
    assert.deepEqual((await alerts()).map((a) => [a.kind, a.closed]), [['payments', false]]);
    assert.deepEqual((await mails()).map((m) => [m.address, m.subject]), [['patronne@example.test', 'Empire World · Alerte · Paiement en échec']]);
    const s = await call('/v1/status', null);
    assert.deepEqual([s.status, s.problems], [503, ['payments']]);
    assert.doesNotMatch(JSON.stringify(s), /signature|refus/, 'aucun détail en public');
    await f.sql('DELETE FROM payment_failures');
    await thrice();
    assert.deepEqual((await alerts()).map((a) => a.closed), [true]);
    assert.match((await mails()).at(-1).subject, /Rétabli/);
    assert.equal((await owner.request('data/status')).alerts.length, 1);
  });

  await t.test('monde arrêté : /healthz répond encore, /v1/status alerte', async () => {
    const { world } = f.svc, real = world.epochMs;
    world.epochMs = real - 4 * 3600000;   // quatre heures de retard, comme un moteur bloqué
    const frozen = world.catchUp; world.catchUp = async () => {};
    await f.svc.watch.check();
    assert.equal((await call('/healthz', null)).ok, true);
    assert.deepEqual((await call('/v1/status', null)).problems, ['world']);
    world.epochMs = real; world.catchUp = frozen;
    await f.svc.watch.check();
    assert.equal((await call('/v1/status', null)).status, 200);
  });

  await t.test('sauvegarde et e-mails', () => {
    const fine = { now: new Date(), moving: true, godot: true, pay: { failures: 0, errors: 0 }, queue: {} };
    assert.deepEqual(problems(fine), {});
    assert.deepEqual(Object.keys(problems({ ...fine, backup_watched: true, backup: null })), ['backup']);
    assert.deepEqual(Object.keys(problems({ ...fine, backup_watched: true, backup: new Date(Date.now() - 3600000) })), []);
    assert.deepEqual(Object.keys(problems({ ...fine, queue: { blocked_since: new Date(Date.now() - 3600000) } })), ['mail']);
  });

  await t.test('version trop ancienne : refusée partout, prévenue en direct', async () => {
    const old = `android/${serverBuild - 1}`, body = JSON.stringify({ username: 'joueuse', password: 'motdepasse-test' });
    // Le vrai client est connecté avec la version d'avant le minimum. Il est prévenu, puis revient une fois « mis à jour ».
    const game = spawn(process.env.GODOT_BIN || 'godot', ['--headless', '--path', '.', '--script', 'res://empire/tests/run_update_tests.gd', '--', '--server', f.svc.base, '--user', 'joueuse', '--password', 'motdepasse-test', '--build', String(serverBuild - 1)],
      { cwd: fileURLToPath(new URL('../../', import.meta.url)), windowsHide: true });
    let out = '', live;
    const ready = new Promise((done) => { live = done; });
    for (const s of [game.stdout, game.stderr]) s.on('data', (d) => { out += d; if (/^LIVE/m.test(out)) live(); });
    const ended = new Promise((done) => game.on('close', (code) => { live(); done(code); }));
    await ready;
    await owner.publish('config', 'world', { ...config, min_client: serverBuild });
    assert.equal(await ended, 0, out.slice(-3000));
    for (const [client, protocol] of [[old, 0], [null, 0], [`android/${serverBuild}`, PROTOCOL]]) assert.equal((await call('/v1/world', client)).protocol, protocol);
    for (const client of [old, null]) {
      const sync = await call('/v1/sync', client), login = await call('/v1/auth/login', client, { method: 'POST', body });
      assert.deepEqual([sync.status, sync.error, login.status], [426, 'client_outdated', 426]);
    }
    assert.equal((await call('/v1/sync', `web/${serverBuild}`)).status, 200);
    f.svc.world.content.get('config|world').value.min_client = serverBuild + 5;
    assert.equal((await call('/v1/sync', `web/${serverBuild}`)).status, 200, 'serveur revenu en arrière : son propre client entre');
    assert.equal((await fetch(f.svc.base + '/v1/legal/cgu')).status, 200, 'les pages publiques restent ouvertes');
  });
});
