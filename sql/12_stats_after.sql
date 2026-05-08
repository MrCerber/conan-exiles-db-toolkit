.print ''
.print '=== [12] DB stats AFTER cleanup ==='
SELECT 'Total objects:    ' || COUNT(*) FROM actor_position;
SELECT 'Buildings:        ' || COUNT(*) FROM buildings;
SELECT 'Building parts:   ' || COUNT(*) FROM building_instances;
SELECT 'Characters:       ' || COUNT(*) FROM characters;
SELECT 'Items in storage: ' || COUNT(*) FROM item_inventory;
