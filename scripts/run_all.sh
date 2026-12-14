#!/bin/sh
# Запуск усіх скриптів ЛР5 по черзі з збереженням виводу в docs/output/
# Використання (з кореня проєкту, Git Bash): sh scripts/run_all.sh
export MSYS_NO_PATHCONV=1
P="docker exec lab05_db psql -U postgres -d autoservice"
run() { echo ">> $1"; $P -f /lab05/$1.sql > docs/output/$1.txt 2>&1; }
mkdir -p docs/output
for f in 01_explain_before 02_indexes 03_explain_after 04_views 05_trigger_log 06_limited_user; do run $f; done
docker exec lab05_db psql -U report_viewer -d autoservice -f /lab05/06_limited_user_test.sql > docs/output/06_limited_user_test.txt 2>&1
for f in 07_rules_view 08_validation_trigger 08_validation_test 09_audit_log 10_partial_indexes; do run $f; done
docker exec lab05_db sh /lab05/11_backup_restore.sh > docs/output/11_backup_restore.txt 2>&1
for f in 12_materialized_view 13_cascade_triggers 13_cascade_test 14_roles 14_roles_test 15_maintenance; do run $f; done
$P -c "SELECT pg_stat_statements_reset();" > /dev/null
for i in 1 2 3; do $P -f /lab05/16_workload.sql > /dev/null 2>&1; done
run 16_monitoring
echo done
