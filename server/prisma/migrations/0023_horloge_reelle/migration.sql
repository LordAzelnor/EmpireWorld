-- L’époque de naissance du monde sert aussi à l’activation de l’administration.
-- Conserver cette identité. L’outil de bascule date la nouvelle horloge à part.
ALTER TABLE worlds ADD COLUMN clock_epoch_ms bigint;
