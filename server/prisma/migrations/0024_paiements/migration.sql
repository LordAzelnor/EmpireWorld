-- EW-070 · Achats en euros et provenance des Jetons d'Empire. Ajouts seulement.
CREATE TABLE purchases (
 id uuid PRIMARY KEY,
 account_id bigint NOT NULL REFERENCES accounts,
 world_id integer NOT NULL REFERENCES worlds,
 holding_id bigint NOT NULL,
 channel text NOT NULL CHECK (channel IN ('stripe','google')),
 test boolean NOT NULL,
 offer_id text NOT NULL,
 offer jsonb NOT NULL,                 -- nom, prix et contenu vendus, figés à la commande
 once boolean NOT NULL,
 price_cents bigint NOT NULL CHECK (price_cents > 0),
 tokens bigint NOT NULL CHECK (tokens >= 0),
 state text NOT NULL CHECK (state IN ('created','expired','failed','paid','credited','refund_requested','refunding','refunded','disputed')),
 claim text CHECK (claim IN ('refunded','disputed')),   -- décision du prestataire, à appliquer en jeu
 reference text,                       -- session Stripe ou jeton d'achat Google Play
 payment text,                         -- paiement Stripe ou commande Google Play
 country text,
 terms_version text NOT NULL,
 immediate_at timestamptz NOT NULL,    -- livraison immédiate demandée par le joueur
 created_at timestamptz NOT NULL,
 expires_at timestamptz,
 paid_at timestamptz,
 credited_at timestamptz,
 consumed_at timestamptz,              -- Google Play : achat consommé
 closed_at timestamptz,
 receipt jsonb,
 blocked text,
 refund_cents bigint CHECK (refund_cents BETWEEN 0 AND price_cents),
 refund_tokens bigint,
 refund_reason text,
 refund_manual boolean NOT NULL DEFAULT false,
 refund_at timestamptz,
 attempts integer NOT NULL DEFAULT 0,
 next_try timestamptz,
 last_error text,
 FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id)
);
CREATE UNIQUE INDEX purchases_reference ON purchases(channel, reference) WHERE reference IS NOT NULL;
CREATE INDEX purchases_account ON purchases(account_id, created_at DESC);
CREATE INDEX purchases_payment ON purchases(payment) WHERE payment IS NOT NULL;
CREATE INDEX purchases_work ON purchases(world_id, state) WHERE state IN ('created','paid','refunding') OR claim IS NOT NULL OR (channel='google' AND consumed_at IS NULL);

-- Chaque lot de jetons garde sa provenance. Les plus anciens sont dépensés d'abord.
CREATE TABLE token_lots (
 id bigserial PRIMARY KEY,
 world_id integer NOT NULL,
 holding_id bigint NOT NULL,
 source text NOT NULL CHECK (source IN ('opening','gift','purchase')),
 purchase_id uuid UNIQUE REFERENCES purchases,
 qty bigint NOT NULL CHECK (qty > 0),
 left_qty bigint NOT NULL CHECK (left_qty BETWEEN 0 AND qty),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK ((source = 'purchase') = (purchase_id IS NOT NULL)),
 FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id)
);
CREATE INDEX token_lots_open ON token_lots(world_id, holding_id, id) WHERE left_qty > 0;
INSERT INTO token_lots (world_id, holding_id, source, qty, left_qty)
 SELECT world_id, id, 'opening', (extra->>'empire_tokens')::bigint, (extra->>'empire_tokens')::bigint
 FROM holdings WHERE COALESCE((extra->>'empire_tokens')::bigint, 0) > 0 ORDER BY world_id, id;

-- Achats désactivés tant que le joueur ne les a pas activés lui-même.
CREATE TABLE purchase_settings (
 account_id bigint PRIMARY KEY REFERENCES accounts ON DELETE CASCADE,
 enabled boolean NOT NULL DEFAULT false,
 adult_at timestamptz,
 cap_cents bigint CHECK (cap_cents > 0),
 next_cap_cents bigint CHECK (next_cap_cents > 0),
 next_cap_from timestamptz,
 changed_at timestamptz NOT NULL,
 CHECK (NOT enabled OR (adult_at IS NOT NULL AND cap_cents IS NOT NULL))
);
-- Une notification est traitée une fois, même reçue dix fois.
CREATE TABLE payment_events (
 channel text NOT NULL,
 id text NOT NULL,
 kind text NOT NULL,
 purchase_id uuid REFERENCES purchases,
 received_at timestamptz NOT NULL,
 outcome text NOT NULL,
 PRIMARY KEY (channel, id)
);
CREATE INDEX payment_events_recent ON payment_events(received_at DESC);
CREATE TABLE payment_failures (
 id bigserial PRIMARY KEY, channel text NOT NULL, reason text NOT NULL, at timestamptz NOT NULL
);
CREATE INDEX payment_failures_recent ON payment_failures(at DESC);
-- Comptes à examiner dans l'administration : remboursement ou litige venu du prestataire.
CREATE TABLE account_flags (
 id bigserial PRIMARY KEY,
 account_id bigint NOT NULL REFERENCES accounts,
 kind text NOT NULL,
 detail text NOT NULL,
 purchase_id uuid REFERENCES purchases,
 at timestamptz NOT NULL,
 resolved_at timestamptz,
 resolved_by bigint REFERENCES accounts,
 resolution text
);
CREATE INDEX account_flags_open ON account_flags(account_id) WHERE resolved_at IS NULL;
-- E-mails de service liés au compte (achat, rétractation, demande). Le relais les reprend jusqu'à la remise.
CREATE TABLE service_mails (
 id bigserial PRIMARY KEY,
 account_id bigint REFERENCES accounts ON DELETE CASCADE,
 address text NOT NULL,
 subject text NOT NULL,
 body text NOT NULL,
 created_at timestamptz NOT NULL,
 send_due timestamptz,
 attempts integer NOT NULL DEFAULT 0,
 sent_at timestamptz
);
CREATE INDEX service_mails_due ON service_mails(send_due) WHERE send_due IS NOT NULL;
