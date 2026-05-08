.headers on
.mode column

.print ''
.print '=== TOP {{TOP_BUILDERS_LIMIT}} BUILDERS ==='
.print 'Note: owner can be a player or a clan (Conan stores both in owner_id)'
SELECT 
    COALESCE(c.char_name, '(clan)') AS player,
    COALESCE(g.name, '(solo)') AS clan,
    bld.owner_id AS owner_id,
    COUNT(b.object_id) AS pieces
FROM building_instances b
JOIN buildings bld ON b.object_id = bld.object_id
LEFT JOIN characters c ON bld.owner_id = c.id
LEFT JOIN guilds g ON bld.owner_id = g.guildId
GROUP BY bld.owner_id
ORDER BY pieces DESC
LIMIT {{TOP_BUILDERS_LIMIT}};

.print ''
.print '=== BUILDINGS LARGER THAN {{LARGE_BUILDING_PIECES}} PIECES ==='
SELECT 
    bld.object_id AS building_id,
    COALESCE(c.char_name, g.name, '(unknown)') AS owner,
    COUNT(b.object_id) AS pieces
FROM buildings bld
JOIN building_instances b ON b.object_id = bld.object_id
LEFT JOIN characters c ON bld.owner_id = c.id
LEFT JOIN guilds g ON bld.owner_id = g.guildId
GROUP BY bld.object_id
HAVING pieces > {{LARGE_BUILDING_PIECES}}
ORDER BY pieces DESC
LIMIT {{LARGE_BUILDINGS_LIMIT}};

.print ''
.print '=== INACTIVE PLAYERS ({{INACTIVE_DAYS}}+ DAYS) WITH BUILDINGS ==='
.print 'Counts buildings owned directly by the player AND via their clan'
SELECT 
    c.char_name AS player,
    datetime(c.lastTimeOnline, 'unixepoch') AS last_visit,
    COUNT(DISTINCT bld.object_id) AS buildings_count,
    COUNT(b.object_id) AS total_pieces
FROM characters c
LEFT JOIN buildings bld ON (bld.owner_id = c.id OR bld.owner_id = c.guild)
LEFT JOIN building_instances b ON b.object_id = bld.object_id
WHERE c.lastTimeOnline < strftime('%s', 'now') - ({{INACTIVE_DAYS}} * 86400)
  AND bld.object_id IS NOT NULL
GROUP BY c.id
ORDER BY total_pieces DESC
LIMIT {{INACTIVE_PLAYERS_LIMIT}};

.print ''
.print '=== BEDROLLS AND CAMPFIRES ==='
SELECT 'Bedrolls/campfires: ' || COUNT(*) AS bedrolls_and_campfires
FROM properties
WHERE name IN (
    'BP_PL_Bedroll_Fiber_C.HasHitGround',
    'BP_PL_Crafting_CampFire_C.HasHitGround'
);

.print ''
.print '=== DB FILE SIZE ==='
PRAGMA page_count;
PRAGMA page_size;
PRAGMA freelist_count;

.print ''
.print '=== DB INTEGRITY ==='
PRAGMA integrity_check;
