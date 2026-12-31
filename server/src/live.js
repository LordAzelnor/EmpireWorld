// WebSocket sécurisé (WSS terminé par Caddy) : événements en direct. Première trame du client : {type:"auth", token, after}.
// Le service répond par une mise à jour complète (état + événements manqués depuis le curseur), puis pousse chaque changement APRÈS sa validation en base.
import { policy } from './admin/schedule.js';
import { WebSocketServer } from 'ws';
import { buildOf, outdated } from './client_version.js';

export function attachLive({ server, world, auth, log }) {
  const wss = new WebSocketServer({ noServer: true, perMessageDeflate: { threshold: 1024 }, maxPayload: 16 * 1024 });
  server.on('upgrade', (req, socket, head) => {
    if ((world.config.adminOrigin && req.headers.host?.toLowerCase()===new URL(world.config.adminOrigin).host) || !req.url?.startsWith('/v1/live')) { socket.destroy(); return; }
    wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws, req));
  });

  wss.on('connection', (ws) => {
    let verificationTimer;
    const client = {
      holdingId: 0, accountId: 0, alive: true,
      send(obj) {
        if (ws.readyState !== ws.OPEN) return;
        try { policy(world, client.accountId, obj.type?.startsWith('chat_')?'chat':'game'); }
        catch(e){ if(e.code!=='chat_closed') client.invalidate();return; }
        if (Date.now() >= client.expiresAt) { client.invalidate(); return; }
        if (+auth.now() >= client.verificationDue) { ws.close(4403,'confirmation requise'); return; }
        ws.send(JSON.stringify(obj));
      },
      invalidate() { ws.close(4401, 'session expirée'); },
      refuseOld() { if (!outdated(world, client.build)) return false; ws.close(4426, 'mise à jour requise'); return true; },
      close() { try { ws.close(1001, 'arrêt du service'); } catch { /* ignoré */ } },
    };
    const authTimer = setTimeout(() => ws.close(4001, 'auth requise'), 5000);
    let authenticating = false;
    ws.on('pong', () => { client.alive = true; });
    ws.on('message', async (data) => {
      let msg;
      try { msg = JSON.parse(data.toString()); } catch { return; }
      try {
        if (msg.type === 'auth') {
          if (authenticating) { ws.close(4401, 'session déjà attribuée'); return; }
          authenticating = true;
          client.build = buildOf(msg.client);
          if (client.refuseOld()) return;
          const account = await auth.authenticate(msg.token);
          if (!account) { ws.close(4401, 'session invalide'); return; }
          if (ws.readyState !== ws.OPEN) return;
          try { policy(world, account.accountId); } catch { ws.close(4403,'Accès restreint');return; }
          client.verificationDue = account.verificationDue;
          if (+auth.now() >= client.verificationDue) { ws.close(4403,'confirmation requise'); return; }
          if (Number.isFinite(client.verificationDue)) verificationTimer = setTimeout(async () => {
            try {
              const current=await auth.authenticate(msg.token);
              if (!current) {client.invalidate(); return;}
              client.verificationDue=current.verificationDue;
              if (+auth.now() >= client.verificationDue) ws.close(4403,'confirmation requise');
            } catch { ws.close(1011,'reconnexion'); }
          }, Math.max(1,client.verificationDue - +auth.now()));
          client.sessionId = account.sessionId; client.expiresAt = account.expiresAt;
          clearTimeout(authTimer);
          client.holdingId = account.holdingId; client.accountId = account.accountId;
          client.connectedAt = Date.now();
          world.clients.add(client);
          const snap = await world.sync(account, Number.isFinite(msg.after) ? msg.after : 0);
          client.send({ type: 'update', hello: true, ...snap });
        } else if (msg.type === 'sync' && client.holdingId) {
          const snap = await world.sync({ accountId: client.accountId, holdingId: client.holdingId }, Number.isFinite(msg.after) ? msg.after : 0);
          client.send({ type: 'update', ...snap });
        } else if (msg.type === 'ping') {
          client.send({ type: 'pong', ...world.clock() });
        }
      } catch (e) { log('ws', e.message); }
    });
    ws.on('close', () => { clearTimeout(authTimer); clearTimeout(verificationTimer); world.clients.delete(client); });
  });

  // Pings réguliers : Cloudflare/Caddy coupent les connexions silencieuses, et on détecte les téléphones disparus.
  const beat = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) { ws.terminate(); continue; }
      ws.isAlive = false;
      ws.ping();
    }
  }, 25000);
  wss.on('connection', (ws) => { ws.isAlive = true; ws.on('pong', () => { ws.isAlive = true; }); });
  wss.on('close', () => clearInterval(beat));
  return wss;
}
