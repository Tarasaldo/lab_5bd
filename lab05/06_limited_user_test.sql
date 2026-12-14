-- Виконується від імені report_viewer: psql -U report_viewer -d autoservice
\pset pager off
\set ON_ERROR_STOP off
SELECT current_user;
\echo '--- дозволено: представлення та дозволені стовпці'
SELECT service, times_done FROM v_service_stats ORDER BY times_done DESC LIMIT 3;
SELECT client_id, last_name, first_name FROM clients ORDER BY client_id LIMIT 3;
\echo '--- заборонено: телефони клієнтів, таблиця оплат, зміна даних'
SELECT last_name, phone FROM clients LIMIT 1;
SELECT count(*) FROM payments;
UPDATE services SET price = 1 WHERE service_id = 1;
DELETE FROM v_active_orders;
