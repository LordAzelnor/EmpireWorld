-- Une autorité antérieure omet parcel_schema en sérialisant son état.
-- Le refus annule aussi les autres écritures de sa transaction.
CREATE FUNCTION preserve_parcel_schema() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF COALESCE((NEW.extra->>'parcel_schema')::integer, 0)
       < COALESCE((OLD.extra->>'parcel_schema')::integer, 0) THEN
        RAISE EXCEPTION 'Version des parcelles incompatible' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER holdings_preserve_parcel_schema BEFORE UPDATE OF extra ON holdings
    FOR EACH ROW EXECUTE FUNCTION preserve_parcel_schema();
