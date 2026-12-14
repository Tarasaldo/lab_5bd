-- =====================================================================
-- ЛР5. Рівень 3, п.5 — моніторинг продуктивності
-- Запуск: scripts/monitor.ps1 (зберігає звіт у monitoring/звіт_дата.txt)
-- Потрібне розширення pg_stat_statements (shared_preload_libraries у docker-compose.yml)
-- =====================================================================
\pset pager off
\pset footer off
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

\echo '=== 1. Загальний стан бази'
SELECT pg_size_pretty(pg_database_size(current_database())) AS db_size,
       numbackends AS connections,
       xact_commit AS commits, xact_rollback AS rollbacks,
       round(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS cache_hit_pct,
       deadlocks, temp_files, pg_size_pretty(temp_bytes) AS temp_size
FROM pg_stat_database WHERE datname = current_database();

\echo '=== 2. Таблиці: послідовні сканування проти індексних (кандидати на індекси)'
SELECT relname AS table_name, n_live_tup AS rows, seq_scan, seq_tup_read, idx_scan,
       round(100.0 * idx_scan / NULLIF(seq_scan + idx_scan, 0), 1) AS idx_usage_pct,
       n_dead_tup AS dead_rows, last_autovacuum::timestamp(0), last_analyze::timestamp(0)
FROM pg_stat_user_tables
ORDER BY seq_tup_read DESC LIMIT 8;

\echo '=== 3. Використання індексів (найактивніші)'
SELECT relname AS table_name, indexrelname AS index_name, idx_scan, idx_tup_read, idx_tup_fetch,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes
ORDER BY idx_scan DESC LIMIT 10;

\echo '=== 4. Невикористовувані індекси (idx_scan = 0, крім первинних і унікальних ключів)'
SELECT s.relname AS table_name, s.indexrelname AS index_name,
       pg_size_pretty(pg_relation_size(s.indexrelid)) AS size
FROM pg_stat_user_indexes s
JOIN pg_index i ON i.indexrelid = s.indexrelid
WHERE s.idx_scan = 0 AND NOT i.indisunique AND NOT i.indisprimary
ORDER BY pg_relation_size(s.indexrelid) DESC;

\echo '=== 5. Найповільніші запити (pg_stat_statements, середній час)'
SELECT left(regexp_replace(query, '\s+', ' ', 'g'), 70) AS query,
       calls, round(total_exec_time::numeric, 1) AS total_ms,
       round(mean_exec_time::numeric, 2) AS mean_ms, round(max_exec_time::numeric, 1) AS max_ms,
       rows,
       round(100.0 * shared_blks_hit / NULLIF(shared_blks_hit + shared_blks_read, 0), 1) AS hit_pct
FROM pg_stat_statements
WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND query !~* '^\s*(EXPLAIN|CREATE|DROP|ALTER|VACUUM|ANALYZE|REINDEX|SET|SHOW|BEGIN|COMMIT|CALL|COPY|GRANT|REVOKE)'
  AND query !~* 'pg_stat|pg_class|pg_index|pg_database|pg_roles'
ORDER BY mean_exec_time DESC LIMIT 10;

\echo '=== 6. Найбільші таблиці (дані + індекси)'
SELECT relname AS table_name,
       pg_size_pretty(pg_table_size(relid)) AS data, pg_size_pretty(pg_indexes_size(relid)) AS indexes,
       pg_size_pretty(pg_total_relation_size(relid)) AS total
FROM pg_stat_user_tables ORDER BY pg_total_relation_size(relid) DESC LIMIT 6;

\echo '=== 7. Активні запити довше 1 секунди'
SELECT pid, usename, state, now() - query_start AS duration, left(query, 60) AS query
FROM pg_stat_activity
WHERE state <> 'idle' AND now() - query_start > interval '1 second' AND pid <> pg_backend_pid();
