-- =====================================================================
-- ЛР5. Рівень 3, п.4 — збережена процедура автоматизованого обслуговування
-- maintain_database(p_reindex_min_mb, p_dry_run):
--   1) ANALYZE кожної таблиці (оновлення статистики оптимізатора);
--   2) REINDEX лише тих таблиць, де індекси «роздулися» (розмір індексів
--      більший за p_reindex_min_mb МБ і їх частка змін > 10 %);
--   3) REFRESH матеріалізованого представлення;
--   4) запис кожного кроку з тривалістю в maintenance_log.
-- VACUUM у процедурі неможливий (не працює всередині транзакції) — його
-- виконує autovacuum або окремий скрипт scripts/maintenance.ps1 (vacuumdb).
-- =====================================================================
\pset pager off

CREATE TABLE IF NOT EXISTS maintenance_log (
    log_id      SERIAL PRIMARY KEY,
    operation   TEXT NOT NULL,
    object_name TEXT,
    duration_ms NUMERIC(10, 1),
    details     TEXT,
    executed_at TIMESTAMP NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE PROCEDURE maintain_database(p_reindex_min_mb INT DEFAULT 5, p_dry_run BOOLEAN DEFAULT FALSE)
LANGUAGE plpgsql
AS $$
DECLARE
    t        RECORD;
    v_start  TIMESTAMP;
    v_total  TIMESTAMP := clock_timestamp();
    v_count  INT := 0;
BEGIN
    -- 1) статистика
    FOR t IN SELECT relname, n_mod_since_analyze FROM pg_stat_user_tables WHERE schemaname = 'public' ORDER BY relname LOOP
        v_start := clock_timestamp();
        IF NOT p_dry_run THEN EXECUTE format('ANALYZE public.%I', t.relname); END IF;
        INSERT INTO maintenance_log (operation, object_name, duration_ms, details)
        VALUES ('ANALYZE', t.relname, extract(epoch FROM clock_timestamp() - v_start) * 1000,
                'змін з минулого ANALYZE: ' || t.n_mod_since_analyze);
    END LOOP;

    -- 2) перебудова індексів великих таблиць з великою кількістю змін
    FOR t IN
        SELECT s.relname,
               pg_indexes_size(s.relid) / 1048576.0 AS idx_mb,
               (s.n_tup_upd + s.n_tup_del)::numeric / GREATEST(s.n_live_tup, 1) AS churn
        FROM pg_stat_user_tables s
        WHERE s.schemaname = 'public'
          AND pg_indexes_size(s.relid) > p_reindex_min_mb * 1048576
        ORDER BY 2 DESC
    LOOP
        IF t.churn > 0.10 THEN
            v_start := clock_timestamp();
            IF NOT p_dry_run THEN EXECUTE format('REINDEX TABLE public.%I', t.relname); END IF;
            v_count := v_count + 1;
            INSERT INTO maintenance_log (operation, object_name, duration_ms, details)
            VALUES ('REINDEX', t.relname, extract(epoch FROM clock_timestamp() - v_start) * 1000,
                    format('індекси %s МБ, частка змін %s %%', round(t.idx_mb, 1), round(t.churn * 100, 1)));
        ELSE
            INSERT INTO maintenance_log (operation, object_name, details)
            VALUES ('SKIP REINDEX', t.relname, format('індекси %s МБ, частка змін лише %s %%', round(t.idx_mb, 1), round(t.churn * 100, 1)));
        END IF;
    END LOOP;

    -- 3) матеріалізовані представлення
    v_start := clock_timestamp();
    IF NOT p_dry_run THEN REFRESH MATERIALIZED VIEW mv_monthly_revenue; END IF;
    INSERT INTO maintenance_log (operation, object_name, duration_ms)
    VALUES ('REFRESH MV', 'mv_monthly_revenue', extract(epoch FROM clock_timestamp() - v_start) * 1000);

    INSERT INTO maintenance_log (operation, duration_ms, details)
    VALUES ('TOTAL', extract(epoch FROM clock_timestamp() - v_total) * 1000,
            CASE WHEN p_dry_run THEN 'пробний запуск, ' ELSE '' END || 'перебудовано таблиць: ' || v_count);
    RAISE NOTICE 'Обслуговування завершено за % мс, перебудовано індексів таблиць: %',
        round(extract(epoch FROM clock_timestamp() - v_total) * 1000), v_count;
END;
$$;

GRANT EXECUTE ON PROCEDURE maintain_database(INT, BOOLEAN) TO svc_admin;

\echo '--- імітація «роздування»: масове оновлення 40 % замовлень (з вимкненими тригерами)'
SET session_replication_role = replica;
UPDATE orders SET mileage = mileage + 1 WHERE order_id % 5 IN (1, 2);
SET session_replication_role = DEFAULT;
SELECT pg_size_pretty(pg_indexes_size('orders')) AS orders_indexes_before;

CALL maintain_database(5);

SELECT pg_size_pretty(pg_indexes_size('orders')) AS orders_indexes_after;
SELECT operation, object_name, duration_ms, details
FROM maintenance_log
WHERE operation <> 'ANALYZE' OR duration_ms > 20
ORDER BY log_id;
