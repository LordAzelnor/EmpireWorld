-- Identifiants des recrues déjà engagées pendant la rotation en cours.
ALTER TABLE worlds ADD COLUMN junior_hires bigint[] NOT NULL DEFAULT '{}';
