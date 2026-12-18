// Opération locale. Aucune option ne choisit une adresse de courrier ou un mot de passe.
import {open,realpath} from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {createInterface} from 'node:readline/promises';
import {createPool} from '../src/db.js';
import {id,provision} from '../src/admin/access.js';

async function main(){
  const [action,environment,world,account,file]=process.argv.slice(2);
  if(!['init','recover'].includes(action)||!environment||environment!==process.env.ADMIN_ENVIRONMENT||
     !process.env.DIRECT_URL||!world||!file||!process.stdin.isTTY||!process.stdout.isTTY)throw Error('arguments');
  id(account);
  const repository=await realpath(fileURLToPath(new URL('../../',import.meta.url)));
  const directory=await realpath(path.dirname(file));
  const relative=path.relative(repository,directory);
  if(!path.isAbsolute(relative)&&relative!=='..'&&!relative.startsWith('..'+path.sep))throw Error('fichier dans le dépôt');
  const pool=createPool(process.env.DIRECT_URL,1);
  const rl=createInterface({input:process.stdin,output:process.stdout});
  try{
    const {rows:[found]}=await pool.query(`SELECT w.id,a.username,current_database() AS database FROM worlds w CROSS JOIN accounts a JOIN account_emails e ON a.id=e.account_id AND e.confirmed
      WHERE w.code=$1 AND a.id=$2`,[world,account]);
    if(!found)throw Error('compte non vérifié ou monde inconnu');
    console.log('Empire World ·',environment,found.database,world,action,found.username,'#'+account);
    if(await rl.question('Confirmez en ressaisissant l’identifiant du compte > ')!==account)throw Error('confirmation');
    const destination=await open(path.join(directory,path.basename(file)),'wx',0o600);
    try{
      const proof=await provision(pool,{worldId:found.id,config:{accountNow:()=>new Date()}},account,action==='recover');
      await destination.writeFile(proof);
      await destination.sync();
      console.log('Code à usage unique écrit dans le fichier privé indiqué. Validité 24 h.');
    }finally{await destination.close();}
  }finally{rl.close();await pool.end();}
}
main().catch(()=>{console.error('Opération refusée ou interrompue. Vérifiez le compte, le propriétaire existant, la cible et le chemin privé hors dépôt.');process.exitCode=1;});
