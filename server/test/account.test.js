import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { PNG } from 'pngjs';
import {
  Player,
  startDb,
  startGodot,
  startNode,
  freePort,
  waitFor,
  setupProducer,
  pickParcels,
} from './helpers/stack.js';
import { hashPassword } from '../src/auth.js';
import { sendPromotion } from '../src/mail.js';

test('Comptes, changement de profil, sept jours, préférences et reprise', async (t) => {
  const db = await startDb();
  let host, svc;
  t.after(async () => {
    await svc?.stop();
    await host?.stop();
    await db.stop();
  });
  host = await startGodot(await freePort());
  const [parcel] = await pickParcels(host.port, 'agriculture', 1);
  let now = new Date('2026-12-03T13:00:00Z');
  let runningSince;
  const clock = () => (runningSince ? new Date(+now + Date.now() - runningSince) : now);
  const sent = [];
  const transport = {
    async sendMail(m) {
      sent.push(m);
    },
  };
  svc = await startNode(db.url, host.port, { accountNow: clock, mailTransport: transport, tickMs: 150000 });
  const a = new Player(svc.base, 'Alpha'),
    b = new Player(svc.base, 'Bravo');
  const post = (p, path, body) => p.http('POST', path, body);
  const update = (field, value, extra = {}) => post(a, '/v1/account/update', { field, value, ...extra });
  const link = async (address) => {
    await waitFor(() => sent.some((m) => m.to === address && m.subject.startsWith('Confirme')));
    return sent
      .filter((m) => m.to === address && m.subject.startsWith('Confirme'))
      .at(-1)
      .text.match(/#([\w-]+)/)[1];
  };
  const confirm = (token) => post(a, '/v1/email/confirm', { token });
  const registration = {
    username: 'Alpha',
    password: 'initial-1234',
    email: 'Alpha@example.test',
    company_name: 'Alpha SARL',
    marketing: true,
    timezone: 'Europe/Paris',
  };
  assert.equal((await post(a, '/v1/auth/register', { ...registration, email: 'err' })).error, 'bad_email');
  const signed = await post(a, '/v1/auth/register', registration);
  assert.equal(signed.status, 201);
  a.token = signed.token;
  a.holdingId = signed.holding_id;
  assert.equal(signed.account.due_ms, Date.parse('2026-12-10T13:00:00Z'));
  const first = await link('alpha@example.test');
  const message = sent.find(m => m.to === 'alpha@example.test');
  const confirmation = message.text.split('\n').find(line => line.includes('/v1/email/confirm#'));
  assert.equal(message.from, svc.config.mailFrom);
  assert.ok(confirmation.endsWith('#' + first));
  assert.equal(message.html.split('href="' + confirmation + '"').length - 1, 2);
  assert.ok(message.html.includes('Confirmer mon adresse'));
  const [map] = message.attachments;
  assert.ok(message.html.includes('src="cid:' + map.cid + '"'));
  assert.equal(map.content.subarray(1, 4).toString(), 'PNG');
  assert.doesNotMatch(message.html, /<img[^>]+src="https?:/i);
  assert.equal(
    (await post(b, '/v1/auth/register', { ...registration, username: 'Third' })).error,
    'email_taken',
  );
  assert.equal(
    (await post(b, '/v1/auth/register', { ...registration, email: 'other@example.test' })).error,
    'username_taken',
  );
  assert.equal((await b.register()).status, 201);
  assert.equal((await confirm(await link('bravo@example.test'))).status, 200);
  await setupProducer(a, signed.account.company_name, parcel);
  svc.world.epochMs -= 6 * svc.world.tickMs;
  await svc.world.catchUp();
  await a.sync();
  assert.ok(a.stock('wheat') > 0);
  assert.equal((await b.cmd('FoundSociety', { name: 'Beta SA', family: 'agriculture' })).accepted, true);
  assert.equal((await update('resend')).error, 'email_rate');
  const aid = (await svc.pool.query("SELECT id FROM accounts WHERE username='Alpha'")).rows[0].id;
  const promo = () => sendPromotion({ pool: svc.pool }, svc.config, transport, aid, 'Offre de test', 'Offre');
  assert.equal(await promo(), false);
  now = new Date(+now + 2 * 86400000);
  assert.equal((await confirm(first)).error, 'invalid_link');
  assert.equal((await update('resend')).status, 200);
  await waitFor(() => sent.filter((x) => x.to === 'alpha@example.test').length === 2);
  const second = await link('alpha@example.test');
  now = new Date(+now + 61000);
  assert.equal((await update('email', 'next@example.test')).due_ms, signed.account.due_ms);
  assert.equal((await confirm(second)).error, 'invalid_link');
  await link('next@example.test');
  now = new Date(signed.account.due_ms - 1);
  assert.equal((await a.sync()).status, 200);
  // Maintenir la connexion ouverte à la bascule, avec une échéance serveur contrôlée.
  await a.connectWs();
  const close = once(a.ws, 'close');
  now = new Date(signed.account.due_ms);
  a.ws.send(JSON.stringify({ type: 'ping' }));
  assert.equal((await close)[0], 4403);
  for (const url of ['/v1/sync', '/v1/chat/global', '/v1/profiles'])
    assert.equal((await a.http('GET', url)).status, 403);
  assert.equal((await a.cmd('AcquireParcel', { parcel_id: 1 })).status, 403);
  const offline = new Player(svc.base, 'Alpha');
  assert.equal((await offline.login('initial-1234')).account.blocked, true);
  assert.equal((await update('resend')).status, 200);
  await waitFor(() => sent.filter((x) => x.to === 'next@example.test').length === 2);
  const valid = await link('next@example.test');
  assert.equal((await confirm(valid)).status, 200);
  assert.equal((await confirm(valid)).status, 400);
  assert.equal((await a.sync()).state.society.name, 'Alpha SARL');
  assert.equal(await promo(), true);
  const unsub = sent.at(-1).text.match(/#([\w-]+)/)[1];
  assert.equal((await post(b, '/v1/email/unsubscribe', { token: unsub })).status, 200);
  assert.equal(await promo(), false);
  const choices = await svc.pool.query(
    'SELECT agreed,changed_at,wording_version FROM marketing_choices WHERE account_id=$1 ORDER BY id',
    [aid],
  );
  assert.deepEqual(
    choices.rows.map((r) => r.agreed),
    [true, false],
  );
  assert.ok(choices.rows.every((r) => r.changed_at && r.wording_version));
  const profileBefore = (await a.sync()).state;
  await a.connectWs();
  const initialMessage = await post(a, '/v1/chat/' + b.holdingId, {
    body: 'Bonjour !',
    send_id: 'initial-private-message',
  });
  assert.equal(initialMessage.status, 200);
  assert.equal((await update('username', 'Bravo')).error, 'username_taken');
  assert.equal((await update('username', 'Alpha2')).status, 200);
  assert.equal((await update('company', 'Nord')).status, 200);
  const conversation = (await b.http('GET', '/v1/chat/inbox')).threads;
  assert.equal(conversation.length, 1);
  assert.equal(conversation[0].peer, a.holdingId);
  assert.equal(conversation[0].username, 'Alpha2');
  const previous = (await b.http('GET', '/v1/chat/' + a.holdingId)).messages;
  assert.equal(previous[0].id, initialMessage.message.id);
  assert.equal(previous[0].author_username, 'Alpha2');
  assert.deepEqual((await b.http('GET', '/v1/chat/online')).players, ['Alpha2']);
  await post(b, '/v1/chat/global', { body: '@Alpha2 bonjour', send_id: 'after-name-change' });
  assert.equal((await a.http('GET', '/v1/chat/mentions')).unread, true);
  a.closeWs();
  const image = new PNG({ width: 2, height: 2 });
  image.data.fill(155);
  assert.equal((await update('logo', PNG.sync.write(image).toString('base64'))).status, 200);
  const publicLogo = (await b.http('GET', '/v1/profiles/' + a.holdingId + '/logo')).logo;
  assert.ok(publicLogo);
  assert.equal((await update('logo', 'invalid')).error, 'bad_logo');
  assert.equal((await b.http('GET', '/v1/profiles/' + a.holdingId + '/logo')).logo, publicLogo);
  const peer = (await b.http('GET', '/v1/profiles')).profiles.find((p) => p.id === a.holdingId);
  assert.equal(peer.username, 'Alpha2');
  assert.equal(peer.company_name, 'Nord');
  assert.ok(!JSON.stringify([peer, (await b.sync()).state]).includes('@example.test'));
  const renamed = (await a.sync()).state;
  for (const key of ['owners', 'buildings', 'employees', 'stocks', 'enterprises'])
    assert.deepEqual(renamed[key], profileBefore[key]);
  assert.equal(renamed.society.name, 'Nord');
  assert.equal(renamed.society.cash, profileBefore.society.cash);
  assert.equal((await update('password', 'replacement', { current: 'wrong' })).error, 'current_password');
  assert.equal((await update('password', 'replacement', { current: 'initial-1234' })).status, 200);
  const reconnect = new Player(svc.base, 'Alpha2');
  assert.equal((await reconnect.login('initial-1234')).status, 401);
  const saved = (await reconnect.login('replacement')).account;
  assert.equal(saved.logo, publicLogo);
  assert.equal(saved.company_name, 'Nord');
  assert.equal(saved.marketing, false);
  now = new Date(+now + 61000);
  assert.equal((await update('email', 'newer@example.test')).email, 'next@example.test');
  assert.equal((await confirm(await link('newer@example.test'))).status, 200);
  assert.equal((await a.http('GET', '/v1/account')).email, 'newer@example.test');
  assert.equal((await update('logo', '')).logo, '');
  assert.equal((await b.http('GET', '/v1/profiles/' + a.holdingId + '/logo')).logo, '');
  // Date civile au changement d'heure et fermeture effective d'un socket inactif.
  now = new Date('2027-03-24T13:00:00Z');
  const spring = new Player(svc.base, 'Equinoxe');
  const registered = await post(spring, '/v1/auth/register', {
    ...registration,
    timezone: 'Europe/Paris',
    username: 'Equinoxe',
    email: 'spring@example.test',
  });
  assert.equal(registered.account.due_ms, Date.parse('2027-03-31T12:00:00Z'));
  spring.token = registered.token;
  now = new Date(registered.account.due_ms - 1200);
  runningSince = Date.now();
  await spring.connectWs();
  assert.equal((await once(spring.ws, 'close', { signal: AbortSignal.timeout(5000) }))[0], 4403);
  runningSince = undefined;
  const hash = await hashPassword('historique1234');
  await svc.pool.query(
    "INSERT INTO accounts(username,username_key,password_hash) VALUES('Ancien','ancien',$1)",
    [hash],
  );
  const {
    rows: [oldHolding],
  } = await svc.pool.query(
    "INSERT INTO holdings(world_id,account_id) SELECT $1,id FROM accounts WHERE username='Ancien' RETURNING id",
    [svc.config.worldId],
  );
  await svc.world.ensureHolding(oldHolding.id);
  const legacy = new Player(svc.base, 'Ancien');
  const initial = await legacy.login('historique1234');
  assert.equal(initial.account.needs_email, true);
  assert.equal(initial.holding_id, oldHolding.id);
  assert.equal(
    (await legacy.cmd('FoundSociety', { name: 'Fonderie historique', family: 'agriculture' })).accepted,
    true,
  );
  // Représenter un ancien monde déjà fondé à l'instant où la migration vient d'ajouter les colonnes.
  await svc.pool.query(
    "UPDATE accounts SET verification_started_at=NULL,verification_due_at=NULL WHERE username='Ancien'",
  );
  const presented = await legacy.http('GET', '/v1/account');
  assert.equal(presented.company_name, 'Fonderie historique');
  assert.equal(presented.holding_id, oldHolding.id);
  now = new Date(+now + 8 * 86400000);
  const later = await legacy.login('historique1234');
  assert.equal(later.holding_id, initial.holding_id);
  assert.equal(later.account.due_ms, presented.due_ms);
  assert.equal(later.account.company_name, presented.company_name);
  assert.equal(later.account.blocked, true);
  assert.equal(
    (await post(legacy, '/v1/account/update', { field: 'email', value: 'legacy@example.test' })).due_ms,
    initial.account.due_ms,
  );
});
