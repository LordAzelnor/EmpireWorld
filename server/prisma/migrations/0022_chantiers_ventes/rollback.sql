-- Hors ligne uniquement. Refus si l'ancienne clé unique perdrait des règlements.
BEGIN;
SELECT pg_advisory_xact_lock(727274);
LOCK TABLE goods_settlements IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM _prisma_migrations WHERE migration_name='0022_chantiers_ventes'
    AND finished_at IS NOT NULL AND rolled_back_at IS NULL
  ) THEN
    RETURN;
  END IF;
  IF EXISTS (
    SELECT 1 FROM goods_settlements
    GROUP BY world_id, account_id, command_id HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION 'Retour 0022 refusé, des règlements groupés existent';
  END IF;
  ALTER TABLE goods_settlements DROP CONSTRAINT goods_settlements_pkey,
    ADD PRIMARY KEY (world_id, account_id, command_id);
  UPDATE _prisma_migrations SET rolled_back_at = now()
    WHERE migration_name='0022_chantiers_ventes' AND rolled_back_at IS NULL;
END;
$$;
COMMIT;
