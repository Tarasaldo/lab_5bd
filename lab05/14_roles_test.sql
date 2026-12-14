\pset pager off
\set ON_ERROR_STOP off
\echo
\echo '===== olena_user (звичайний користувач)'
\c autoservice olena_user
SELECT session_user;
SELECT count(*) AS services FROM services;
SELECT count(*) FROM clients;
UPDATE services SET price = price WHERE service_id = 1;

\echo
\echo '===== petro_moder (модератор)'
\c autoservice petro_moder
SELECT session_user;
SELECT count(*) AS services FROM services;                       -- успадковано від svc_user
INSERT INTO clients (last_name, first_name, phone) VALUES ('Роленко', 'Іван', '+380930000077') RETURNING client_id;
UPDATE v_order_card SET mileage = mileage + 1 WHERE order_id = 22;   -- правило: рядок «UPDATE 0» стосується останньої команди правила
SELECT order_id, mileage FROM v_order_card WHERE order_id = 22;
DELETE FROM clients WHERE last_name = 'Роленко';
UPDATE services SET price = 1 WHERE service_id = 1;
SELECT count(*) FROM audit_log;

\echo
\echo '===== taras_admin (адміністратор)'
\c autoservice taras_admin
SELECT session_user;
DELETE FROM clients WHERE last_name = 'Роленко';
SELECT operation, table_name, changed_by FROM audit_log WHERE new_values ->> 'last_name' = 'Роленко' OR old_values ->> 'last_name' = 'Роленко';
CREATE TABLE admin_notes (id serial PRIMARY KEY, note text);
DROP TABLE admin_notes;
