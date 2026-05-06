.print ''
.print '=== [STATS-AFTER] Статистика БД ПОСЛЕ очистки ==='
SELECT 'Объектов всего: ' || COUNT(*) FROM actor_position;
SELECT 'Построек: ' || COUNT(*) FROM buildings;
SELECT 'Деталей построек: ' || COUNT(*) FROM building_instances;
SELECT 'Персонажей: ' || COUNT(*) FROM characters;
SELECT 'Предметов в контейнерах: ' || COUNT(*) FROM item_inventory;
