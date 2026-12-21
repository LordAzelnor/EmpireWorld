// Recette facultative hors ligne. PostgreSQL temporaire, courriel en mémoire, certificat éphémère.
// node test/admin_browser.mjs <dossier-de-captures> [--economics | --maquette <fichier.html>]
import {fixture} from './helpers/admin.js';
import {pathToFileURL} from 'node:url';
import {freePort,purchaseQuote,assertOk} from './helpers/stack.js';
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import https from 'node:https';
import assert from 'node:assert/strict';
import {refresh} from '../src/admin/schedule.js';
const {chromium}=createRequire(import.meta.url)('playwright');
const port=await freePort(),origin='https://127.0.0.1:'+port,dir=fs.mkdtempSync(path.join(os.tmpdir(),'ew-056-tls-'));
const out=path.resolve(process.argv[2]||'../captures/ew-056');
const cert=path.join(dir,'cert.pem'),key=path.join(dir,'key.pem');
let cleanup,server,browser;
try{
  execFileSync(process.env.OPENSSL_BIN||'openssl',['req','-x509','-newkey','rsa:2048','-nodes','-days','1','-subj','/CN=localhost','-keyout',key,'-out',cert],{stdio:'ignore',windowsHide:true});
  const f=await fixture({after:fn=>cleanup=fn},origin,process.argv.includes('--economics')?3600000:undefined);
  const owner=await f.register('RecetteOwner'),proof=await f.provision(owner.id);
  const client=await f.register('AtelierDuPort');
  const trader=await f.register('ComptoirNord');
  const [parcel_id]=(await f.svc.world.link.request('pick_parcels',{family:'agriculture',count:1})).ids;
  assertOk(await trader.game.cmd('AcquireParcel',purchaseQuote(parcel_id)),'parcelle');
  assertOk(await trader.game.cmd('BuildBuilding',{parcel_id,building_id:'field_wheat'}),'champ');
  await trader.game.connectWs();
  await refresh(f.svc.world);
  server=https.createServer({key:fs.readFileSync(key),cert:fs.readFileSync(cert)},f.svc.server.listeners('request')[0]);
  await new Promise(ok=>server.listen(port,'127.0.0.1',ok));
  browser=await chromium.launch({executablePath:process.env.CHROMIUM_BIN||undefined,headless:true});
  const p=await browser.newPage({ignoreHTTPSErrors:true,viewport:{width:1440,height:900}});
  p.setDefaultTimeout(5000);
  const errors=[];
  p.on('pageerror',e=>{errors.push(e.message);console.error(e.message);});
  p.on('response',r=>{if(r.status()>=400&&new URL(r.url()).pathname!=='/api/me')console.error(r.status(),new URL(r.url()).pathname);});
  p.on('request',r=>{if(r.url()===origin+'/api/auth/reauth')errors.push('Réauthentification pendant une action');});
  await p.route('**/*',r=>r.request().url().startsWith(origin+'/')?r.continue():r.abort());
  await p.goto(origin);
  const fill=(k,v)=>p.locator('[name="'+k+'"]').fill(String(v)),click=a=>p.locator('[data-a="'+a+'"]').first().click(),submit=()=>p.locator('form .fn button:not([type])').last().click();
  await fill('username',owner.name);await fill('password','motdepasse-test');await fill('invitation',proof);await submit();
  owner.secret=await p.locator('#page pre').textContent();await fill('code',owner.code());await submit();
  await p.locator('dialog pre').waitFor();
  await p.locator('dialog .btn.main').click();
  const go=async i=>{
    if(await p.locator('dialog[open]').count())await p.keyboard.press('Escape');
    if(p.viewportSize().width<=1090)await click('menu');
    await p.locator('nav [data-a="go:'+i+'"]').click();
    await p.locator('#page .heading').waitFor();await p.evaluate(()=>document.fonts.ready);
    if(i===16)await p.locator('#fabCompare .fabBalance').waitFor();
  };
  const capture=async (name,modal=false)=>{
    await p.evaluate(()=>Promise.all(document.getAnimations().map(anim=>anim.finished.catch(()=>{}))));
    const issue=await p.evaluate(()=>{
      const missing=/undefined|NaN|\[object Object\]/.test(document.body.innerText);
      const broken=[...document.images].filter(el=>el.complete&&!el.naturalWidth).map(el=>el.getAttribute('src'));
      const over=document.documentElement.scrollWidth>innerWidth+2;
      const dlg=document.querySelector('dialog[open]'),overflow=dlg&&dlg.scrollWidth>dlg.clientWidth+4;
      return broken.length||over||overflow||missing?{broken,over,overflow,missing}:null;
    });
    if(issue)errors.push(name+' '+JSON.stringify(issue));
    await p.screenshot({path:path.join(out,name+'.png'),animations:'disabled'});
  };
  if(process.argv.includes('--economics'))await economicControls();
  else if(!process.argv.includes('--views'))await workflows();
  async function economicControls(){
    fs.mkdirSync(out,{recursive:true});
    const choose=(k,v)=>p.locator('[name="'+k+'"]').selectOption(String(v));
    const change=(k,v)=>p.locator('[data-economic="'+k+'"]').fill(String(v));
    const wait=async selector=>p.locator(selector).first().waitFor();
    const review=async action=>{
      await click(action);
      await wait('dialog [name=reason]');
      await p.keyboard.press('Escape');
    };
    await go(3);
    await wait('#ecoProfit .fabCap');
    await change('sale_xp',3);await change('cents_per_xp_sold',20);
    await wait('#xpPreview table');
    assert.match(await p.locator('#xpPreview').innerText(),/9/);
    const center=selector=>p.locator(selector).first().evaluate(el=>el.scrollIntoView({block:'center',behavior:'instant'}));
    await center('[data-extra=cents_per_xp_sold]');await capture('xp');
    await choose('ecoProduct','glass');await change('price:glass','0.99');
    await choose('ecoProduct','flour');await change('price:flour','1.10');
    await choose('ecoBuilding','bakery');await change('cost:bakery',3200);
    await wait('#ecoProfit table');
    assert.match(await p.locator('#ecoProfit').innerText(),/88,00/);
    await center('#ecoProfit');await capture('prices');
    await review('publishEco');
    console.log('XP et prix vérifiés.');
    await go(16);
    await fill('minutes',10);await choose('fabValuation','current');
    await p.locator('#fabCompare').filter({hasText:'Cours actuels'}).waitFor();
    assert.match(await p.locator('#fabCompare').innerText(),/12 min/);
    await center('#fabCompare .fabCap:last-of-type');await capture('margins');
    await review('fabPublish');
    await click('tab:1');
    await wait('#workComparison table');
    await p.locator('#workEditor summary').click();await click('workModel:0');
    await wait('#workComparison table');
    assert.equal(await p.locator('[name=workType]').inputValue(),'datacenter');
    assert.deepEqual(await p.locator('.workRow select').evaluateAll(nodes=>nodes.map(el=>el.value)),['servers','network']);
    await click('workCancel');
    await p.locator('#workEditor summary').click();await click('workModel:1');
    await wait('#workComparison table');
    assert.equal(await p.locator('.workRow').count(),5);
    await fill('workQty0',129);
    await wait('#workComparison table');
    await capture('construction');
    await review('workPublish');
    await Promise.all([p.waitForResponse(r=>r.url()===origin+'/api/draft'),click('workSave')]);
    await p.waitForFunction(()=>!busy);
    await choose('workAction','upgrade');await wait('#workComparison table');
    await click('workCopy');await wait('#workComparison table');
    assert.equal(await p.locator('[name=workQty0]').inputValue(),'129');
    await review('workPublish');
    await p.setViewportSize({width:844,height:390});
    await center('[name=workQty1]');await capture('upgrade-mobile');
    await click('workCancel');
    await choose('workType','plot');await wait('#workComparison table');
    assert.equal(await p.locator('[data-a=workAdd]').count(),0);
    await choose('workType','warehouse');await wait('#workComparison table');
    await fill('workMinutes',45);await wait('#workComparison table');
    await review('workPublish');
    console.log('Production et matériaux vérifiés.');
    await go(14);await wait('.levelMap');
    assert.equal(await p.locator('.levelMap button').count(),50);
    await capture('levels-mobile');
    await p.setViewportSize({width:1440,height:900});
    await capture('levels');
  }
  async function workflows(){
  // Dépasser le seuil historique avant la première modification dans la console.
  f.now+=6*60000;
  const files=path.join(out,'workflows');
  fs.mkdirSync(files,{recursive:true});
  const field=k=>p.locator('dialog[open] [name="'+k+'"]');
  const set=(k,v)=>field(k).fill(String(v)),select=(k,v)=>field(k).selectOption(String(v));
  const btn=a=>p.locator('dialog[open] [data-a="'+a+'"]').first().click();
  async function send(operation,fn=submit){
    const waiting=p.waitForResponse(r=>r.url()===origin+'/api/'+operation);
    await fn();
    const res=await waiting;
    if(!res.ok())throw Error(operation+' '+res.status()+' '+(await res.json()).message);
    await p.waitForFunction(()=>!busy);
  }
  async function save(label,fn=submit){
    console.log('Validation',label);
    if(fn===submit)assert.deepEqual(await p.locator('dialog[open] form :invalid').evaluateAll(fields=>fields.map(x=>[x.name,x.validationMessage])),[]);
    await send('preview',fn);
    await set('reason','Vérification locale du formulaire');
    await capture('workflows/'+label);
    await send('publish');
    const err=p.locator('dialog[open] .error');
    if(await err.count())assert.equal(await err.innerText(),'');
  }
  await go(1);await click('player:'+trader.id);await btn('profile:1');await p.locator('dialog h3').waitFor();
  assert.match(await p.locator('dialog').innerText(),/Stock commun/);
  await btn('profile:2');await p.locator('dialog table').first().waitFor();assert.doesNotMatch(await p.locator('dialog').innerText(),/BuildingBuilt|AdminNotice/);
  await btn('profile:3');await p.locator('dialog .pad').first().waitFor();assert.ok(await p.locator('dialog [data-a="sanction:'+trader.id+'"]').count());
  await p.keyboard.press('Escape');await click('player:'+client.id);await btn('adjust');await select('currency','ducats');await select('direction','credit');await set('amount','10.05');
  await save('solde');await client.game.sync();assert.equal(client.game.cash,1001005);
  await click('player:'+trader.id);await btn('give:'+trader.id);await btn('addPrize:resource');await set('qty0',20);
  await select('ref0','wheat');await save('ressources');
  const offer=()=>trader.game.cmd('ListProduct',{product:'wheat',qty:5,unit_cents:120});
  assertOk(await offer(),'mise en vente');
  await go(8);await click('listing:0');await save('retrait',()=>btn('withdraw:0'));
  await trader.game.sync();assert.equal(trader.game.stock('wheat'),20);
  assertOk(await offer(),'annonce finale');
  await go(3);await p.locator('[data-eco="1"]').fill('3');
  await click('ecoHelp');await p.locator('#sale table').nth(1).waitFor();await select('kind','gross');await set('amount',1000);await btnForSale();
  async function btnForSale(){await send('preview');assert.match((await p.locator('#sale').textContent()).replace(/\s/g,''),/970,00/);await p.keyboard.press('Escape');}
  await send('draft',()=>click('saveEco'));await save('commission',()=>click('publishEco'));
  await go(4);await click('create');await set('name','Escouade des rivages');await set('base_price',85);await set('quantity',3);await select('rank','D');await save('offre');
  await go(5);await click('tab:1');await click('daily:7');await btn('addPrize:pack');await btn('nestedHire');
  await select('rank','B');await select('pair','1');await set('name','Romain Forestier');
  assert.match(await p.locator('#employeePreview').innerText(),/12 %/);
  await save('employe');
  assert.match(await p.locator('#dayPreview').innerText(),/Romain Forestier/);
  await save('connexion');
  await go(5);await click('create');await set('name','Ravitaillement');await select('scope','account');await set('account',client.id);await btn('addPrize:xp');await save('campagne');
  await go(6);await click('create');await set('title','Une première récolte');await set('text','Produis dix unités.');await set('qty',10);await btn('addPrize:xp');await save('mission');
  await go(7);await click('create');await set('name','Mois de la récolte');await select('family','agriculture');
  const date=d=>new Date(f.now+86400000*d).toISOString().slice(0,16);
  await set('start',date(1));await set('end',date(3));await save('evenement');await click('tab:1');await capture('workflows/calendrier');
  await go(10);await click('create');await set('name','Avis du Bureau');await set('body','Atelier du port, votre dossier est prêt.');await select('scope','account');await set('account',client.id);await save('annonce');
  await go(11);await click('manualSanction');await set('account',client.id);await set('message','Rappel de la charte du monde');await save('signalement');
  await go(12);await p.locator('#config [name=name]').fill('Monde de recette');await save('configuration',()=>p.locator('#config .btn.main').click());
  await go(14);await p.locator('#query').fill('Extraction');await p.locator('.unlockRow').first().click();await set('level',9);await save('deblocage');
  await go(16);await p.locator('[data-fab="amount"]').first().fill('90');
  await send('draft',()=>click('fabSave'));await go(0);await go(16);assert.equal(await p.locator('[data-fab="amount"]').first().inputValue(),'90');
  await save('production',()=>click('fabPublish'));await click('fabOrigin');await save('reference',()=>click('fabPublish'));
  await click('fabHistory');await save('restauration',()=>btn('restore:1'));
  await click('fabOrigin');await save('retour-80',()=>click('fabPublish'));
  await refresh(f.svc.world);
  await trader.game.http('POST','/v1/reports',{holding:client.game.holdingId,reason:'Signalement de recette'});
  await go(13);
  const event=p.waitForEvent('download');await click('export');const file=await event;
  assert.equal(file.suggestedFilename(),'history.csv');
  await go(15);await click('teamForm');await set('member',client.name);await btn('member:'+client.id);
  await select('role','moderator');assert.ok(await field('p-production').isDisabled());await set('reason','Recette des droits');await send('team');
  console.log('Invitation locale en mémoire');
  const proofMember=f.letters.find(m=>m.subject.includes('Invitation')&&m.to.toLowerCase()===client.name.toLowerCase()+'@example.test').text.split(' ').pop();
  await click('about');await btn('logout');await fill('username',client.name);await fill('password','motdepasse-test');await fill('invitation',proofMember);await submit();
  client.secret=await p.locator('#page pre').textContent();await fill('code',client.code());await submit();await p.locator('dialog .btn.main').click();
  assert.equal(await p.locator('nav [data-a="go:16"]').count(),0);
  await go(1);assert.doesNotMatch(await p.locator('#page').innerText(),/Ducats|Jetons|NaN/);
  await click('player:'+client.id);assert.doesNotMatch(await p.locator('dialog').innerText(),/Ducats|Jetons|NaN/);
  await capture('workflows/moderateur');await p.keyboard.press('Escape');
  f.now+=61000;
  await click('about');await btn('logout');await fill('username',owner.name);await fill('password','motdepasse-test');await submit();await fill('code',owner.code());await submit();
  await p.locator('nav [data-a="go:16"]').waitFor();
  f.now+=6*60000;
  await go(15);await click('disconnect:1');await set('reason','Vérification des sessions');await send('team');

  }
  async function touchControls(){
    const touch=await browser.newContext({hasTouch:true,ignoreHTTPSErrors:true,storageState:await p.context().storageState()});
    const screen=await touch.newPage();
    screen.setDefaultTimeout(5000);
    screen.on('pageerror',err=>errors.push(err.message));
    await screen.route('**/*',r=>r.request().url().startsWith(origin+'/')?r.continue():r.abort());
    const tap=a=>screen.locator('[data-a="'+a+'"]').first().tap();
    const open=async i=>{await tap('menu');await screen.locator('nav [data-a="go:'+i+'"]').tap();await screen.locator('#page .heading').waitFor();};
    for(const [width,height] of [[844,390],[390,844]]){
      const size=width+'x'+height;
      console.log('Tactile',size);await screen.setViewportSize({width,height});await screen.goto(origin);
      await open(16);await screen.locator('#fabCompare .fabBalance').waitFor();
      const list=screen.locator('.fabScroll');
      const recipe=screen.locator('.fabChoice').filter({hasText:'Pain'}).first();
      await recipe.scrollIntoViewIfNeeded();
      const position=await list.evaluate(el=>el.scrollTop);
      await recipe.tap();await screen.locator('#fabCompare .fabBalance').waitFor();
      await screen.locator('[data-fab="amount"]').first().tap();
      await screen.locator('[data-fab="amount"]').first().fill('90');
      await screen.locator('[data-qty="90"]').waitFor();
      await tap('fabCancel');
      if(width<=800)await tap('fabBack');
      assert.ok(Math.abs((await list.evaluate(el=>el.scrollTop))-position)<5,'Position du catalogue');
      await open(9);await tap('hire');await screen.locator('dialog [name="name"]').tap();
      await screen.locator('dialog [name="name"]').fill('Identité de recette');
      await tap('portraits');await tap('portrait:4');
      await screen.locator('dialog .fn .main').tap();await screen.locator('dialog [name="reason"]').waitFor();
      await screen.locator('dialog [name="reason"]').tap();await screen.locator('dialog [name="reason"]').fill('Contrôle au toucher');
      await screen.screenshot({path:path.join(out,'tactile-'+size+'.png'),animations:'disabled'});
      await tap('back');assert.equal(await screen.locator('dialog [name="name"]').inputValue(),'Identité de recette');
      await tap('close');
      assert.equal(await screen.locator('dialog[open]').count(),0);
    }
    await touch.close();
  }
  if(!process.argv.includes('--economics')){
  await touchControls();
  for(const [width,height] of [[1440,900],[1366,768],[844,390],[390,844]]){
    const folder=width+'x'+height;fs.mkdirSync(path.join(out,folder),{recursive:true});await p.setViewportSize({width,height});
    const forms=process.argv.includes('--forms');
    for(let i=0;i<17;i++){
      if(forms&&i!==2)continue;
      console.log(folder,i);await go(i);if(!forms)await capture(folder+'/'+i);
      if(i===0){const ticks=await p.locator('.chart text').allTextContents();assert.equal(new Set(ticks).size,ticks.length);assert.doesNotMatch(await p.locator('#page').innerText(),/1 parcelles|AdminNotice|AdministrationChanged/);}
      const action={0:'bell',1:'player:'+client.id,2:'company:'+trader.id,3:'ecoHelp',4:'create',5:'create',6:'create',7:'create',8:'listing:0',9:'hire',10:'create',11:process.argv.includes('--views')?'manualSanction':'report:0',12:'about',13:'log:0',14:'peekLevel',15:'teamForm',16:'fabAdd'}[i];
      const control=p.locator((i===12||i===0?'header ':'#page ')+'[data-a="'+action+'"]').first();
      if(!process.argv.includes('--views'))assert.ok(await control.count(),'Commande absente '+action);
      if(action&&await control.count()){
        // Les cellules dirigeant/vendeur ouvrent la fiche joueur, même dans une autre rubrique.
        if(i===2||i===8)await control.locator('td').first().click();else await control.click();
        await p.locator('dialog[open]').waitFor();
        if(i===3)await p.locator('#sale table').nth(1).waitFor();
        if(i===2)await p.locator('dialog button[data-a="plot:0"]').waitFor();
        if(i===8)await p.locator('dialog button[data-a="withdraw:0"]').waitFor();
        if(!forms)await capture(folder+'/modal-'+i,true);
        if(i===2){
          await p.locator('dialog button[data-a="plot:0"]').click();
          await p.locator('dialog h3').first().waitFor();
          assert.doesNotMatch(await p.locator('dialog p').first().innerText(),/\w_\w/);
          await capture(folder+'/parcelle',true);
        }
        await p.keyboard.press('Escape');
      }
    }
    if(forms)continue;
    assert.equal(await p.locator('#fabSearch').inputValue(),'');
    assert.equal(await p.locator('.fabChoice').count(),await p.evaluate(()=>Object.keys(data.base.production).length));
    await click('fabAdd');await p.locator('#fabPicker').fill('Blé');
    await p.locator('#fabPicks button').first().click();
    assert.equal(await p.locator('[data-fab="amount"]').count(),2);
    await click('fabDrop:1');await click('fabCancel');
    await p.locator('#fabSearch').fill('farine');assert.ok(await p.locator('.fabChoice').count());
    await p.locator('#fabUnits').fill('121');await p.locator('[data-fab="amount"]').first().fill('90');
    await p.locator('[data-qty="91"]').waitFor();await p.locator('[data-stock="flour"]').fill('45');
    assert.match(await p.locator('[data-short="flour"]').textContent(),/46/);
    await p.locator('#fabSearch').fill('');await click('fabCancel');await go(5);await click('tab:1');await click('daily:7');await p.locator('dialog .dayFields').waitFor();await capture(folder+'/daily',true);
    await p.keyboard.press('Escape');await go(15);await click('teamForm');await fill('member',trader.name);await click('member:'+trader.id);await p.keyboard.press('Escape');
    await p.keyboard.press('Control+k');await p.locator('#find').fill('Production');await p.locator('#found [data-a="go:16"]').click();
  }
  if(!process.argv.includes('--views')){
    await go(11);await click('report:0');await click('dismiss:0');await fill('reason','Aucune intervention requise');
    const waiting=p.waitForResponse(r=>r.url()===origin+'/api/dismiss');await submit();
    assert.ok((await waiting).ok());await p.waitForFunction(()=>!busy);await click('tab:1');
    await p.locator('[data-a="report:0"]').waitFor();await capture('workflows/classement');
  }
  if(!process.argv.includes('--forms')){
    if(process.argv.includes('--maquette'))await compareDialogs(browser,out,process.argv[process.argv.indexOf('--maquette')+1]);
    if(fs.existsSync(path.resolve(out,'..','maquette','1440x900','0.png')))await compareViews(browser,out);
  }
  }
  assert.deepEqual(errors,[]);
  if(process.argv.includes('--economics'))console.log('EW-066 · Écrans de la console');
  else console.log(process.argv.includes('--forms')?'Parcours de saisie validés':'A20 · 68 vues, modales, clavier, filtres et simulation');
}finally{
  await browser?.close();
  server?.closeAllConnections();server?.close();
  await cleanup?.();fs.rmSync(dir,{recursive:true,force:true});
}


// Les références du kit n’entrent jamais dans le bundle de la console.
async function compareViews(browser,out){
  const review=await browser.newPage({viewport:{width:1280,height:1000}});
  const labels=['Tableau de bord','Joueurs','Entreprises','Économie','Boutique','Récompenses','Missions','Événements','Marché','Employés','Communication','Modération','Configuration','Historique','Déblocages','Équipe','Production'];
  const comparisons=[];
  for(const size of ['1440x900','1366x768','844x390','390x844']){
    const [width,height]=size.split('x').map(Number);
    const html=labels.map((title,i)=>`<section><b>${title}</b><div><img src="../../maquette/${size}/${i}.png" alt="Maquette"><img src="${i}.png" alt="Recette"></div></section>`).join('');
    const file=path.join(out,size,'comparatif.html');
    fs.writeFileSync(file,comparisonHtml(size,html));
    await review.goto(pathToFileURL(file).href);
    // Charger les captures en mémoire pour que le canvas n’accède à aucun fichier voisin.
    const sources=labels.flatMap((_,i)=>[path.join(out,'..','maquette',size),path.join(out,size)].map(dir=>'data:image/png;base64,'+fs.readFileSync(path.join(dir,i+'.png')).toString('base64')));
    await review.locator('img').evaluateAll((imgs,sources)=>imgs.forEach((img,i)=>{img.src=sources[i];}),sources);
    const rows=await review.evaluate(async({width,height})=>{
      const c=document.createElement('canvas');c.width=width;c.height=height;
      const ctx=c.getContext('2d',{willReadFrequently:true}),rows=[];
      for(const section of document.querySelectorAll('section')){
        const pair=[];
        for(const img of section.querySelectorAll('img')){
          await img.decode();
          if(img.naturalWidth!==width||img.naturalHeight!==height)throw Error('Dimension de capture différente');
          ctx.drawImage(img,0,0);pair.push(ctx.getImageData(0,0,width,height).data);
        }
        let count=0,shellCount=0,shellTotal=0;
        for(let i=0;i<width*height;i++){
          const hit=[0,1,2].every(k=>Math.abs(pair[0][i*4+k]-pair[1][i*4+k])<=12);
          if(hit)count++;
          const x=i%width,y=Math.floor(i/width);
          if(y<(width>1090?68:48)||(width>1090&&x<220)){shellTotal++;if(hit)shellCount++;}
        }
        rows.push({page:section.querySelector('b').textContent,width,height,similarPixels:+(100*count/(width*height)).toFixed(2),shell:+(100*shellCount/shellTotal).toFixed(2)});
      }
      return rows;
    },{width,height});
    comparisons.push(...rows);
    await review.setViewportSize({width:width>1100?960:width===844?960:600,height:720});
    await review.screenshot({path:path.join(out,size,'comparatif.png'),fullPage:true});
  }
  await review.close();
  fs.writeFileSync(path.join(out,'comparaison.json'),JSON.stringify(comparisons,null,2));
  assert.equal(comparisons.length,68);
  console.log('Comparaison avec les 68 captures de la maquette • tailles et contenu analysés');
}

function comparisonHtml(size,html){
  return `<!DOCTYPE html><html lang="fr"><meta charset="utf-8"><title>Comparaison ${size}</title>
      <style>body{background:#0e1724;color:#edf3fb;font:15px system-ui;margin:0}section{break-inside:avoid}h2,b{display:block;color:#f1cd8d;padding:8px 18px;margin:0}div{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:4px}img{width:100%;height:auto}button{font:inherit}</style>
      <h2>${size} · Référence à gauche, monde de recette à droite</h2>${html}</html>`;
}

// L’option explicite --maquette ouvre la référence locale dans un contexte sans session ni accès réseau.
async function compareDialogs(browser,out,file){
  const example=await browser.newPage();
  const review=await browser.newPage();
  const root=pathToFileURL(path.resolve(file)).href;
  await example.route('**/*',r=>r.request().url()===root?r.continue():r.abort());
  await example.goto(root);
  await example.evaluate(()=>document.fonts.ready);
  const control=['bell','player:1002','company:1002','ecoHelp','edit:shop','edit:rewards','edit:missions','edit:events','listing:400','hire','edit:news','report:30','about','log:0','peekLevel','teamForm','fabAdd'];
  const labels=['Notifications','Joueur','Entreprise','Vente','Offre','Distribution','Mission','Événement','Annonce du marché','Employé','Communication','Signalement','Profil','Journal','Simulation','Administrateur','Intrant'];
  const clicked=selector=>example.locator(selector).first().evaluate(button=>button.click(),null,{timeout:3500});
  for(const [width,height] of [[1440,900],[1366,768],[844,390],[390,844]]){
    const size=width+'x'+height,folder=path.join(out,size);
    const pages=path.resolve(out,'..','maquette',size);fs.mkdirSync(pages,{recursive:true});
    const ref=path.join(folder,'modales-maquette');fs.mkdirSync(ref,{recursive:true});
    await example.setViewportSize({width,height});
    const html=[];
    for(const [i,action] of control.entries()){
      await clicked('nav [data-a="go:'+i+'"]');
      const pageFile=path.join(pages,i+'.png');
      if(!fs.existsSync(pageFile)){
        await example.evaluate(()=>Promise.all(document.getAnimations().map(anim=>anim.finished.catch(()=>{}))));
        await example.screenshot({path:pageFile,animations:'disabled'});
      }
      await clicked('[data-a="'+action+'"]');
      await example.locator('dialog[open]').waitFor({timeout:3000});
      await example.screenshot({path:path.join(ref,i+'.png'),animations:'disabled'});
      await example.keyboard.press('Escape');
      html.push(`<section><b>${labels[i]}</b><div><img src="modales-maquette/${i}.png" alt="Maquette"><img src="modal-${i}.png" alt="Recette"></div></section>`);
    }
    const compare=path.join(folder,'modales.html');
    fs.writeFileSync(compare,comparisonHtml('Modales · '+size,html.join('')));
    await review.setViewportSize({width:width===390?600:960,height:720});
    await review.goto(pathToFileURL(compare).href);
    assert.ok(await review.evaluate(()=>Array.from(document.images).every(img=>img.complete&&img.naturalWidth)));
    await review.screenshot({path:path.join(folder,'modales.png'),fullPage:true});
    console.log('Comparatif de 17 modales',size);
  }
  await example.close();await review.close();
}
