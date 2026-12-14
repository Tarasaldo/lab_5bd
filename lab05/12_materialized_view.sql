-- =====================================================================
-- ЛР5. Рівень 3, п.1 — матеріалізоване представлення з автооновленням
-- mv_monthly_revenue: виручка за місяцями і способами оплати.
-- Звичайний запит агрегує ~284 тис. оплат, а з MV читається ~150 готових рядків.
-- =====================================================================
\pset pager off

DROP MATERIALIZED VIEW IF EXISTS mv_monthly_revenue CASCADE;
CREATE MATERIALIZED VIEW mv_monthly_revenue AS
SELECT date_trunc('month', p.paid_at)::date AS month,
       p.method,
       count(*)                     AS payments,
       count(DISTINCT o.mechanic_id) AS mechanics,
       sum(p.amount)                AS revenue,
       round(avg(p.amount), 2)      AS avg_check,
       max(p.paid_at)               AS last_payment
FROM payments p
JOIN orders o ON o.order_id = p.order_id
GROUP BY 1, 2;

-- унікальний індекс обов'язковий для REFRESH ... CONCURRENTLY (читачі не блокуються)
CREATE UNIQUE INDEX idx_mv_monthly_revenue ON mv_monthly_revenue (month, method);

-- автоматичне оновлення: тригер рівня оператора (FOR EACH STATEMENT) —
-- одне оновлення на весь INSERT/UPDATE/DELETE, а не на кожен рядок
CREATE OR REPLACE FUNCTION trg_refresh_mv_monthly_revenue()
RETURNS TRIGGER AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_revenue;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS payments_refresh_mv ON payments;
CREATE TRIGGER payments_refresh_mv
AFTER INSERT OR UPDATE OR DELETE ON payments
FOR EACH STATEMENT EXECUTE FUNCTION trg_refresh_mv_monthly_revenue();

\echo '--- швидкість: агрегування з таблиць проти читання з MV'
\timing on
SELECT sum(revenue) FROM (
    SELECT date_trunc('month', p.paid_at), p.method, sum(p.amount) AS revenue
    FROM payments p JOIN orders o ON o.order_id = p.order_id GROUP BY 1, 2) t;
SELECT sum(revenue) FROM mv_monthly_revenue;
\timing off

\echo '--- грудень 2026 до нової оплати'
SELECT month, method, payments, revenue, avg_check FROM mv_monthly_revenue
WHERE month = DATE '2026-12-01' ORDER BY method;

INSERT INTO payments (order_id, amount, method) VALUES (19, 2500, 'cash');

\echo '--- після INSERT оплати 2500 грн готівкою (MV оновлено тригером автоматично)'
SELECT month, method, payments, revenue, avg_check FROM mv_monthly_revenue
WHERE month = DATE '2026-12-01' ORDER BY method;
