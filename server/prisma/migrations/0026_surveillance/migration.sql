-- EW-070 · Incidents relevés par la passerelle : un seul e-mail à l'ouverture, un à la fin. Ajout seulement.
CREATE TABLE service_alerts (
 id bigserial PRIMARY KEY,
 world_id integer NOT NULL REFERENCES worlds,
 kind text NOT NULL,
 detail text NOT NULL,
 opened_at timestamptz NOT NULL,
 closed_at timestamptz
);
CREATE UNIQUE INDEX service_alerts_open ON service_alerts(world_id, kind) WHERE closed_at IS NULL;
