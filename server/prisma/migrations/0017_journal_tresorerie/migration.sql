ALTER TABLE holdings ADD COLUMN journal_since timestamptz NOT NULL DEFAULT now();

CREATE TABLE cash_entries (
  world_id integer NOT NULL,
  holding_id bigint NOT NULL,
  seq bigint NOT NULL,
  at_ms bigint NOT NULL,
  mode text NOT NULL CHECK (mode IN ('hand','auto','away')),
  reason text NOT NULL,
  source text NOT NULL,
  net bigint NOT NULL CHECK (net <> 0),
  before_cents bigint NOT NULL,
  after_cents bigint NOT NULL CHECK (after_cents = before_cents + net),
  details jsonb NOT NULL,
  PRIMARY KEY (world_id, holding_id, seq),
  FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id) ON DELETE CASCADE
);

CREATE INDEX cash_entries_period ON cash_entries(world_id, holding_id, at_ms DESC, seq DESC);
