CREATE TABLE friendships (
  id bigserial PRIMARY KEY,
  world_id integer NOT NULL,
  lo bigint NOT NULL,
  hi bigint NOT NULL,
  sender bigint NOT NULL,
  accepted boolean NOT NULL DEFAULT false,
  CHECK (lo < hi AND sender IN (lo, hi)),
  UNIQUE (world_id, lo, hi),
  FOREIGN KEY (world_id, lo) REFERENCES holdings(world_id, id) ON DELETE CASCADE,
  FOREIGN KEY (world_id, hi) REFERENCES holdings(world_id, id) ON DELETE CASCADE
);
CREATE INDEX friendships_by_hi ON friendships(world_id, hi);
