import http from 'node:http';
import { pathToFileURL } from 'node:url';
import { spawn } from 'node:child_process';
import { loadConfig } from './config.js';
import { createPool } from './db.js';
import { migrate } from './migrate.js';
import { GodotLink } from './godot_link.js';
import { World } from './world.js';
import { startMail } from './mail.js';
import { Auth } from './auth.js';
import { createApp } from './http.js';
import { Payments } from './payments/index.js';
import { attachLive } from './live.js';
import { Faults } from './faults.js';
import { startWatch } from './watch.js';
import { Deletions } from './deletion.js';
import { startRetention } from './retention.js';
import { configureService, reportService } from './admin/hosting.js';

/** Assemble et démarre le service. Retourne { stop, world, server, config } (utilisé par le programme principal et par les tests). */
export async function startService(overrides = {}, configure = null) {
  const config = loadConfig(overrides);
  const log = (...a) => { if (!config.quiet) console.log(new Date().toISOString(), ...a); };
  if (config.autoMigrate) await migrate(config.directUrl, { log });
  const pool = createPool(config.databaseUrl, config.poolMax);
  if (configure) await configure(pool, config, log);
  let godotProc = null;
  if (config.godot.spawn) {
    godotProc = spawn(config.godot.bin, ['--headless', '--path', config.godot.project, '--script', 'res://tools/server.gd', '--', '--port', String(config.godot.port), '--seed', String(config.worldSeed), ...(config.godot.testControls ? ['--test-controls'] : [])], { stdio: config.quiet ? 'ignore' : 'inherit' });
  }
  const link = new GodotLink(config.godot);
  const world = new World({ pool, link, config, log, faults: new Faults(config.fault) });
  await world.start();
  const auth = new Auth({ pool, world, sessionDays: config.sessionDays, now:config.accountNow });
  const mail = startMail(auth, config, log);
  auth.wakeMailer = mail.wake;
  const payments = new Payments({ world, auth, config, log });
  const deletions = new Deletions({ world, auth, payments, config, log });
  await deletions.replay();
  const watch = startWatch({ world, config, log, wake: mail.wake });
  const app = createApp({ world, auth, config, log, payments, watch, deletions });
  const server = http.createServer(app);
  const wss = attachLive({ server, world, auth, log });
  await new Promise((resolve) => server.listen(config.http.port, config.http.host, resolve));
  log(`service prêt sur http://${config.http.host}:${server.address().port} (monde ${config.worldCode}, tick ${world.tick})`);
  deletions.start();
  const retention = startRetention({ pool, now: () => auth.now(), log });
  const stop = async () => {
    await retention.stop();
    await deletions.stop();
    await watch.stop();
    await payments.stop();
    await mail.stop();
    await world.stop();
    for (const ws of wss.clients) ws.terminate();
    wss.close();
    server.closeAllConnections?.();
    await new Promise((r) => server.close(r));
    await pool.end();
    if (godotProc) godotProc.kill('SIGTERM');
  };
  return { stop, world, server, config, pool, godotProc, payments, mail, watch, deletions, retention };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const svc = await startService({}, configureService);
  reportService(svc).catch(() => svc.world.log('administration', 'contrôle local indisponible'));
  const shutdown = async () => { await svc.stop(); process.exit(0); };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}
