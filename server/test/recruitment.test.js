import test from 'node:test';
import assert from 'node:assert/strict';
import { fixture } from './helpers/admin.js';
import { assertOk } from './helpers/stack.js';

test('EW-070 · employés rendus au bureau et limite du monde', async (t) => {
  const f = await fixture(t), owner = await f.register('BureauProprio'), a = await f.register('BureauDepart'), b = await f.register('BureauArrivee');
  await owner.enroll(await f.provision(owner.id));
  const state = async (who) => (await who.game.sync(0)).state;
  const office = async (who) => (await state(who)).listings.filter((l) => l.id < -1 && l.kind === 'employee');
  const free = () => f.sql('SELECT id, employee FROM free_employees ORDER BY id DESC');
  const [marc] = (await state(a)).employees;
  let offer;

  await t.test('un licenciement refusé par la base ne libère personne, un licenciement validé survit au redémarrage', async () => {
    f.svc.world.hooks = { beforeCommit: () => { throw new Error('interruption de test avant COMMIT'); } };
    try { assert.equal((await a.game.cmd('DismissEmployee', { employee_id: marc.id })).status, 503); } finally { f.svc.world.hooks = null; }
    assert.deepEqual([(await free()).length, (await state(a)).employees.length], [0, 1]);
    assertOk(await a.game.cmd('DismissEmployee', { employee_id: marc.id }), 'licenciement');
    assert.equal((await state(a)).employees.length, 0);
    offer = (await office(b))[0];
    assert.deepEqual([offer.employee.name, offer.employee.talent], [marc.name, marc.talent]);
    await f.restart();
    assert.deepEqual((await office(b))[0], offer, 'même offre après redémarrage');
  });

  await t.test('une seule embauche, au prix du bureau', async () => {
    const before = [a, b].map((p) => p.game.cash);
    const results = await Promise.all([a, b].map((p) => p.game.cmd('BuyListing', { listing_id: offer.id, qty: 1 })));
    const win = results.findIndex((r) => r.accepted);
    assert.ok(win >= 0); assert.equal(results[1 - win].reason, 'listing_gone');
    const hired = (await state([a, b][win])).employees.at(-1);
    assert.deepEqual([hired.name, hired.skills, hired.talent], [marc.name, marc.skills, marc.talent]);
    assert.equal([a, b][win].game.cash, before[win] - offer.unit_cents);
    assert.equal((await free()).length, 0);
    await f.restart();
    assert.equal((await office(a)).some((o) => o.id === offer.id), false);
  });

  await t.test('limite réglée dans l’administration', async () => {
    const page = await owner.get('data/economy');
    assert.equal(page.base.economy.staff_per_company, 20);
    assert.deepEqual([page.summary.companies, page.summary.hired, page.summary.free], [3, 3, 0]);
    assert.equal((await office(a)).length, 50);
    const rules = page.base.economy;
    assert.equal((await owner.request('preview', { category: 'economy', item: 'world', version: 0, value: { ...rules, staff_per_company: 0 }, params: {} })).status, 400);
    await owner.publish('economy', 'world', { ...rules, staff_per_company: 1 });
    assert.equal((await office(a)).length, 0, 'trois employés pour trois compagnies : le bureau ne crée plus personne');
    const team = [a, b].find((p) => p.game.state.employees.length);
    const leaving = team.game.state.employees[0];
    assertOk(await team.game.cmd('DismissEmployee', { employee_id: leaving.id }), 'licenciement');
    assert.deepEqual((await office(a)).map((o) => o.employee.name), [leaving.name]);
    const { employees } = await owner.get('data/staff');
    assert.deepEqual(employees.filter((e) => e.company === 'Bureau de recrutement').map((e) => e.name), [leaving.name]);
    await f.restart();
    assert.deepEqual((await office(b)).map((o) => o.employee.name), [leaving.name], 'réglage et employé libre gardés');
    await owner.publish('economy', 'world', { ...rules, staff_per_company: 20 }, 1);
    assert.ok((await office(a)).length >= 50);
  });
});
