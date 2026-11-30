-- L'avatar du joueur est l'un des 100 avatars du jeu (1 à 100) : il remplace le logo importé.
-- La colonne logo_png est conservée (anciennes données) mais n'est plus ni lue ni exposée.
ALTER TABLE holdings ADD COLUMN avatar smallint CHECK (avatar BETWEEN 1 AND 100);
