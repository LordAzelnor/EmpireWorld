// Faux Stripe et faux Google Play : mêmes routes, mêmes signatures, aucun appel vers l'extérieur.
import crypto from 'node:crypto';
import http from 'node:http';

export async function providers(t) {
  const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
  const p = { calls: [], sessions: new Map(), refunds: [], google: new Map(), consumed: [], ordersRefunded: [], voided: [], down: false };
  const server = http.createServer(async (req, res) => {
    let body = '';
    for await (const part of req) body += part;
    const url = new URL(req.url, 'http://x'), form = Object.fromEntries(new URLSearchParams(body));
    p.calls.push({ method: req.method, path: url.pathname, form, key: req.headers['idempotency-key'], auth: req.headers.authorization });
    const send = (status, json) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(json)); };
    if (p.down) return send(503, { error: { code: 'down' } });
    if (url.pathname === '/token') return send(200, { access_token: 'jeton-google', expires_in: 3600 });
    if (url.pathname === '/v1/checkout/sessions') {
      const s = { id: 'cs_test_' + crypto.randomBytes(8).toString('hex'), url: 'https://checkout.example/pay', form };
      p.sessions.set(form['metadata[purchase]'], s);
      return send(200, s);
    }
    if (/^\/v1\/checkout\/sessions\/[^/]+\/expire$/.test(url.pathname)) return send(200, {});
    if (url.pathname === '/v1/refunds' && req.method === 'GET') return send(200, { data: p.refunds.filter((r) => r.payment_intent === url.searchParams.get('payment_intent')) });
    if (url.pathname === '/v1/refunds') {
      p.refunds.push({ payment_intent: form.payment_intent, amount: Number(form.amount), status: 'succeeded', metadata: { purchase: form['metadata[purchase]'] } });
      return send(200, p.refunds.at(-1));
    }
    const google = url.pathname.replace('/androidpublisher/v3/applications/app.test/', '');
    if (google.startsWith('purchases/productsv2/tokens/')) {
      const g = p.google.get(decodeURIComponent(google.split('/').pop()));
      return g ? send(200, g) : send(404, { error: { code: 404 } });
    }
    if (google.endsWith(':consume')) { p.consumed.push(google); return send(200, {}); }
    if (google.endsWith(':refund')) { p.ordersRefunded.push(decodeURIComponent(google.split('/')[1]).replace(':refund', '')); return send(200, {}); }
    if (google === 'purchases/voidedpurchases') return send(200, { voidedPurchases: p.voided });
    send(404, {});
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  p.secret = 'whsec_essai';
  p.config = { live: false, stripeKey: 'sk_test_essai', stripeWebhook: p.secret, stripeApi: base, googleApi: base, googleTokenUrl: `${base}/token`, googlePackage: 'app.test',
    googleCredentials: { client_email: 'service@app.test', private_key: privateKey } };
  /** Notification signée comme celles de Stripe. */
  p.event = (type, object, extra = {}) => ({ id: 'evt_' + crypto.randomBytes(8).toString('hex'), type, livemode: false, data: { object }, ...extra });
  p.paid = (id, country = 'FR', extra = {}) => {
    const s = p.sessions.get(id);
    return p.event('checkout.session.completed', { id: s.id, payment_status: 'paid', payment_intent: 'pi_' + id.slice(0, 8), amount_total: Number(s.form['line_items[0][price_data][unit_amount]']), currency: 'eur',
      metadata: { purchase: id }, customer_details: { address: { country } }, ...extra });
  };
  p.post = async (svc, event, now, secret = p.secret) => {
    const raw = JSON.stringify(event), at = Math.floor(now / 1000);
    const sign = crypto.createHmac('sha256', secret).update(`${at}.${raw}`).digest('hex');
    const res = await fetch(`${svc.base}/v1/stripe/webhook`, { method: 'POST', headers: { 'content-type': 'application/json', 'stripe-signature': `t=${at},v1=${sign}` }, body: raw });
    return { status: res.status, ...(await res.json()) };
  };
  p.play = (token, purchase, product, state = 'PURCHASED', extra = {}) => p.google.set(token, { orderId: 'GPA.' + token, regionCode: 'FR', obfuscatedExternalProfileId: purchase,
    purchaseStateContext: { purchaseState: state }, testPurchaseContext: { fopType: 'TEST' }, productLineItem: [{ productId: product, productOfferDetails: { quantity: 1 } }], ...extra });
  return p;
}

export const LEGAL = { publisher: 'Éditeur de test', status: 'Entreprise individuelle', address: '1 rue de l’Essai, 75000 Paris', siret: '000 000 000 00000', phone: '01 00 00 00 00', email: 'contact@example.test',
  director: 'Direction de test', vat: 'TVA non applicable, article 293 B du CGI', host: 'Hébergeur de test', mediator: 'Médiateur de test', processors: 'Relais de test', transfers: 'Aucun',
  keep_account: 'test', keep_messages: 'test', keep_logs: 'test', keep_backups: 'test', keep_purchases: 'test', keep_requests: 'test', published: true };
