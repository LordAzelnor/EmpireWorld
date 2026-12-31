-- EW-070 · Preuve d'acceptation des conditions, réponses aux demandes, retrait de messages. Ajouts seulement.
CREATE TABLE terms_acceptances (
 account_id bigint NOT NULL REFERENCES accounts ON DELETE CASCADE,
 version text NOT NULL,
 minimum_age smallint NOT NULL,        -- âge confirmé en même temps
 accepted_at timestamptz NOT NULL,
 PRIMARY KEY (account_id, version)
);
ALTER TABLE privacy_requests ADD COLUMN answer text, ADD COLUMN closed_by bigint REFERENCES accounts ON DELETE SET NULL;
-- Un message retiré disparaît du jeu et reste lisible par la modération, pour instruire un recours.
ALTER TABLE chat_messages ADD COLUMN removed_at timestamptz, ADD COLUMN removed_by bigint REFERENCES accounts ON DELETE SET NULL;
