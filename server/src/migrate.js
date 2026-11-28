// Applique prisma/migrations/*/migration.sql dans l'ordre. Compatible avec `prisma migrate deploy` : même table
// `_prisma_migrations`, même somme de contrôle (SHA-256 du fichier) ; les deux outils peuvent donc se relayer sur la même base.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const here = path.dirname(fileURLToPath(import.meta.url));
export const MIGRATIONS_DIR = path.resolve(here, '../prisma/migrations');

export function listMigrations(dir = MIGRATIONS_DIR) {
  return fs.readdirSync(dir, { withFileTypes: true })
    .filter((d) => d.isDirectory() && fs.existsSync(path.join(dir, d.name, 'migration.sql')))
    .map((d) => d.name).sort()
    .map((name) => {
      const sql = fs.readFileSync(path.join(dir, name, 'migration.sql'), 'utf8');
      return { name, sql, checksum: crypto.createHash('sha256').update(sql).digest('hex') };
    });
}

export async function migrate(url, { log = () => {} } = {}) {
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    await client.query('SELECT pg_advisory_lock(727274)');   // un seul migrateur à la fois
    await client.query(`CREATE TABLE IF NOT EXISTS _prisma_migrations (
      id varchar(36) PRIMARY KEY, checksum varchar(64) NOT NULL, finished_at timestamptz, migration_name varchar(255) NOT NULL,
      logs text, rolled_back_at timestamptz, started_at timestamptz NOT NULL DEFAULT now(), applied_steps_count integer NOT NULL DEFAULT 0)`);
    const done = new Map((await client.query('SELECT migration_name, checksum, finished_at FROM _prisma_migrations WHERE rolled_back_at IS NULL')).rows.map((r) => [r.migration_name, r]));
    const applied = [];
    for (const m of listMigrations()) {
      const prev = done.get(m.name);
      if (prev) {
        if (prev.checksum !== m.checksum) throw new Error(`Migration ${m.name} modifiée après application (somme de contrôle différente) : créez une nouvelle migration`);
        continue;
      }
      log(`migration ${m.name}`);
      await client.query('BEGIN');
      try {
        await client.query(m.sql);
        await client.query('INSERT INTO _prisma_migrations (id, checksum, finished_at, migration_name, applied_steps_count) VALUES ($1,$2,now(),$3,1)', [crypto.randomUUID(), m.checksum, m.name]);
        await client.query('COMMIT');
      } catch (e) {
        await client.query('ROLLBACK');
        throw new Error(`Migration ${m.name} échouée : ${e.message}`);
      }
      applied.push(m.name);
    }
    return applied;
  } finally {
    try { await client.query('SELECT pg_advisory_unlock(727274)'); } catch { /* ignoré */ }
    await client.end();
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const { loadConfig } = await import('./config.js');
  const cfg = loadConfig();
  const applied = await migrate(cfg.directUrl, { log: (m) => console.log(m) });
  console.log(applied.length ? `${applied.length} migration(s) appliquée(s)` : 'base à jour');
}
