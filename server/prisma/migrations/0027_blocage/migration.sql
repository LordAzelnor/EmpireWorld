-- EW-070 · Joueurs bloqués. Un blocage est à sens unique et n'est jamais annoncé. Ajout seulement.
CREATE TABLE player_blocks (
 world_id integer NOT NULL,
 holding_id bigint NOT NULL,           -- celui qui bloque
 target_id bigint NOT NULL,            -- celui qui est bloqué
 created_at timestamptz NOT NULL,
 PRIMARY KEY (world_id, holding_id, target_id),
 CHECK (holding_id <> target_id),
 FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id) ON DELETE CASCADE,
 FOREIGN KEY (world_id, target_id) REFERENCES holdings(world_id, id) ON DELETE CASCADE
);
CREATE INDEX player_blocks_target ON player_blocks(world_id, target_id);
