-- =====================================================================
-- ЛР5. Рівень 3, п.3 — ієрархія ролей (користувач → модератор → адміністратор)
-- Групові ролі NOLOGIN містять права; облікові записи LOGIN лише входять у групи.
-- Кожен вищий рівень успадковує права нижчого (GRANT роль TO роль).
-- =====================================================================
\pset pager off

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_user')      THEN CREATE ROLE svc_user NOLOGIN;      END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_moderator') THEN CREATE ROLE svc_moderator NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_admin')     THEN CREATE ROLE svc_admin NOLOGIN;     END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'olena_user')    THEN CREATE ROLE olena_user  LOGIN PASSWORD 'User#Lab5';  END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'petro_moder')   THEN CREATE ROLE petro_moder LOGIN PASSWORD 'Moder#Lab5'; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'taras_admin')   THEN CREATE ROLE taras_admin LOGIN PASSWORD 'Admin#Lab5' CREATEROLE; END IF;
END $$;

-- ---------- звичайний користувач: лише читання довідників і звітів
GRANT CONNECT ON DATABASE autoservice TO svc_user;
GRANT USAGE ON SCHEMA public TO svc_user;
GRANT SELECT ON brands, models, services, mechanics, v_service_stats, mv_monthly_revenue TO svc_user;
GRANT EXECUTE ON FUNCTION status_title(VARCHAR) TO svc_user;

-- ---------- модератор (= svc_user + робота з клієнтами і замовленнями, без видалення)
GRANT svc_user TO svc_moderator;
GRANT SELECT ON clients, cars, orders, order_services, order_parts, payments, parts,
               v_active_orders, v_order_card TO svc_moderator;
GRANT INSERT, UPDATE ON clients, cars, orders, order_services, order_parts, payments TO svc_moderator;
GRANT UPDATE ON v_order_card TO svc_moderator;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO svc_moderator;

-- ---------- адміністратор (= svc_moderator + видалення, довідники, журнали, структура)
GRANT svc_moderator TO svc_admin;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO svc_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO svc_admin;
GRANT CREATE ON SCHEMA public TO svc_admin;
GRANT pg_read_all_stats TO svc_admin;          -- перегляд статистики (моніторинг)
-- нові таблиці, створені postgres, автоматично доступні адміністратору
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO svc_admin;

-- Тригер журналу з ЛР4 виконувався з правами користувача, тому модератор не міг
-- нічого змінити (немає прав на activity_log). SECURITY DEFINER — функція працює
-- з правами власника, а журнал лишається недоступним для прямого запису.
ALTER FUNCTION trg_audit() SECURITY DEFINER;

-- ---------- облікові записи
GRANT svc_user      TO olena_user;
GRANT svc_moderator TO petro_moder;
GRANT svc_admin     TO taras_admin;

\echo '--- ієрархія ролей (хто в яку групу входить)'
WITH RECURSIVE tree AS (
    SELECT r.oid, r.rolname::text AS role, 0 AS lvl, r.rolname::text AS path
    FROM pg_roles r WHERE r.rolname = 'svc_user'
    UNION ALL
    SELECT m.member, u.rolname, t.lvl + 1, t.path || ' → ' || u.rolname
    FROM tree t JOIN pg_auth_members m ON m.roleid = t.oid JOIN pg_roles u ON u.oid = m.member
)
SELECT repeat('    ', lvl) || role AS hierarchy, path FROM tree ORDER BY path;

\echo '--- матриця прав (has_table_privilege з урахуванням успадкування)'
SELECT u AS login, t AS "table",
       has_table_privilege(u, t, 'SELECT') AS sel,
       has_table_privilege(u, t, 'INSERT') AS ins,
       has_table_privilege(u, t, 'UPDATE') AS upd,
       has_table_privilege(u, t, 'DELETE') AS del
FROM unnest(ARRAY['olena_user', 'petro_moder', 'taras_admin']) AS u,
     unnest(ARRAY['services', 'clients', 'payments', 'audit_log']) AS t
ORDER BY 1, 2;
