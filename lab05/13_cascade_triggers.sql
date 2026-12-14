-- =====================================================================
-- ЛР5. Рівень 3, п.2 — каскадні тригери для бізнес-логіки
--
-- Ланцюжок: оплата → замовлення → клієнт → програма лояльності
--   1) payments  AFTER INSERT/UPDATE/DELETE → перераховує orders.paid_total;
--   2) orders    BEFORE UPDATE OF paid_total → змінює clients.total_spent на різницю
--                і позначає замовлення повністю оплаченим (is_paid);
--   3) clients   BEFORE UPDATE OF total_spent → визначає рівень лояльності
--                (знижка) і записує підвищення рівня в loyalty_history.
-- =====================================================================
\pset pager off

ALTER TABLE orders  ADD COLUMN IF NOT EXISTS paid_total NUMERIC(12, 2) NOT NULL DEFAULT 0;
ALTER TABLE orders  ADD COLUMN IF NOT EXISTS is_paid    BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE clients ADD COLUMN IF NOT EXISTS total_spent   NUMERIC(12, 2) NOT NULL DEFAULT 0;
ALTER TABLE clients ADD COLUMN IF NOT EXISTS loyalty_level VARCHAR(10) NOT NULL DEFAULT 'standard'
    CHECK (loyalty_level IN ('standard', 'silver', 'gold', 'platinum'));

CREATE TABLE IF NOT EXISTS loyalty_history (
    id         SERIAL PRIMARY KEY,
    client_id  INT NOT NULL REFERENCES clients(client_id) ON DELETE CASCADE,
    old_level  VARCHAR(10) NOT NULL,
    new_level  VARCHAR(10) NOT NULL,
    total      NUMERIC(12, 2) NOT NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT clock_timestamp()
);

-- Рівень лояльності за сумою витрат (знижка: 0 / 3 / 5 / 10 %)
CREATE OR REPLACE FUNCTION loyalty_level_for(p_total NUMERIC)
RETURNS VARCHAR AS $$
    SELECT CASE WHEN p_total >= 50000 THEN 'platinum'
                WHEN p_total >= 20000 THEN 'gold'
                WHEN p_total >= 8000  THEN 'silver'
                ELSE 'standard' END;
$$ LANGUAGE sql IMMUTABLE;

-- Тригер ЛР4 забороняв будь-які зміни закритого замовлення; тепер дозволено
-- змінювати лише службові поля оплати (їх змінюють каскадні тригери)
CREATE OR REPLACE FUNCTION trg_orders_before_update()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.status IN ('done', 'cancelled')
       AND (to_jsonb(NEW) - 'paid_total' - 'is_paid' - 'updated_at')
           IS DISTINCT FROM (to_jsonb(OLD) - 'paid_total' - 'is_paid' - 'updated_at') THEN
        RAISE EXCEPTION 'Замовлення % закрите (статус «%»)', OLD.order_id, status_title(OLD.status);
    END IF;
    IF NEW.status <> OLD.status THEN
        IF NOT ((OLD.status = 'new' AND NEW.status IN ('in_progress', 'cancelled'))
             OR (OLD.status = 'in_progress' AND NEW.status IN ('done', 'cancelled'))) THEN
            RAISE EXCEPTION 'Недопустимий перехід статусу: «%» → «%»', status_title(OLD.status), status_title(NEW.status);
        END IF;
        NEW.completed_at := CASE WHEN NEW.status = 'done' THEN CURRENT_TIMESTAMP END;
    END IF;
    NEW.updated_at := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 1) payments → orders
CREATE OR REPLACE FUNCTION trg_cascade_payment_to_order()
RETURNS TRIGGER AS $$
DECLARE v_id INT;
BEGIN
    FOR v_id IN SELECT DISTINCT x FROM unnest(ARRAY[
                    CASE WHEN TG_OP <> 'INSERT' THEN OLD.order_id END,
                    CASE WHEN TG_OP <> 'DELETE' THEN NEW.order_id END]) AS x WHERE x IS NOT NULL
    LOOP
        UPDATE orders
        SET paid_total = (SELECT COALESCE(sum(amount), 0) FROM payments WHERE order_id = v_id)
        WHERE order_id = v_id;
    END LOOP;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

-- 2) orders → clients
CREATE OR REPLACE FUNCTION trg_cascade_order_to_client()
RETURNS TRIGGER AS $$
BEGIN
    NEW.is_paid := NEW.paid_total >= order_total(NEW.order_id) AND NEW.paid_total > 0;
    IF NEW.paid_total IS DISTINCT FROM OLD.paid_total THEN
        UPDATE clients
        SET total_spent = total_spent + (NEW.paid_total - OLD.paid_total)
        WHERE client_id = (SELECT client_id FROM cars WHERE car_id = NEW.car_id);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 3) clients → рівень лояльності + історія
CREATE OR REPLACE FUNCTION trg_cascade_client_loyalty()
RETURNS TRIGGER AS $$
BEGIN
    NEW.loyalty_level := loyalty_level_for(NEW.total_spent);
    IF NEW.loyalty_level <> OLD.loyalty_level THEN
        INSERT INTO loyalty_history (client_id, old_level, new_level, total)
        VALUES (NEW.client_id, OLD.loyalty_level, NEW.loyalty_level, NEW.total_spent);
        RAISE NOTICE 'Клієнт %: рівень лояльності % → %', NEW.client_id, OLD.loyalty_level, NEW.loyalty_level;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_cascade ON payments;
CREATE TRIGGER payments_cascade
AFTER INSERT OR UPDATE OF amount, order_id OR DELETE ON payments
FOR EACH ROW EXECUTE FUNCTION trg_cascade_payment_to_order();

DROP TRIGGER IF EXISTS orders_cascade_paid ON orders;
CREATE TRIGGER orders_cascade_paid
BEFORE UPDATE OF paid_total ON orders
FOR EACH ROW EXECUTE FUNCTION trg_cascade_order_to_client();

DROP TRIGGER IF EXISTS clients_loyalty ON clients;
CREATE TRIGGER clients_loyalty
BEFORE UPDATE OF total_spent ON clients
FOR EACH ROW EXECUTE FUNCTION trg_cascade_client_loyalty();

-- Початкове заповнення нових полів для наявних даних (без запуску тригерів)
SET session_replication_role = replica;
UPDATE orders o SET paid_total = p.s, is_paid = TRUE
FROM (SELECT order_id, sum(amount) s FROM payments GROUP BY order_id) p
WHERE p.order_id = o.order_id;
UPDATE orders SET is_paid = paid_total >= order_total(order_id) AND paid_total > 0 WHERE order_id < 100;
UPDATE clients c SET total_spent = t.s, loyalty_level = loyalty_level_for(t.s)
FROM (SELECT ca.client_id, sum(o.paid_total) s FROM orders o JOIN cars ca USING (car_id) GROUP BY 1) t
WHERE t.client_id = c.client_id;
SET session_replication_role = DEFAULT;

\echo '--- розподіл клієнтів за рівнями лояльності'
SELECT loyalty_level, count(*) AS clients, min(total_spent), max(total_spent)
FROM clients GROUP BY 1 ORDER BY min(total_spent);
