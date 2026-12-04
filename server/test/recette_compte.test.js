import test from 'node:test';
import assert from 'node:assert/strict';
import { Player, startDb, startGodot, startNode, freePort, waitFor } from './helpers/stack.js';

test('Premier lien depuis les paramètres, renvoi déconnecté et récupération du mot de passe', async t => {
  const db = await startDb();
  const host = await startGodot(await freePort());
  let now = new Date();
  const messages = [];
  const svc = await startNode(db.url, host.port, {
    accountNow: () => now,
    mailTransport: { sendMail: async message => messages.push(message) },
    tickMs: 3600000,
  });
  t.after(async () => { await svc.stop(); await host.stop(); await db.stop(); });
  const a = new Player(svc.base, 'Papa');
  const visitor = new Player(svc.base, 'Anonyme');
  const address = 'papa@example.test';
  const registration = await a.register();
  assert.equal(registration.status, 201);
  const post = (page, body) => visitor.http('POST', '/v1/email/' + page, body);
  async function token(sentTo, page, which = 1) {
    const matches = () => messages.filter(m => m.to === sentTo && m.text.includes('/v1/email/' + page + '#'));
    await waitFor(() => matches().length >= which);
    return matches()[which-1].text.match(/#([\w-]+)/)[1];
  }
  const first = await token(address, 'confirm');
  assert.match(messages[0].text, /24 heures/);
  const launch = await a.http('POST','/v1/account/forms',{ mode:'settings' });
  const settings = new Player(svc.base,'Settings');
  settings.token = launch.launch;
  assert.equal((await settings.http('GET','/v1/account/form')).account.pending_email,address);
  for (const [field,value] of [['email',address],['marketing',true]]) {
    assert.equal((await settings.http('POST','/v1/account/form/update',{field,value})).status,200);
  }
  now = new Date(+now+86400000-1);
  assert.equal((await post('confirm',{token:first})).status,200);
  assert.equal((await post('confirm',{token:first})).error,'already_confirmed');
  assert.equal(messages.filter(m=>m.to===address).length,1);

  const request = email => post('forgot',{email});
  assert.deepEqual(await request('inconnu@example.test'),await request(address));
  const reset = await token(address,'reset');
  await request(address); // deuxième demande dans la minute
  assert.equal(messages.filter(m=>m.text.includes('/email/reset#')).length,1);
  now = new Date(+now+30*60000);
  assert.equal((await post('reset',{token:reset,password:'nouveau-test'})).error,'invalid_link');
  await request(address);
  const next = await token(address,'reset',2);
  const results = await Promise.all([1,2].map(()=>post('reset',{token:next,password:'nouveau-test'})));
  assert.deepEqual(results.map(r=>r.status).sort(),[200,400]);
  assert.equal((await a.sync()).status,401);
  assert.equal((await a.login()).error,'bad_credentials');
  assert.equal((await a.login('nouveau-test')).status,200);

  const b = new Player(svc.base,'Retard');
  const signed = await b.register();
  const old = await token('retard@example.test','confirm');
  now = new Date(+now+86400000);
  assert.equal((await post('confirm',{token:old})).error,'invalid_link');
  now = new Date(signed.account.due_ms);
  assert.equal((await b.sync()).status,403);
  const resend = email=>post('resend',{email});
  assert.deepEqual(await resend('inconnu@example.test'),await resend('retard@example.test'));
  const fresh = await token('retard@example.test','confirm',2);
  await resend('retard@example.test');
  assert.equal((await b.http('GET','/v1/account')).due_ms,signed.account.due_ms);
  assert.equal((await post('confirm',{token:fresh})).status,200);
  assert.equal((await b.sync()).status,200);
});
