.print ''
.print '=== [7] Removing buildings of inactive players ==='

CREATE TEMP TABLE inactive_owners AS
SELECT id FROM characters
WHERE lastTimeOnline < strftime('%s', 'now') - ({{INACTIVE_DAYS}} * 86400);

SELECT 'Inactive owners found: ' || COUNT(*) FROM inactive_owners;

CREATE TEMP TABLE buildings_to_delete AS
SELECT object_id FROM buildings WHERE owner_id IN (SELECT id FROM inactive_owners);

SELECT 'Buildings to delete:   ' || COUNT(*) FROM buildings_to_delete;

DELETE FROM building_instances WHERE object_id IN (SELECT object_id FROM buildings_to_delete);
DELETE FROM buildable_health WHERE object_id IN (SELECT object_id FROM buildings_to_delete);
DELETE FROM buildings WHERE object_id IN (SELECT object_id FROM buildings_to_delete);
DELETE FROM properties WHERE object_id IN (SELECT object_id FROM buildings_to_delete);
DELETE FROM actor_position WHERE id IN (SELECT object_id FROM buildings_to_delete);

DROP TABLE inactive_owners;
DROP TABLE buildings_to_delete;
