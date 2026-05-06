.print ''
.print '=== [PRAGMAS] Применение PRAGMA для производительности ==='
PRAGMA synchronous = NORMAL;
PRAGMA journal_mode = WAL;
PRAGMA cache_size = -64000;
PRAGMA page_size = 4096;
PRAGMA temp_store = MEMORY;
PRAGMA mmap_size = 268435456;
