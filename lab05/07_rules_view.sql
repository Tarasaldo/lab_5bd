-- =====================================================================
-- ЛР5. Рівень 2, п.1 — складне представлення, оновлюване через правила (RULES)
-- v_order_card об'єднує замовлення, авто і клієнта (3 таблиці), тому
-- автоматично не оновлюється. Правила визначають, що робить UPDATE і DELETE.
-- =====================================================================
\pset pager off

CREATE OR REPLACE VIEW v_order_card AS
SELECT o.order_id, o.status, o.mileage, o.complaint,
       c.car_id, c.plate_number, c.color,
       cl.client_id, cl.last_name, cl.first_name, cl.phone, cl.email
FROM orders o
JOIN cars c     ON c.car_id = o.car_id
JOIN clients cl ON cl.client_id = c.client_id;

-- UPDATE: дозволено змінювати пробіг і скаргу (orders), колір авто (cars)
-- та контакти клієнта (clients); статус, ПІБ і номер авто — лише через основні таблиці
CREATE OR REPLACE RULE v_order_card_update AS
ON UPDATE TO v_order_card
DO INSTEAD (
    UPDATE orders  SET mileage = NEW.mileage, complaint = NEW.complaint
     WHERE order_id = OLD.order_id
       AND (mileage, complaint) IS DISTINCT FROM (NEW.mileage, NEW.complaint);
    UPDATE cars    SET color = NEW.color
     WHERE car_id = OLD.car_id AND color IS DISTINCT FROM NEW.color;
    UPDATE clients SET phone = NEW.phone, email = NEW.email
     WHERE client_id = OLD.client_id AND (phone, email) IS DISTINCT FROM (NEW.phone, NEW.email);
);

-- DELETE через картку: нове замовлення не видаляється, а скасовується
CREATE OR REPLACE RULE v_order_card_delete AS
ON DELETE TO v_order_card
DO INSTEAD
    UPDATE orders SET status = 'cancelled'
    WHERE order_id = OLD.order_id AND status = 'new';

\echo '--- до змін'
SELECT order_id, status, mileage, complaint, plate_number, color, last_name, phone, email
FROM v_order_card WHERE order_id IN (22, 23) ORDER BY order_id;

UPDATE v_order_card
SET mileage = 154321, complaint = complaint || '; клієнт просить перевірити і гальма',
    color = 'графітовий', phone = '+380671112233', email = 'yakovchuk.new@gmail.com'
WHERE order_id = 22;
DELETE FROM v_order_card WHERE order_id = 23;

\echo '--- після UPDATE (замовлення 22) і DELETE (замовлення 23) через представлення'
SELECT order_id, status, mileage, complaint, plate_number, color, last_name, phone, email
FROM v_order_card WHERE order_id IN (22, 23) ORDER BY order_id;

\echo '--- правила представлення'
SELECT rulename, CASE ev_type WHEN '2' THEN 'UPDATE' WHEN '4' THEN 'DELETE' END AS event, is_instead
FROM pg_rewrite WHERE ev_class = 'v_order_card'::regclass AND rulename <> '_RETURN';
