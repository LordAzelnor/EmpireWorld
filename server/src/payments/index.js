// Achats en euros. Le serveur seul crédite, une fois le paiement vérifié auprès de Stripe ou de Google Play.
//   commande (created) → paiement vérifié (paid) → livraison par la commande interne du monde (credited).
// Chaque étape est écrite avant la suivante : un arrêt entre deux étapes se reprend tout seul.
import crypto from 'node:crypto';
import { tx } from '../db.js';
import { HttpError } from '../world.js';
import { execute, catalogue } from '../admin/operations.js';
import { active } from '../admin/content.js';
import { purchaseLeft } from '../ledger.js';
import { BUY_AGE, WITHDRAWAL_DAYS, describeOffer, euros, legalOf, legalSections, legalText, legalUrl, missingLegal, odds, published, termsVersion } from '../legal.js';
import { stripeClient } from './stripe.js';
import { googleClient } from './google.js';

const ZONE = 'Europe/Paris';
const MINUTE = 60000;
export const DEFAULT_SALES = { open: false, countries: ['FR'], testers: [] };
// Ce qui compte comme acheté : tout sauf une commande jamais payée.
const BOUGHT = ['paid', 'credited', 'refund_requested', 'refunding', 'refunded', 'disputed'];
const REASONS = { country: 'pays de facturation hors de la zone de vente', already_bought: 'offre déjà achetée une fois', withdrawal: 'rétractation', admin: 'décision de l’éditeur' };
const WAITING = { employee_cap_reached: 'Libère un poste dans ton équipe.', warehouse_full: 'Libère de la place dans ton entrepôt.' };
const refuse = (status, code, message) => { throw new HttpError(status, code, message); };

const tokensOf = (offer) => offer.rewards.filter((r) => r.type === 'tokens').reduce((n, r) => n + Number(r.qty), 0);
const tokensOnly = (offer) => offer.rewards.every((r) => r.type === 'tokens');
/** Une offre qui donne une personne nommée ne s'achète qu'une fois par compte. */
const once = (offer) => offer.rewards.some((r) => r.type === 'employee' && r.name);
const deliverable = (offer) => offer.rewards?.length > 0 && offer.rewards.every((r) => Number.isSafeInteger(Number(r.qty)) && Number(r.qty) > 0 &&
  (['tokens', 'ducats'].includes(r.type) || (r.type === 'recruit' && r.allowed?.length) || (r.type === 'employee' && r.name && r.family && Number(r.qty) === 1)));

/** Fin du 14e jour, à Paris. Un délai qui tombe le week-end finit le lundi. */
export function withdrawalEnd(paidAt) {
  const [y, m, d] = new Intl.DateTimeFormat('en-CA', { timeZone: ZONE }).format(paidAt).split('-').map(Number);
  const day = new Date(Date.UTC(y, m - 1, d + WITHDRAWAL_DAYS));
  while ([0, 6].includes(day.getUTCDay())) day.setUTCDate(day.getUTCDate() + 1);
  const next = new Date(+day + 86400000);
  const offset = Number(/GMT([+-]\d+)/.exec(new Intl.DateTimeFormat('en', { timeZone: ZONE, timeZoneName: 'shortOffset' }).format(next))?.[1] ?? 1);
  return new Date(+next - offset * 3600000);
}

export class Payments {
  constructor({ world, auth, config, log }) {
    Object.assign(this, { world, auth, config, log, pool: world.pool });
    const settings = config.payments ?? {};
    this.live = settings.live === true;
    this.stripe = stripeClient({ ...settings, live: this.live });
    this.google = googleClient(settings);
    this.voidedAt = 0;
    this.timer = setInterval(() => this.work(), 5000);
    this.timer.unref();
  }
  async stop() { this.stopped = true; clearInterval(this.timer); await this.running; }
  now() { return this.auth.now(); }
  sales() { return { ...DEFAULT_SALES, ...this.world.content?.get('sales|world')?.value }; }

  /** Ce qui manque avant de pouvoir vendre. Affiché tel quel dans l'administration. */
  readiness() {
    const missing = missingLegal(legalOf(this.world));
    return [
      ...(this.sales().open ? [] : ['Vente fermée dans l’administration.']),
      ...(this.sales().countries.length ? [] : ['Aucun pays de vente.']),
      ...(missing.length ? [`Textes légaux incomplets : ${missing.join(', ')}.`] : []),
      ...(published(this.world) ? [] : ['Textes légaux non publiés.']),
      ...(this.config.smtpUrl || this.config.mailTransport ? [] : ['Relais SMTP absent : la confirmation par e-mail est obligatoire.']),
      ...(this.stripe.problem && this.google.problem ? ['Aucun moyen de paiement configuré.'] : []),
    ];
  }
  /** Hors production, seuls les comptes testeurs commandent : une carte de test donnerait des jetons à tout le monde. */
  allowed(account) { return this.live || this.sales().testers.includes(String(account)); }

  /** Offres en euros en vigueur : le catalogue du jeu, puis ce que l'administration a publié. */
  async offers() {
    const base = await catalogue(this.world), all = new Map(base.shop.map((o) => [o.id, o]));
    for (const row of this.world.content?.values() ?? []) if (row.category === 'shop') {
      if (active(row.value, this.now())) all.set(row.item, row.value); else all.delete(row.item);
    }
    return [...all.values()].filter((o) => o.currency === 'eur_cents' && Number.isSafeInteger(o.price) && o.price > 0 && deliverable(o))
      .map((o) => ({ id: o.id, name: o.name, price: o.price, rewards: o.rewards, limit: once(o) ? 1 : Number(o.limit ?? 0), once: once(o) }));
  }
  async legalContext() {
    const base = await catalogue(this.world);
    const draws = base.shop.filter((o) => o.currency === 'tokens' && o.rewards.some((r) => r.type === 'recruit') && !/_[23]$/.test(o.id))
      .map((o) => ({ name: o.name, odds: odds(base, o.rewards.find((r) => r.type === 'recruit').allowed) }));
    return { world: this.world, config: this.config, offers: await this.offers(), draws, countries: this.sales().countries };
  }

  async player(c, accountId, lock = false) {
    const now = this.now();
    const { rows: [s] } = await c.query(`SELECT * FROM purchase_settings WHERE account_id=$1${lock ? ' FOR UPDATE' : ''}`, [accountId]);
    if (s?.next_cap_from && s.next_cap_from <= now) { s.cap_cents = s.next_cap_cents; s.next_cap_cents = s.next_cap_from = null; }
    const { rows: [m] } = await c.query(`SELECT coalesce(sum(price_cents-coalesce(refund_cents,0)),0)::bigint AS spent FROM purchases
      WHERE account_id=$1 AND state NOT IN ('expired','failed') AND NOT (state='created' AND coalesce(expires_at,'infinity') < $2::timestamptz - interval '10 minutes') AND created_at >= date_trunc('month', $2::timestamptz AT TIME ZONE '${ZONE}') AT TIME ZONE '${ZONE}'`, [accountId, now]);
    return { enabled: s?.enabled ?? false, adult: Boolean(s?.adult_at), cap: s?.cap_cents ?? null, nextCap: s?.next_cap_cents ?? null, nextFrom: s?.next_cap_from ?? null, spent: m.spent };
  }
  async counts(c, accountId) {
    return new Map((await c.query('SELECT offer_id, count(*)::int AS n FROM purchases WHERE account_id=$1 AND state=ANY($2) GROUP BY offer_id', [accountId, BOUGHT])).rows.map((r) => [r.offer_id, r.n]));
  }

  async view(account) {
    const s = await this.player(this.pool, account.accountId), had = await this.counts(this.pool, account.accountId);
    const open = !this.readiness().length && this.allowed(account.accountId);
    return {
      open, adult_age: BUY_AGE, channels: { stripe: open && !this.stripe.problem, google: open && !this.google.problem }, test: !this.live,
      terms_version: termsVersion(this.world), links: { cgu: legalUrl(this.config, 'cgu'), cgv: legalUrl(this.config, 'cgv'), confidentialite: legalUrl(this.config, 'confidentialite') },
      offers: Object.fromEntries((await this.offers()).map((o) => [o.id, { price_cents: o.price, content: describeOffer(o), once: o.once, sold_out: o.limit > 0 && (had.get(o.id) ?? 0) >= o.limit }])),
      settings: { enabled: s.enabled, adult: s.adult, cap_cents: s.cap, next_cap_cents: s.nextCap, next_cap_from: s.nextFrom?.toISOString() ?? null, spent_cents: s.spent },
    };
  }

  /** Activer, désactiver, changer la limite. La baisse vaut tout de suite, la hausse au mois suivant. */
  async configure(account, body) {
    const { enabled, adult, cap_cents: cap } = body ?? {};
    if (typeof enabled !== 'boolean') refuse(400, 'bad_settings', 'Réglage incomplet.');
    if (cap != null && (!Number.isSafeInteger(cap) || cap < 100 || cap > 1000000)) refuse(400, 'bad_cap', 'Choisis une limite entre 1 € et 10 000 € par mois.');
    await tx(this.pool, async (c) => {
      const now = this.now();
      await c.query('INSERT INTO purchase_settings(account_id,changed_at) VALUES($1,$2) ON CONFLICT DO NOTHING', [account.accountId, now]);
      const s = await this.player(c, account.accountId, true);
      if (enabled && !s.adult && adult !== true) refuse(400, 'adult_required', `Confirme que tu as ${BUY_AGE} ans ou plus.`);
      let next = s.nextCap, from = s.nextFrom, value = s.cap;
      // null : aucune limite. Retirer une limite est une hausse : elle attend le mois suivant.
      if (cap !== undefined) {
        if (value === null || (cap !== null && cap <= value)) { value = cap; next = from = null; }
        else {
          next = cap;
          from = (await c.query(`SELECT (date_trunc('month', $1::timestamptz AT TIME ZONE '${ZONE}') + interval '1 month') AT TIME ZONE '${ZONE}' AS at`, [now])).rows[0].at;
        }
      }
      await c.query(`UPDATE purchase_settings SET enabled=$2, adult_at=CASE WHEN $3 THEN coalesce(adult_at,$4) ELSE adult_at END,
        cap_cents=$5, next_cap_cents=$6, next_cap_from=$7, changed_at=$4 WHERE account_id=$1`, [account.accountId, enabled, adult === true, now, value, next, from]);
    });
    return this.view(account);
  }

  // --- Commande ------------------------------------------------------------------------------------

  async order(account, body, channel) {
    const { offer_id: offerId, price_cents: price, immediate, terms_version: terms } = body ?? {};
    if (this.readiness().length || !this.allowed(account.accountId) || this[channel].problem) refuse(403, 'sales_closed', 'Les achats ne sont pas ouverts.');
    const offer = (await this.offers()).find((o) => o.id === offerId);
    if (!offer) refuse(404, 'offer_unavailable', 'Cette offre n’est plus disponible.');
    if (price !== offer.price) refuse(409, 'offer_changed', 'Le prix de cette offre a changé. Vérifie-le avant de payer.');
    if (terms !== termsVersion(this.world)) refuse(409, 'terms_changed', 'Les conditions de vente ont changé. Rouvre la boutique.');
    if (immediate !== true) refuse(400, 'consent_required', 'Coche la demande de livraison immédiate.');
    const id = crypto.randomUUID(), now = this.now();
    await tx(this.pool, async (c) => {
      // Fenêtre Google Play refermée sans payer : elle ne compte plus. Un paiement tardif reste reconnu.
      if (channel === 'google') await c.query("UPDATE purchases SET state='expired',closed_at=$2 WHERE account_id=$1 AND channel='google' AND state='created' AND reference IS NULL", [account.accountId, now]);
      const s = await this.player(c, account.accountId, true);
      if (!s.enabled) refuse(403, 'purchases_disabled', 'Active d’abord les achats dans la boutique.');
      if (!(await c.query('SELECT 1 FROM holdings WHERE world_id=$1 AND id=$2 AND founded', [this.world.worldId, account.holdingId])).rowCount) refuse(409, 'no_society', 'Fonde d’abord ta compagnie.');
      if (offer.limit && ((await this.counts(c, account.accountId)).get(offer.id) ?? 0) >= offer.limit) refuse(409, 'already_bought', 'Tu as déjà acheté cette offre.');
      if (s.cap !== null && s.spent + offer.price > s.cap) refuse(409, 'cap_reached', `Cet achat dépasse ta limite de ${euros(s.cap)} par mois.`);
      await c.query(`INSERT INTO purchases(id,account_id,world_id,holding_id,channel,test,offer_id,offer,once,price_cents,tokens,state,terms_version,immediate_at,created_at,expires_at)
        VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,'created',$12,$13,$13,$14)`,
      [id, account.accountId, this.world.worldId, account.holdingId, channel, !this.live, offer.id, offer, offer.limit === 1, offer.price, tokensOf(offer), terms, now, new Date(+now + 31 * MINUTE)]);
    });
    return { id, offer };
  }

  async checkout(account, body) {
    // Une seule page de paiement ouverte par compte : l'ancienne est fermée chez Stripe avant d'en ouvrir une autre.
    for (const p of (await this.pool.query("SELECT id,reference FROM purchases WHERE account_id=$1 AND channel='stripe' AND state='created' AND reference IS NOT NULL", [account.accountId])).rows) {
      try {
        await this.stripe.expireSession(p.reference);
        await this.pool.query("UPDATE purchases SET state='expired',closed_at=$2 WHERE id=$1 AND state='created'", [p.id, this.now()]);
      } catch { /* déjà payée ou expirée : la notification tranchera */ }
    }
    const { id, offer } = await this.order(account, body, 'stripe');
    const { rows: [mail] } = await this.pool.query('SELECT address FROM account_emails WHERE account_id=$1 AND confirmed', [account.accountId]);
    const back = new URL('/v1/account/ui/', this.config.publicOrigin).href;
    try {
      const session = await this.stripe.createSession({ id, offer, description: describeOffer(offer), email: mail?.address, expiresAt: new Date(+this.now() + 31 * MINUTE),
        successUrl: `${back}?action=paye`, cancelUrl: `${back}?action=annule` });
      await this.pool.query('UPDATE purchases SET reference=$2 WHERE id=$1', [id, session.id]);
      return { id, url: session.url };
    } catch (e) {
      await this.pool.query("UPDATE purchases SET state='failed',last_error=$2,closed_at=$3 WHERE id=$1", [id, e.message, this.now()]);
      this.log('paiement', e.message);
      refuse(502, 'payment_unavailable', 'Le paiement est momentanément indisponible. Rien n’a été débité.');
    }
  }

  // --- Preuves de paiement ----------------------------------------------------------------------------

  failure(channel, reason) {
    this.log('paiement', `${channel} · ${reason}`);
    return this.pool.query('INSERT INTO payment_failures(channel,reason,at) VALUES($1,$2,$3)', [channel, String(reason).slice(0, 300), this.now()]).catch(() => {});
  }
  flag(c, p, kind, detail) {
    return c.query('INSERT INTO account_flags(account_id,kind,detail,purchase_id,at) VALUES($1,$2,$3,$4,$5)', [p.account_id, kind, detail, p.id, this.now()]);
  }
  /** Paiement prouvé : le livrer, ou le rendre en entier s'il n'aurait pas dû passer. */
  async settle(c, p, { payment, country, test }) {
    const reason = !this.sales().countries.includes(country) ? 'country' :
      p.once && (await c.query('SELECT 1 FROM purchases WHERE account_id=$1 AND offer_id=$2 AND id<>$3 AND state=ANY($4)', [p.account_id, p.offer_id, p.id, BOUGHT])).rowCount ? 'already_bought' : null;
    await c.query(`UPDATE purchases SET state=$2,payment=$3,country=$4,test=$5,paid_at=$6,next_try=$6,attempts=0,last_error=NULL,refund_reason=$7,
      refund_cents=CASE WHEN $7::text IS NULL THEN NULL ELSE price_cents END,refund_tokens=CASE WHEN $7::text IS NULL THEN NULL ELSE 0 END,refund_at=CASE WHEN $7::text IS NULL THEN NULL ELSE $6::timestamptz END WHERE id=$1`,
    [p.id, reason ? 'refunding' : 'paid', payment, country ?? null, test, this.now(), reason]);
    return reason ?? 'paid';
  }

  /** Notification Stripe. Écrite et appliquée dans la même transaction, une seule fois par identifiant. */
  async stripeEvent(raw, header) {
    let event;
    try {
      if (this.stripe.problem) throw Error(this.stripe.problem);
      event = this.stripe.verify(raw, header, this.now());
    } catch (e) {
      await this.failure('stripe', e.message);
      refuse(400, 'webhook_refused', 'Notification refusée.');
    }
    const outcome = await tx(this.pool, async (c) => {
      const fresh = await c.query("INSERT INTO payment_events(channel,id,kind,received_at,outcome) VALUES('stripe',$1,$2,$3,'') ON CONFLICT DO NOTHING", [event.id, event.type, this.now()]);
      if (!fresh.rowCount) return 'duplicate';
      const o = event.data.object;
      const find = async (where, value) => (await c.query(`SELECT * FROM purchases WHERE channel='stripe' AND ${where}=$1 FOR UPDATE`, [value])).rows[0];
      let p, result = 'ignored';
      if (event.type.startsWith('checkout.session.')) {
        p = await find('reference', o.id);
        if (!p) result = 'unknown';
        else if (!['created', 'expired'].includes(p.state)) result = 'already';
        else if (event.type === 'checkout.session.expired') { result = 'expired'; await c.query("UPDATE purchases SET state='expired',closed_at=$2 WHERE id=$1", [p.id, this.now()]); }
        else if (event.type === 'checkout.session.async_payment_failed') { result = 'failed'; await c.query("UPDATE purchases SET state='failed',closed_at=$2 WHERE id=$1", [p.id, this.now()]); }
        else if (!['checkout.session.completed', 'checkout.session.async_payment_succeeded'].includes(event.type)) result = 'ignored';
        else if (o.payment_status !== 'paid') { result = 'pending'; await c.query('UPDATE purchases SET expires_at=NULL WHERE id=$1', [p.id]); }
        else if (o.amount_total !== p.price_cents || o.currency !== 'eur' || o.metadata?.purchase !== p.id) {
          result = 'mismatch';
          await c.query("UPDATE purchases SET payment=$2,last_error='Montant ou commande différents' WHERE id=$1", [p.id, o.payment_intent]);
          await this.flag(c, p, 'mismatch', 'Montant payé différent de la commande.');
        } else result = await this.settle(c, p, { payment: o.payment_intent, country: o.customer_details?.address?.country, test: this.stripe.test });
      } else if (['charge.refunded', 'charge.dispute.created', 'charge.dispute.closed', 'refund.failed', 'charge.refund.updated'].includes(event.type) && o.payment_intent) {
        p = await find('payment', o.payment_intent);
        if (!p) result = 'unknown';
        else if (event.type === 'charge.dispute.created') { result = 'disputed'; await this.claim(c, p, 'disputed'); }
        else if (event.type === 'charge.dispute.closed') { result = 'closed'; await this.flag(c, p, 'dispute_closed', `Litige clos : ${o.status === 'won' ? 'gagné' : o.status === 'lost' ? 'perdu' : o.status}.`); }
        else if (event.type === 'charge.refunded') {
          if (p.refund_cents != null) result = 'known';   // remboursement demandé d'ici
          else { result = 'refunded'; await this.claim(c, p, 'refunded', Math.min(o.amount_refunded, p.price_cents)); }
        } else if (o.status === 'failed') { result = 'refund_failed'; await this.flag(c, p, 'refund_failed', 'Le remboursement a échoué chez Stripe. À refaire à la main.'); }
      }
      await c.query("UPDATE payment_events SET outcome=$2,purchase_id=$3 WHERE channel='stripe' AND id=$1", [event.id, result, p?.id ?? null]);
      return result;
    });
    this.wake();
    return outcome;
  }
  claim(c, p, claim, cents = null) {
    return c.query('UPDATE purchases SET claim=$2,refund_cents=coalesce(refund_cents,$3),next_try=$4,attempts=0 WHERE id=$1 AND state<>$2', [p.id, claim, cents, this.now()]);
  }

  /** Achat Google Play présenté par le jeu, ou relu tant qu'il est en attente. */
  async googlePurchase(purchaseToken, account = null) {
    if (typeof purchaseToken !== 'string' || purchaseToken.length < 10 || purchaseToken.length > 1000) refuse(400, 'bad_token', 'Achat illisible.');
    if (this.google.problem) refuse(403, 'sales_closed', 'Les achats ne sont pas ouverts.');
    let g;
    try { g = await this.google.purchase(purchaseToken); }
    catch (e) {
      await this.failure('google', e.message);
      refuse([400, 404, 410].includes(e.status) ? 404 : 502, 'purchase_unverified', 'Achat non vérifié auprès de Google Play.');
    }
    const state = await tx(this.pool, async (c) => {
      const { rows: [p] } = await c.query("SELECT * FROM purchases WHERE channel='google' AND id::text=$1 FOR UPDATE", [String(g.purchase ?? '')]);
      if (!p || (account && p.account_id !== account.accountId) || p.offer_id !== g.product || g.lines !== 1 || g.quantity !== 1 || (p.reference && p.reference !== purchaseToken)) return null;
      if (!['created', 'expired'].includes(p.state)) return p.state;
      if (g.state === 'CANCELLED') { await c.query("UPDATE purchases SET state='failed',closed_at=$2 WHERE id=$1", [p.id, this.now()]); return 'failed'; }
      await c.query('UPDATE purchases SET reference=$2,expires_at=NULL,next_try=$3 WHERE id=$1', [p.id, purchaseToken, new Date(+this.now() + 5 * MINUTE)]);
      if (g.state !== 'PURCHASED') return 'pending';
      return this.settle(c, p, { payment: g.order, country: g.country, test: g.test });
    });
    if (state === null) { await this.failure('google', 'Achat sans commande correspondante'); refuse(409, 'purchase_unknown', 'Cet achat ne correspond à aucune commande de ce compte.'); }
    this.wake();
    return { state };
  }

  // --- Livraison, retraits et remboursements : repris jusqu'au bout -----------------------------------------

  wake() { if (!this.stopped) setImmediate(() => this.work()); }
  work() {
    if (this.running) { this.again = true; return this.running; }
    if (this.stopped || this.world.stopped || this.world.recovering || !this.world.link.up) return;
    this.running = this.pass().catch((e) => this.log('paiement', e.message)).finally(() => { this.running = null; if (this.again) { this.again = false; this.wake(); } });
    return this.running;
  }
  async pass() {
    const { rows } = await this.pool.query(`SELECT id,state,claim FROM purchases WHERE world_id=$1 AND (next_try IS NULL OR next_try<=$2)
      AND (claim IS NOT NULL OR state='paid' OR (state='refunding' AND NOT refund_manual)
        OR (channel='google' AND ((state='created' AND reference IS NOT NULL) OR (consumed_at IS NULL AND payment IS NOT NULL AND (state='credited' OR blocked IS NOT NULL)))))
      ORDER BY created_at LIMIT 50`, [this.world.worldId, this.now()]);
    for (const row of rows) {
      if (this.stopped) return;
      try {
        const p = (await this.pool.query('SELECT * FROM purchases WHERE id=$1', [row.id])).rows[0];
        if (p.claim) await this.revoke(p.id);
        else if (p.state === 'paid') await this.deliver(p.id);
        else if (p.state === 'refunding') await this.payBack(p);
        else if (p.state === 'created') await this.googlePurchase(p.reference);
        if (p.channel === 'google') await this.consume(p.id);
      } catch (e) {
        await this.pool.query('UPDATE purchases SET attempts=attempts+1,last_error=$2,next_try=$3::timestamptz + interval \'1 minute\' * least(60, power(2, least(attempts,6))) WHERE id=$1', [row.id, String(e.message).slice(0, 300), this.now()]);
        this.log('paiement', `${row.id} · ${e.message}`);
      }
    }
    if (!this.google.problem && +this.now() - this.voidedAt >= 3600000) await this.readVoided();
  }
  notice(p, title, body) { return { type: 'AdminNotice', holding_id: p.holding_id, payload: { title, body, reference: p.id } }; }
  mail(c, p, subject, body) {
    return c.query(`INSERT INTO service_mails(account_id,address,subject,body,created_at,send_due)
      SELECT account_id,address,$2,$3,$4,$4 FROM account_emails WHERE account_id=$1 AND confirmed`, [p.account_id, subject, body, this.now()]);
  }

  async deliver(id) {
    const context = await this.legalContext();
    await this.world.mutex.run(async () => {
      const { rows: [p] } = await this.pool.query("SELECT * FROM purchases WHERE id=$1 AND state='paid' AND claim IS NULL", [id]);
      if (!p) return;
      const entry = { category: 'purchase', item: p.id, version: 1, value: { offer: p.offer } };
      try {
        await execute(this.world, { entry, holding_id: p.holding_id }, p.id, async (c, result) => {
          const done = await c.query("UPDATE purchases SET state='credited',credited_at=$2,receipt=$3,blocked=NULL,attempts=0,next_try=NULL,last_error=NULL WHERE id=$1 AND state='paid' AND claim IS NULL", [p.id, this.now(), result.receipt]);
          if (!done.rowCount) refuse(409, 'credited', 'Achat déjà livré.');
          await this.mail(c, p, `Empire World · Confirmation de ton achat « ${p.offer.name} »`, this.confirmation(p, context));
        }, [this.notice(p, 'Achat livré', `${p.offer.name} : ${describeOffer(p.offer)}. Merci !`)], { holding: p.holding_id, purchase: p.id, credit: p.tokens });
      } catch (e) {
        if (!WAITING[e.message]) throw e;
        if (!p.blocked) {
          await execute(this.world, { entry: { category: 'news', item: p.id, version: 1, value: {} }, holding_id: p.holding_id }, p.id,
            (c) => c.query('UPDATE purchases SET blocked=$2 WHERE id=$1', [p.id, e.message]), [this.notice(p, 'Achat en attente', `${p.offer.name} est payé. ${WAITING[e.message]} Il sera livré automatiquement.`)]);
        }
        await this.pool.query('UPDATE purchases SET next_try=$2 WHERE id=$1', [p.id, new Date(+this.now() + MINUTE)]);
      }
    });
  }
  confirmation(p, context) {
    const version = termsVersion(this.world), v = legalOf(this.world);
    return [
      'Merci pour ton achat dans Empire World.',
      `Offre : ${p.offer.name}\nContenu : ${describeOffer(p.offer)}\nPrix payé : ${euros(p.price_cents)} TTC${v.vat ? ` (${v.vat})` : ''}\nDate : ${p.paid_at.toLocaleString('fr-FR', { timeZone: ZONE })}\nRéférence : ${p.id}\nPaiement : ${p.channel === 'google' ? 'Google Play' : 'Stripe'}${p.test ? ' (essai, sans argent réel)' : ''}`,
      `Vendeur : ${v.publisher ?? ''}\n${v.address ?? ''}\n${v.email ?? ''}`,
      `Le ${p.immediate_at.toLocaleString('fr-FR', { timeZone: ZONE })}, tu as demandé la livraison immédiate. Tu gardes ton droit de rétractation jusqu’au ${withdrawalEnd(p.paid_at).toLocaleString('fr-FR', { timeZone: ZONE })} : les jetons non utilisés sont remboursés au prorata.\nPour te rétracter : Boutique › Mes achats, ou ${new URL('/v1/account/ui/?action=achats', this.config.publicOrigin).href}`,
      legalText('cgv', legalSections('cgv', context), version),
    ].join('\n\n');
  }

  /** Remboursement ou litige décidé par le prestataire : reprendre les jetons restants de cet achat, et eux seuls. */
  async revoke(id) {
    await this.world.mutex.run(async () => {
      const { rows: [p] } = await this.pool.query('SELECT * FROM purchases WHERE id=$1 AND claim IS NOT NULL', [id]);
      if (!p) return;
      const left = await purchaseLeft(this.pool, p.id), used = p.credited_at ? p.tokens - left : 0;
      const what = p.claim === 'disputed' ? 'Litige' : 'Remboursement';
      await this.take(p, left, async (c) => {
        const done = await c.query('UPDATE purchases SET state=claim,claim=NULL,refund_tokens=coalesce(refund_tokens,$2),refund_at=coalesce(refund_at,$3),closed_at=$3,attempts=0,next_try=NULL,last_error=NULL WHERE id=$1 AND claim=$4', [p.id, left, this.now(), p.claim]);
        if (!done.rowCount) refuse(409, 'claimed', 'Déjà traité.');
        await this.flag(c, p, p.claim, `${what} ${p.channel === 'google' ? 'Google Play' : 'Stripe'} · ${p.offer.name} · ${left} jeton(s) repris, ${used} déjà utilisé(s).`);
      }, `${what} de ${p.offer.name} : ${left} jeton(s) de cet achat ont été retirés.`);
    });
  }
  /** Retire `left` jetons du lot de cet achat, avec l'écriture `save` dans la même transaction. */
  take(p, left, save, message) {
    if (!left) return tx(this.pool, save);
    return execute(this.world, { entry: { category: 'revoke', item: p.id, version: 1, value: { tokens: left } }, holding_id: p.holding_id }, p.id, save,
      [this.notice(p, 'Achat remboursé', message)], { holding: p.holding_id, purchase: p.id, revoke: left });
  }

  /** Rétractation du joueur, ou remboursement décidé dans l'administration (`by` et `cents`). */
  async refund(id, { account = null, by = null, cents = null, note = null, save = null }) {
    if (typeof id !== 'string' || !/^[a-f0-9-]{36}$/.test(id)) refuse(400, 'bad_purchase', 'Achat inconnu.');
    const out = await this.world.mutex.run(async () => {
      const now = this.now();
      const { rows: [p] } = await this.pool.query('SELECT * FROM purchases WHERE id=$1 AND world_id=$2 AND claim IS NULL AND ($3::bigint IS NULL OR account_id=$3)', [id, this.world.worldId, account]);
      if (!p) refuse(404, 'bad_purchase', 'Achat inconnu dans ce monde.');
      const done = p.credited_at !== null;
      if (!(by ? ['paid', 'credited', 'refund_requested'] : ['paid', 'credited']).includes(p.state)) refuse(409, 'refund_closed', 'Cet achat est déjà remboursé ou en cours de remboursement.');
      if (!by && now >= withdrawalEnd(p.paid_at)) refuse(409, 'withdrawal_over', `Le délai de ${WITHDRAWAL_DAYS} jours est passé.`);
      const left = done ? await purchaseLeft(this.pool, p.id) : 0;
      if (!by && done && !tokensOnly(p.offer)) {
        // Un lot mixte n'a pas de prix par jeton : la demande est reçue, l'éditeur fixe le montant.
        await tx(this.pool, async (c) => {
          await c.query("UPDATE purchases SET state='refund_requested',refund_reason='withdrawal',refund_at=$2 WHERE id=$1 AND state='credited'", [p.id, now]);
          await this.mail(c, p, 'Empire World · Demande de rétractation reçue', `Ta demande de rétractation du ${now.toLocaleString('fr-FR', { timeZone: ZONE })} est bien reçue.\n\nAchat : ${p.offer.name} · ${euros(p.price_cents)}\nRéférence : ${p.id}\n\nTu recevras une réponse au plus tard sous 14 jours.`);
        });
        return { state: 'refund_requested' };
      }
      const share = !done ? p.price_cents : p.tokens ? Math.round((p.price_cents * left) / p.tokens) : 0;
      const amount = cents ?? share;
      if (!Number.isSafeInteger(amount) || amount < (by ? 0 : 1) || amount > p.price_cents) refuse(409, 'tokens_used', by ? 'Montant hors limites.' : 'Tous les jetons de cet achat ont été utilisés : il n’y a rien à rembourser.');
      const manual = p.channel === 'google' && amount > 0 && amount < p.price_cents;
      await this.take(p, left, async (c) => {
        const ok = await c.query(`UPDATE purchases SET state=$2,refund_cents=$3,refund_tokens=$4,refund_reason=$5,refund_manual=$6,refund_at=$7,closed_at=CASE WHEN $2='refunded' THEN $7::timestamptz END,
          attempts=0,next_try=$7,last_error=NULL WHERE id=$1 AND state=$8 AND claim IS NULL`, [p.id, amount ? 'refunding' : 'refunded', amount, left, by ? 'admin' : 'withdrawal', manual, now, p.state]);
        if (!ok.rowCount) refuse(409, 'refund_closed', 'Cet achat a changé. Recharge la page.');
        await this.mail(c, p, `Empire World · ${by ? 'Remboursement' : 'Rétractation'} de « ${p.offer.name} »`, [
          by ? `L’éditeur a décidé un remboursement.${note ? ` ${note}` : ''}` : `Ta rétractation du ${now.toLocaleString('fr-FR', { timeZone: ZONE })} est bien reçue.`,
          `Achat : ${p.offer.name} · ${euros(p.price_cents)}\nRéférence : ${p.id}\nJetons repris : ${left}${p.tokens ? ` sur ${p.tokens}` : ''}\nMontant remboursé : ${euros(amount)}`,
          'Le remboursement est fait par le même moyen de paiement, sous 14 jours au plus.'].join('\n\n'));
        if (save) await save(c, p, { amount, left });
      }, `${p.offer.name} : ${left} jeton(s) retiré(s), ${euros(amount)} remboursés.`);
      return { state: amount ? 'refunding' : 'refunded', refund_cents: amount, tokens: left, manual };
    });
    this.wake(); this.auth.wakeMailer?.();
    return out;
  }
  async payBack(p) {
    if (p.channel === 'stripe') await this.stripe.refund({ id: p.id, payment: p.payment, cents: p.refund_cents, retry: p.attempts > 0 });
    else await this.google.refund(p.payment);
    await this.refunded(this.pool, p);
  }
  refunded(c, p) {
    return c.query("UPDATE purchases SET state='refunded',closed_at=$2,attempts=0,next_try=NULL,last_error=NULL WHERE id=$1 AND state='refunding'", [p.id, this.now()]);
  }
  async consume(id) {
    const { rows: [p] } = await this.pool.query("SELECT * FROM purchases WHERE id=$1 AND consumed_at IS NULL AND (state='credited' OR blocked IS NOT NULL)", [id]);
    if (!p) return;
    await this.google.consume(p.offer_id, p.reference);
    await this.pool.query('UPDATE purchases SET consumed_at=$2 WHERE id=$1', [id, this.now()]);
  }
  async readVoided() {
    for (const v of await this.google.voided(new Date(+this.now() - 29 * 86400000))) await tx(this.pool, async (c) => {
      const { rows: [p] } = await c.query("SELECT * FROM purchases WHERE channel='google' AND reference=$1 FOR UPDATE", [v.token]);
      if (p && p.refund_cents === null && !['refunded', 'disputed'].includes(p.state)) await this.claim(c, p, v.disputed ? 'disputed' : 'refunded', p.price_cents);
    });
    this.voidedAt = +this.now();
  }

  async history(accountId) {
    const { rows } = await this.pool.query(`SELECT p.*, l.left_qty FROM purchases p LEFT JOIN token_lots l ON l.purchase_id=p.id
      WHERE p.account_id=$1 AND p.state NOT IN ('expired','failed') AND (p.state<>'created' OR p.reference IS NOT NULL) ORDER BY p.created_at DESC LIMIT 200`, [accountId]);
    return rows.map((p) => {
      const open = p.world_id === this.world.worldId && ['paid', 'credited'].includes(p.state) && !p.claim && this.now() < withdrawalEnd(p.paid_at);
      const share = !p.credited_at ? p.price_cents : p.tokens ? Math.round((p.price_cents * (p.left_qty ?? 0)) / p.tokens) : 0;
      return { id: p.id, name: p.offer.name, content: describeOffer(p.offer), price_cents: p.price_cents, at: (p.paid_at ?? p.created_at).toISOString(), channel: p.channel, test: p.test, state: p.state, blocked: p.blocked,
        tokens: p.tokens, tokens_left: p.left_qty ?? 0, refund_cents: p.refund_cents, until: p.paid_at ? withdrawalEnd(p.paid_at).toISOString() : null,
        withdraw: !open ? 'closed' : !p.credited_at || tokensOnly(p.offer) ? (share > 0 ? 'auto' : 'used') : 'request', withdraw_cents: open && (!p.credited_at || tokensOnly(p.offer)) ? share : null };
    });
  }
}
export { REASONS };
