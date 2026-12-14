-- =====================================================================
-- ЛР5. Рівень 1, п.5 — користувач з обмеженими правами
-- report_viewer (аналітик) бачить лише представлення-звіти, довідник
-- послуг і ПІБ клієнтів (без телефонів та e-mail), нічого не змінює.
-- =====================================================================
\pset pager off

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'report_viewer') THEN
        CREATE ROLE report_viewer LOGIN PASSWORD 'Viewer#Lab5' CONNECTION LIMIT 3;
    END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM report_viewer;
GRANT CONNECT ON DATABASE autoservice TO report_viewer;
GRANT USAGE ON SCHEMA public TO report_viewer;
GRANT SELECT ON v_service_stats, v_active_orders, services TO report_viewer;
GRANT SELECT (client_id, last_name, first_name) ON clients TO report_viewer;   -- права на рівні стовпців
GRANT EXECUTE ON FUNCTION status_title(VARCHAR) TO report_viewer;

\echo '--- права report_viewer'
SELECT table_name, string_agg(DISTINCT privilege_type, ', ') AS privileges
FROM information_schema.role_table_grants
WHERE grantee = 'report_viewer' GROUP BY table_name ORDER BY table_name;
SELECT table_name, string_agg(column_name, ', ' ORDER BY column_name) AS columns
FROM information_schema.column_privileges
WHERE grantee = 'report_viewer' AND table_name = 'clients' GROUP BY table_name;
