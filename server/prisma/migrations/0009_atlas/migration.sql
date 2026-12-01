CREATE TABLE world_parcels (
    world_id integer NOT NULL REFERENCES worlds(id) ON DELETE CASCADE,
    parcel_id integer NOT NULL CHECK (parcel_id BETWEEN 1 AND 5250),
    region text NOT NULL,
    longitude double precision NOT NULL,
    latitude double precision NOT NULL,
    name text NOT NULL,
    PRIMARY KEY (world_id, parcel_id)
);
