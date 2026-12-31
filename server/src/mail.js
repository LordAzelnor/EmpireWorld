import crypto from 'node:crypto';
import { readFile } from 'node:fs/promises';
import nodemailer from 'nodemailer';
import { tx } from './db.js';
import { RESET_MINUTES } from './recovery.js';
import { digest } from './account.js';
import { confirmationEmail, CONFIRM_HOURS } from './confirmation_email.js';

export function mailTransport(config) {
  if (config.mailTransport) return config.mailTransport;
  if (!config.smtpUrl || !config.mailFrom) return null;
  return nodemailer.createTransport(config.smtpUrl, { disableFileAccess: true, disableUrlAccess: true });
}
function link(config, page, token) {
  const url = new URL('/v1/email/' + page, config.publicOrigin);
  url.hash = token;
  return url.href;
}
export function startMail(auth, config, log) {
  const transport = mailTransport(config);
  if (!transport) log('mail', 'Relais SMTP non configuré. Les confirmations restent en file.');
  const map = transport && readFile(new URL('../../empire/data/biome_map_preview.png', import.meta.url)).catch(() => {
    log('mail', 'Carte indisponible. Le lien de confirmation reste inclus.');
    return null;
  });
  let running,
    stopped = false;
  async function deliver() {
    for (let i = 0; i < 32 && !stopped; i++) {
      const found = await tx(auth.pool, async (c) => {
        const now = auth.now();
        const {
          rows: [row],
        } = await c.query(
          `SELECT address,attempts FROM account_emails
          WHERE NOT confirmed AND send_due<=$1 ORDER BY send_due FOR UPDATE SKIP LOCKED LIMIT 1`,
          [now],
        );
        if (!row) {
          const { rows: [reset] } = await c.query('SELECT * FROM password_resets WHERE send_due<=$1 ORDER BY send_due FOR UPDATE SKIP LOCKED LIMIT 1',[now]);
          if (!reset) return service(c, now);
          const secret = crypto.randomBytes(32).toString('base64url');
          const url = link(config, 'reset', secret);
          try {
            await transport.sendMail({ from: config.mailFrom, to: reset.address, subject: 'Réinitialise ton mot de passe Empire World',
              text: `Choisis un nouveau mot de passe dans les ${RESET_MINUTES} minutes. Ce lien est à usage unique.\n\n${url}\n\nSi tu n’as pas demandé ce changement, ignore ce message.` });
          } catch {
            await c.query('UPDATE password_resets SET attempts=attempts+1,send_due=$2 WHERE address=$1',
              [reset.address, new Date(+now+60000*Math.min(60,2**Math.min(6,reset.attempts)))]);
            return true;
          }
          await c.query('UPDATE password_resets SET token_hash=$2,expires_at=$3,send_due=NULL WHERE address=$1',
            [reset.address,digest(secret),new Date(+now+RESET_MINUTES*60000)]);
          return true;
        }
        const token = crypto.randomBytes(32).toString('base64url');
        try {
          await transport.sendMail({
            from: config.mailFrom,
            to: row.address,
            ...confirmationEmail(link(config, 'confirm', token), await map),
          });
        } catch {
          const retry = new Date(+now + 60000 * Math.min(60, 2 ** Math.min(6, row.attempts)));
          await c.query('UPDATE account_emails SET attempts=attempts+1,send_due=$2 WHERE address=$1', [
            row.address,
            retry,
          ]);
          log('mail', 'remise SMTP différée');
          return true;
        }
        await c.query(
          'UPDATE account_emails SET token_hash=$2,token_expires_at=$3,send_due=NULL WHERE address=$1',
          [row.address, digest(token), new Date(+now + CONFIRM_HOURS * 3600000)],
        );
        return true;
      });
      if (!found) break;
    }
  }
  /** Achats, rétractations et demandes : texte déjà rédigé, remis dans l'ordre. */
  async function service(c, now) {
    const { rows: [m] } = await c.query('SELECT * FROM service_mails WHERE send_due<=$1 ORDER BY send_due,id FOR UPDATE SKIP LOCKED LIMIT 1', [now]);
    if (!m) return false;
    try {
      await transport.sendMail({ from: config.mailFrom, to: m.address, subject: m.subject, text: m.body });
    } catch {
      await c.query('UPDATE service_mails SET attempts=attempts+1,send_due=$2 WHERE id=$1', [m.id, new Date(+now + 60000 * Math.min(60, 2 ** Math.min(6, m.attempts)))]);
      log('mail', 'remise SMTP différée');
      return true;
    }
    await c.query('UPDATE service_mails SET sent_at=$2,send_due=NULL WHERE id=$1', [m.id, now]);
    return true;
  }
  function wake() {
    if (!stopped && transport && !running)
      running = deliver()
        .catch(() => log('mail', 'file indisponible'))
        .finally(() => {
          running = null;
        });
    return running;
  }
  const timer = setInterval(wake, 15000);
  timer.unref();
  wake();
  return {
    wake,
    async stop() {
      stopped = true;
      clearInterval(timer);
      await running;
      transport?.close?.();
    },
  };
}
// Envoi unitaire d'une campagne : vérification au dernier moment sous le même verrou que le retrait.
export async function sendPromotion(auth, config, transport, id, subject, text) {
  return tx(auth.pool, async (c) => {
    const {
      rows: [r],
    } = await c.query(`SELECT marketing,unsubscribe_key FROM accounts WHERE id=$1 FOR UPDATE`, [id]);
    if (!r?.marketing) return false;
    const {
      rows: [e],
    } = await c.query('SELECT address FROM account_emails WHERE account_id=$1 AND confirmed', [id]);
    if (!e) return false;
    await transport.sendMail({
      from: config.mailFrom,
      to: e.address,
      subject,
      text:
        text +
        '\n\nSe désinscrire des offres Empire World : ' +
        link(config, 'unsubscribe', r.unsubscribe_key),
    });
    return true;
  });
}
