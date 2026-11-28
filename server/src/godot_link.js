// Liaison avec le serveur de monde Godot headless : TCP sur la boucle locale, un objet JSON par ligne, requête/réponse numérotées.
import net from 'node:net';
import { EventEmitter } from 'node:events';

export class GodotLink extends EventEmitter {
  constructor({ host, port, timeoutMs = 60000 }) {
    super();
    this.host = host; this.port = port; this.timeoutMs = timeoutMs;
    this.sock = null; this.buf = ''; this.pending = new Map(); this.nextRid = 1; this.up = false;
  }

  /** Se connecte (réessaie jusqu'à `waitMs`, le temps que Godot génère le monde). */
  async connect(waitMs = 90000) {
    const t0 = Date.now();
    let lastErr;
    while (Date.now() - t0 < waitMs) {
      try { await this._open(); return; } catch (e) { lastErr = e; await new Promise((r) => setTimeout(r, 300)); }
    }
    throw new Error(`serveur de jeu injoignable sur ${this.host}:${this.port} (${lastErr?.message})`);
  }

  _open() {
    return new Promise((resolve, reject) => {
      const s = net.createConnection({ host: this.host, port: this.port });
      s.setNoDelay(true);
      s.once('error', reject);
      s.once('connect', () => {
        s.removeListener('error', reject);
        this.sock = s; this.buf = ''; this.up = true;
        s.setEncoding('utf8');
        s.on('data', (d) => this._data(d));
        s.on('close', () => this._closed());
        s.on('error', () => {});
        resolve();
      });
    });
  }

  _data(chunk) {
    this.buf += chunk;
    let i;
    while ((i = this.buf.indexOf('\n')) >= 0) {
      const line = this.buf.slice(0, i); this.buf = this.buf.slice(i + 1);
      if (!line.trim()) continue;
      let msg;
      try { msg = JSON.parse(line); } catch { continue; }
      const p = this.pending.get(msg.rid);
      if (p) { this.pending.delete(msg.rid); clearTimeout(p.timer); p.resolve(msg); }
    }
  }

  _closed() {
    this.up = false;
    for (const [, p] of this.pending) { clearTimeout(p.timer); p.reject(new Error('godot_disconnected')); }
    this.pending.clear();
    this.emit('down');
  }

  request(op, body = {}) {
    if (!this.up) return Promise.reject(new Error('godot_disconnected'));
    const rid = this.nextRid++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => { this.pending.delete(rid); reject(new Error(`godot_timeout:${op}`)); }, this.timeoutMs);
      this.pending.set(rid, { resolve, reject, timer });
      this.sock.write(`${JSON.stringify({ rid, op, ...body })}\n`);
    });
  }

  close() { try { this.sock?.destroy(); } catch { /* ignoré */ } }
}
