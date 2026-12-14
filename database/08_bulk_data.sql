-- =====================================================================
-- ЛР5. Автосервіс. 08 — великий обсяг тестових даних для аналізу продуктивності
--
-- На 30 замовленнях з ЛР4 будь-який запит виконується за частки мілісекунди
-- і планувальник завжди обирає послідовне сканування, тому для EXPLAIN ANALYZE
-- згенеровано дані за 4 роки роботи автосервісу:
--   20 000 клієнтів, 30 000 авто, 300 000 замовлень, ~600 000 рядків робіт,
--   ~255 000 оплат.
-- Тригери під час масового завантаження вимкнено (session_replication_role),
-- щоб історичні дані не потрапляли в журнал і не блокувалися перевірками.
-- =====================================================================

SET session_replication_role = replica;
SELECT setseed(0.42);   -- відтворювані «випадкові» дані

-- клієнти
INSERT INTO clients (last_name, first_name, phone, email, registered_at)
SELECT (ARRAY['Коваленко','Бондаренко','Ткачук','Кравчук','Олійник','Шевчук','Поліщук','Мельник',
              'Савчук','Бойко','Марчук','Лисенко','Гнатюк','Павлюк','Романюк','Климчук'])[1 + (i % 16)],
       (ARRAY['Іван','Олена','Андрій','Марія','Петро','Наталія','Сергій','Ірина','Олег','Тетяна',
              'Василь','Юлія'])[1 + (i % 12)],
       '+38091' || lpad(i::text, 7, '0'),
       'client' || i || '@mail.test',
       DATE '2022-01-01' + (random() * 1460)::int
FROM generate_series(1, 20000) AS i;

-- автомобілі (VIN і номер унікальні, у VIN немає літер I, O, Q)
INSERT INTO cars (client_id, model_id, vin, plate_number, year, color)
SELECT (SELECT min(client_id) FROM clients WHERE email LIKE '%@mail.test') + (i % 20000),
       1 + (random() * ((SELECT count(*) FROM models) - 1))::int,
       'BULK' || lpad(i::text, 13, '0'),
       'X' || lpad(i::text, 6, '0') || 'Z',
       2000 + (random() * 25)::int,
       (ARRAY['білий','чорний','сірий','синій','червоний','срібний','зелений'])[1 + (random() * 6)::int]
FROM generate_series(1, 30000) AS i;

-- замовлення за 2023–2026 роки
INSERT INTO orders (car_id, mechanic_id, status, mileage, complaint, created_at, completed_at)
SELECT car_id, mechanic_id,
       status, mileage, complaint, created_at,
       CASE WHEN status = 'done' THEN created_at + make_interval(hours => 1 + (random() * 72)::int) END
FROM (
    SELECT (SELECT min(car_id) FROM cars WHERE vin LIKE 'BULK%') + (random() * 29999)::int AS car_id,
           1 + (random() * 9)::int AS mechanic_id,
           ts AS created_at,
           CASE
               WHEN ts > TIMESTAMP '2026-11-25' THEN (ARRAY['new','in_progress'])[1 + (random())::int]
               WHEN random() < 0.05 THEN 'cancelled'
               ELSE 'done'
           END AS status,
           10000 + (random() * 290000)::int AS mileage,
           (ARRAY['Планове ТО','Стук у підвісці','Скрип гальм','Не заводиться зранку',
                  'Горить Check Engine','Вібрація на швидкості','Заміна шин','Підтікає масло',
                  'Не працює кондиціонер','Тягне вбік','Шум у коробці передач','Перегрів двигуна',
                  'Розряджається акумулятор','Діагностика перед купівлею','Не світить фара'])[1 + (random() * 14)::int]
           || ' (звернення ' || g || ')' AS complaint
    FROM generate_series(1, 300000) AS g,
         LATERAL (SELECT TIMESTAMP '2023-01-01' + random() * (TIMESTAMP '2026-12-01' - TIMESTAMP '2023-01-01') + g * interval '0 second' AS ts) t
) s;

-- роботи: 1–3 різні послуги на замовлення
INSERT INTO order_services (order_id, service_id, quantity, price)
SELECT o.order_id, s.service_id, 1, s.price
FROM orders o
CROSS JOIN LATERAL (
    SELECT service_id, price FROM services
    WHERE o.order_id IS NOT NULL
    ORDER BY random()
    LIMIT 1 + (o.order_id % 3)
) s
WHERE o.complaint LIKE '%(звернення %';

-- оплати виконаних замовлень (одна оплата на суму всіх робіт)
INSERT INTO payments (order_id, amount, method, paid_at)
SELECT o.order_id, t.total,
       (ARRAY['cash','card','card','transfer'])[1 + (o.order_id % 4)],
       o.completed_at + interval '15 minutes'
FROM orders o
JOIN (SELECT order_id, sum(quantity * price) AS total FROM order_services GROUP BY order_id) t USING (order_id)
WHERE o.status = 'done' AND o.complaint LIKE '%(звернення %';

SET session_replication_role = DEFAULT;
ANALYZE;
