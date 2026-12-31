import test from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
import {fixture, Admin} from './helpers/admin.js';
import {freePort,startDb,startGodot,startNode} from './helpers/stack.js';
import {listMigrations,migrate} from '../src/migrate.js';
import {provision} from '../src/admin/access.js';
import {refresh} from '../src/admin/schedule.js';

const fresh = url => new pg.Client({connectionString:url});
const targetMigration = '0019_administration';
const expectStatus = async (result,status) => assert.equal((await result).status,status);

test('MFA à la connexion uniquement · actions des quatre rôles après six minutes',async t=>{
  const f=await fixture(t);
  const owner=await f.register('Directeur'),admin=await f.register('Gestionnaire');
  const animator=await f.register('Animateur'),moderator=await f.register('Moderateur');
  await owner.enroll(await f.provision(owner.id));
  for(const [member,role] of [[admin,'admin'],[animator,'animator'],[moderator,'moderator']]){
    await member.enroll(await f.invite(owner,member,role));
  }
  const actors=[owner,admin,animator,moderator];
  const sessions=actors.map(a=>[a.cookie,a.csrf]);
  const mission={title:'Atelier',text:'Produire',objective:'produce',level:1,qty:1,items:[{kind:'xp',qty:5}]};
  const stale=await owner.prepare('missions','atelier',mission);
  f.now+=6*60000;

  const prepared=await animator.prepare('missions','atelier',mission);
  await expectStatus(animator.request('publish',prepared.body,{'x-csrf-token':'invalide'}),403);
  const pending=await animator.post('publish',prepared.body);
  assert.equal(pending.state,'pending');
  assert.equal((await animator.post('publish',prepared.body)).replayed,true);
  const {digest}=(await owner.get('me')).requests.find(x=>x.id===pending.id);
  const decision={id:pending.id,digest,approve:true,reason:'Mission vérifiée'};
  await expectStatus(admin.request('decision',decision),403);
  await expectStatus(owner.request('publish',stale.body),409);
  assert.equal((await owner.post('decision',decision)).state,'done');
  assert.equal((await admin.publish('news','journal',{name:'Actualité',channel:'notification',body:'Bonjour',scope:'account',account:animator.id})).state,'pending');

  const report=await animator.game.http('POST','/v1/reports',{holding:admin.game.holdingId,reason:'Recette de modération'});
  assert.equal(report.status,201);
  await moderator.post('dismiss',{report:report.id,reason:'Contrôle du signalement'});
  await expectStatus(moderator.request('team',{action:'disconnect',account:admin.id,reason:'Test'}),403);
  for(const [i,a] of actors.entries()){
    await a.get('me');
    assert.ok(a.cookie===sessions[i][0]&&a.csrf===sessions[i][1],'La session doit rester la même');
  }
  await owner.post('team',{action:'disconnect',account:admin.id,reason:'Fin de la session'});
  await expectStatus(admin.request('me'),401);
  assert.equal((await f.sql("SELECT count(*)::int n FROM admin_versions WHERE category='missions' AND item='atelier'"))[0].n,1);
  assert.equal((await f.sql("SELECT 1 FROM admin_log WHERE action='reauth' OR reason='reauth'")).length,0);
});

test('A01 · installation vierge et migration sur une copie de la version 0018 sans perte',async t=>{
  const db=await startDb();
  t.after(()=>db.stop());
  const source=new URL(db.url);
  // Même registre que le service. Conserver les sommes calculées depuis les fichiers versionnés.
  const pristine=await migrate(db.url);
  assert.ok(pristine.includes(targetMigration));
  assert.deepEqual(await migrate(db.url),[]);
  const root=fresh(db.url);
  await root.connect();
  try{
    assert.equal((await root.query('SELECT * FROM admin_members')).rowCount,0);
    await root.query('CREATE DATABASE source0018');
    source.pathname='/source0018';
    const old=fresh(source.href);
    await old.connect();
    const snapshot=async c=>{
      const rows={};
      for(const name of ['accounts','account_emails','worlds','holdings','enterprises','world_parcels','parcel_owners','stocks','listings','events','cash_entries']){
        const r=await c.query('SELECT to_jsonb(t)::text AS whole FROM '+name+' t');
        assert.equal(r.rowCount,1);
        rows[name]=r.rows[0].whole;
      }
      return rows;
    };
    let before;
    try{
      await old.query(`CREATE TABLE _prisma_migrations (
        id varchar(36) PRIMARY KEY, checksum varchar(64) NOT NULL, finished_at timestamptz, migration_name varchar(255) NOT NULL,
        logs text, rolled_back_at timestamptz, started_at timestamptz NOT NULL DEFAULT now(), applied_steps_count integer NOT NULL DEFAULT 0)`);
      for(const m of listMigrations()){
        if(m.name===targetMigration)break;
        await old.query(m.sql);
        await old.query('INSERT INTO _prisma_migrations(id,checksum,finished_at,migration_name,applied_steps_count) VALUES(gen_random_uuid(),$1,now(),$2,1)',[m.checksum,m.name]);
      }
      await old.query(`
        INSERT INTO worlds(id,code,seed,epoch_ms,tick_ms) VALUES(1,'local',2026,1,150000);
        INSERT INTO accounts(id,username,username_key,password_hash) VALUES(9007199254740993,'Ancien','ancien','inutilisable');
        INSERT INTO account_emails(address,account_id,confirmed) VALUES('ancien@example.test',9007199254740993,true);
        INSERT INTO holdings(world_id,id,account_id,name,founded,cash_cents,level,xp,extra)
          VALUES(1,1,9007199254740993,'Ferme',true,122456,7,31,'{"employees":[{"id":21,"rarity":"D"}],"empire_tokens":17,"society":{"streak":6},"parcel_schema":3}');
        INSERT INTO enterprises(world_id,holding_id,id,name,family) VALUES(1,1,1,'Ferme','agriculture');
        INSERT INTO world_parcels VALUES(1,2,'europe_est',26,48,'Réserve');
        INSERT INTO parcel_owners VALUES(1,2,1,1);
        INSERT INTO stocks VALUES(1,1,1,'wheat',12);
        INSERT INTO listings(world_id,holding_id,id,kind,product,qty,qty0,unit_cents,expires_tick)
          VALUES(1,1,1,'product','wheat',7,8,90,120);
        INSERT INTO events(world_id,seq,holding_id,kind,payload,tick) VALUES(1,1,1,'CheckedIn','{"streak":6}',12);
        INSERT INTO cash_entries VALUES(1,1,1,1200,'hand','Achat','Marché',-1000,123456,122456,'{}');
      `);
      before=await snapshot(old);
    }finally{await old.end();}
    await root.query('CREATE DATABASE copie0018 TEMPLATE source0018');
    source.pathname='/copie0018';
    assert.equal((await migrate(source.href))[0],targetMigration);
    assert.deepEqual(await migrate(source.href),[]);
    const copy=fresh(source.href);
    await copy.connect();
    try{
      // L’ajout de l’horloge EW-066 ne doit ni activer la bascule ni changer un champ historique.
      const after=await snapshot(copy);
      assert.deepEqual(JSON.parse(after.worlds),{...JSON.parse(before.worlds),clock_epoch_ms:null});
      // La suppression de compte (EW-070) ajoute une date, vide pour tous les comptes et sociétés existants.
      assert.deepEqual(JSON.parse(after.accounts),{...JSON.parse(before.accounts),deleted_at:null});
      assert.deepEqual(JSON.parse(after.holdings),{...JSON.parse(before.holdings),removed_at:null});
      for(const name of ['worlds','accounts','holdings']){
        delete after[name];
        delete before[name];
      }
      assert.deepEqual(after,before);
      assert.equal((await copy.query('SELECT * FROM admin_members')).rowCount,0);
      assert.equal((await copy.query('SELECT * FROM admin_sessions')).rowCount,0);
    }finally{await copy.end();}
  }finally{await root.end();}
});

test('EW-056 · révocations, sessions et secours de la console isolée',async t=>{
  const f=await fixture(t),owner=await f.register('ChefTest'),member=await f.register('AgentTest'),player=await f.register('ClientTest');
  const minted=await f.provision(owner.id);
  const enrolled=await owner.enroll(minted);
  const activeFor=async client=>(await f.sql("SELECT * FROM admin_sessions WHERE account_id=$1 AND stage='active'",[client.id])).length;
  const why='Fin de la délégation';
  await t.test('A06 · fermer deux sessions, annuler une demande et bloquer une tâche programmée',async()=>{
    const invitation=await f.invite(owner,member,'admin');
    await member.enroll(invitation);
    const second=new Admin(f,member);
    second.secret=member.secret;
    f.now+=61000;
    await second.enroll();
    assert.equal(await activeFor(member),2);
    const news={name:'Message de recette',body:'Message prévu après la révocation',channel:'notification',scope:'account',account:player.id,start:new Date(f.now+65000).toISOString()};
    const scheduled=await member.publish('news','scheduled',news);
    const approval=(await owner.get('me')).requests.find(x=>x.id===scheduled.id);
    assert.equal(approval.state,'pending');
    assert.equal((await owner.post('decision',{id:scheduled.id,digest:approval.digest,approve:true,reason:'Pour la recette'})).state,'done');
    const pending=await second.publish('news','waiting',news);
    const p=(await owner.get('me')).requests.find(x=>x.id===pending.id);
    assert.equal(p.state,'pending');
    const before=(await member.game.sync()).state.society;
    await owner.post('team',{account:member.id,action:'revoke',reason:why});
    assert.equal(await activeFor(member),0);
    for(const c of [member,second]){
      await expectStatus(c.request('me'),401);
      await expectStatus(c.request('export/history'),401);
      await expectStatus(c.request('data/players'),401);
      await expectStatus(c.request('auth/login',{username:member.name,password:'motdepasse-test'}),401);
    }
    await expectStatus(owner.request('decision',{id:p.id,digest:p.digest,approve:true,reason:why}),409);
    assert.equal((await f.sql('SELECT state FROM admin_requests WHERE id=$1',[p.id]))[0].state,'cancelled');
    f.now+=70000;
    await refresh(f.svc.world);
    assert.equal((await f.sql("SELECT * FROM admin_deliveries WHERE item IN ('scheduled','waiting')")).length,0);
    assert.deepEqual((await member.game.sync()).state.society,before);
    const log=await f.sql('SELECT action FROM admin_log WHERE reference=$1',[p.id]);
    assert.ok(log.some(x=>x.action==='request.cancelled'));
  });
  await t.test('A07 · un code de secours ne donne aucun accès sans nouvel enrôlement',async()=>{
    const second=new Admin(f,owner);
    const [backup,remaining]=enrolled.codes;
    await second.login();
    const challenge=await second.post('auth/verify',{code:backup});
    assert.equal(challenge.stage,'enroll');
    assert.ok(challenge.secret&&challenge.secret!==owner.secret);
    await expectStatus(owner.request('me'),401);
    await expectStatus(second.request('data/history'),401);
    await expectStatus(second.request('auth/verify',{code:backup}),401);
    assert.equal(await activeFor(owner),0);

    // Perte de la réponse avant la saisie du premier code TOTP de la nouvelle application.
    f.now+=301000;
    await expectStatus(second.request('auth/verify',{code:backup}),401);
    await owner.login();
    await expectStatus(owner.request('auth/verify',{code:backup}),401);
    const resumed=await owner.post('auth/verify',{code:remaining});
    owner.secret=resumed.secret;
    const freshCodes=(await owner.post('auth/verify',{code:owner.code()})).codes;
    assert.equal(freshCodes.length,10);
    assert.equal((await owner.get('me')).actor.role,'owner');
    await second.login();
    await expectStatus(second.request('auth/verify',{code:remaining}),401);

    const data=await f.sql("SELECT * FROM admin_log ORDER BY id");
    assert.equal(data.filter(x=>x.action==='mfa.recovery').length,2);
    const logs=JSON.stringify(data);
    for(const secret of [minted,challenge.secret,owner.secret,owner.csrf,owner.cookie,...enrolled.codes,...freshCodes]){
      assert.equal(logs.includes(secret),false,'Le journal ne doit conserver aucun secret');
    }
    await assert.rejects(f.sql('DELETE FROM admin_log'),/immuable/);
    await assert.rejects(f.sql('TRUNCATE admin_versions'),/immuable/);
  });
  await t.test('A07 · reprise hors ligne limitée au même propriétaire',async()=>{
    await assert.rejects(provision(f.svc.pool,f.svc.world,member.id,true));
    const proof=await provision(f.svc.pool,f.svc.world,owner.id,true);
    await expectStatus(owner.request('me'),401);
    await expectStatus(owner.request('auth/login',{username:owner.name,password:'motdepasse-test',invitation:minted}),401);
    f.now+=61000;
    await owner.enroll(proof);
    assert.equal((await owner.get('me')).actor.id,owner.id);
    assert.equal((await f.sql("SELECT * FROM admin_log WHERE action='owner.recover'")).length,1);
  });
  await t.test('A03 · session conservée jusqu’à la déconnexion, échéance glissante et accès provisoire',async()=>{
    await expectStatus(owner.request('me',null,{'x-forwarded-proto':'http'}),403);
    await expectStatus(owner.request('me',null,{origin:'https://autre.test'}),403);
    await expectStatus(owner.request('me',null,{'sec-fetch-site':'cross-site'}),403);
    const day=86400000, start=f.now;
    f.now+=30*day;
    const before=owner.cookie;
    await owner.get('me');
    assert.ok(before===owner.cookie);
    // Le cookie est renouvelé avec la même session et les mêmes protections.
    assert.match(owner.setCookie,/^__Host-ew-admin=[^;]+; Max-Age=34560000; Path=\/;.*HttpOnly; Secure; SameSite=Strict/);
    f.now+=399*day;await owner.get('data/players');
    f.now+=399*day;await owner.get('me');
    // Une session abandonnée finit par s'éteindre.
    f.now+=401*day;await expectStatus(owner.request('me'),401);
    f.now=start+1500*day;await owner.enroll();
    const cookie=owner.cookie;
    await expectStatus(owner.request('auth/reauth',{password:'motdepasse-test',code:owner.code()}),403);
    await expectStatus(owner.request('auth/verify',{code:owner.code()}),403);
    await owner.publish('news','fin-session',{name:'Information',channel:'notification',body:'Test de fin de session',scope:'account',account:player.id});
    assert.ok(cookie===owner.cookie);
    await owner.post('auth/logout',{});
    owner.cookie=cookie;await expectStatus(owner.request('me'),401);
    await owner.login();
    await expectStatus(owner.request('data/players'),401);
    f.now+=300000;
    await expectStatus(owner.request('auth/verify',{code:owner.code()}),401);
  });
  await t.test('A04 · refus volontaire, changement d’adresse et échéance auditée',async()=>{
    f.now+=61000;await owner.enroll();
    const proof=await f.invite(owner,member,'admin');
    const login={username:member.name,password:'motdepasse-test',invitation:proof};
    await f.sql("UPDATE account_emails SET address='autre@example.test' WHERE account_id=$1",[member.id]);
    await expectStatus(member.request('auth/login',login),401);
    await f.sql("UPDATE account_emails SET address='agenttest@example.test' WHERE account_id=$1",[member.id]);
    assert.equal((await member.post('auth/login',{...login,decline:true})).stage,'closed');
    await expectStatus(member.request('auth/login',login),401);
    await member.enroll(await f.invite(owner,member,'admin'));
    const req=await member.publish('news','expire-me',{name:'Information',body:'Annonce',channel:'notification',scope:'account',account:player.id});
    assert.equal(req.state,'pending');
    f.now+=86400001;
    await owner.enroll();
    for(let i=0;i<2;i++)assert.equal((await owner.get('me')).requests.find(x=>x.id===req.id).state,'expired');
    assert.equal((await f.sql("SELECT * FROM admin_log WHERE reference=$1 AND result='expired'",[req.id])).length,1);
  });
  await t.test('A05 · après retrait de Production et des Ducats, seul le statut reste visible',async()=>{
    const settings={action:'edit',account:member.id,role:'admin',limits:{tokens:0,ducats:500},reason:'Modification des droits'};
    await owner.post('team',{...settings,permissions:['production','ducats']});
    f.now+=61000;
    await member.enroll();
    const p=await member.publish('production','bakery:bread',{inputs:[{product:'flour',qty:82}],hours:4,qty:120});
    const a=await member.publish('adjust',player.id,{currency:'ducats',expected:player.game.cash,amount:10,direction:'credit'});
    const before=(await member.get('me')).requests;
    for(const entry of [p,a])assert.ok(before.find(x=>x.id===entry.id).info.proposed);
    await owner.post('team',{...settings,permissions:['stats']});
    f.now+=61000;
    await member.enroll();
    const after=(await member.get('me')).requests;
    for(const entry of [p,a]){
      const request=after.find(x=>x.id===entry.id);
      assert.equal(request.state,'cancelled');
      for(const field of ['info','item','reason','decision','digest'])assert.equal(request[field],undefined);
    }
    await expectStatus(member.request('data/production'),403);
  });
  await t.test('A05 · deux mondes actifs, sessions distinctes et délégation limitée au premier monde',async()=>{
    const godot=await startGodot(await freePort());
    const origin='https://deuxieme.test';
    const worldId=f.svc.world.worldId+1;
    let svc;
    try{
      svc=await startNode(f.db.url,godot.port,{
        worldId,worldCode:'autre',tickMs:150000,adminOrigin:origin,adminEnvironment:'Recette locale',
        adminKey:f.svc.world.config.adminKey,accountNow:()=>new Date(f.now),mailTransport:{sendMail:async()=>assert.fail('Pas de courrier prévu')}
      });
      svc.server.listeners('request')[0].set('trust proxy','loopback');
      const other={origin,svc,get now(){return f.now;}};
      const delegate=new Admin(other,member);
      const proprietor=new Admin(other,owner);
      await expectStatus(delegate.request('me',null,{cookie:member.cookie}),401);
      await expectStatus(delegate.request('export/history',null,{cookie:member.cookie}),401);
      await expectStatus(delegate.request('auth/login',{username:member.name,password:'motdepasse-test'}),401);
      await expectStatus(proprietor.request('me',null,{cookie:owner.cookie}),401);
      f.now+=61000;
      proprietor.secret=owner.secret;
      await proprietor.enroll();
      const me=await proprietor.get('me');
      assert.equal(me.worldId,worldId);
      assert.deepEqual(me.requests,[]);
      assert.deepEqual((await proprietor.get('data/team')).members.map(m=>m.id),[owner.id]);
      await expectStatus(proprietor.request('team',{action:'revoke',account:member.id,reason:why}),403);
      assert.equal((await member.get('me')).worldId,f.svc.world.worldId);
      assert.equal((await owner.get('me')).worldId,f.svc.world.worldId);
    }finally{
      await svc?.stop();
      await godot.stop();
    }
  });
});
