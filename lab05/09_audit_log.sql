-- =====================================================================
-- ЛР5. Рівень 2, п.3 — система логування змін audit_log
-- Зберігає: тип операції, таблицю, ключ запису, часову мітку, користувача
-- СУБД, старі й нові значення (JSONB) і список змінених полів для UPDATE.
-- Один універсальний тригер; назва ключового стовпця передається аргументом.
-- =====================================================================
\pset pager off

CREATE TABLE IF NOT EXISTS audit_log (
    audit_id       BIGSERIAL PRIMARY KEY,
    operation      VARCHAR(6)  NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    table_name     VARCHAR(63) NOT NULL,
    record_id      TEXT,
    changed_at     TIMESTAMP   NOT NULL DEFAULT clock_timestamp(),
    changed_by     VARCHAR(63) NOT NULL DEFAULT session_user,
    old_values     JSONB,
    new_values     JSONB,
    changed_fields TEXT[]
);
CREATE INDEX IF NOT EXISTS idx_audit_log_table_record ON audit_log (table_name, record_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_changed_at   ON audit_log (changed_at DESC);

CREATE OR REPLACE FUNCTION trg_audit_log()
RETURNS TRIGGER AS $$
DECLARE
    v_old    JSONB;
    v_new    JSONB;
    v_fields TEXT[];
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP IN ('UPDATE', 'INSERT') THEN v_new := to_jsonb(NEW); END IF;

    IF TG_OP = 'UPDATE' THEN
        SELECT array_agg(key ORDER BY key) INTO v_fields
        FROM jsonb_each(v_new) n
        WHERE n.value IS DISTINCT FROM v_old -> n.key AND n.key <> 'updated_at';
        IF v_fields IS NULL THEN RETURN NULL; END IF;     -- нічого не змінилося
    END IF;

    INSERT INTO audit_log (operation, table_name, record_id, changed_by, old_values, new_values, changed_fields)
    VALUES (TG_OP, TG_TABLE_NAME, COALESCE(v_new, v_old) ->> TG_ARGV[0], session_user, v_old, v_new, v_fields);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;   -- користувачі без прав на audit_log теж логуються

DO $$
DECLARE t TEXT[];
BEGIN
    FOREACH t SLICE 1 IN ARRAY ARRAY[['clients','client_id'], ['cars','car_id'], ['orders','order_id'],
                                     ['payments','payment_id'], ['services','service_id'], ['parts','part_id']]
    LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', 'audit_log_' || t[1], t[1]);
        EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I
                        FOR EACH ROW EXECUTE FUNCTION trg_audit_log(%L)', 'audit_log_' || t[1], t[1], t[2]);
    END LOOP;
END $$;

\echo '--- перевірка: INSERT, UPDATE і DELETE клієнта, зміна запчастини'
INSERT INTO clients (last_name, first_name, phone, email)
VALUES ('Аудитенко', 'Тест', '+380930000001', 'audit.test@gmail.com');
UPDATE clients SET phone = '+380930000002', email = 'audit.new@gmail.com' WHERE last_name = 'Аудитенко';
DELETE FROM clients WHERE last_name = 'Аудитенко';
UPDATE parts SET price = price + 50, stock_qty = stock_qty + 5 WHERE part_id = 1;

SELECT audit_id, operation, table_name, record_id, changed_by, changed_at::time(0) AS time,
       changed_fields,
       left(COALESCE(old_values, '{}')::text, 45) AS old_values,
       left(COALESCE(new_values, '{}')::text, 45) AS new_values
FROM audit_log ORDER BY audit_id DESC LIMIT 4;

\echo '--- детально: що саме змінилося в UPDATE клієнта (старе → нове)'
SELECT f AS field, old_values ->> f AS old_value, new_values ->> f AS new_value
FROM audit_log, unnest(changed_fields) AS f
WHERE table_name = 'clients' AND operation = 'UPDATE' AND new_values ->> 'last_name' = 'Аудитенко';
