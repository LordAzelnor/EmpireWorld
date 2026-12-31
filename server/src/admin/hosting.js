// Profil du service systemd existant. Aucun routage public, port ou privilège supplémentaire.
import { randomBytes } from 'node:crypto';
import { lstat, mkdir, open, readFile, realpath } from 'node:fs/promises';
import { get } from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { audit } from './access.js';
import { VERSION } from '../version.js';

const project = fileURLToPath(new URL('../../../', import.meta.url));
const profileFile = new URL('../../deploy/staging/administration.json', import.meta.url);

async function privatePath(file, directory) {
  const stat = await lstat(file);
  if (!(directory ? stat.isDirectory() : stat.isFile()) ||
      (process.getuid && (stat.uid !== process.getuid() || (stat.mode & 0o077) !== 0))) {
    throw Error('Permissions incorrectes du répertoire ou fichier privé.');
  }
}

// Ne jamais produire de clé de remplacement pour des facteurs déjà chiffrés.
async function persistentKey(folder, enrolled) {
  if (!path.isAbsolute(folder) || path.resolve(folder).startsWith(path.resolve(project) + path.sep))
    throw Error('Emplacement privé invalide.');
  await mkdir(folder, { recursive: true, mode: 0o700 });
  await privatePath(folder, true);
  if ((await realpath(folder)).startsWith(path.resolve(project) + path.sep))
    throw Error('Emplacement privé dans le dépôt.');
  const file = path.join(folder, 'admin-mfa.key');
  try {
    await privatePath(file, false);
  } catch (e) {
    if (e.code !== 'ENOENT' || enrolled) throw e;
    const fd = await open(file, 'wx', 0o600);
    try {
      await fd.writeFile(randomBytes(32).toString('base64') + '\n');
      await fd.sync();
    } finally { await fd.close(); }
    if (process.platform !== 'win32') {
      const parent = await open(folder, 'r');
      try { await parent.sync(); } finally { await parent.close(); }
    }
    await privatePath(file, false);
  }
  const value = (await readFile(file, 'utf8')).trim();
  if (!/^[a-zA-Z0-9+/]{43}=$/.test(value) || Buffer.from(value,'base64').toString('base64') !== value)
    throw Error('Clé du service invalide.');
  return value;
}

export async function activateProfile(pool, config, profile, folder) {
  if (!profile.enabled || config.adminOrigin !== undefined ||
      config.worldId !== profile.worldId || config.worldCode !== profile.worldCode ||
      config.publicOrigin !== profile.gameOrigin || config.http.host !== '127.0.0.1' ||
      config.godot.testControls || config.godot.spawn) return false;
  const url = new URL(profile.adminOrigin);
  if (url.protocol !== 'https:' || url.origin !== profile.adminOrigin ||
      url.hostname === new URL(config.publicOrigin).hostname || !profile.environment.trim()) return false;
  const { rows } = await pool.query(`SELECT
      EXISTS(SELECT FROM admin_members WHERE otp IS NOT NULL) OR
      EXISTS(SELECT FROM admin_sessions WHERE secret IS NOT NULL) AS enrolled
    FROM worlds WHERE id=$1 AND code=$2 AND epoch_ms=$3
      AND EXISTS(SELECT FROM admin_members WHERE role='owner')`,
    [profile.worldId,profile.worldCode,profile.epochMs]);
  if (rows.length !== 1) return false;
  const key = config.adminKey ?? await persistentKey(folder, rows[0].enrolled);
  if (Buffer.from(key, 'base64').length !== 32 || Buffer.from(key, 'base64').toString('base64') !== key)
    throw Error('Clé invalide.');
  config.adminKey = key;
  config.adminEnvironment = config.adminEnvironment || profile.environment;
  config.adminOrigin = url.origin;
  return true;
}

export async function configureService(pool, config, log) {
  // Dossier privé du service, repris par les sauvegardes.
  if (process.platform === 'linux') config.deletionsFile ??= path.join(os.homedir(), '.config', 'empire-world', 'suppressions.jsonl');
  // Seul le binaire du déploiement Linux charge ce profil. Les autres installations
  // conservent le fonctionnement explicite par variables d'environnement.
  if (process.platform !== 'linux' || path.resolve(project) !== '/opt/empire-world' ||
      config.adminOrigin !== undefined) return;
  try {
    const profile = JSON.parse(await readFile(profileFile, 'utf8'));
    const folder = path.join(os.homedir(), '.config', 'empire-world');
    if (!await activateProfile(pool, config, profile, folder) && profile.enabled)
      config.adminFailure = 'profile';
  } catch {
    // Une anomalie du stockage de l'administration ne doit pas arrêter les joueurs.
    config.adminFailure = 'configuration';
    log('administration fermée', 'vérifier le profil et la clé privée du service');
  }
}

function inspect(port, host, route) {
  return new Promise((resolve, reject) => {
    const req = get({ hostname:'127.0.0.1', port, path:route, agent:false,
      headers:{host, 'x-forwarded-proto':'https'} }, response => {
      const cache = response.headers['cache-control'] || '';
      const type = response.headers['content-type'] || '';
      const ok = response.statusCode === 200 && cache.includes('no-store') &&
        (route === '/' ? type.includes('text/html') : type.includes('javascript'));
      response.resume();
      response.once('end', () => resolve(ok));
      response.once('error', reject);
    });
    req.setTimeout(5000, () => req.destroy(Error('Délai dépassé')));
    req.once('error', reject);
  });
}

// Preuve interne du raccordement. Ne crée ni cookie ni session ni identité privilégiée.
// Le DNS et le certificat publics font l'objet d'un contrôle externe distinct.
export async function reportService({ world, server, config, pool }) {
  if (config.adminFailure) {
    await audit(pool, world, null, 'service.admin', 'world', 'closed', {
      effect: {build: VERSION.build, stage: config.adminFailure}
    });
    return;
  }
  if (!config.adminOrigin || config.http.host !== '127.0.0.1') return;
  const port = server.address().port;
  const host = new URL(config.adminOrigin).host;
  const pages = await Promise.all(['/', '/app.js', '/rules.js'].map(route => inspect(port, host, route).catch(() => false)));
  const catalog = await world.mutex.run(() => world.link.request('admin_catalog')).catch(() => ({ok:false}));
  const ready = pages.every(Boolean) && catalog.ok && !!catalog.catalog?.production;
  await audit(pool, world, null, 'service.admin', 'world', ready ? 'ok' : 'closed', {
    effect: {build: VERSION.build, node: process.versions.node, host, port, pages,
      catalog: !!catalog.ok, smtpConfigured: Boolean(config.smtpUrl && config.mailFrom)}
  });
}
