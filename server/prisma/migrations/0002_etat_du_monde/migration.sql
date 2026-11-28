-- 0002 — État nécessaire au parcours : entreprises, parcelles, entrepôts, annonces.

CREATE TABLE enterprises (
    world_id    integer NOT NULL,
    holding_id  bigint  NOT NULL,
    id          integer NOT NULL,                                       -- identifiant local à la société (se répète d'une société à l'autre)
    name        text    NOT NULL,
    family      text    NOT NULL,
    hq          jsonb   NOT NULL DEFAULT '{}'::jsonb,
    PRIMARY KEY (world_id, holding_id, id),
    FOREIGN KEY (world_id, holding_id) REFERENCES holdings (world_id, id) ON DELETE CASCADE
);

-- Une parcelle a au plus un propriétaire dans un monde : la clé primaire est la barrière ultime contre deux acquisitions simultanées.
CREATE TABLE parcel_owners (
    world_id      integer NOT NULL,
    parcel_id     integer NOT NULL,
    holding_id    bigint  NOT NULL,
    enterprise_id integer NOT NULL,
    PRIMARY KEY (world_id, parcel_id),
    FOREIGN KEY (world_id, holding_id, enterprise_id) REFERENCES enterprises (world_id, holding_id, id) ON DELETE CASCADE
);
CREATE INDEX parcel_owners_holding_idx ON parcel_owners (world_id, holding_id);

-- Un entrepôt par entreprise ; entreprise 0 = réserve d'une société qui n'a pas encore d'entreprise.
CREATE TABLE stocks (
    world_id      integer NOT NULL,
    holding_id    bigint  NOT NULL,
    enterprise_id integer NOT NULL,
    product       text    NOT NULL,
    qty           bigint  NOT NULL CHECK (qty > 0),                      -- unités entières
    PRIMARY KEY (world_id, holding_id, enterprise_id, product),
    FOREIGN KEY (world_id, holding_id) REFERENCES holdings (world_id, id) ON DELETE CASCADE
);

-- Annonces des joueurs (les annonces PNJ sont dans holdings.extra : elles se déduisent du monde).
-- `src` garde l'origine des unités réservées (entrepôt, quantité) : une annulation ou une expiration restitue le reliquat au bon entrepôt.
CREATE TABLE listings (
    world_id     integer NOT NULL,
    holding_id   bigint  NOT NULL,
    id           integer NOT NULL,                                       -- identifiant local à la société
    kind         text    NOT NULL CHECK (kind IN ('product', 'employee')),
    product      text    NOT NULL DEFAULT '',
    qty          bigint  NOT NULL CHECK (qty >= 0),                      -- quantité restante ; 0 seulement DANS la transaction d'achat (l'annonce épuisée est supprimée avant la validation)
    qty0         bigint  NOT NULL CHECK (qty0 > 0),
    unit_cents   bigint  NOT NULL CHECK (unit_cents > 0),
    expires_tick bigint  NOT NULL,
    sold         bigint  NOT NULL DEFAULT 0 CHECK (sold >= 0),
    earned_cents bigint  NOT NULL DEFAULT 0 CHECK (earned_cents >= 0),
    acc          integer NOT NULL DEFAULT 0,
    src          jsonb   NOT NULL DEFAULT '[]'::jsonb,
    seller_name  text    NOT NULL DEFAULT '',
    employee     jsonb   NOT NULL DEFAULT '{}'::jsonb,
    PRIMARY KEY (world_id, holding_id, id),
    FOREIGN KEY (world_id, holding_id) REFERENCES holdings (world_id, id) ON DELETE CASCADE
);
CREATE INDEX listings_market_idx ON listings (world_id, product) WHERE kind = 'product';
