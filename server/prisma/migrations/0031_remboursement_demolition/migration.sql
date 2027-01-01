-- Un niveau offert ou un taux nul produit un reçu sans mouvement de fonds.
ALTER TABLE cash_entries
    DROP CONSTRAINT cash_entries_net_check,
    ADD CONSTRAINT cash_entries_net_check CHECK (
        net <> 0 OR (reason = 'Remboursement de démolition' AND details ? 'instance')
    );
