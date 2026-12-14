-- типове навантаження для збору статистики pg_stat_statements (імітація роботи застосунку)
\pset pager off
\o /dev/null
SELECT * FROM v_active_orders ORDER BY days_in_work DESC LIMIT 20;
SELECT * FROM v_service_stats ORDER BY revenue DESC;
SELECT * FROM mv_monthly_revenue WHERE month >= DATE '2026-01-01';
SELECT o.order_id, o.complaint FROM orders o WHERE o.complaint ILIKE '%кондиціонер%' AND created_at >= '2026-06-01' ORDER BY created_at DESC LIMIT 50;
SELECT o.order_id, o.complaint FROM orders o WHERE o.complaint ILIKE '%гальм%' ORDER BY created_at DESC LIMIT 50;
SELECT o.order_id, sum(os.price) FROM orders o JOIN order_services os USING (order_id) WHERE mechanic_id = 3 AND created_at >= '2026-09-01' GROUP BY 1;
SELECT o.order_id, sum(os.price) FROM orders o JOIN order_services os USING (order_id) WHERE mechanic_id = 5 AND created_at >= '2026-06-01' GROUP BY 1;
SELECT date_trunc('month', paid_at), method, sum(amount) FROM payments WHERE paid_at >= '2026-01-01' GROUP BY 1, 2;
SELECT cl.loyalty_level, count(*), avg(total_spent) FROM clients cl GROUP BY 1;
SELECT c.color, count(*) FROM cars c JOIN orders o USING (car_id) GROUP BY 1;
SELECT * FROM clients WHERE lower(last_name) LIKE 'марч%';
SELECT * FROM orders WHERE order_id = 19;
SELECT * FROM orders WHERE order_id = 22;
SELECT count(*) FROM orders WHERE mileage > 250000;
\o
