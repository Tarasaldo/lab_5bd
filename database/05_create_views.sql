-- =====================================================================
-- ЛР4. Автосервіс. 05 — представлення
-- =====================================================================

-- 1. Повна інформація про замовлення: клієнт, авто, механік, суми, стан оплати
CREATE OR REPLACE VIEW v_order_details AS
WITH s AS (SELECT order_id, SUM(quantity * price) AS services_sum FROM order_services GROUP BY order_id),
     p AS (SELECT order_id, SUM(quantity * price) AS parts_sum    FROM order_parts    GROUP BY order_id),
     pay AS (SELECT order_id, SUM(amount) AS paid FROM payments GROUP BY order_id)
SELECT o.order_id,
       o.status,
       o.created_at,
       o.completed_at,
       o.mileage,
       o.complaint,
       c.client_id,
       c.last_name || ' ' || c.first_name          AS client_name,
       c.phone                                     AS client_phone,
       car.car_id,
       b.name || ' ' || m.name                     AS car_model,
       car.plate_number,
       mech.mechanic_id,
       mech.last_name || ' ' || mech.first_name    AS mechanic_name,
       COALESCE(s.services_sum, 0)                 AS services_sum,
       COALESCE(p.parts_sum, 0)                    AS parts_sum,
       COALESCE(s.services_sum, 0) + COALESCE(p.parts_sum, 0) AS total,
       COALESCE(pay.paid, 0)                       AS paid,
       CASE
           WHEN o.status <> 'done' THEN '—'
           WHEN COALESCE(pay.paid, 0) = 0 THEN 'не оплачено'
           WHEN COALESCE(pay.paid, 0) < COALESCE(s.services_sum, 0) + COALESCE(p.parts_sum, 0) THEN 'частково'
           ELSE 'оплачено'
       END                                         AS payment_status
FROM orders o
JOIN cars car       ON car.car_id = o.car_id
JOIN clients c      ON c.client_id = car.client_id
JOIN models m       ON m.model_id = car.model_id
JOIN brands b       ON b.brand_id = m.brand_id
JOIN mechanics mech ON mech.mechanic_id = o.mechanic_id
LEFT JOIN s   ON s.order_id = o.order_id
LEFT JOIN p   ON p.order_id = o.order_id
LEFT JOIN pay ON pay.order_id = o.order_id;

-- 2. Завантаженість механіків: активні замовлення та виконана робота
CREATE OR REPLACE VIEW v_mechanic_workload AS
SELECT m.mechanic_id,
       m.last_name || ' ' || m.first_name AS mechanic_name,
       m.specialization,
       m.is_active,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.status IN ('new', 'in_progress')) AS open_orders,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.status = 'done')                  AS done_orders,
       COALESCE(SUM(os.quantity * sv.duration_hours) FILTER (WHERE o.status = 'done'), 0) AS hours_done
FROM mechanics m
LEFT JOIN orders o          ON o.mechanic_id = m.mechanic_id
LEFT JOIN order_services os ON os.order_id = o.order_id
LEFT JOIN services sv       ON sv.service_id = os.service_id
GROUP BY m.mechanic_id;

-- 3. Запчастини, які потрібно дозамовити
CREATE OR REPLACE VIEW v_low_stock_parts AS
SELECT part_id, name, part_number, stock_qty, min_stock,
       GREATEST(min_stock * 2 - stock_qty, 1) AS to_order,
       price
FROM parts
WHERE stock_qty <= min_stock;

-- 4. Клієнти з кількістю авто, візитів та сумою витрат
CREATE OR REPLACE VIEW v_client_summary AS
SELECT c.client_id,
       c.last_name || ' ' || c.first_name AS client_name,
       c.phone,
       c.email,
       COUNT(DISTINCT car.car_id) AS cars_count,
       COUNT(DISTINCT d.order_id) FILTER (WHERE d.status = 'done') AS visits,
       COALESCE(SUM(d.total) FILTER (WHERE d.status = 'done'), 0)  AS spent,
       MAX(d.created_at) AS last_visit
FROM clients c
LEFT JOIN cars car         ON car.client_id = c.client_id
LEFT JOIN v_order_details d ON d.car_id = car.car_id
GROUP BY c.client_id;
