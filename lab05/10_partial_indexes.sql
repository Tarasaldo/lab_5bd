-- =====================================================================
-- ЛР5. Рівень 2, п.4 — часткові індекси для запитів з умовами WHERE
-- =====================================================================
\pset pager off
SET max_parallel_workers_per_gather = 0;

\echo '=== A. Черга активних замовлень механіка (status IN new/in_progress — ~0,4 % рядків)'
\echo '--- до створення індексу'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT order_id, created_at, status FROM orders
WHERE status IN ('new', 'in_progress') AND mechanic_id = 4
ORDER BY created_at;

CREATE INDEX IF NOT EXISTS idx_orders_active_mechanic
    ON orders (mechanic_id, created_at)
    WHERE status IN ('new', 'in_progress');

\echo '--- після створення індексу'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT order_id, created_at, status FROM orders
WHERE status IN ('new', 'in_progress') AND mechanic_id = 4
ORDER BY created_at;

\echo '=== B. Великі оплати (amount >= 6000 грн) за місяць'
\echo '--- до створення індексу'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT payment_id, order_id, amount, paid_at FROM payments
WHERE amount >= 6000 AND paid_at >= TIMESTAMP '2026-10-01' AND paid_at < TIMESTAMP '2026-11-01'
ORDER BY amount DESC;

CREATE INDEX IF NOT EXISTS idx_payments_big
    ON payments (paid_at, amount)
    WHERE amount >= 6000;
ANALYZE payments;

\echo '--- після створення індексу'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT payment_id, order_id, amount, paid_at FROM payments
WHERE amount >= 6000 AND paid_at >= TIMESTAMP '2026-10-01' AND paid_at < TIMESTAMP '2026-11-01'
ORDER BY amount DESC;

\echo '=== C. Розмір часткових індексів порівняно з повними'
CREATE INDEX idx_tmp_full_orders ON orders (mechanic_id, created_at);
CREATE INDEX idx_tmp_full_payments ON payments (paid_at, amount);
SELECT c.relname AS index_name,
       CASE WHEN i.indpred IS NULL THEN 'повний' ELSE 'частковий' END AS kind,
       c.reltuples::bigint AS entries,
       pg_size_pretty(pg_relation_size(c.oid)) AS size
FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
WHERE c.relname IN ('idx_orders_active_mechanic', 'idx_tmp_full_orders', 'idx_payments_big', 'idx_tmp_full_payments')
ORDER BY c.relname;
DROP INDEX idx_tmp_full_orders, idx_tmp_full_payments;   -- лише для порівняння
