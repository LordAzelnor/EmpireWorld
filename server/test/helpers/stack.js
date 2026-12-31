// Outils de test : vraie base PostgreSQL (binaires embarqués), vrai serveur Godot headless, vrai service Node, clients HTTP/WSS.
import EmbeddedPostgres from 'embedded-postgres';
import { spawn, execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import { WebSocket } from 'ws';
import pg from 'pg';
import { startService } from '../../src/index.js';
import { GodotLink } from '../../src/godot_link.js';

export const GODOT_BIN = process.env.GODOT_BIN || path.join(os.homedir(), 'godot_dl/Godot_v4.7.2-stable_linux.x86_64');
export const PROJECT = process.env.GODOT_PROJECT || path.resolve(process.cwd(), '..');

export function freePort() {
  return new Promise((resolve) => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => resolve(p)); }); });
}

export async function startDb() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ew-pg-'));
  const port = await freePort();
  const pgs = new EmbeddedPostgres({ databaseDir: dir, initdbFlags: ['--encoding=UTF8'], user: 'empire', password: 'empire', port, persistent: false, onLog: () => {}, onError: () => {} });
  await pgs.initialise();
  await pgs.start();
  await pgs.createDatabase('empire');
  const url = `postgres://empire:empire@127.0.0.1:${port}/empire`;
  return { url, stop: async () => {
    // Sous Windows, taskkill peut être indisponible. Arrêter uniquement le cluster de ce test.
    if (process.platform === 'win32' && pgs.process?.exitCode === null) {
      const ctl = path.join(path.dirname(pgs.process.spawnfile), 'pg_ctl.exe');
      execFileSync(ctl, ['stop','-m','fast','-D',dir,'-t','15'], { windowsHide:true });
      pgs.process = undefined;
    } else await pgs.stop();
    fs.rmSync(dir, { recursive: true, force: true });
  } };
}

export async function startGodot(port, seed = 2026) {
  const child = spawn(GODOT_BIN, ['--headless', '--path', PROJECT, '--script', 'res://tools/server.gd', '--', '--port', String(port), '--seed', String(seed), '--test-controls'], { stdio: ['ignore', 'pipe', 'pipe'] });
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('Godot : démarrage trop long')), 120000);
    child.stdout.on('data', (d) => { if (String(d).includes('SERVER_READY')) { clearTimeout(t); resolve(); } });
    child.on('exit', (c) => { clearTimeout(t); reject(new Error(`Godot arrêté (${c})`)); });
  });
  return { port, child, stop: () => new Promise((r) => { if (child.exitCode !== null) return r(); child.once('exit', r); child.kill('SIGKILL'); }) };
}

const landPrices = JSON.parse(fs.readFileSync(new URL('../../../empire/data/foncier_prix.json', import.meta.url)));

export function purchaseQuote(parcelId, rank = 1) {
  const landClass = landPrices.classes[landPrices.plots[parcelId - 1]];
  return { parcel_id: parcelId, rank, price_cents: landClass.prices[rank - 1] };
}

/** Parcelles bon marché d'un métier (outil de test du serveur de jeu). */
export async function pickParcels(godotPort, family, count, skip = []) {
  return (await parcelOffers(godotPort, family, count, skip, 0)).ids;
}

export async function parcelOffers(godotPort, family, count, skip, owned) {
  const link = new GodotLink({ host: '127.0.0.1', port: godotPort });
  await link.connect(10000);
  const r = await link.request('pick_parcels', { family, count, skip, owned });
  link.close();
  await new Promise((res) => setTimeout(res, 200));
  return r;
}

export async function startNode(dbUrl, godotPort, extra = {}) {
  const httpPort = await freePort();
  const svc = await startService({
    databaseUrl: dbUrl, directUrl: dbUrl, autoMigrate: true, quiet: process.env.TEST_LOG !== '1',
    tickMs: Number(process.env.TEST_TICK_MS || 1500), worldSeed: 2026,
    godot: { host: '127.0.0.1', port: godotPort, spawn: false, bin: GODOT_BIN, project: PROJECT, testControls: true },
    http: { host: '127.0.0.1', port: httpPort, trustProxy: 0, corsOrigins: [] },
    ...extra,
  });
  svc.base = `http://127.0.0.1:${httpPort}`;
  return svc;
}

/** Arrêt brutal d'un service (comme un processus tué : rien de plus n'est écrit, rien n'est diffusé). */
export async function crashNode(svc) {
  svc.world.stopped = true;
  clearInterval(svc.world.timer);
  clearInterval(svc.world.adminTimer);
  svc.world.link.close();
  svc.server.closeAllConnections?.();
  await new Promise((r) => svc.server.close(r));
  await svc.pool.end().catch(() => {});
}

export const newId = () => crypto.randomBytes(9).toString('hex');
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export async function waitFor(fn, { timeout = 30000, every = 100, what = 'condition' } = {}) {
  const t0 = Date.now();
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() - t0 > timeout) throw new Error(`délai dépassé : ${what}`);
    await sleep(every);
  }
}

export class Player {
  constructor(base, name) { this.base = base; this.name = name; this.token = null; this.cursor = 0; this.state = null; this.events = []; this.ws = null; }
  async http(method, url, body, { raw = false } = {}) {
    if (url === '/v1/commands' && body) body = { protocol: 2, ...body };
    const res = await fetch(this.base + url, { method, headers: { 'content-type': 'application/json', ...(this.token ? { authorization: `Bearer ${this.token}` } : {}) }, body: body ? JSON.stringify(body) : undefined });
    if (raw) return res;
    const j = await res.json().catch(() => ({}));
    return { status: res.status, ...j };
  }
  async register(password = 'motdepasse-test') { const { version: terms_version } = await this.http('GET', '/v1/terms'); const r = await this.http('POST', '/v1/auth/register', { username: this.name, password, email:this.name+'@example.test', company_name:this.name, terms:true, terms_version }); this.token = r.token; this.holdingId = r.holding_id; return r; }
  async login(password = 'motdepasse-test') { const r = await this.http('POST', '/v1/auth/login', { username: this.name, password }); this.token = r.token; return r; }
  async sync(after = this.cursor) { const r = await this.http('GET', `/v1/sync?after=${after}`); if (r.state) { this.state = r.state; this.cursor = r.cursor; } return r; }
  async cmd(type, payload = {}, commandId = newId()) { const r = await this.http('POST', '/v1/commands', { command_id: commandId, type, payload }); r.sentId = commandId; return r; }
  get cash() { return this.state.society.cash; }
  stock(pid) { let n = 0; for (const e of Object.values(this.state.stocks || {})) n += Number(e[pid] || 0); return n; }
  async connectWs() {
    const url = this.base.replace('http', 'ws') + '/v1/live';
    this.ws = new WebSocket(url);
    this.updates = [];
    this.ws.on('message', (d) => { const m = JSON.parse(d.toString()); if (m.type === 'update') { this.updates.push(m); this.state = m.state; this.cursor = m.cursor; this.events.push(...m.events); } });
    await new Promise((res, rej) => { this.ws.once('open', res); this.ws.once('error', rej); });
    this.ws.send(JSON.stringify({ type: 'auth', token: this.token, after: this.cursor }));
    await waitFor(() => this.updates.length > 0, { what: 'première mise à jour WSS' });
  }
  closeWs() { try { this.ws?.terminate(); } catch { /* ignoré */ } this.ws = null; }
}

export async function rawQuery(dbUrl, sql, params = []) {
  const c = new pg.Client({ connectionString: dbUrl });
  await c.connect();
  try { return (await c.query(sql, params)).rows; } finally { await c.end(); }
}

/** Fonde une société d'agriculture avec une parcelle, un champ de blé et son employé : elle produit du blé tout de suite. */
export async function setupProducer(P, name, parcel) {
  assertOk(await P.cmd('FoundSociety', { name, family: 'agriculture' }), 'fondation');
  assertOk(await P.cmd('AcquireParcel', purchaseQuote(parcel)), 'acquisition');
  assertOk(await P.cmd('BuildBuilding', { parcel_id: parcel, building_id: 'field_wheat' }), 'construction');
  await P.sync();
  assertOk(await P.cmd('AssignEmployee', { employee_id: 1000000, building_id: P.state.buildings[0].id }), 'affectation');
  assertOk(await P.cmd('StartProduction', { parcel_id: parcel, line: 0, recipe: 0, count: 240 }), 'production lancée à la main');
}

export function assertOk(r, what) {
  if (!r.accepted) throw new Error(`${what} refusé : ${JSON.stringify(r)}`);
  return r;
}
