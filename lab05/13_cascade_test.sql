\pset pager off
\echo '--- стан до оплати: замовлення 19 і його клієнт'
SELECT o.order_id, o.status, order_total(o.order_id) AS total, o.paid_total, o.is_paid,
       cl.client_id, cl.last_name, cl.total_spent, cl.loyalty_level
FROM orders o JOIN cars c USING (car_id) JOIN clients cl USING (client_id) WHERE o.order_id = 19;

\echo '--- одна вставка в payments запускає ланцюжок з трьох тригерів'
INSERT INTO payments (order_id, amount, method) VALUES (19, 4600, 'transfer');

SELECT o.order_id, order_total(o.order_id) AS total, o.paid_total, o.is_paid,
       cl.client_id, cl.total_spent, cl.loyalty_level
FROM orders o JOIN cars c USING (car_id) JOIN clients cl USING (client_id) WHERE o.order_id = 19;
SELECT * FROM loyalty_history ORDER BY id DESC LIMIT 3;

\echo '--- повернення коштів (DELETE оплати) — каскад працює у зворотному напрямку'
DELETE FROM payments WHERE order_id = 19 AND amount = 4600;
SELECT o.order_id, o.paid_total, o.is_paid, cl.total_spent, cl.loyalty_level
FROM orders o JOIN cars c USING (car_id) JOIN clients cl USING (client_id) WHERE o.order_id = 19;

\echo '--- журнал audit_log фіксує всі три рівні каскаду'
SELECT audit_id, operation, table_name, record_id, changed_fields
FROM audit_log ORDER BY audit_id DESC LIMIT 6;
