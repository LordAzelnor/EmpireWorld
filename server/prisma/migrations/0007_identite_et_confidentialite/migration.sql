-- Les comptes existants démarrent leur délai à leur prochaine présentation authentifiée.
ALTER TABLE accounts ADD COLUMN verification_started_at timestamptz,
    ADD COLUMN verification_due_at timestamptz,
    ADD COLUMN marketing boolean NOT NULL DEFAULT false,
    ADD COLUMN marketing_changed_at timestamptz,
    ADD COLUMN marketing_version text,
    ADD COLUMN unsubscribe_key uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    ADD COLUMN last_email_request timestamptz;
ALTER TABLE holdings ADD COLUMN registration_name text NOT NULL DEFAULT '',
    ADD COLUMN logo_png bytea CHECK (octet_length(logo_png) <= 98304);
-- L'unicité couvre les adresses actives ET les nouvelles adresses en attente.
CREATE TABLE account_emails (
    address text PRIMARY KEY CHECK (address = lower(address)),
    account_id bigint NOT NULL REFERENCES accounts ON DELETE CASCADE,
    confirmed boolean NOT NULL DEFAULT false,
    token_hash bytea UNIQUE,
    token_expires_at timestamptz,
    send_due timestamptz,
    attempts integer NOT NULL DEFAULT 0,
    UNIQUE(account_id,confirmed)
);
CREATE INDEX account_emails_delivery ON account_emails(send_due) WHERE send_due IS NOT NULL;
CREATE TABLE marketing_choices (
    id bigserial PRIMARY KEY, account_id bigint NOT NULL REFERENCES accounts ON DELETE CASCADE,
    agreed boolean NOT NULL, changed_at timestamptz NOT NULL, wording_version text NOT NULL
);
CREATE TABLE privacy_requests (
    id bigserial PRIMARY KEY, account_id bigint REFERENCES accounts ON DELETE SET NULL,
    kind text NOT NULL CHECK (kind IN ('access','rectification','erasure')),
    details text NOT NULL DEFAULT '' CHECK (length(details)<=1500),
    created_at timestamptz NOT NULL DEFAULT now(), completed_at timestamptz
);
CREATE UNIQUE INDEX privacy_request_open ON privacy_requests(account_id,kind) WHERE completed_at IS NULL;
-- Échange entre le formulaire du navigateur et le client Godot (Web ou application native).
CREATE TABLE account_forms (
    launch_hash bytea PRIMARY KEY, poll_hash bytea UNIQUE NOT NULL,
    world_id integer NOT NULL REFERENCES worlds, mode text NOT NULL CHECK(mode IN ('register','settings','verify')),
    session_id bigint REFERENCES sessions ON DELETE CASCADE, result_id bigint REFERENCES accounts ON DELETE CASCADE,
    finished boolean NOT NULL DEFAULT false, signed_out boolean NOT NULL DEFAULT false, expires_at timestamptz NOT NULL
);
CREATE INDEX account_forms_expiry ON account_forms(expires_at);
