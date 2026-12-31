-- EW-070 · Employés rendus au bureau de recrutement : licenciés, ou d'une compagnie supprimée. Le numéro est celui de l'offre, négatif et jamais repris.
CREATE TABLE free_employees (
 world_id integer NOT NULL REFERENCES worlds,
 id bigint NOT NULL,
 employee jsonb NOT NULL,
 PRIMARY KEY(world_id,id)
);
