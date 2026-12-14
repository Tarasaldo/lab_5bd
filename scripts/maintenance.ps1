# ЛР5. Нічне обслуговування: VACUUM (окремою командою, бо він не працює в процедурі) + процедура maintain_database
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8   # вивід psql у UTF-8
docker exec lab05_db vacuumdb -U postgres -d autoservice --analyze-in-stages=false -z -j 2
docker exec lab05_db psql -U postgres -d autoservice -c "CALL maintain_database(5);"
