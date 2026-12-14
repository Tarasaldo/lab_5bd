-- =====================================================================
-- ЛР5. Рівень 2, п.2 — тригер валідації перед вставкою (BEFORE INSERT/UPDATE)
-- Оплата відхиляється, якщо:
--   * замовлення нове або скасоване (оплачують лише роботи «в роботі» чи виконані);
--   * сума більша за непогашений залишок (переплата);
--   * дата оплати в майбутньому або раніша за створення замовлення.
-- =====================================================================
\pset pager off

CREATE OR REPLACE FUNCTION trg_validate_payment()
RETURNS TRIGGER AS $$
DECLARE
    v_status  VARCHAR;
    v_created TIMESTAMP;
    v_total   NUMERIC;
    v_paid    NUMERIC;
BEGIN
    SELECT status, created_at INTO v_status, v_created FROM orders WHERE order_id = NEW.order_id;

    IF v_status IN ('new', 'cancelled') THEN
        RAISE EXCEPTION 'Оплата відхилена: замовлення № % має статус «%»', NEW.order_id, status_title(v_status)
            USING ERRCODE = 'check_violation', HINT = 'Оплачувати можна замовлення «У роботі» або «Виконано».';
    END IF;

    IF NEW.paid_at > CURRENT_TIMESTAMP + interval '1 minute' OR NEW.paid_at < v_created THEN
        RAISE EXCEPTION 'Оплата відхилена: дата % поза межами [%, зараз]', NEW.paid_at::timestamp(0), v_created::timestamp(0)
            USING ERRCODE = 'check_violation';
    END IF;

    v_total := order_total(NEW.order_id);
    SELECT COALESCE(sum(amount), 0) INTO v_paid
    FROM payments WHERE order_id = NEW.order_id
      AND payment_id IS DISTINCT FROM NEW.payment_id;     -- при UPDATE не враховуємо стару суму цього ж рядка

    IF v_paid + NEW.amount > v_total THEN
        RAISE EXCEPTION 'Оплата відхилена: сума % грн перевищує залишок % грн (вартість %, сплачено %)',
            NEW.amount, v_total - v_paid, v_total, v_paid
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;     -- запис проходить перевірку і вставляється
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_validate ON payments;
CREATE TRIGGER payments_validate
BEFORE INSERT OR UPDATE OF amount, paid_at, order_id ON payments
FOR EACH ROW EXECUTE FUNCTION trg_validate_payment();
