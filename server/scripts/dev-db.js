// PostgreSQL LOCAL sans Docker ni installation : binaires PostgreSQL 17 fournis par le paquet npm « embedded-postgres ».
// Données persistantes dans server/.data/pg (supprimer le dossier pour repartir de zéro). Deux développeurs obtiennent la même base.
//   npm run db:local        -> écoute sur 127.0.0.1:55432, base « empire », utilisateur « empire » (mot de passe local « empire »)
import EmbeddedPostgres from 'embedded-postgres';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const here = path.dirname(fileURLToPath(import.meta.url));
const dir = path.resolve(here, '../.data/pg');
const port = Number(process.env.LOCAL_PG_PORT || 55432);
const fresh = !fs.existsSync(path.join(dir, 'PG_VERSION'));
const server = new EmbeddedPostgres({ databaseDir: dir, user: 'empire', password: 'empire', port, persistent: true, onLog: () => {}, onError: (m) => console.error(String(m).trim()) });
if (fresh) await server.initialise();
await server.start();
if (fresh) await server.createDatabase('empire');
const c = new pg.Client({ connectionString: `postgres://empire:empire@127.0.0.1:${port}/empire` });
await c.connect(); const v = (await c.query('show server_version')).rows[0].server_version; await c.end();
console.log(`PostgreSQL ${v} prêt : postgres://empire:empire@127.0.0.1:${port}/empire  (Ctrl+C pour arrêter)`);
const stop = async () => { await server.stop(); process.exit(0); };
process.on('SIGINT', stop);
process.on('SIGTERM', stop);
setInterval(() => {}, 1 << 30);
