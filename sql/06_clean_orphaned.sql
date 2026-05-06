.print ''
.print '=== [CLEAN-ORPHANED] Очистка осиротевших объектов ==='
DELETE FROM actor_position WHERE id NOT IN (SELECT object_id FROM properties);
DELETE FROM properties WHERE object_id NOT IN (SELECT id FROM actor_position);
DELETE FROM building_instances WHERE object_id NOT IN (SELECT id FROM actor_position);
DELETE FROM buildable_health WHERE object_id NOT IN (SELECT id FROM actor_position);
DELETE FROM item_inventory WHERE owner_id NOT IN (SELECT id FROM actor_position);
