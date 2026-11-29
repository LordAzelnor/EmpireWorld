-- Une ligne privée a exactement un destinataire. La lecture appartient à ce destinataire.
-- Les bornes de la paire sont calculées en base, indépendamment du sens de l'envoi.
CREATE TABLE chat_messages (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    world_id integer NOT NULL REFERENCES worlds(id),
    author_id bigint NOT NULL,
    recipient_id bigint,
    pair_low bigint GENERATED ALWAYS AS (CASE WHEN recipient_id IS NOT NULL THEN least(author_id, recipient_id) END) STORED,
    pair_high bigint GENERATED ALWAYS AS (CASE WHEN recipient_id IS NOT NULL THEN greatest(author_id, recipient_id) END) STORED,
    send_id text NOT NULL,
    body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 500),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    read_at timestamptz,
    FOREIGN KEY (world_id, author_id) REFERENCES holdings(world_id, id),
    FOREIGN KEY (world_id, recipient_id) REFERENCES holdings(world_id, id),
    CHECK (author_id <> recipient_id),
    CHECK (recipient_id IS NOT NULL OR read_at IS NULL),
    UNIQUE (world_id, author_id, send_id)
);
CREATE INDEX chat_thread_idx ON chat_messages(world_id, pair_low, pair_high, id DESC);
CREATE INDEX chat_inbox_idx ON chat_messages(world_id, recipient_id, id DESC);
CREATE INDEX chat_author_idx ON chat_messages(world_id, author_id, created_at DESC);
