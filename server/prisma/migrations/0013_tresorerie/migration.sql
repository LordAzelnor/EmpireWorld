CREATE TABLE daily_cash (
  world_id integer NOT NULL,
  holding_id bigint NOT NULL,
  day date NOT NULL,
  opening_cents bigint NOT NULL,
  closing_cents bigint NOT NULL,
  PRIMARY KEY (world_id, holding_id, day),
  FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id) ON DELETE CASCADE
);

-- Synchroniser le premier point avec les écritures concurrentes pendant la migration.
LOCK TABLE holdings IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO daily_cash
SELECT world_id, id, (clock_timestamp() AT TIME ZONE 'UTC')::date, cash_cents, cash_cents
FROM holdings WHERE founded;

CREATE FUNCTION record_daily_cash() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  opening bigint := NEW.cash_cents;
BEGIN
  IF NEW.founded THEN
    IF TG_OP = 'UPDATE' THEN
      IF OLD.founded AND OLD.cash_cents = NEW.cash_cents THEN RETURN NEW; END IF;
      IF OLD.founded THEN opening := OLD.cash_cents; END IF;
    END IF;
    INSERT INTO daily_cash VALUES (NEW.world_id, NEW.id, (clock_timestamp() AT TIME ZONE 'UTC')::date, opening, NEW.cash_cents)
    ON CONFLICT (world_id, holding_id, day) DO UPDATE SET closing_cents = EXCLUDED.closing_cents;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER holding_daily_cash AFTER INSERT OR UPDATE OF cash_cents, founded ON holdings
FOR EACH ROW EXECUTE FUNCTION record_daily_cash();
