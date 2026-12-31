-- EW-070 · Le journal d'administration est gardé 12 mois. Une écriture plus récente reste intouchable ; une plus ancienne peut seulement être effacée.
CREATE FUNCTION ew_admin_log_keep() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD.at >= now() - interval '12 months' THEN
  RAISE EXCEPTION 'Historique administratif immuable';
 END IF;
 RETURN OLD;
END $$;
DROP TRIGGER immutable_admin_log ON admin_log;
CREATE TRIGGER immutable_admin_log BEFORE UPDATE OR TRUNCATE ON admin_log FOR EACH STATEMENT EXECUTE FUNCTION ew_admin_append_only();
CREATE TRIGGER kept_admin_log BEFORE DELETE ON admin_log FOR EACH ROW EXECUTE FUNCTION ew_admin_log_keep();
