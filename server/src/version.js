// Version et identifiant de build du service (affichés dans le jeu, en bas à droite, et par /healthz et /v1/world).
// build : variable BUILD_ID, sinon l'identifiant court du commit git du dépôt, sinon « dev ».
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function readVersion() {
  try { return JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).version || '0.0.0'; } catch { return '0.0.0'; }
}
function readBuild() {
  if (process.env.BUILD_ID) return process.env.BUILD_ID;
  try { return execFileSync('git', ['-C', root, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8', timeout: 3000 }).trim() || 'dev'; } catch { return 'dev'; }
}

export const VERSION = Object.freeze({ version: readVersion(), build: readBuild() });
