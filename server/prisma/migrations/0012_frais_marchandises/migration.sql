CREATE TABLE goods_settlements (
  world_id integer NOT NULL REFERENCES worlds(id),
  account_id bigint NOT NULL REFERENCES accounts(id),
  command_id text NOT NULL,
  listing_id integer NOT NULL,
  buyer bigint NOT NULL,
  seller bigint NOT NULL,
  qty bigint NOT NULL CHECK (qty > 0),
  gross bigint NOT NULL CHECK (gross > 0),
  buyer_fee bigint NOT NULL CHECK (buyer_fee >= 0),
  seller_fee bigint NOT NULL CHECK (seller_fee >= 0),
  PRIMARY KEY (world_id, account_id, command_id)
);
