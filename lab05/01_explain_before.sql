-- =====================================================================
-- ЛР5. Рівень 1, п.1 — аналіз продуктивності трьох складних запитів
-- (до створення нових індексів)
-- =====================================================================
\pset pager off
SET max_parallel_workers_per_gather = 0;   -- плани без паралельних воркерів простіше порівнювати

\echo '=== Запит 1. Пошук замовлень за словом у скарзі клієнта (з авто і клієнтом)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.created_at, cl.last_name || ' ' || cl.first_name AS client,
       b.name || ' ' || m.name AS car, o.complaint
FROM orders o
JOIN cars c     ON c.car_id = o.car_id
JOIN clients cl ON cl.client_id = c.client_id
JOIN models m   ON m.model_id = c.model_id
JOIN brands b   ON b.brand_id = m.brand_id
WHERE o.complaint ILIKE '%кондиціонер%'
  AND o.created_at >= TIMESTAMP '2026-06-01'
ORDER BY o.created_at DESC
LIMIT 50;

\echo '=== Запит 2. Замовлення механіка за квартал із сумою робіт'
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.created_at, o.status, cl.last_name, c.plate_number,
       sum(os.quantity * os.price) AS works_total
FROM orders o
JOIN cars c            ON c.car_id = o.car_id
JOIN clients cl        ON cl.client_id = c.client_id
JOIN order_services os ON os.order_id = o.order_id
WHERE o.mechanic_id = 3
  AND o.created_at >= TIMESTAMP '2026-09-01' AND o.created_at < TIMESTAMP '2026-12-01'
GROUP BY o.order_id, o.created_at, o.status, cl.last_name, c.plate_number
ORDER BY o.created_at DESC;

\echo '=== Запит 3. Денна виручка за способами оплати за рік'
EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('month', paid_at) AS month, method,
       count(*) AS payments, sum(amount) AS revenue, round(avg(amount), 2) AS avg_check
FROM payments
WHERE paid_at >= TIMESTAMP '2026-01-01' AND paid_at < TIMESTAMP '2027-01-01'
GROUP BY 1, 2
ORDER BY 1, 2;
