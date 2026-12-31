// Configuration lue dans l'environnement (voir .env.example). Aucun secret par défaut.
import fs from 'node:fs';
import path from 'node:path';

function loadDotEnv(file) {
  if (!fs.existsSync(file)) return;
  for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const m = /^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/.exec(line);
    if (m && !line.trim().startsWith('#') && process.env[m[1]] === undefined) {
      process.env[m[1]] = m[2].replace(/^"(.*)"$/, '$1');
    }
  }
}
loadDotEnv(path.resolve(process.cwd(), '.env'));

const env = process.env;
const int = (v, d) => (v === undefined || v === '' ? d : Number.parseInt(v, 10));

/** WORLDS : [{ "id": 1, "name": "Serveur 1", "url": "https://…" }]. Vide = seulement le monde de ce service. */
export function parseWorlds(text) {
  if (!text) return [];
  const list = JSON.parse(text);
  const seen = new Set();
  if (!Array.isArray(list)) throw new Error('WORLDS : liste JSON attendue');
  return list.map(({ id, name, url }) => {
    if (!Number.isSafeInteger(id) || id < 1 || seen.has(id)) throw new Error('WORLDS : identifiant invalide ou répété');
    if (typeof name !== 'string' || !name.trim() || name.length > 40) throw new Error(`WORLDS : nom du monde ${id} invalide`);
    const at = new URL(url);
    if (at.protocol !== 'https:' && !['localhost', '127.0.0.1'].includes(at.hostname)) throw new Error(`WORLDS : adresse HTTPS requise pour le monde ${id}`);
    seen.add(id);
    return { id, name: name.trim(), url: at.origin };
  });
}

export function loadConfig(overrides = {}) {
  const cfg = {
    databaseUrl: env.DATABASE_URL,
    directUrl: env.DIRECT_URL || env.DATABASE_URL,
    autoMigrate: env.AUTO_MIGRATE !== '0',
    poolMax: int(env.PG_POOL_MAX, 10),
    worldId: int(env.WORLD_ID, 1),
    worldCode: env.WORLD_CODE || 'main',
    worldSeed: int(env.WORLD_SEED, 2026),
    worlds: parseWorlds(env.WORLDS),
    tickMs: int(env.TICK_MS, 3600000),
    godot: {
      host: env.GODOT_HOST || '127.0.0.1',
      port: int(env.GODOT_PORT, 47001),
      spawn: env.GODOT_SPAWN === '1',
      bin: env.GODOT_BIN || 'godot',
      project: path.resolve(process.cwd(), env.GODOT_PROJECT || '..'),
      testControls: env.TEST_CONTROLS === '1' && env.NODE_ENV !== 'production',
    },
    http: { host: env.HOST || '127.0.0.1', port: int(env.PORT, 8080), trustProxy: int(env.TRUST_PROXY, 1), corsOrigins: (env.CORS_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean) },
    accountNow: () => new Date(),
    adminOrigin: env.ADMIN_ORIGIN, adminKey:env.ADMIN_MFA_KEY, adminEnvironment:env.ADMIN_ENVIRONMENT,
    publicOrigin: env.PUBLIC_ORIGIN || 'https://staging.empworld.fun',
    backupStamp: env.BACKUP_STAMP,   // fichier touché après chaque sauvegarde vérifiée
    deletionsFile: env.DELETIONS_FILE,   // registre des comptes supprimés, hors de la base (hosting.js pose l'emplacement habituel)
    smtpUrl: env.SMTP_URL, mailFrom: env.MAIL_FROM || 'Empire World <contact@empworld.fun>',
    publisher: env.PRIVACY_PUBLISHER || '', privacyContact: env.PRIVACY_CONTACT || '',
    privacyProcessors: env.PRIVACY_PROCESSORS, privacyTransfers: env.PRIVACY_TRANSFERS,
    payments: {   // Clés saisies sur le serveur. Sans clé, la vente reste fermée.
      live: env.PAYMENTS_LIVE === '1',
      stripeKey: env.STRIPE_SECRET_KEY, stripeWebhook: env.STRIPE_WEBHOOK_SECRET,
      googleCredentials: env.GOOGLE_PLAY_CREDENTIALS, googlePackage: env.GOOGLE_PLAY_PACKAGE,
    },
    sessionDays: int(env.SESSION_DAYS, 30),
    fault: env.NODE_ENV === 'production' ? '' : env.EMPIRE_FAULT || '',   // injection de pannes pour les tests (jamais en production)
    commandRate: { windowMs: 10000, max: 60 },
    ...overrides,
  };
  if (!cfg.databaseUrl) throw new Error('DATABASE_URL manquant (voir server/.env.example)');
  if (!cfg.godot.testControls && cfg.tickMs !== 3600000) throw Error('EW-066 · TICK_MS=3600000 requis. Vérifier la bascule avant démarrage.');
  return cfg;
}
