-- =====================================================================
-- ЛР5. Рівень 1, п.3 — два представлення для часто використовуваних запитів
-- =====================================================================
\pset pager off

-- Активні замовлення (черга робіт): клієнт, авто, механік, скільки днів у роботі
CREATE OR REPLACE VIEW v_active_orders AS
SELECT o.order_id,
       status_title(o.status)                       AS status,
       o.created_at::date                           AS created,
       (CURRENT_DATE - o.created_at::date)          AS days_in_work,
       cl.last_name || ' ' || cl.first_name         AS client,
       cl.phone,
       b.name || ' ' || m.name || ', ' || c.plate_number AS car,
       me.last_name || ' ' || left(me.first_name, 1) || '.' AS mechanic,
       o.complaint
FROM orders o
JOIN cars c       ON c.car_id = o.car_id
JOIN clients cl   ON cl.client_id = c.client_id
JOIN models m     ON m.model_id = c.model_id
JOIN brands b     ON b.brand_id = m.brand_id
JOIN mechanics me ON me.mechanic_id = o.mechanic_id
WHERE o.status IN ('new', 'in_progress');

-- Популярність і виручка послуг (лише виконані замовлення)
CREATE OR REPLACE VIEW v_service_stats AS
SELECT s.service_id, s.name AS service, s.category,
       count(*)                          AS times_done,
       sum(os.quantity * os.price)       AS revenue,
       round(avg(os.price), 2)           AS avg_price,
       max(o.completed_at)::date         AS last_done
FROM services s
JOIN order_services os ON os.service_id = s.service_id
JOIN orders o          ON o.order_id = os.order_id AND o.status = 'done'
GROUP BY s.service_id, s.name, s.category;

\echo '--- v_active_orders: 5 найдовших у роботі'
SELECT order_id, status, created, days_in_work, client, car, mechanic
FROM v_active_orders ORDER BY days_in_work DESC, order_id LIMIT 5;

\echo '--- v_service_stats: топ-5 послуг за виручкою'
SELECT service, category, times_done, revenue, avg_price, last_done
FROM v_service_stats ORDER BY revenue DESC LIMIT 5;
