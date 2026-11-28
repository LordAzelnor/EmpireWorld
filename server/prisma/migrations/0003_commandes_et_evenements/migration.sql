-- 0003 — Résultats de commandes (idempotence durable) et journal d'événements.

-- Une commande est identifiée par (monde, compte, command_id). Rejouer le même identifiant avec le même contenu restitue le résultat
-- d'origine, même après un redémarrage ; avec un contenu différent (request_hash), le service signale un conflit.
CREATE TABLE commands (
    world_id     integer     NOT NULL REFERENCES worlds (id),
    account_id   bigint      NOT NULL REFERENCES accounts (id),
    command_id   text        NOT NULL CHECK (command_id ~ '^[A-Za-z0-9_-]{8,64}$'),
    holding_id   bigint      NOT NULL,
    type         text        NOT NULL,
    request_hash text        NOT NULL,                                   -- SHA-256 de {type, payload} canonique
    accepted     boolean     NOT NULL,
    reason       text        NOT NULL DEFAULT '',
    result       jsonb       NOT NULL,                                   -- résultat d'origine renvoyé tel quel aux rejeux
    first_seq    bigint,                                                 -- premier événement du journal produit par cette commande
    last_seq     bigint,
    tick         bigint      NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (world_id, account_id, command_id)
);

-- Journal append-only. holding_id NULL = événement public (annonces du marché, propriétaires de parcelles) ; sinon privé à cette société.
-- `seq` est attribué dans la transaction qui écrit l'état, sans trou, dans l'ordre de validation : un client qui reprend « après N » ne perd rien.
CREATE TABLE events (
    world_id    integer     NOT NULL REFERENCES worlds (id),
    seq         bigint      NOT NULL,
    holding_id  bigint,
    kind        text        NOT NULL,
    payload     jsonb       NOT NULL,
    tick        bigint      NOT NULL,
    command_id  text,
    account_id  bigint,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (world_id, seq)
);
CREATE INDEX events_holding_idx ON events (world_id, holding_id, seq);
