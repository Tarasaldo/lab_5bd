#!/bin/sh
# =====================================================================
# ЛР5. Рівень 2, п.5 — резервне копіювання pg_dump і відновлення
# Запуск: docker exec lab05_db sh /lab05/11_backup_restore.sh
# =====================================================================
set -e
DB=autoservice
TS=$(date +%Y%m%d_%H%M)
cd /backups

echo "=== 1. Повна копія у custom-форматі (стиснена, для pg_restore)"
time pg_dump -U postgres -d $DB -Fc -Z 6 -f ${DB}_${TS}.dump
echo "=== 2. Копія у вигляді SQL-скрипта (лише схема) і копія однієї таблиці"
pg_dump -U postgres -d $DB --schema-only -f ${DB}_schema_${TS}.sql
pg_dump -U postgres -d $DB -t services -t service_price_history -Fc -f services_${TS}.dump
ls -lh /backups | grep $TS
echo "=== вміст архіву (перші об'єкти)"
pg_restore -l ${DB}_${TS}.dump | grep -E "TABLE |VIEW |TRIGGER " | head -8

echo "=== 3. Відновлення в нову базу autoservice_restore"
dropdb -U postgres --if-exists autoservice_restore
createdb -U postgres autoservice_restore
time pg_restore -U postgres -d autoservice_restore --no-owner -j 2 ${DB}_${TS}.dump

echo "=== 4. Перевірка: кількість рядків в оригіналі та копії"
Q="SELECT 'clients' t, count(*) FROM clients UNION ALL SELECT 'orders', count(*) FROM orders
   UNION ALL SELECT 'order_services', count(*) FROM order_services UNION ALL SELECT 'payments', count(*) FROM payments
   UNION ALL SELECT 'audit_log', count(*) FROM audit_log UNION ALL SELECT 'service_price_history', count(*) FROM service_price_history"
for d in $DB autoservice_restore; do
  echo "--- $d"
  psql -U postgres -d $d -Atc "$Q" | tr '\n' ' '; echo
done
echo "--- тригери, представлення та індекси відновлено:"
psql -U postgres -d autoservice_restore -Atc "SELECT (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal) || ' тригерів, ' ||
  (SELECT count(*) FROM pg_views WHERE schemaname='public') || ' представлень, ' ||
  (SELECT count(*) FROM pg_indexes WHERE schemaname='public') || ' індексів'"
psql -U postgres -d autoservice_restore -Atc "SELECT 'контрольна сума оплат: ' || sum(amount) FROM payments"
psql -U postgres -d $DB -Atc "SELECT 'контрольна сума оплат (оригінал): ' || sum(amount) FROM payments"
