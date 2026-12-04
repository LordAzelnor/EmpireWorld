-- Les bâtiments existants occupent le premier emplacement. Garder les objets et leur ordre.
UPDATE holdings AS h
SET extra = jsonb_set(h.extra, '{buildings}', (
    SELECT jsonb_agg('{"slot":0}'::jsonb || building ORDER BY position)
    FROM jsonb_array_elements(h.extra->'buildings') WITH ORDINALITY AS b(building, position)
))
WHERE EXISTS (
    SELECT 1 FROM jsonb_array_elements(h.extra->'buildings') AS b(building)
    WHERE NOT (building ? 'slot')
);
