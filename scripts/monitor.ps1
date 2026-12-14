# ЛР5. Автоматизований моніторинг продуктивності.
# Запускає lab05/16_monitoring.sql у контейнері і зберігає звіт з датою в monitoring/.
# Можна додати в Планувальник завдань Windows (наприклад, щогодини):
#   schtasks /Create /SC HOURLY /TN "Lab05 DB monitor" /TR "powershell -File D:\Claude\lab05-database\scripts\monitor.ps1"
param([switch]$Reset)   # -Reset: після звіту обнулити статистику pg_stat_statements
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8   # вивід psql у UTF-8
$root = Split-Path $PSScriptRoot -Parent
$out  = Join-Path $root ("monitoring\report_{0:yyyyMMdd_HHmm}.txt" -f (Get-Date))
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
$report = docker exec lab05_db psql -U postgres -d autoservice -f /lab05/16_monitoring.sql
$report | Set-Content -Encoding utf8 $out
if ($Reset) { docker exec lab05_db psql -U postgres -d autoservice -c "SELECT pg_stat_statements_reset();" | Out-Null }
# попередження: невикористовувані індекси та низький cache hit
if ($report -match 'cache_hit_pct') { Write-Host "Звіт збережено: $out" }
