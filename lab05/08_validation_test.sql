\pset pager off
\set ON_ERROR_STOP off
\echo '--- замовлення для перевірки'
SELECT order_id, status, order_total(order_id) AS total,
       (SELECT COALESCE(sum(amount), 0) FROM payments p WHERE p.order_id = o.order_id) AS paid
FROM orders o WHERE order_id IN (19, 22, 23) ORDER BY order_id;

\echo '--- 1) коректна часткова оплата замовлення в роботі — проходить'
INSERT INTO payments (order_id, amount, method) VALUES (19, 500, 'card') RETURNING payment_id, order_id, amount;
\echo '--- 2) переплата — відхилено'
INSERT INTO payments (order_id, amount, method) VALUES (19, 999999, 'cash');
\echo '--- 3) оплата нового замовлення — відхилено'
INSERT INTO payments (order_id, amount, method) VALUES (22, 100, 'cash');
\echo '--- 4) оплата скасованого замовлення — відхилено'
INSERT INTO payments (order_id, amount, method) VALUES (23, 100, 'card');
\echo '--- 5) дата оплати в майбутньому — відхилено'
INSERT INTO payments (order_id, amount, method, paid_at) VALUES (19, 10, 'card', now() + interval '3 days');
\echo '--- 6) некоректний спосіб оплати — відхиляє CHECK-обмеження таблиці'
INSERT INTO payments (order_id, amount, method) VALUES (19, 10, 'bitcoin');
\echo '--- оплати замовлення 19 після перевірок'
SELECT payment_id, order_id, amount, method, paid_at::timestamp(0) FROM payments WHERE order_id = 19 ORDER BY payment_id;
