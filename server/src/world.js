// Service du monde : orchestre le serveur de jeu Godot (qui décide) et PostgreSQL (qui garde).
// Toutes les écritures d'un monde passent par UN verrou en mémoire (une opération à la fois) ; la base en ajoute deux autres :
// le verrou de ligne du monde et les versions de société. Ordre de chaque commande :
//   1. rejeu ? (même command_id : on restitue le résultat d'origine ; contenu différent : conflit)
//   2. Godot applique en mémoire et renvoie les lignes à écrire + les événements (jeton de transaction)
//   3. UNE transaction SQL valide (gardes, état, résultat, journal, échéances)  -> succès : confirm ; échec : revert (la mémoire revient au dernier état validé)
//   4. APRÈS validation seulement : diffusion WSS puis réponse HTTP.
import { initializeContent, policy, refresh, nextBatch, nextBoundary, projectAt } from './admin/schedule.js';
import crypto from 'node:crypto';
import { atlasCount, atlasVersion, installAtlas } from './atlas.js';
import { blocked } from './blocks.js';
import { commitBatch, recordRejection, findCommand, eventsAfter, loadWorldRows, saveInvestments, GuardFailed, StaleState, Desync } from './persist.js';

class Mutex {
  constructor() { this.tail = Promise.resolve(); }
  run(fn) {
    const r = this.tail.then(() => fn());
    this.tail = r.catch(() => {});
    return r;
  }
}

/** Panne simulée par les tests (le processus « meurt » après la validation SQL). */
export class CrashSimulated extends Error {}

export class HttpError extends Error {
  constructor(status, code, message) { super(message || code); this.status = status; this.code = code; }
}

export function companyName(input) {
  const name = typeof input === 'string' ? input.trim() : '';
  if ([...name].length < 2 || [...name].length > 24 || /\p{C}/u.test(name)) throw new HttpError(400,'bad_company', 'Choisis un nom de compagnie de 2 à 24 caractères.');
  return name;
}

export function canonical(v) {
  if (Array.isArray(v)) return `[${v.map(canonical).join(',')}]`;
  if (v && typeof v === 'object') return `{${Object.keys(v).sort().map((k) => `${JSON.stringify(k)}:${canonical(v[k])}`).join(',')}}`;
  return JSON.stringify(v);
}

const COMMAND_TYPE = /^[A-Za-z]{2,40}$/;
const COMMAND_ID = /^[A-Za-z0-9_-]{8,64}$/;

export class World {
  constructor({ pool, link, config, log = () => {}, faults }) {
    this.pool = pool; this.link = link; this.config = config; this.log = log; this.faults = faults;
    this.worldId = config.worldId;
    this.mutex = new Mutex();
    this.versions = new Map();
    this.clients = new Set();
    this.rate = new Map();
    this.tick = 0; this.epochMs = 0; this.tickMs = config.tickMs; this.cursor = 0;
    this.wakes = new Map(); this.nextWake = Infinity;
    this.timer = null; this.stopped = false; this.recovering = false;
  }

  // --- Démarrage / reprise -----------------------------------------------------------------

  async start() {
    const c = this.config;
    await this.pool.query(
      'INSERT INTO worlds (id, code, seed, epoch_ms, tick_ms) VALUES ($1,$2,$3,$4,$5) ON CONFLICT (id) DO NOTHING',
      [this.worldId, c.worldCode, c.worldSeed, Date.now(), c.tickMs]);
    await this.link.connect();
    this.link.on('down', () => this.onGodotDown());
    await this.mutex.run(() => this.reloadAll());
    await this.catchUp();
    this.adminTimer = setInterval(() => refresh(this).catch(e=>this.log("calendrier",e.code)), 5000);
    this.timer = setInterval(() => { this.catchUp().catch((e) => this.log('tick', e.message)); }, Math.max(100, Math.min(1000, Math.floor(this.tickMs / 4))));
  }

  /** (Re)charge TOUT le monde depuis la base dans le serveur de jeu : c'est la reprise après redémarrage de l'un ou de l'autre. */
  async reloadAll() {
    const w = (await this.pool.query('SELECT code, seed, COALESCE(clock_epoch_ms,epoch_ms) AS epoch_ms, tick_ms, last_tick, event_seq, junior_hires FROM worlds WHERE id=$1', [this.worldId])).rows[0];
    if (w.code !== this.config.worldCode) throw new Error('WORLD_ID déjà attribué à un autre WORLD_CODE');
    if (!this.config.godot.testControls && w.tick_ms !== 3600000)
      throw Error('EW-066 · horloge historique. Arrêt contrôlé et migration ew066-clock requis.');
    this.epochMs = w.epoch_ms; this.tickMs = w.tick_ms; this.tick = w.last_tick; this.cursor = w.event_seq;
    const hello = await this.link.request('hello');
    if (!hello.ok || Number(hello.seed) !== Number(w.seed)) throw new Error(`graine du monde incohérente : base ${w.seed}, serveur de jeu ${hello.seed}`);
    if (hello.protocol !== 2) throw new Error('Version du serveur Godot incompatible avec les parcelles');
    if (hello.partial_clock !== true || hello.resale_pricing !== 2)
      throw new Error('EW-066 · moteur Godot sans horloge partielle ou sans les nouveaux devis de revente.');
    if (hello.atlas_version !== atlasVersion || Number(hello.default_parcels) !== atlasCount)
      throw new Error('Version du serveur Godot incompatible avec l’atlas');
    const atlas = await installAtlas(this.pool, this.worldId, async () => {
      const check = await this.link.request('validate_legacy_atlas');
      if (!check.ok) throw new Error(check.error);
    });
    const { holdings, versions } = await loadWorldRows(this.pool, this.worldId);
    for (const h of holdings) for (const hold of Object.values(h.extra?.society?.parcel_escrows ?? {})) {
      if ('duty' in hold || 'rank' in hold || hold.bid !== hold.total)
        throw new Error('EW-066 · réservations historiques. Vérifier ew066-resales avant le redémarrage.');
    }
    this.versions = versions;
    let phase = this.tickMs;
    for (const h of holdings) if (h.holding.founded) phase = Math.min(phase,h.extra.phase_ms ?? 0);
    this.ruleCursorMs = this.epochMs + this.tick * this.tickMs + (phase===this.tickMs ? 0 : phase);
    const records=await initializeContent(this);
    const { rows: freeStaff } = await this.pool.query('SELECT id, employee FROM free_employees WHERE world_id=$1 ORDER BY id DESC', [this.worldId]);   // du plus ancien au plus récent
    const r = await this.link.request('reset', { ...(records.length?{records}:{}), tick: this.tick, tick_ms: this.tickMs, holdings, atlas, junior_hires: w.junior_hires, free_staff: freeStaff });
    if (!r.ok) throw new Error(`Chargement du monde refusé · société ${r.holding_id ?? '?'} · ${r.detail ?? r.error}`);
    await saveInvestments(this.pool, this.worldId, this.versions, r.investments ?? {});
    this.wakes.clear();
    this.rememberDeadlines(r.deadlines);
    this.atlas = atlas;
    this.log('monde chargé', `tick ${this.tick}, ${holdings.length} société(s)`);
  }

  onGodotDown() {
    if (this.stopped || this.recovering) return;
    this.recovering = true;
    this.log('liaison Godot perdue : reprise');
    (async () => {
      for (;;) {
        try {
          await this.link.connect(600000);
          await this.mutex.run(() => this.reloadAll());
          break;
        } catch (e) { this.log('reprise', e.message); await new Promise((r) => setTimeout(r, 1000)); if (this.stopped) return; }
      }
      this.recovering = false;
    })();
  }

  async stop() {
    this.stopped = true;
    clearInterval(this.timer);
    clearInterval(this.adminTimer);
    await this.mutex.run(async () => {});
    for (const cl of this.clients) cl.close?.();
    this.link.close();
  }

  onlineSince() {
    const users = {};
    for (const cl of this.clients) {
      if (cl.holdingId) users[cl.holdingId] = Math.min(users[cl.holdingId] ?? Infinity, cl.connectedAt);
    }
    return users;
  }

  currentTick(now = Date.now()) { return Math.max(0, Math.floor((now - this.epochMs) / this.tickMs)); }

  async ensureHolding(holdingId) {
    await this.mutex.run(async () => {
      this.versions.set(holdingId, 0);
      await this.link.request('ensure', { holding_id: holdingId });
    });
  }

  // --- Horloge : le serveur pilote le temps -----------------------------------------------------

  // One wake-up per active holding. Empty seconds do not touch SQL or Godot.
  // The committed timetable can always be rebuilt by reset, including after a
  // crash between the SQL commit and Godot's acknowledgement.
  rememberDeadlines(deadlines = {}) {
    if (this.tickMs !== 3600000) return; // Old worlds keep their own clock until cutover.
    for (const [id, rows] of Object.entries(deadlines)) {
      let at = Infinity;
      for (const row of rows) if (Number.isSafeInteger(row.due_ms)) at = Math.min(at, row.due_ms);
      if (at === Infinity) this.wakes.delete(Number(id));
      else this.wakes.set(Number(id), at);
    }
    this.nextWake = Infinity;
    for (const at of this.wakes.values()) this.nextWake = Math.min(this.nextWake, at);
  }

  async catchUp() {
    const now = Date.now();
    if (this.stopped || this.recovering || (this.currentTick(now) <= this.tick && now - this.epochMs < this.nextWake && now < this.nextBoundaryMs)) return;
    await this.mutex.run(() => this.advanceLocked(Date.now()));
  }

  async advanceLocked(now, flushIds = null) {
    const target = this.currentTick(now);
    const elapsed = now - this.epochMs;
    for (let guard = 0; guard < 100000; guard++) {
      if (this.stopped) return;
      const realtime = this.tickMs === 3600000;
      const cut = this.nextBoundaryMs;
      const split = cut <= now && cut < this.epochMs + (this.tick+1)*this.tickMs;
      const partial = split || target <= this.tick;
      if (partial && !split && elapsed < this.nextWake && !flushIds) return;
      const common = { epoch_ms: this.epochMs, online_since: this.onlineSince() };
      let out;
      if (partial) {
        const ids = new Set(split ? this.versions.keys() : flushIds);
        const at = split ? cut-this.epochMs : elapsed;
        if (!split && at >= this.nextWake) {
          for (const [id, due] of this.wakes) if (due <= at) ids.add(id);
        }
        if (!ids.size && !split) return;
        out = await this.link.request('advance_partial', { ...common, elapsed_ms: at, ids:[...ids] });
      } else {
        const max = realtime
          ? Math.min(24,target-this.tick,Math.floor((cut-this.epochMs)/this.tickMs)-this.tick)
          : await nextBatch(this, target);
        out = await this.link.request('advance', { ...common, target, max });
      }
      if (!out.ok) throw new Error('avance refusée : ' + out.error);
      if (!out.token) return;
      let res;
      try {
        res = await commitBatch(this.pool, { worldId: this.worldId, rows: out.rows, versions: this.versions, events: out.events, deadlines: out.deadlines, tick: out.to, fromTick: out.from, lastTick: out.to });
      } catch (e) {
        await this.link.request('revert', { token: out.token });
        throw e;
      }
      await this.link.request('confirm', { token: out.token });
      this.rememberDeadlines(out.deadlines);
      for (const [h, v] of res.versions) this.versions.set(h, v);
      this.tick = out.to; this.cursor = res.cursor;
      await this.broadcast({ journal: res.journal, touched: new Set(Object.keys(out.rows).map(Number)), cursor: res.cursor });
      if (realtime) {
        this.ruleCursorMs = Math.max(this.ruleCursorMs, split ? cut : (partial ? now : this.epochMs + this.tick*this.tickMs));
        if (cut<=this.ruleCursorMs) {
          await projectAt(this,new Date(this.ruleCursorMs));
          this.nextBoundaryMs = nextBoundary(this,this.ruleCursorMs);
        }
      } else if (this.timed && this.tick === target) await projectAt(this, this.config.accountNow());
      if (partial && !split) return;
    }
    throw new Error('Limite de rattrapage atteinte');
  }

  // --- Commandes -------------------------------------------------------------------------------

  checkRate(accountId) {
    const { windowMs, max } = this.config.commandRate;
    const now = Date.now();
    const arr = (this.rate.get(accountId) || []).filter((t) => now - t < windowMs);
    if (arr.length >= max) { this.rate.set(accountId, arr); throw new HttpError(429, 'rate_limited', 'trop de commandes : réessaie dans un instant'); }
    arr.push(now); this.rate.set(accountId, arr);
  }

  async submit(account, body) {
    const { command_id: commandId, type, payload = {} } = body || {};
    if (typeof commandId !== 'string' || !COMMAND_ID.test(commandId)) throw new HttpError(400, 'bad_command_id', 'command_id invalide (8 à 64 caractères : lettres, chiffres, _ -)');
    if (typeof type !== 'string' || /^admin/i.test(type) || !COMMAND_TYPE.test(type)) throw new HttpError(400, 'bad_type', 'type de commande invalide');
    if (typeof payload !== 'object' || payload === null || Array.isArray(payload)) throw new HttpError(400, 'bad_payload', 'payload invalide');
    if (['AcquireParcel', 'CedeParcel', 'PlaceLandBid'].includes(type)) {
      for (const key of ['parcel_id', 'rank', 'price_cents', 'bid_cents', 'last_bid_cents']) {
        if (key in payload && (!Number.isSafeInteger(payload[key]) || payload[key] < 0))
          throw new HttpError(400, 'bad_payload', 'Le devis doit contenir des montants et identifiants entiers valides.');
      }
    }
    if (['PublishParcelSale', 'WithdrawParcelSale', 'BidParcelSale'].includes(type)) {
      const fields = type === 'PublishParcelSale' ? ['parcel_id', 'price_cents'] : ['parcel_id', 'version'];
      if (type === 'BidParcelSale') {
        if (payload.pricing !== 2 || 'duty_cents' in payload || 'rank' in payload)
          throw new HttpError(409, 'bid_changed', 'Actualise le devis avec la nouvelle version du jeu.');
        fields.push('bid_cents', 'last_bid_cents', 'minimum_cents');
      }
      if (fields.some(k => !Number.isSafeInteger(payload[k]) || payload[k] < 0) ||
          (type === 'PublishParcelSale'
            ? payload.confirmed !== true || typeof payload.quote !== 'string' || !/^[a-f0-9]{64}$/.test(payload.quote)
            : typeof payload.sale_id !== 'string' || !/^\d{1,16}-\d{1,16}$/.test(payload.sale_id)))
        throw new HttpError(400, 'bad_payload', 'Devis de vente invalide.');
    }
    if (type === 'DemolishBuilding') {
      // La passerelle ne transporte aucun montant ni identifiant de propriétaire donné par le client.
      const fields = ['parcel_id', 'slot', 'epoch', 'level', 'service', 'instance', 'stamp', 'confirmed', 'replacement'];
      if ('replacement' in payload && (typeof payload.replacement !== 'string' || !/^[a-z][a-z0-9_]{0,79}$/.test(payload.replacement)))
        throw new HttpError(400, 'bad_payload', 'Remplaçant invalide.');
      if (Object.keys(payload).some(k => !fields.includes(k)) || payload.confirmed !== true ||
          typeof payload.service !== 'boolean' ||
          ['instance', 'stamp'].some(k => typeof payload[k] !== 'string' || !/^[a-f0-9]{64}$/.test(payload[k])) ||
          ['parcel_id', 'slot', 'epoch', 'level'].some(k => !Number.isSafeInteger(payload[k]) || payload[k] < 0))
        throw new HttpError(400, 'bad_payload', 'Devis de démolition invalide.');
    }
    if (type === 'RenameSociety') companyName(payload.name);
    const requestHash = crypto.createHash('sha256').update(canonical({ type, payload })).digest('hex');
    this.checkRate(account.accountId);
    return this.mutex.run(async () => {
      policy(this,account.accountId);
      if (+this.config.accountNow() >= account.verificationDue) {
        throw new HttpError(403, 'verification_required', 'Confirme ton adresse e-mail pour jouer.');
      }
      if (this.recovering || !this.link.up) throw new HttpError(503, 'world_unavailable', 'le monde redémarre, réessaie dans un instant');
      const prev = await findCommand(this.pool, this.worldId, account.accountId, commandId);
      if (prev) {
        if (prev.request_hash !== requestHash) throw new HttpError(409, 'command_conflict', 'ce command_id a déjà servi pour une autre commande');
        return { ...prev.result, command_id: commandId, type: prev.type, replayed: true };
      }
      const now = Date.now();
      if (this.tickMs === 3600000) await this.advanceLocked(now);
      if(this.timed)await projectAt(this,this.config.accountNow());
      if (['ProposeDeal', 'AnswerDeal', 'CancelDeal'].includes(type)) {
        const checks = type === 'ProposeDeal'
          ? [['partner_id', 'unknown_partner'], ['qty', 'bad_qty'], ['unit_cents', 'bad_price']]
          : [['id', 'unknown_deal']];
        const invalid = checks.find(([field]) => !Number.isSafeInteger(payload[field]) || payload[field] <= 0);
        if (invalid) return this.reject(account, { accountId: account.accountId, commandId, holdingId: account.holdingId,
          type, requestHash, tick: this.tick }, invalid[1]);
      }
      if (type === 'ProposeDeal' && Number.isSafeInteger(payload.partner_id) && await blocked(this.pool, this.worldId, payload.partner_id, account.holdingId)) {
        return this.reject(account, { accountId: account.accountId, commandId, holdingId: account.holdingId, type, requestHash, tick: this.tick }, 'unknown_partner');
      }
      const out = await this.link.request('command', { online_since: this.onlineSince(), holding_id: account.holdingId, elapsed_ms: now - this.epochMs, command: { command_id: commandId, type, payload } });
      if (!out.ok) throw new HttpError(503, 'game_error', out.error || 'erreur du serveur de jeu');
      const result = out.result;
      const cmd = { accountId: account.accountId, commandId, holdingId: account.holdingId, type, requestHash, accepted: result.accepted, reason: result.reason || '', result: { accepted: result.accepted, reason: result.reason || '', detail: result.detail || '', ...(result.deal_quota && {deal_quota:result.deal_quota}), events: result.events, tick: out.tick }, tick: out.tick };
      let res;
      try {
        res = await commitBatch(this.pool, { worldId: this.worldId, rows: out.rows, versions: this.versions, events: out.events, deadlines: out.deadlines, tick: out.tick, command: cmd, quote: payload, trade: out.trade, hooks: this.hooks });
      } catch (e) {
        await this.link.request('revert', { token: out.token });
        if (e instanceof GuardFailed) {
          await this.reloadAfterIncident();   // la base fait foi : la mémoire du jeu repart de ses lignes
          return this.rejectAfterGuard(account, cmd, e);
        }
        if (e instanceof StaleState || e instanceof Desync) {
          this.log('incohérence', e.message);
          await this.reloadAfterIncident();
          throw new HttpError(503, 'state_refreshed', 'l\'état a été resynchronisé, réessaie');
        }
        this.log('persistance', e.stack || e.message);
        throw new HttpError(503, 'persistence_failed', 'écriture impossible : rien n\'a été appliqué, réessaie avec le même command_id');
      }
      await this.link.request('confirm', { token: out.token });
      for (const [h, v] of res.versions) this.versions.set(h, v);
      this.cursor = res.cursor;
      this.rememberDeadlines(out.deadlines);
      if (this.faults?.fire('crash_after_commit', type)) {   // panne simulée : validée en base, rien de diffusé ni de répondu
        if (this.config.onCrash) await this.config.onCrash();
        else process.exit(137);
        throw new CrashSimulated();
      }
      const dropResponse = this.faults?.fire('drop_response', type) || false;
      await this.broadcast({ journal: res.journal, touched: new Set(Object.keys(out.rows).map(Number)), cursor: res.cursor });
      if(result.accepted && ['FoundSociety','RenameSociety'].includes(type)) {
        for(const cl of this.clients) cl.send({type:'profiles_changed',holding_id:account.holdingId});
      }
      return { ...cmd.result, command_id: commandId, type, cursor: res.cursor, replayed: false, dropResponse };
    });
  }

  async rejectAfterGuard(account, cmd, e) {
    this.log('refus à la validation', `${cmd.type}: ${e.message}`);
    return this.reject(account, cmd, e.reason);
  }

  async reject(account, cmd, reason) {
    const result = { accepted: false, reason, events: [], tick: cmd.tick };
    const cursor = await recordRejection(this.pool, this.worldId, { ...cmd, reason, result });
    return { ...result, command_id: cmd.commandId, type: cmd.type, cursor, replayed: false };
  }

  async reloadAfterIncident() {
    try { await this.reloadAll(); } catch (e) { this.log('rechargement', e.message); }
  }

  // --- Synchronisation d'un client ------------------------------------------------------------------

  async sync(account, after = 0) {
    return this.mutex.run(async () => {
      if (this.recovering || !this.link.up) throw new HttpError(503, 'world_unavailable', 'le monde redémarre, réessaie dans un instant');
      policy(this,account.accountId);
      return this.buildSync(account, after);
    });
  }

  publicSettings(){
    const config=this.content?.get('config|world')?.value;
    if(!config)return {};
    const {name,chat,join,maintenance,message}=config;
    return {settings:{name,chat,join,maintenance,message}};
  }
  async appendNotices(state,holdingId){
    if(!this.content?.size)return;
    const {rows}=await this.pool.query(`SELECT payload FROM events WHERE world_id=$1 AND holding_id=$2
      AND kind='AdminNotice' ORDER BY seq DESC LIMIT 50`,[this.worldId,holdingId]);
    if(rows.length)state.admin_notices=rows.reverse().map(x=>x.payload);
  }
  async buildSync(account, after) {
    const view = await this.link.request('view', { holding_id: account.holdingId });
    if (!view.ok) throw new HttpError(503, 'game_error', 'état indisponible');
    await this.appendNotices(view.state,account.holdingId);
    const w = (await this.pool.query('SELECT event_seq, last_tick FROM worlds WHERE id=$1', [this.worldId])).rows[0];
    const rows = after >= 0 && after <= w.event_seq ? await eventsAfter(this.pool, this.worldId, account.holdingId, after) : null;
    const reset = rows === null || rows.length > 1000;
    // Les alertes privées manquées restent accessibles même si le journal
    // dépasse la fenêtre de rejeu ou si la première connexion part de -1.
    if (reset || after < 0 || rows.length > 30) {
      const notices = await this.pool.query(`SELECT payload FROM events WHERE world_id=$1 AND holding_id=$2
        AND kind='ParcelAuctionNotice' ORDER BY seq DESC LIMIT 50`, [this.worldId, account.holdingId]);
      if (notices.rowCount) view.state.auction_notices = notices.rows.reverse().map(e => e.payload);
    }
    return {
      cursor: w.event_seq, tick: w.last_tick, ...this.clock(),
      reset, events: reset ? [] : rows.map((r) => ({ seq: r.seq, type: r.kind, payload: r.payload, tick: r.tick, public: r.holding_id === null })),
      state: view.state, deadlines: this.deadlinesOut(view.deadlines),
    };
  }

  clock() {
    return { server_time_ms: Date.now(), epoch_ms: this.epochMs, tick_ms: this.tickMs, next_tick_at_ms: this.epochMs + (this.tick + 1) * this.tickMs };
  }

  deadlinesOut(list) {
    return (list || []).map((d) => ({ kind: d.kind, ref: d.ref, due_tick: d.due_tick, due_at_ms: this.epochMs + (d.due_ms ?? d.due_tick * this.tickMs) }));
  }

  // --- Diffusion (APRÈS validation) ----------------------------------------------------------------------

  async broadcast({ journal, touched, cursor }) {
    for (const cl of [...this.clients]) {
      if (!cl.holdingId) continue;
      const visible = journal.filter((e) => e.holding_id === null || e.holding_id === cl.holdingId);
      if (!touched.has(cl.holdingId) && visible.length === 0) continue;
      try {
        const view = await this.link.request('view', { holding_id: cl.holdingId });
        cl.send({ type: 'update', cursor, tick: this.tick, ...this.clock(), events: visible.map((e) => ({ seq: e.seq, type: e.kind, payload: e.payload, tick: e.tick, public: e.holding_id === null })), state: view.state, deadlines: this.deadlinesOut(view.deadlines) });
      } catch (e) { this.log('diffusion', e.message); }
    }
  }
}
