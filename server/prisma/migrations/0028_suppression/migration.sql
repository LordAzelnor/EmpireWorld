-- EW-070 · Suppression d'un compte : demande annulable, exécution, trace. Ajouts seulement.
ALTER TABLE accounts ADD COLUMN deleted_at timestamptz;
ALTER TABLE holdings ADD COLUMN removed_at timestamptz;   -- société retirée de ce monde
CREATE TABLE account_deletions (
 id uuid PRIMARY KEY,
 account_id bigint NOT NULL REFERENCES accounts,
 request_id bigint REFERENCES privacy_requests ON DELETE SET NULL,
 requested_at timestamptz NOT NULL,
 due_at timestamptz NOT NULL,
 cancelled_at timestamptz,
 completed_at timestamptz,
 proof jsonb,                          -- pseudo et adresse, gardés avec les preuves d'achat et effacés avec elles
 CHECK (cancelled_at IS NULL OR completed_at IS NULL)
);
CREATE UNIQUE INDEX account_deletion_open ON account_deletions(account_id) WHERE cancelled_at IS NULL AND completed_at IS NULL;
CREATE INDEX account_deletion_due ON account_deletions(due_at) WHERE cancelled_at IS NULL AND completed_at IS NULL;
-- Conservation : retrouver vite ce qui a dépassé sa durée.
CREATE INDEX chat_messages_age ON chat_messages(created_at);
CREATE INDEX events_age ON events(created_at);
CREATE INDEX commands_age ON commands(created_at);
