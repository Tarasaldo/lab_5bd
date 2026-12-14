-- =====================================================================
-- ЛР5. Рівень 1, п.4 — тригер логування операцій вставки/оновлення
-- Таблиця services: кожна нова послуга і кожна зміна ціни записується
-- в історію цін service_price_history.
-- =====================================================================
\pset pager off

CREATE TABLE IF NOT EXISTS service_price_history (
    history_id  SERIAL PRIMARY KEY,
    service_id  INT NOT NULL REFERENCES services(service_id) ON DELETE CASCADE,
    operation   VARCHAR(6) NOT NULL,          -- INSERT або UPDATE
    old_price   NUMERIC(10, 2),
    new_price   NUMERIC(10, 2) NOT NULL,
    change_pct  NUMERIC(6, 2),                -- зміна ціни у відсотках
    changed_by  VARCHAR(63) NOT NULL DEFAULT current_user,
    changed_at  TIMESTAMP NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION trg_log_service_price()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO service_price_history (service_id, operation, new_price)
        VALUES (NEW.service_id, TG_OP, NEW.price);
    ELSIF NEW.price IS DISTINCT FROM OLD.price THEN       -- лише якщо ціна справді змінилася
        INSERT INTO service_price_history (service_id, operation, old_price, new_price, change_pct)
        VALUES (NEW.service_id, TG_OP, OLD.price, NEW.price,
                round((NEW.price - OLD.price) * 100 / OLD.price, 2));
    END IF;
    RETURN NULL;     -- AFTER-тригер: результат ігнорується
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS service_price_log ON services;
CREATE TRIGGER service_price_log
AFTER INSERT OR UPDATE OF price ON services
FOR EACH ROW EXECUTE FUNCTION trg_log_service_price();

\echo '--- перевірка: нова послуга, підвищення цін категорії «ТО» на 10 %, зміна назви без зміни ціни'
INSERT INTO services (name, category, price, duration_hours)
VALUES ('Чистка інжектора ультразвуком', 'Двигун', 1450, 2);
UPDATE services SET price = round(price * 1.10, 0) WHERE category = 'ТО';
UPDATE services SET name = name WHERE category = 'Гальма';    -- ціна та сама: в історію не потрапляє

SELECT h.history_id, s.name AS service, h.operation, h.old_price, h.new_price,
       h.change_pct, h.changed_by, h.changed_at::time(0) AS time
FROM service_price_history h JOIN services s USING (service_id)
ORDER BY h.history_id;
