# Лабораторна робота №5 — керування БД, оптимізація продуктивності та автоматизація

База даних «Автосервіс» з ЛР4 (PostgreSQL 17 у Docker) + 300 тис. згенерованих замовлень для аналізу продуктивності.

**Автор:** Самойло Тарас, група ІПЗ-32. **Звіт:** [docs/report.md](docs/report.md)

## Структура

```
lab05-database/
├── docker-compose.yml        PostgreSQL 17 + pg_stat_statements (порт 5433)
├── database/                 виконуються автоматично при першому запуску контейнера
│   ├── 01…07_*.sql           схема, дані, процедури, тригери, представлення, аудит з ЛР4
│   └── 08_bulk_data.sql      20 тис. клієнтів, 30 тис. авто, 300 тис. замовлень, 600 тис. робіт
├── lab05/                    завдання ЛР5 (виконуються по черзі)
│   ├── 01_explain_before.sql … 06_limited_user*.sql        рівень 1
│   ├── 07_rules_view.sql … 11_backup_restore.sh            рівень 2
│   └── 12_materialized_view.sql … 16_monitoring.sql        рівень 3
├── scripts/
│   ├── run_all.sh            усі скрипти ЛР5 з виводом у docs/output/
│   ├── monitor.ps1           звіт моніторингу → monitoring/
│   └── maintenance.ps1       vacuumdb + CALL maintain_database()
├── tools/render_output.py    вивід psql → PNG для звіту
└── docs/                     звіт, вивід скриптів (output/), зображення (screenshots/)
```

## Запуск

```powershell
docker compose up -d                       # база (перший запуск ~1 хв — генерація даних)
sh scripts/run_all.sh                      # Git Bash: усі завдання ЛР5
powershell -File scripts/monitor.ps1       # моніторинг
docker exec -it lab05_db psql -U postgres -d autoservice
```
