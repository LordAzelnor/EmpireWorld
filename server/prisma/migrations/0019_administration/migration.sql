-- La propriété est globale. Les délégations et les données de jeu sont cloisonnées par monde.
CREATE INDEX admin_notices ON events(world_id,holding_id,seq DESC) WHERE kind='AdminNotice';
CREATE TABLE admin_members (
 account_id bigint PRIMARY KEY REFERENCES accounts(id), world_id integer REFERENCES worlds(id),
 role text NOT NULL CHECK (role IN ('owner','admin','moderator','animator')),
 status text NOT NULL CHECK (status IN ('invited','enroll','active','revoked')),
 permissions text[] NOT NULL DEFAULT '{}', limits jsonb NOT NULL DEFAULT '{}', approval boolean NOT NULL DEFAULT true,
 invite_hash bytea UNIQUE, expires_at timestamptz, otp bytea, last_step bigint NOT NULL DEFAULT -1,
 recovery bytea[] NOT NULL DEFAULT '{}', revision integer NOT NULL DEFAULT 1, last_seen timestamptz,
 CHECK ((role='owner') = (world_id IS NULL)), CHECK(role<>'owner' OR status IN ('enroll','active'))
);
CREATE UNIQUE INDEX admin_one_owner ON admin_members(role) WHERE role='owner';
CREATE TABLE admin_sessions (
 token bytea PRIMARY KEY, account_id bigint NOT NULL REFERENCES admin_members, world_id int NOT NULL REFERENCES worlds,
 revision int NOT NULL, csrf bytea NOT NULL, stage text NOT NULL CHECK(stage IN ('enroll','mfa','active')),
 created_at timestamptz NOT NULL, last_seen timestamptz NOT NULL, expires_at timestamptz NOT NULL, verified_at timestamptz,
 secret bytea, credential bytea NOT NULL
);
CREATE INDEX admin_session_account ON admin_sessions(account_id);
CREATE TABLE admin_log (
 id bigserial PRIMARY KEY, world_id integer REFERENCES worlds, author bigint REFERENCES accounts,
 reviewer bigint REFERENCES accounts, action text NOT NULL, target text NOT NULL, reason text NOT NULL,
 result text NOT NULL, reference text NOT NULL, at timestamptz NOT NULL, prior jsonb, effect jsonb
);
CREATE INDEX admin_log_world ON admin_log(world_id,at DESC);
CREATE TABLE admin_requests (
 id uuid PRIMARY KEY, world_id int NOT NULL REFERENCES worlds, author bigint NOT NULL REFERENCES admin_members,
 revision integer NOT NULL, payload jsonb NOT NULL, digest text NOT NULL, expires_at timestamptz NOT NULL,
 created_at timestamptz NOT NULL, state text NOT NULL DEFAULT 'pending', reviewer bigint REFERENCES accounts,
 decision text, result jsonb
);
CREATE INDEX admin_requests_world ON admin_requests(world_id,author,state);
CREATE TABLE admin_budgets (
 author bigint NOT NULL REFERENCES admin_members, day date NOT NULL, currency text NOT NULL,
 spent bigint NOT NULL CHECK(spent>=0), PRIMARY KEY(author,day,currency)
);
CREATE TABLE admin_versions (
 world_id integer NOT NULL REFERENCES worlds, category text NOT NULL, item text NOT NULL, version int NOT NULL,
 value jsonb NOT NULL, author bigint NOT NULL REFERENCES admin_members, reviewer bigint REFERENCES accounts,
 at timestamptz NOT NULL, reference uuid NOT NULL, PRIMARY KEY(world_id,category,item,version)
);
CREATE TABLE admin_drafts (
 world_id int NOT NULL REFERENCES worlds, author bigint NOT NULL REFERENCES admin_members,
 category text NOT NULL, item text NOT NULL, version int NOT NULL, value jsonb NOT NULL, changed timestamptz NOT NULL,
 PRIMARY KEY(world_id,author,category,item)
);
CREATE TABLE admin_deliveries (
 world_id int NOT NULL REFERENCES worlds, category text NOT NULL, item text NOT NULL, occurrence text NOT NULL,
 holding_id bigint NOT NULL, version int NOT NULL, at timestamptz NOT NULL, payload jsonb NOT NULL, result jsonb,
 PRIMARY KEY(world_id,category,item,occurrence,holding_id)
);
CREATE TABLE admin_metrics (
 world_id int NOT NULL REFERENCES worlds, at timestamptz NOT NULL, stats jsonb NOT NULL,
 PRIMARY KEY(world_id,at)
);
CREATE TABLE admin_reports (
 id bigserial PRIMARY KEY, world_id int NOT NULL REFERENCES worlds, reporter bigint NOT NULL REFERENCES accounts,
 subject bigint NOT NULL REFERENCES accounts, reason text NOT NULL, evidence text NOT NULL, created_at timestamptz NOT NULL,
 resolution text, resolved_at timestamptz
);
CREATE FUNCTION ew_admin_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 RAISE EXCEPTION 'Historique administratif immuable';
END $$;
CREATE TRIGGER immutable_admin_log BEFORE UPDATE OR DELETE OR TRUNCATE ON admin_log FOR EACH STATEMENT EXECUTE FUNCTION ew_admin_append_only();
CREATE TRIGGER immutable_admin_versions BEFORE UPDATE OR DELETE OR TRUNCATE ON admin_versions FOR EACH STATEMENT EXECUTE FUNCTION ew_admin_append_only();
