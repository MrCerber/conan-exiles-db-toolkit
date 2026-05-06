.print ''
.print '=== [REMOVE-DECAY] Удаление построек с истёкшим decay ==='

CREATE TEMP TABLE decayed_buildings AS
SELECT object_id FROM buildings
WHERE owner_id NOT IN (SELECT id FROM characters);

SELECT 'Заброшенных построек к удалению: ' || COUNT(*) FROM decayed_buildings;

DELETE FROM building_instances WHERE object_id IN (SELECT object_id FROM decayed_buildings);
DELETE FROM buildable_health WHERE object_id IN (SELECT object_id FROM decayed_buildings);
DELETE FROM buildings WHERE object_id IN (SELECT object_id FROM decayed_buildings);
DELETE FROM properties WHERE object_id IN (SELECT object_id FROM decayed_buildings);
DELETE FROM actor_position WHERE id IN (SELECT object_id FROM decayed_buildings);

DROP TABLE decayed_buildings;
