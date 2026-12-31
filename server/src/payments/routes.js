// Routes de la boutique en euros. Le compte vient toujours de la session, le prix toujours du serveur.
import express from 'express';
import { DOCUMENTS, legalPage, legalSections, published, termsVersion } from '../legal.js';
import { HttpError } from '../world.js';

/** À poser avant la lecture JSON : la signature de Stripe porte sur le corps brut. */
export function attachWebhook(app, payments) {
  app.post('/v1/stripe/webhook', express.raw({ type: () => true, limit: '256kb' }), async (req, res) => {
    const raw = Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0);
    res.json({ received: true, outcome: await payments.stripeEvent(raw, req.headers['stripe-signature']) });
  });
}

export function attachShop(app, { payments, world, needAuth, needGame }) {
  const calm = (req, _res, next) => { world.checkRate(req.account.accountId); next(); };
  app.get('/v1/shop', needGame, async (req, res) => res.json(await payments.view(req.account)));
  app.post('/v1/shop/settings', needGame, calm, async (req, res) => res.json(await payments.configure(req.account, req.body)));
  app.post('/v1/shop/checkout', needGame, calm, async (req, res) => res.status(201).json(await payments.checkout(req.account, req.body)));
  app.post('/v1/shop/google/start', needGame, calm, async (req, res) => res.status(201).json({ id: (await payments.order(req.account, req.body, 'google')).id }));
  app.post('/v1/shop/google/confirm', needAuth, calm, async (req, res) => res.json(await payments.googlePurchase(req.body?.token, req.account)));
  // Consulter ses achats et se rétracter restent possibles même suspendu ou sans adresse confirmée.
  app.get('/v1/shop/purchases', needAuth, async (req, res) => res.json({ purchases: await payments.history(req.account.accountId) }));
  app.post('/v1/shop/withdraw', needAuth, calm, async (req, res) => res.json(await payments.refund(req.body?.id, { account: req.account.accountId })));

  app.get('/v1/legal/:doc', async (req, res) => {
    const id = req.params.doc;
    if (!Object.hasOwn(DOCUMENTS, id)) throw new HttpError(404, 'not_found', 'Texte introuvable.');
    res.set({ 'Content-Security-Policy': "default-src 'none'; style-src 'self'; base-uri 'none'; frame-ancestors 'self'", 'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff' });
    res.type('html').send(legalPage(id, legalSections(id, await payments.legalContext()), termsVersion(world), !published(world)));
  });
}
