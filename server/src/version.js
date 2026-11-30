// Version et identifiant de build du service (affichés dans le jeu, en bas à droite, et par /healthz et /v1/world).
// Même numéro que le client : <majeur>.<mineur> de package.json + NOMBRE DE COMMITS du dépôt (variable BUILD_COUNT, sinon git) : il monte à chaque mise à jour.
// build : variable BUILD_ID, sinon l'identifiant court du commit git du dépôt, sinon « dev ».
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function readCount() {
  if (process.env.BUILD_COUNT && /^\d+$/.test(process.env.BUILD_COUNT)) return process.env.BUILD_COUNT;
  try { const n = execFileSync('git', ['-C', root, 'rev-list', '--count', 'HEAD'], { encoding: 'utf8', timeout: 3000 }).trim(); return /^\d+$/.test(n) ? n : '0'; } catch { return '0'; }
}
function readVersion() {
  let base = '0.0.0';
  try { base = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).version || base; } catch { /* version par défaut */ }
  const [major = '0', minor = '0'] = base.split('.');
  return `${major}.${minor}.${readCount()}`;
}
function readBuild() {
  if (process.env.BUILD_ID) return process.env.BUILD_ID;
  try { return execFileSync('git', ['-C', root, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8', timeout: 3000 }).trim() || 'dev'; } catch { return 'dev'; }
}

export const VERSION = Object.freeze({ version: readVersion(), build: readBuild() });
