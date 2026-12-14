-- =====================================================================
-- ЛР5. Рівень 1, п.2 — три індекси для оптимізації повільних запитів
-- =====================================================================
\pset pager off
\timing on

-- 1) Пошук підрядка в скарзі (ILIKE '%...%') звичайний B-tree не прискорює:
--    потрібен GIN-індекс за триграмами (розширення pg_trgm).
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;   -- статистика запитів для моніторингу (рівень 3)
CREATE INDEX IF NOT EXISTS idx_orders_complaint_trgm
    ON orders USING gin (complaint gin_trgm_ops);

-- 2) Замовлення механіка за період: складений індекс (механік, дата) замість
--    індексу лише за mechanic_id — відбираються тільки рядки потрібного кварталу
--    і вже в порядку сортування.
CREATE INDEX IF NOT EXISTS idx_orders_mechanic_created
    ON orders (mechanic_id, created_at DESC);

-- 3) Звіт про виручку: покривний індекс (INCLUDE) містить усі потрібні стовпці,
--    тож запит виконується Index Only Scan без звернення до таблиці.
CREATE INDEX IF NOT EXISTS idx_payments_paid_cover
    ON payments (paid_at) INCLUDE (method, amount);

VACUUM ANALYZE orders;     -- оновлює статистику і карту видимості (потрібна для Index Only Scan)
VACUUM ANALYZE payments;
\timing off

SELECT indexrelname AS index_name, relname AS table_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes
WHERE indexrelname IN ('idx_orders_complaint_trgm', 'idx_orders_mechanic_created', 'idx_payments_paid_cover');
