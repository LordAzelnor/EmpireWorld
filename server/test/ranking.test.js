import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { GODOT_BIN, PROJECT, startDb, startNode, startGodot, freePort, Player, assertOk, pickParcels, purchaseQuote } from './helpers/stack.js';

test('EW-052 · classement public dans le client connecté', async t => {
  const db = await startDb();
  let engine, svc;
  t.after(async () => { await svc?.stop(); await engine?.stop(); await db.stop(); });
  engine = await startGodot(await freePort());
  const plots = await pickParcels(engine.port, 'agriculture', 4);
  svc = await startNode(db.url, engine.port, { tickMs: 3600000 });
  const names = ['Nacre','Atlas','Meridien','Ambre','Sirocco','Opale','Grenat','Corail'];
  const players = [];
  for (const [i, name] of names.entries()) {
    const p = new Player(svc.base, name);
    await p.register();
    players.push(p);
    assertOk(await p.cmd('FoundSociety', { name: 'Comptoir ' + name, family: 'agriculture' }), 'fondation');
    if (i !== 6) {
      const r = await p.http('POST', '/v1/account/update', {field:'avatar', value:i * 7 + 1});
      assert.equal(r.status, 200);
    }
    if (i < plots.length) {
      assertOk(await p.cmd('AcquireParcel', purchaseQuote(plots[i])), 'parcelle');
      if (i % 2 === 0)
        assertOk(await p.cmd('BuildBuilding', { parcel_id:plots[i], building_id:'field_wheat' }), 'champ');
    }
  }
  // Construire les trois états par les commandes du monde, avec les identités réelles du jeu de recette.
  const [partner,,viewer] = players;
  await partner.sync();
  const offer = partner.state.listings.find(l => l.seller === 'npc' && l.kind === 'product' && l.qty >= 3);
  assert.ok(offer, 'lot disponible dans le monde de recette');
  assertOk(await partner.cmd('BuyListing',{listing_id:offer.id,qty:3}),'stock à livrer');
  for (const frequency of ['weekly','daily','once']) {
    assertOk(await partner.cmd('ProposeDeal',{partner_id:viewer.holdingId,role:'seller',product:offer.product,qty:1,unit_cents:offer.unit_cents,recurrence:frequency}),'offre humaine');
    if (frequency !== 'weekly') {
      await viewer.sync();
      const last = viewer.state.society.deals.findLast(d => d.peer_id === partner.holdingId);
      assertOk(await viewer.cmd('AnswerDeal',{id:last.id,accept:true}),'livraison');
    }
  }
  const data = await mkdtemp(path.join(tmpdir(), 'ew-ranking-client-'));
  t.after(() => rm(data, {recursive:true, force:true}));
  const env = {...process.env, APPDATA:data, XDG_DATA_HOME:data};
  const output = process.env.RANKING_CAPTURE_DIR;
  for (const size of output ? ['844x390','1440x810'] : ['844x390']) {
    const args = ['--path', PROJECT, '--resolution', size, ...(output ? ['--rendering-method','gl_compatibility'] : ['--headless']),
      '--script','res://empire/tests/run_ranking_profiles_tests.gd','--','--server',svc.base,'--verify-friends','--partner',String(partner.holdingId),'--user',names[2],'--password','motdepasse-test'];
    if (!output || size === '1440x810') args.push('--verify-proposal', '--verify-owner', names[1]);
    if (output) {
      const dir = path.join(output, size);
      await mkdir(dir, {recursive:true});
      args.push('--capture-dir', dir);
    }
    const { stdout, stderr } = await promisify(execFile)(GODOT_BIN, args, { timeout:60000, env });
    assert.doesNotMatch(stdout + stderr, /SCRIPT ERROR|ÉCHEC/);
    assert.match(stdout, /EW-052 .*0 échec/);
    if (args.includes('--verify-owner')) {
      assert.match(stdout, /EW-053 · cloche, reconnexion, visite et cession/);
      t.diagnostic(stdout.split('\n').find(line => line.startsWith('EW-053')).trim());
    }
    t.diagnostic(stdout.split('\n').find(line => line.startsWith('EW-052')).trim());
  }
});
