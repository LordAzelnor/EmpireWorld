-- Un achat groupé peut régler plusieurs annonces, y compris d'un même vendeur.
-- Les anciens règlements restent valides, avec leurs identifiants originaux.
ALTER TABLE goods_settlements DROP CONSTRAINT goods_settlements_pkey,
  ADD PRIMARY KEY (world_id, account_id, command_id, seller, listing_id);
