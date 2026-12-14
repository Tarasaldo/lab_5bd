-- =====================================================================
-- ЛР4. Автосервіс. 03 — збережені процедури та функції
-- Кожна перевіряє вхідні дані та повідомляє про помилку через RAISE EXCEPTION
-- (транзакція при цьому відкочується повністю).
-- =====================================================================

-- 0. Назва статусу замовлення українською — для зрозумілих повідомлень про помилки
CREATE OR REPLACE FUNCTION status_title(p_status VARCHAR)
RETURNS TEXT AS $$
    SELECT CASE p_status
        WHEN 'new'         THEN 'Нове'
        WHEN 'in_progress' THEN 'У роботі'
        WHEN 'done'        THEN 'Виконано'
        WHEN 'cancelled'   THEN 'Скасовано'
        ELSE p_status
    END;
$$ LANGUAGE sql IMMUTABLE;

-- 1. Створення замовлення-наряду разом із переліком послуг.
--    Ціна кожної послуги фіксується на момент замовлення.
CREATE OR REPLACE FUNCTION create_order(
    p_car_id      INT,
    p_mechanic_id INT,
    p_service_ids INT[],
    p_mileage     INT DEFAULT NULL,
    p_complaint   TEXT DEFAULT NULL
) RETURNS INT AS $$
DECLARE
    v_order_id INT;
    v_active   BOOLEAN;
    v_missing  INT;
    v_last_mileage INT;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cars WHERE car_id = p_car_id) THEN
        RAISE EXCEPTION 'Автомобіль з id=% не знайдено', p_car_id USING ERRCODE = 'no_data_found';
    END IF;

    SELECT is_active INTO v_active FROM mechanics WHERE mechanic_id = p_mechanic_id;
    IF v_active IS NULL THEN
        RAISE EXCEPTION 'Механіка з id=% не знайдено', p_mechanic_id USING ERRCODE = 'no_data_found';
    ELSIF NOT v_active THEN
        RAISE EXCEPTION 'Механік з id=% не працює в автосервісі', p_mechanic_id;
    END IF;

    IF p_service_ids IS NULL OR cardinality(p_service_ids) = 0 THEN
        RAISE EXCEPTION 'Замовлення має містити хоча б одну послугу';
    END IF;

    SELECT COUNT(*) INTO v_missing
    FROM unnest(p_service_ids) AS s(id)
    WHERE NOT EXISTS (SELECT 1 FROM services WHERE service_id = s.id);
    IF v_missing > 0 THEN
        RAISE EXCEPTION 'Серед послуг є неіснуючі (%)', v_missing;
    END IF;

    -- пробіг не може зменшуватися порівняно з попереднім візитом
    SELECT MAX(mileage) INTO v_last_mileage FROM orders WHERE car_id = p_car_id;
    IF p_mileage IS NOT NULL AND v_last_mileage IS NOT NULL AND p_mileage < v_last_mileage THEN
        RAISE EXCEPTION 'Пробіг % км менший за попередній (% км)', p_mileage, v_last_mileage;
    END IF;

    INSERT INTO orders (car_id, mechanic_id, mileage, complaint)
    VALUES (p_car_id, p_mechanic_id, p_mileage, p_complaint)
    RETURNING order_id INTO v_order_id;

    INSERT INTO order_services (order_id, service_id, quantity, price)
    SELECT v_order_id, s.service_id, COUNT(*), s.price
    FROM unnest(p_service_ids) AS u(id)
    JOIN services s ON s.service_id = u.id
    GROUP BY s.service_id, s.price;

    RETURN v_order_id;
END;
$$ LANGUAGE plpgsql;


-- 2. Додавання запчастини до замовлення. Наявність на складі перевіряє
--    і списує тригер trg_order_parts_stock (04_create_triggers.sql).
CREATE OR REPLACE FUNCTION add_part_to_order(
    p_order_id INT,
    p_part_id  INT,
    p_quantity INT
) RETURNS NUMERIC AS $$
DECLARE
    v_status VARCHAR;
    v_price  NUMERIC;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Кількість має бути додатною';
    END IF;

    SELECT status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF v_status IS NULL THEN
        RAISE EXCEPTION 'Замовлення % не знайдено', p_order_id USING ERRCODE = 'no_data_found';
    ELSIF v_status IN ('done', 'cancelled') THEN
        RAISE EXCEPTION 'Замовлення % має статус «%», змінювати його не можна', p_order_id, status_title(v_status);
    END IF;

    SELECT price INTO v_price FROM parts WHERE part_id = p_part_id;
    IF v_price IS NULL THEN
        RAISE EXCEPTION 'Запчастину % не знайдено', p_part_id USING ERRCODE = 'no_data_found';
    END IF;

    -- якщо запчастина вже є в замовленні — збільшуємо кількість
    INSERT INTO order_parts (order_id, part_id, quantity, price)
    VALUES (p_order_id, p_part_id, p_quantity, v_price)
    ON CONFLICT (order_id, part_id)
    DO UPDATE SET quantity = order_parts.quantity + EXCLUDED.quantity;

    RETURN v_price * p_quantity;
END;
$$ LANGUAGE plpgsql;


-- 3. Зміна статусу замовлення з перевіркою допустимих переходів.
--    При скасуванні запчастини повертаються на склад (через тригер на DELETE).
CREATE OR REPLACE PROCEDURE change_order_status(
    p_order_id   INT,
    p_new_status VARCHAR
) LANGUAGE plpgsql AS $$
DECLARE
    v_old VARCHAR;
BEGIN
    SELECT status INTO v_old FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF v_old IS NULL THEN
        RAISE EXCEPTION 'Замовлення % не знайдено', p_order_id USING ERRCODE = 'no_data_found';
    END IF;

    IF NOT (
        (v_old = 'new'         AND p_new_status IN ('in_progress', 'cancelled')) OR
        (v_old = 'in_progress' AND p_new_status IN ('done', 'cancelled'))
    ) THEN
        RAISE EXCEPTION 'Недопустимий перехід статусу: «%» → «%»', status_title(v_old), status_title(p_new_status);
    END IF;

    IF p_new_status = 'done' AND NOT EXISTS (SELECT 1 FROM order_services WHERE order_id = p_order_id) THEN
        RAISE EXCEPTION 'Не можна завершити замовлення без жодної послуги';
    END IF;

    IF p_new_status = 'cancelled' THEN
        DELETE FROM order_parts WHERE order_id = p_order_id;  -- тригер поверне запчастини на склад
    END IF;

    UPDATE orders
    SET status = p_new_status,
        completed_at = CASE WHEN p_new_status = 'done' THEN CURRENT_TIMESTAMP END
    WHERE order_id = p_order_id;
END;
$$;


-- 4. Реєстрація оплати: лише для виконаних замовлень і не більше залишку боргу.
CREATE OR REPLACE FUNCTION register_payment(
    p_order_id INT,
    p_amount   NUMERIC,
    p_method   VARCHAR
) RETURNS NUMERIC AS $$
DECLARE
    v_status VARCHAR;
    v_total  NUMERIC;
    v_paid   NUMERIC;
BEGIN
    SELECT status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF v_status IS NULL THEN
        RAISE EXCEPTION 'Замовлення % не знайдено', p_order_id USING ERRCODE = 'no_data_found';
    ELSIF v_status <> 'done' THEN
        RAISE EXCEPTION 'Оплатити можна лише виконане замовлення (поточний статус: «%»)', status_title(v_status);
    END IF;

    v_total := order_total(p_order_id);
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = p_order_id;

    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Сума оплати має бути додатною';
    ELSIF p_amount > v_total - v_paid THEN
        RAISE EXCEPTION 'Сума % перевищує залишок до оплати %', p_amount, v_total - v_paid;
    END IF;

    INSERT INTO payments (order_id, amount, method) VALUES (p_order_id, p_amount, p_method);
    RETURN v_total - v_paid - p_amount;   -- залишок боргу
END;
$$ LANGUAGE plpgsql;


-- 5. Допоміжна функція: повна вартість замовлення (послуги + запчастини)
CREATE OR REPLACE FUNCTION order_total(p_order_id INT)
RETURNS NUMERIC AS $$
    SELECT COALESCE((SELECT SUM(quantity * price) FROM order_services WHERE order_id = p_order_id), 0)
         + COALESCE((SELECT SUM(quantity * price) FROM order_parts    WHERE order_id = p_order_id), 0);
$$ LANGUAGE sql STABLE;


-- 6. Звіт по механіках за період (для сторінки звітів і PDF)
CREATE OR REPLACE FUNCTION mechanic_report(p_from DATE, p_to DATE)
RETURNS TABLE (
    mechanic       TEXT,
    specialization VARCHAR,
    orders_done    BIGINT,
    hours_worked   NUMERIC,
    services_sum   NUMERIC,
    salary         NUMERIC
) AS $$
    SELECT m.last_name || ' ' || m.first_name,
           m.specialization,
           COUNT(DISTINCT o.order_id),
           COALESCE(SUM(os.quantity * s.duration_hours), 0),
           COALESCE(SUM(os.quantity * os.price), 0),
           ROUND(COALESCE(SUM(os.quantity * s.duration_hours), 0) * m.hourly_rate, 2)
    FROM mechanics m
    LEFT JOIN orders o ON o.mechanic_id = m.mechanic_id
                      AND o.status = 'done'
                      AND o.completed_at::date BETWEEN p_from AND p_to
    LEFT JOIN order_services os ON os.order_id = o.order_id
    LEFT JOIN services s ON s.service_id = os.service_id
    GROUP BY m.mechanic_id
    ORDER BY 5 DESC;
$$ LANGUAGE sql STABLE;
