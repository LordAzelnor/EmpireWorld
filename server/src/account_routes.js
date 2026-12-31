import crypto from 'node:crypto';
import express from 'express';
import { fileURLToPath } from 'node:url';
import { tx } from './db.js';
import { accountView, updateAccount, confirmAddress, digest, recordChoice, termsView } from './account.js';
import { verifyPassword } from './auth.js';
import { legalOf } from './legal.js';
import { HttpError } from './world.js';
import { requestMail, resetPassword } from './recovery.js';
import { privacyNotice } from './privacy.js';

const formsDir = fileURLToPath(new URL('../account-web/', import.meta.url));
const denied = () => new HttpError(401, 'form_expired', 'Formulaire expiré. Rouvre-le depuis le jeu.');
const token = () => crypto.randomBytes(32).toString('base64url');
export function attachAccountRoutes(app, { auth, world, config, needAuth, gameAccess, limitAuth, payments, deletions }) {
  const pool = auth.pool;
  const frameOrigins = config.http.corsOrigins
    .filter((origin) => URL.canParse(origin) && /^https?:$/.test(new URL(origin).protocol))
    .map((origin) => new URL(origin).origin)
    .join(' ');
  app.use(['/v1/account', '/v1/email', '/v1/privacy', '/v1/profiles'], (_req, res, next) => {
    res.set({
      'Cache-Control': 'private, no-store',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
    });
    next();
  });
  app.use(
    '/v1/account/ui',
    express.static(formsDir, {
      index: 'index.html',
      setHeaders(res) {
        res.set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data: blob:; connect-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'self' " +
            frameOrigins,
        );
      },
    }),
  );
  app.get('/v1/privacy', (_req, res) => res.json({ sections: privacyNotice(config, legalOf(world)) }));
  app.get('/v1/terms', (_req, res) => res.set('Cache-Control', 'no-store').json(termsView(world, config)));
  app.get(['/v1/email/confirm', '/v1/email/unsubscribe','/v1/email/reset'], (req, res) =>
    res.redirect(303, '/v1/account/ui/?action=' + req.path.split('/').pop()),
  );
  for (const [path, reset] of [['forgot',true],['resend',false]]) {
    app.post('/v1/email/'+path, async (req,res) => {
      limitAuth(req);
      await requestMail(auth,req.body?.email,reset);
      res.json({ok:true});
    });
  }
  app.post('/v1/email/reset', async (req,res) => {
    limitAuth(req);
    await resetPassword(auth,req.body?.token,req.body?.password);
    res.json({ok:true});
  });
  app.post('/v1/email/confirm', async (req, res) => {
    limitAuth(req);
    await confirmAddress(auth, req.body?.token);
    res.json({ ok: true });
  });
  app.post('/v1/email/unsubscribe', async (req, res) => {
    const key = req.body?.token;
    if (typeof key !== 'string' || !/^[-a-f0-9]{36}$/i.test(key))
      throw new HttpError(400, 'invalid_link', 'Lien invalide.');
    await tx(pool, async (c) => {
      const {
        rows: [row],
      } = await c.query('SELECT id FROM accounts WHERE unsubscribe_key::text=$1 FOR UPDATE', [key]);
      if (row) await recordChoice(c, row.id, false, auth.now());
    });
    res.json({ ok: true });
  });
  app.get('/v1/account', needAuth, async (req, res) => res.json(await accountView(auth, req.account)));
  async function save(req, res) {
    if (!req.body || typeof req.body.field !== 'string')
      throw new HttpError(400, 'bad_field', 'Choisis une information à modifier.');
    if (
      +auth.now() >= req.account.verificationDue &&
      !['email', 'resend', 'marketing', 'terms'].includes(req.body.field)
    )
      throw new HttpError(403, 'verification_required', 'Accepte les conditions et confirme ton adresse e-mail.');
    res.json(await updateAccount(auth, req.account, req.body));
    auth.wakeMailer();
  }
  app.post('/v1/account/update', needAuth, save);
  app.get('/v1/profiles', needAuth, gameAccess, async (_req, res) => {
    const { rows } = await pool.query(
      `SELECT h.id,a.username,h.name AS company_name,h.avatar
      FROM holdings h JOIN accounts a ON a.id=h.account_id WHERE h.world_id=$1 AND h.founded`,
      [world.worldId],
    );
    res.json({ profiles: rows });
  });
  app.post('/v1/account/forms', async (req, res) => {
    const mode = req.body?.mode;
    if (!['register', 'verify', 'settings'].includes(mode)) throw denied();
    let account;
    if (mode === 'register') limitAuth(req);
    else {
      account = await auth.authenticate((req.headers.authorization || '').replace(/^Bearer /, ''));
      if (!account) throw denied();
    }
    const launch = token(),
      poll = token(),
      now = auth.now();
    await pool.query('DELETE FROM account_forms WHERE expires_at<=$1', [now]);
    await pool.query(
      'INSERT INTO account_forms(world_id,mode,launch_hash,poll_hash,session_id,expires_at) VALUES($1,$2,$3,$4,$5,$6)',
      [world.worldId, mode, digest(launch), digest(poll), account?.sessionId, new Date(+now + 30 * 60000)],
    );
    res.json({ launch, poll });
  });
  // Page publique, sans le jeu : l'identité est prouvée par le mot de passe. La session créée ne sert qu'à ce formulaire.
  const nobody = 'scrypt$16384$8$1$AAAAAAAAAAAAAAAAAAAAAA==$' + Buffer.alloc(64).toString('base64');
  app.post('/v1/account/open', async (req, res) => {
    limitAuth(req);
    const { login, password } = req.body || {};
    const refused = new HttpError(401, 'bad_credentials', 'Pseudo, adresse ou mot de passe incorrect.');
    if (typeof login !== 'string' || login.length > 254 || typeof password !== 'string' || password.length > 200) throw refused;
    const key = login.trim().toLowerCase();
    const { rows: [a] } = await pool.query(
      `SELECT id,password_hash FROM accounts WHERE username_key=$1
      OR id=(SELECT account_id FROM account_emails WHERE address=$1 AND confirmed) ORDER BY username_key=$1 DESC LIMIT 1`, [key]);
    if (!(await verifyPassword(password, a?.password_hash ?? nobody)) || !a) throw refused;
    await auth.enterWorld(a.id);
    const launch = token(), now = auth.now();
    await tx(pool, async (c) => {
      const session = digest(await auth.createSession(c, a.id, 30));
      await c.query(`INSERT INTO account_forms(world_id,mode,launch_hash,poll_hash,session_id,expires_at)
        SELECT $1,'settings',$2,$3,id,$4 FROM sessions WHERE token_hash=$5`, [world.worldId, digest(launch), digest(token()), new Date(+now + 30 * 60000), session]);
    });
    res.json({ launch });
  });
  const formAuth = async (req, _res, next) => {
    const secret = (req.headers.authorization || '').replace(/^Bearer /, '');
    const {
      rows: [f],
    } = await pool.query(
      `SELECT f.*,s.account_id FROM account_forms f LEFT JOIN sessions s ON s.id=f.session_id
      WHERE f.launch_hash=$1 AND f.world_id=$2 AND NOT f.finished AND f.expires_at>$3 AND
      (f.mode='register' OR (s.revoked_at IS NULL AND s.expires_at>now()))`,
      [digest(secret), world.worldId, auth.now()],
    );
    if (!f) throw denied();
    req.form = f;
    if (f.account_id) {
      const {
        rows: [h],
      } = await pool.query('SELECT id FROM holdings WHERE world_id=$1 AND account_id=$2', [
        world.worldId,
        f.account_id,
      ]);
      req.account = { accountId: f.account_id, holdingId: h.id, sessionId: f.session_id };
      const view = await accountView(auth, req.account);
      req.account.verificationDue = view.blocked ? 0 : view.email ? Infinity : view.due_ms;
    }
    next();
  };
  app.use('/v1/account/form', formAuth);
  app.get('/v1/account/form', async (req, res) =>
    res.json({ mode: req.form.mode, terms: termsView(world, config), account: req.account ? await accountView(auth, req.account) : null }),
  );
  app.post('/v1/account/form/register', async (req, res) => {
    if (req.form.mode !== 'register') throw denied();
    limitAuth(req);
    await auth.register(req.body || {}, async (c, id) => {
      const r = await c.query(
        'UPDATE account_forms SET result_id=$2,finished=true WHERE launch_hash=$1 AND NOT finished AND expires_at>$3',
        [req.form.launch_hash, id, auth.now()],
      );
      if (!r.rowCount) throw denied();
    });
    auth.wakeMailer();
    res.status(201).json({ ok: true });
  });
  app.post('/v1/account/form/update', async (req, res) => {
    if (!req.account) throw denied();
    await save(req, res);
  });
  app.post('/v1/account/form/rights', async (req, res) => {
    if (!req.account) throw denied();
    const kind = req.body.kind;
    if (!['access', 'rectification', 'erasure'].includes(kind)) throw new HttpError(400, 'bad_kind');
    const details = typeof req.body.details === 'string' ? req.body.details.trim() : '';
    if (details.length > 1500)
      throw new HttpError(400, 'bad_details', 'Limite ta demande à 1 500 caractères.');
    limitAuth(req);
    const id = req.account.accountId;
    if (kind === 'erasure') {
      const { rows: [a] } = await pool.query('SELECT password_hash FROM accounts WHERE id=$1', [id]);
      if (typeof req.body.current !== 'string' || req.body.current.length > 200 || !(await verifyPassword(req.body.current, a.password_hash)))
        throw new HttpError(400, 'current_password', 'Saisis ton mot de passe actuel pour confirmer ton identité.');
      return res.json(await deletions.request(id, details));
    }
    const reference = await tx(pool, async (c) => {
      const { rows: [r] } = await c.query(
        `INSERT INTO privacy_requests(account_id,kind,details,created_at) VALUES($1,$2,$3,$4)
        ON CONFLICT(account_id,kind) WHERE completed_at IS NULL DO UPDATE SET details=excluded.details RETURNING id,(xmax=0) AS fresh`,
        [id, kind, details, auth.now()],
      );
      const subject = { access: 'd’accès', rectification: 'de rectification' }[kind];
      if (r.fresh) await c.query(
        `INSERT INTO service_mails(account_id,address,subject,body,created_at,send_due) SELECT account_id,address,$2,$3,$4,$4 FROM account_emails WHERE account_id=$1 AND confirmed`,
        [id, `Empire World · Demande ${subject} reçue`, `Ta demande ${subject} est bien reçue sous le numéro ${r.id}.\n\nUne personne la traite et te répond à cette adresse, au plus tard dans un mois.\n\nSi tu n’es pas à l’origine de cette demande, change ton mot de passe et réponds à ce message.`, auth.now()],
      );
      return r.id;
    });
    auth.wakeMailer();
    res.json({ reference });
  });
  app.get('/v1/account/form/deletion', async (req, res) => {
    if (!req.account) throw denied();
    res.json(await deletions.view(req.account));
  });
  app.post('/v1/account/form/deletion/cancel', async (req, res) => {
    if (!req.account) throw denied();
    limitAuth(req);
    await deletions.cancel(req.account.accountId);
    res.json({ ok: true });
  });
  app.get('/v1/account/form/purchases', async (req, res) => {
    if (!req.account) throw denied();
    res.json({ purchases: await payments.history(req.account.accountId) });
  });
  app.post('/v1/account/form/withdraw', async (req, res) => {
    if (!req.account) throw denied();
    limitAuth(req);
    res.json(await payments.refund(req.body?.id, { account: req.account.accountId }));
  });
  app.post('/v1/account/form/finish', async (req, res) => {
    const out = req.body?.logout === true && !!req.account;
    if (req.form.mode === 'verify' && !out && (await accountView(auth, req.account)).blocked)
      throw new HttpError(403, 'verification_required', 'Conditions à accepter ou adresse à confirmer.');
    await pool.query('UPDATE account_forms SET finished=true,signed_out=$2 WHERE launch_hash=$1', [
      req.form.launch_hash,
      out,
    ]);
    if (out) await auth.logout(req.account.sessionId);
    res.json({ ok: true });
  });
  app.post('/v1/account/poll', async (req, res) => {
    const result = await tx(pool, async (c) => {
      const {
        rows: [f],
      } = await c.query(
        'SELECT * FROM account_forms WHERE poll_hash=$1 AND world_id=$2 AND expires_at>$3 FOR UPDATE',
        [digest(String(req.body?.poll || '')), world.worldId, auth.now()],
      );
      if (!f) throw denied();
      if (!f.finished && f.mode === 'verify') {
        const ok = await c.query(
          'SELECT s.account_id FROM sessions s JOIN account_emails e ON e.account_id=s.account_id AND e.confirmed WHERE s.id=$1 AND s.revoked_at IS NULL AND s.expires_at>now()',
          [f.session_id],
        );
        if (ok.rowCount && !(await accountView(auth, { accountId: ok.rows[0].account_id })).blocked) f.finished = true;
      }
      if (!f.finished) return { done: false };
      await c.query('DELETE FROM account_forms WHERE poll_hash=$1', [f.poll_hash]);
      return {
        done: true,
        logout: f.signed_out,
        token: f.result_id ? await auth.createSession(c, f.result_id) : null,
      };
    });
    res.json(result);
  });
}
