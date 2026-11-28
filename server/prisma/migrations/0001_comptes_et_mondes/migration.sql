-- 0001 — Comptes, sessions, mondes et sociétés.
-- Unités entières du projet : argent en centimes (bigint), énergie en millièmes (dans `extra`), quantités en unités entières.
-- Chaque ligne porte explicitement son monde (world_id) et son propriétaire (holding_id) : les identifiants issus du prototype solo
-- (entreprise, annonce, bâtiment...) se répètent d'une société à l'autre et ne sont jamais uniques seuls.

CREATE TABLE worlds (
    id          integer     PRIMARY KEY,
    code        text        NOT NULL UNIQUE,
    seed        bigint      NOT NULL,
    epoch_ms    bigint      NOT NULL,                                  -- instant réel (ms Unix) du tick 0
    tick_ms     integer     NOT NULL CHECK (tick_ms > 0),               -- durée réelle d'un tick (150 000 ms = 1 h de jeu à ×24)
    last_tick   bigint      NOT NULL DEFAULT 0 CHECK (last_tick >= 0),  -- dernier tick réglé ; écrit dans la MÊME transaction que les lignes qu'il modifie
    event_seq   bigint      NOT NULL DEFAULT 0 CHECK (event_seq >= 0),  -- dernier numéro du journal d'événements attribué (curseur de reprise)
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE accounts (
    id            bigserial   PRIMARY KEY,
    username      text        NOT NULL CHECK (char_length(username) BETWEEN 3 AND 24),
    username_key  text        NOT NULL UNIQUE,                         -- minuscules : unicité insensible à la casse
    password_hash text        NOT NULL,                                -- scrypt : « scrypt$N$r$p$sel$hash »
    created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sessions (
    id          bigserial   PRIMARY KEY,
    account_id  bigint      NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    token_hash  bytea       NOT NULL UNIQUE,                           -- SHA-256 du jeton ; le jeton lui-même n'est jamais stocké
    created_at  timestamptz NOT NULL DEFAULT now(),
    expires_at  timestamptz NOT NULL,
    revoked_at  timestamptz
);
CREATE INDEX sessions_account_idx ON sessions (account_id);

-- Une société (« holding ») par compte et par monde : elle porte l'argent (centimes), le niveau et l'expérience.
-- `extra` garde le reste de l'état de la société (bâtiments, employés, contrats, marché, annonces PNJ, énergie...) tel que le décrit le serveur de jeu.
CREATE TABLE holdings (
    world_id     integer     NOT NULL REFERENCES worlds (id),
    id           bigserial   NOT NULL,
    account_id   bigint      NOT NULL REFERENCES accounts (id),
    name         text        NOT NULL DEFAULT '',
    founded      boolean     NOT NULL DEFAULT false,
    cash_cents   bigint      NOT NULL DEFAULT 0 CHECK (cash_cents >= 0),
    level        integer     NOT NULL DEFAULT 1 CHECK (level >= 1),
    xp           bigint      NOT NULL DEFAULT 0 CHECK (xp >= 0),
    extra        jsonb       NOT NULL DEFAULT '{}'::jsonb,
    version      bigint      NOT NULL DEFAULT 0,                       -- verrou optimiste : incrémenté à chaque écriture
    updated_tick bigint      NOT NULL DEFAULT 0,
    updated_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (world_id, id),
    UNIQUE (world_id, account_id)
);
