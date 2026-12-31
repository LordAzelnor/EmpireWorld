// API Google Play Developer : vérifier un achat, le consommer, le rembourser, lire les achats annulés.
import crypto from 'node:crypto';
import { readFileSync } from 'node:fs';
import { ProviderError } from './stripe.js';

const SCOPE = 'https://www.googleapis.com/auth/androidpublisher';
const b64 = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value)).toString('base64url');

export function googleClient({ googleCredentials, googlePackage, googleApi = 'https://androidpublisher.googleapis.com', googleTokenUrl = 'https://oauth2.googleapis.com/token' }) {
  let account, problem = '';
  if (!googleCredentials || !googlePackage) problem = 'Compte de service ou identifiant de l’application Android absent.';
  else {
    try {
      account = typeof googleCredentials === 'object' ? googleCredentials : JSON.parse(readFileSync(googleCredentials, 'utf8'));
      crypto.createPrivateKey(account.private_key);
      if (!account.client_email) throw Error();
    } catch { problem = 'Fichier du compte de service Google illisible.'; }
  }
  let token = '', until = 0;

  async function bearer() {
    if (token && Date.now() < until) return token;
    const now = Math.floor(Date.now() / 1000);
    const unsigned = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({ iss: account.client_email, scope: SCOPE, aud: googleTokenUrl, iat: now, exp: now + 3600 })}`;
    const signature = crypto.sign('RSA-SHA256', Buffer.from(unsigned), account.private_key).toString('base64url');
    const res = await fetch(googleTokenUrl, { method: 'POST', signal: AbortSignal.timeout(15000),
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${unsigned}.${signature}` }) });
    const json = await res.json().catch(() => ({}));
    if (!res.ok || !json.access_token) throw new ProviderError('Accès Google refusé', res.status);
    token = json.access_token; until = Date.now() + Math.max(60, Number(json.expires_in ?? 3600) - 120) * 1000;
    return token;
  }
  async function call(method, path) {
    let res;
    try {
      res = await fetch(`${googleApi}/androidpublisher/v3/applications/${encodeURIComponent(googlePackage)}/${path}`,
        { method, signal: AbortSignal.timeout(15000), headers: { Authorization: `Bearer ${await bearer()}` } });
    } catch (e) { throw e instanceof ProviderError ? e : new ProviderError('Google Play injoignable'); }
    if (res.status === 401) token = '';
    if (!res.ok) throw new ProviderError(`Google Play ${res.status}`, res.status);
    return res.json().catch(() => ({}));
  }
  return {
    problem,
    async purchase(purchaseToken) {
      const r = await call('GET', `purchases/productsv2/tokens/${encodeURIComponent(purchaseToken)}`);
      const line = r.productLineItem?.[0];
      return { state: r.purchaseStateContext?.purchaseState, product: line?.productId, lines: r.productLineItem?.length ?? 0,
        quantity: line?.productOfferDetails?.quantity ?? 1, order: r.orderId, purchase: r.obfuscatedExternalProfileId,
        country: r.regionCode, test: Boolean(r.testPurchaseContext) };
    },
    consume: (product, purchaseToken) => call('POST', `purchases/products/${encodeURIComponent(product)}/tokens/${encodeURIComponent(purchaseToken)}:consume`),
    /** Remboursement intégral seulement : Google n'expose aucun montant partiel par son API. */
    refund: (order) => call('POST', `orders/${encodeURIComponent(order)}:refund?revoke=true`),
    async voided(since) {
      const list = [];
      let next = '';
      do {
        const page = await call('GET', `purchases/voidedpurchases?type=0&maxResults=1000&startTime=${+since}${next ? `&token=${encodeURIComponent(next)}` : ''}`);
        list.push(...(page.voidedPurchases ?? []));
        next = page.tokenPagination?.nextPageToken ?? '';
      } while (next);
      return list.map((v) => ({ token: v.purchaseToken, disputed: v.voidedReason === 7 }));
    },
  };
}
