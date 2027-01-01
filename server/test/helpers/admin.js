import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import http from 'node:http';
import { TOTP } from 'otpauth';
import { startDb,startGodot,startNode,freePort,Player } from './stack.js';
import { provision,roles } from '../../src/admin/access.js';

export async function fixture(t,origin='https://console.test',tickMs=150000,extra={}){
  const db=await startDb(),godot=await startGodot(await freePort()),letters=[];
  const data={db,godot,letters,now:Date.now(),origin,accounts:{}};
  const key=crypto.randomBytes(32).toString('base64');
  const trace=d=>{if(/ERROR|\.gd:/.test(d))console.error(String(d).slice(0,800));};
  data.godot.child.stderr.on('data',trace);
  data.start=async()=>{
    data.svc=await startNode(db.url,data.godot.port,{adminOrigin:origin,adminKey:key,adminEnvironment:'Recette locale',
      accountNow:()=>new Date(data.now),tickMs,mailTransport:{sendMail:async m=>letters.push(m)},...extra});
    data.svc.server.listeners('request')[0].set('trust proxy','loopback');
    data.svc.world.log=(k,...args)=>{if(k==='administration')console.error(...args);};
    clearInterval(data.svc.world.adminTimer);
    for(const p of Object.values(data.accounts))p.game.base=data.svc.base;
  };
  t.after(async()=>{for(const p of Object.values(data.accounts))p.game.closeWs();await data.svc?.stop();await data.godot.stop();await db.stop();});
  await data.start();
  data.restart=async({engine=false}={})=>{
    await data.svc.stop();
    if(engine){
      await data.godot.stop();
      data.godot=await startGodot(await freePort());
      data.godot.child.stderr.on('data',trace);
    }
    await data.start();
  };
  data.sql=async(q,args)=>(await data.svc.pool.query(q,args)).rows;
  data.register=async(name)=>{
    const game=new Player(data.svc.base,name);
    const reg=await game.register();
    assert.ok(reg.token,JSON.stringify({error:reg.error,message:reg.message}));
    const [{id}]=await data.sql('SELECT id::text FROM accounts WHERE username=$1',[name]);
    await data.sql('UPDATE account_emails SET confirmed=true,token_hash=NULL,send_due=NULL WHERE account_id=$1',[id]);
    const client=new Admin(data,{name,id,game});
    data.accounts[name]=client;
    await game.sync();
    if(!game.state?.society?.name)assert.equal((await game.cmd('FoundSociety',{name,family:'agriculture'})).accepted,true);
    await game.sync();
    return client;
  };
  data.provision=account=>provision(data.svc.pool,data.svc.world,account);
  data.invite=async(owner,target,role,extra={})=>{
    const rights={role,account:target.id,permissions:roles[role].defaults,limits:{tokens:0,ducats:0},approval:true,...extra};
    await owner.post('team',{action:'invite',reason:'Délégation de recette',...rights});
    const mail=letters.findLast(m=>m.to===target.name.toLowerCase()+'@example.test'&&m.subject.includes('Invitation'));
    return mail.text.split(' ').pop();
  };
  return data;
}
export class Admin{
  constructor(f,{game,id,name}){Object.assign(this,{f,game,id,name,cookie:'',csrf:''});}
  request(path,body,headers={}){
    const {origin,svc}=this.f;
    return new Promise((resolve,reject)=>{
      const req=http.request(svc.base+'/api/'+path,{method:body?'POST':'GET',headers:{
        host:new URL(origin).host,origin,'x-forwarded-proto':'https','content-type':'application/json',
        cookie:this.cookie,'x-csrf-token':this.csrf,...headers}},res=>{
        let content='';
        res.setEncoding('utf8');
        res.on('data',c=>content+=c).on('end',()=>{
          const data=res.headers['content-type']?.includes('application/json')?JSON.parse(content):{content};
          if(res.headers['set-cookie']){this.setCookie=res.headers['set-cookie'][0];this.cookie=this.setCookie.split(';')[0];}
          if(data.csrf)this.csrf=data.csrf;
          resolve({...data,status:res.statusCode});
        });
      });
      req.on('error',reject);req.end(body?JSON.stringify(body):undefined);
    });
  }
  async post(path,body){
    const r=await this.request(path,body);
    assert.equal(r.status,200,path+' '+(r.error||'')+' '+(r.message||''));
    return r;
  }
  get(path){return this.post(path);}
  login(invitation){return this.post('auth/login',{username:this.name,password:'motdepasse-test',invitation});}
  code(){return new TOTP({secret:this.secret}).generate({timestamp:this.f.now});}
  async enroll(proof){
    const x=await this.login(proof);
    this.secret=x.secret??this.secret;
    return this.post('auth/verify',{code:this.code()});
  }
  async prepare(category,item,value,version=0,params={},restore){
    const input={category,item,value,version,params,restore};
    const {info,until,seal,approval}=await this.post('preview',input);
    return {info,approval,body:{...input,until,seal,id:crypto.randomUUID(),reason:'Vérification locale'}};
  }
  async publish(...args){const p=await this.prepare(...args);return this.post('publish',p.body);}
}
