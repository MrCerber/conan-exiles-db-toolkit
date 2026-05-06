.headers on
.mode column

.print ''
.print '=== ТОП {{TOP_BUILDERS_LIMIT}} СТРОИТЕЛЕЙ ==='
.print '(player = игрок, clan = клан, pieces = деталей)'
SELECT 
    c.char_name AS player,
    g.name AS clan,
    COUNT(b.object_id) AS pieces
FROM building_instances b
JOIN buildings bld ON b.object_id = bld.object_id
LEFT JOIN characters c ON bld.owner_id = c.id
LEFT JOIN guilds g ON bld.owner_id = g.guildId
GROUP BY bld.owner_id
ORDER BY pieces DESC
LIMIT {{TOP_BUILDERS_LIMIT}};

.print ''
.print '=== ПОСТРОЙКИ БОЛЬШЕ {{LARGE_BUILDING_PIECES}} ДЕТАЛЕЙ ==='
.print '(building_id = ID постройки, owner = владелец, pieces = деталей)'
SELECT 
    bld.object_id AS building_id,
    c.char_name AS owner,
    COUNT(b.object_id) AS pieces
FROM buildings bld
JOIN building_instances b ON b.object_id = bld.object_id
LEFT JOIN characters c ON bld.owner_id = c.id
GROUP BY bld.object_id
HAVING pieces > {{LARGE_BUILDING_PIECES}}
ORDER BY pieces DESC
LIMIT {{LARGE_BUILDINGS_LIMIT}};

.print ''
.print '=== НЕАКТИВНЫЕ ИГРОКИ ({{INACTIVE_DAYS}}+ ДНЕЙ) С ПОСТРОЙКАМИ ==='
.print '(player = игрок, last_visit = последний визит, buildings_count = построек, total_pieces = всего деталей)'
SELECT 
    c.char_name AS player,
    datetime(c.lastTimeOnline, 'unixepoch') AS last_visit,
    COUNT(DISTINCT bld.object_id) AS buildings_count,
    COUNT(b.object_id) AS total_pieces
FROM characters c
LEFT JOIN buildings bld ON c.id = bld.owner_id
LEFT JOIN building_instances b ON b.object_id = bld.object_id
WHERE c.lastTimeOnline < strftime('%s', 'now') - ({{INACTIVE_DAYS}} * 86400)
  AND bld.object_id IS NOT NULL
GROUP BY c.id
ORDER BY total_pieces DESC
LIMIT {{INACTIVE_PLAYERS_LIMIT}};

.print ''
.print '=== СПАЛЬНИКИ И КОСТРЫ ==='
SELECT 'Спальников/костров: ' || COUNT(*) AS bedrolls_and_campfires
FROM properties
WHERE name IN (
    'BP_PL_Bedroll_Fiber_C.HasHitGround',
    'BP_PL_Crafting_CampFire_C.HasHitGround'
);

.print ''
.print '=== РАЗМЕР БД ==='
PRAGMA page_count;
PRAGMA page_size;
PRAGMA freelist_count;

.print ''
.print '=== ЦЕЛОСТНОСТЬ БД ==='
PRAGMA integrity_check;
