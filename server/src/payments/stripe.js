// Stripe Checkout par son API HTTPS, sans SDK. La clé reste sur le serveur.
import crypto from 'node:crypto';

export class ProviderError extends Error {
  constructor(message, status = 0) { super(message); this.status = status; }
}
const API_VERSION = '2024-06-20';
const TOLERANCE_MS = 300000;

/** Objet imbriqué -> champs « a[b][0][c] » attendus par l'API. */
function encode(value, prefix = '', out = new URLSearchParams()) {
  for (const [key, v] of Object.entries(value)) {
    if (v === undefined || v === null) continue;
    const name = prefix ? `${prefix}[${key}]` : key;
    if (typeof v === 'object') encode(v, name, out);
    else out.append(name, String(v));
  }
  return out;
}

export function stripeClient({ live, stripeKey, stripeWebhook, stripeApi = 'https://api.stripe.com' }) {
  const mode = /^(?:sk|rk)_(test|live)_/.exec(stripeKey ?? '')?.[1];
  // Une clé réelle hors production, ou une clé de test en production (jetons gratuits), ferme la vente.
  const problem = !stripeKey ? 'Clé Stripe absente.' : !mode ? 'Clé Stripe illisible.' :
    !stripeWebhook ? 'Secret du webhook Stripe absent.' :
    (mode === 'live') !== live ? (live ? 'Clé Stripe de test sur un serveur de production.' : 'Clé Stripe réelle sur un serveur de test.') : '';

  async function call(method, path, body, idempotency) {
    let res;
    try {
      res = await fetch(stripeApi + path, {
        method, signal: AbortSignal.timeout(15000),
        headers: { Authorization: `Bearer ${stripeKey}`, 'Stripe-Version': API_VERSION,
          ...(body ? { 'Content-Type': 'application/x-www-form-urlencoded' } : {}), ...(idempotency ? { 'Idempotency-Key': idempotency } : {}) },
        body: body ? encode(body) : undefined,
      });
    } catch { throw new ProviderError('Stripe injoignable'); }
    const json = await res.json().catch(() => ({}));
    if (!res.ok) throw new ProviderError(`Stripe ${res.status} · ${json.error?.code ?? json.error?.type ?? 'erreur'}`, res.status);
    return json;
  }

  return {
    problem, test: mode === 'test',
    createSession({ id, offer, description, email, successUrl, cancelUrl, expiresAt }) {
      return call('POST', '/v1/checkout/sessions', {
        mode: 'payment', locale: 'fr', submit_type: 'pay', billing_address_collection: 'required',
        client_reference_id: id, customer_email: email, success_url: successUrl, cancel_url: cancelUrl,
        expires_at: Math.floor(+expiresAt / 1000), metadata: { purchase: id },
        payment_intent_data: { description: `Empire World · ${offer.name}`, metadata: { purchase: id } },
        line_items: [{ quantity: 1, price_data: { currency: 'eur', unit_amount: offer.price, product_data: { name: offer.name, description } } }],
      }, `checkout-${id}`);
    },
    expireSession: (reference) => call('POST', `/v1/checkout/sessions/${encodeURIComponent(reference)}/expire`, {}),
    /** Remboursement unique par achat, même repris après l'expiration de la clé d'idempotence de Stripe. */
    async refund({ id, payment, cents, retry }) {
      if (retry) {
        const { data = [] } = await call('GET', `/v1/refunds?limit=100&payment_intent=${encodeURIComponent(payment)}`);
        if (data.some((r) => r.metadata?.purchase === id && !['failed', 'canceled'].includes(r.status))) return;
      }
      await call('POST', '/v1/refunds', { payment_intent: payment, amount: cents, reason: 'requested_by_customer', metadata: { purchase: id } }, `refund-${id}`);
    },
    /** Notification signée : le corps brut, l'horodatage et le secret doivent concorder. */
    verify(raw, header, now) {
      const parts = String(header ?? '').split(',').map((x) => x.trim().split('='));
      const at = parts.find(([k]) => k === 't')?.[1];
      if (!/^\d{1,12}$/.test(at ?? '') || Math.abs(+now - Number(at) * 1000) > TOLERANCE_MS) throw new ProviderError('Horodatage du webhook refusé');
      const expected = crypto.createHmac('sha256', stripeWebhook).update(`${at}.`).update(raw).digest();
      const valid = parts.some(([k, v]) => k === 'v1' && /^[a-f0-9]{64}$/.test(v ?? '') && crypto.timingSafeEqual(Buffer.from(v, 'hex'), expected));
      if (!valid) throw new ProviderError('Signature du webhook refusée');
      const event = JSON.parse(raw.toString('utf8'));
      if (event.livemode !== (mode === 'live')) throw new ProviderError('Webhook d’un autre mode');
      return event;
    },
  };
}
