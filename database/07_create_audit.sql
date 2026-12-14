-- =====================================================================
-- ЛР4. Автосервіс. 07 — журнал усіх операцій з даними (рівень 3)
--
-- Зміни даних фіксує тригер на рівні БД, тож вони потрапляють у журнал
-- незалежно від того, звідки прийшли (вебзастосунок, консоль, SQL-клієнт).
-- Вебзастосунок у кожній транзакції виконує
--     SELECT set_config('app.user_id', '<id>', true)
-- і тригер записує, який користувач системи зробив зміну.
-- Події застосунку (вхід, вихід, звіти, бекапи) пише функція log_activity().
-- =====================================================================

CREATE TABLE activity_log (
    log_id     BIGSERIAL PRIMARY KEY,
    user_id    INT REFERENCES users(user_id) ON DELETE SET NULL,
    db_user    VARCHAR(63) NOT NULL DEFAULT CURRENT_USER,
    action     VARCHAR(20) NOT NULL,
    table_name VARCHAR(50),
    record_id  TEXT,
    details    JSONB,
    created_at TIMESTAMP NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX idx_activity_log_created ON activity_log(created_at DESC);
CREATE INDEX idx_activity_log_user    ON activity_log(user_id);
CREATE INDEX idx_activity_log_table   ON activity_log(table_name, record_id);

-- Поточний користувач застосунку (NULL, якщо зміна не з вебзастосунку)
CREATE OR REPLACE FUNCTION app_user_id()
RETURNS INT AS $$
    SELECT NULLIF(current_setting('app.user_id', true), '')::INT;
$$ LANGUAGE sql STABLE;

-- Події застосунку
CREATE OR REPLACE FUNCTION log_activity(
    p_user_id    INT,
    p_action     VARCHAR,
    p_table_name VARCHAR DEFAULT NULL,
    p_record_id  TEXT DEFAULT NULL,
    p_details    JSONB DEFAULT NULL
) RETURNS VOID AS $$
BEGIN
    INSERT INTO activity_log (user_id, action, table_name, record_id, details)
    VALUES (p_user_id, p_action, p_table_name, p_record_id, p_details);
END;
$$ LANGUAGE plpgsql;

-- Універсальний тригер аудиту. Аргумент — вираз первинного ключа (для складених ключів — кілька стовпців)
CREATE OR REPLACE FUNCTION trg_audit()
RETURNS TRIGGER AS $$
DECLARE
    v_row     JSONB;
    v_old     JSONB;
    v_details JSONB;
    v_id      TEXT;
    k         TEXT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_row := to_jsonb(OLD) - 'password_hash';   -- хеші паролів у журнал не потрапляють
        v_details := jsonb_build_object('old', v_row);
    ELSIF TG_OP = 'INSERT' THEN
        v_row := to_jsonb(NEW) - 'password_hash';
        v_details := jsonb_build_object('new', v_row);
    ELSE
        v_row := to_jsonb(NEW) - 'password_hash';
        v_old := to_jsonb(OLD) - 'password_hash';
        -- для UPDATE зберігаємо лише змінені поля: {"поле": [старе, нове]}
        SELECT jsonb_object_agg(n.key, jsonb_build_array(v_old -> n.key, n.value))
        INTO v_details
        FROM jsonb_each(v_row) n
        WHERE n.value IS DISTINCT FROM v_old -> n.key AND n.key NOT IN ('updated_at', 'last_login_at');
        IF v_details IS NULL THEN
            RETURN NULL;   -- нічого суттєвого не змінилося
        END IF;
    END IF;

    -- ідентифікатор запису: значення стовпців з аргументів тригера через «/»
    SELECT string_agg(v_row ->> a, '/') INTO v_id FROM unnest(TG_ARGV) AS a;

    INSERT INTO activity_log (user_id, action, table_name, record_id, details)
    VALUES (app_user_id(), TG_OP, TG_TABLE_NAME, v_id, v_details);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER audit_clients   AFTER INSERT OR UPDATE OR DELETE ON clients   FOR EACH ROW EXECUTE FUNCTION trg_audit('client_id');
CREATE TRIGGER audit_cars      AFTER INSERT OR UPDATE OR DELETE ON cars      FOR EACH ROW EXECUTE FUNCTION trg_audit('car_id');
CREATE TRIGGER audit_mechanics AFTER INSERT OR UPDATE OR DELETE ON mechanics FOR EACH ROW EXECUTE FUNCTION trg_audit('mechanic_id');
CREATE TRIGGER audit_services  AFTER INSERT OR UPDATE OR DELETE ON services  FOR EACH ROW EXECUTE FUNCTION trg_audit('service_id');
CREATE TRIGGER audit_parts     AFTER INSERT OR UPDATE OR DELETE ON parts     FOR EACH ROW EXECUTE FUNCTION trg_audit('part_id');
CREATE TRIGGER audit_orders    AFTER INSERT OR UPDATE OR DELETE ON orders    FOR EACH ROW EXECUTE FUNCTION trg_audit('order_id');
CREATE TRIGGER audit_order_services AFTER INSERT OR UPDATE OR DELETE ON order_services FOR EACH ROW EXECUTE FUNCTION trg_audit('order_id', 'service_id');
CREATE TRIGGER audit_order_parts    AFTER INSERT OR UPDATE OR DELETE ON order_parts    FOR EACH ROW EXECUTE FUNCTION trg_audit('order_id', 'part_id');
CREATE TRIGGER audit_payments  AFTER INSERT OR UPDATE OR DELETE ON payments  FOR EACH ROW EXECUTE FUNCTION trg_audit('payment_id');
CREATE TRIGGER audit_users     AFTER INSERT OR UPDATE OR DELETE ON users     FOR EACH ROW EXECUTE FUNCTION trg_audit('user_id');

-- Зручне представлення журналу для вебінтерфейсу
CREATE OR REPLACE VIEW v_activity_log AS
SELECT l.log_id, l.created_at, COALESCE(u.username, '(' || l.db_user || ')') AS who,
       l.action, l.table_name, l.record_id, l.details
FROM activity_log l
LEFT JOIN users u ON u.user_id = l.user_id;
