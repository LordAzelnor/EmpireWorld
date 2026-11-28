-- 0004 — Échéances en cours (fin d'unité de production, travaux, expiration d'annonce, formation).
-- Réécrites dans la transaction de chaque tick ou commande qui modifie la société. due_at = époque du monde + due_tick × durée du tick :
-- le compte à rebours affiché sur le téléphone découle de l'heure du serveur, jamais de celle de l'appareil.
CREATE TABLE deadlines (
    world_id   integer     NOT NULL,
    holding_id bigint      NOT NULL,
    kind       text        NOT NULL,
    ref        text        NOT NULL,
    due_tick   bigint      NOT NULL,
    due_at     timestamptz NOT NULL,
    PRIMARY KEY (world_id, holding_id, kind, ref),
    FOREIGN KEY (world_id, holding_id) REFERENCES holdings (world_id, id) ON DELETE CASCADE
);
CREATE INDEX deadlines_due_idx ON deadlines (world_id, due_tick);
