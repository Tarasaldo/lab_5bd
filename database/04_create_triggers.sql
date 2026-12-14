-- =====================================================================
-- ЛР4. Автосервіс. 04 — тригери
-- (тригер журналювання всіх змін — у 07_create_audit.sql)
-- =====================================================================

-- 1. Облік складу: додавання запчастини в замовлення списує її зі складу,
--    зміна кількості — коригує, видалення — повертає на склад.
CREATE OR REPLACE FUNCTION trg_order_parts_stock()
RETURNS TRIGGER AS $$
DECLARE
    v_need INT;
    v_left INT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        UPDATE parts SET stock_qty = stock_qty + OLD.quantity WHERE part_id = OLD.part_id;
        RETURN OLD;
    END IF;

    v_need := NEW.quantity - CASE WHEN TG_OP = 'UPDATE' THEN OLD.quantity ELSE 0 END;

    UPDATE parts SET stock_qty = stock_qty - v_need
    WHERE part_id = NEW.part_id AND stock_qty >= v_need
    RETURNING stock_qty INTO v_left;

    IF NOT FOUND THEN
        SELECT stock_qty INTO v_left FROM parts WHERE part_id = NEW.part_id;
        RAISE EXCEPTION 'Недостатньо запчастини % на складі: потрібно %, є %', NEW.part_id, v_need, v_left
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER order_parts_stock
BEFORE INSERT OR UPDATE OF quantity OR DELETE ON order_parts
FOR EACH ROW EXECUTE FUNCTION trg_order_parts_stock();


-- 2. Ціна позиції за замовчуванням береться з каталогу (якщо не передана явно)
CREATE OR REPLACE FUNCTION trg_fill_item_price()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.price IS NULL THEN
        IF TG_TABLE_NAME = 'order_services' THEN
            SELECT price INTO NEW.price FROM services WHERE service_id = NEW.service_id;
        ELSE
            SELECT price INTO NEW.price FROM parts WHERE part_id = NEW.part_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER order_services_fill_price BEFORE INSERT ON order_services
FOR EACH ROW EXECUTE FUNCTION trg_fill_item_price();
CREATE TRIGGER order_parts_fill_price BEFORE INSERT ON order_parts
FOR EACH ROW EXECUTE FUNCTION trg_fill_item_price();


-- 3. Закрите замовлення (done / cancelled) змінювати не можна:
--    ні його позиції, ні саме замовлення.
CREATE OR REPLACE FUNCTION trg_lock_closed_order_items()
RETURNS TRIGGER AS $$
DECLARE
    v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM orders
    WHERE order_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.order_id ELSE NEW.order_id END;

    -- v_status IS NULL: замовлення вже видаляється (каскад) — дозволяємо
    IF v_status IN ('done', 'cancelled') THEN
        RAISE EXCEPTION 'Замовлення має статус «%», його позиції змінювати не можна', status_title(v_status);
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER order_services_lock BEFORE INSERT OR UPDATE OR DELETE ON order_services
FOR EACH ROW EXECUTE FUNCTION trg_lock_closed_order_items();
CREATE TRIGGER order_parts_lock BEFORE INSERT OR UPDATE OR DELETE ON order_parts
FOR EACH ROW EXECUTE FUNCTION trg_lock_closed_order_items();


-- 4. Замовлення: автоматичний updated_at, completed_at і контроль статусу
CREATE OR REPLACE FUNCTION trg_orders_before_update()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.status IN ('done', 'cancelled') AND NEW IS DISTINCT FROM OLD THEN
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

CREATE TRIGGER orders_before_update
BEFORE UPDATE ON orders
FOR EACH ROW EXECUTE FUNCTION trg_orders_before_update();
