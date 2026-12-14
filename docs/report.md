# Звіт з лабораторної роботи №5

**Тема:** Керування БД, оптимізація продуктивності та автоматизація

## Загальна інформація

- **ПІБ студента:** Самойло Тарас
- **Група:** ІПЗ-32
- **База даних:** «Автосервіс» з ЛР4 (PostgreSQL 17 у Docker)
- **Рівень виконання:** 3 (усі вимоги рівнів 1–3)

| Вимога | Скрипт | Результат |
|---|---|---|
| **Рівень 1** | | |
| EXPLAIN ANALYZE трьох складних запитів | `lab05/01_explain_before.sql` | [вивід](output/01_explain_before.txt) |
| Три індекси і перевірка покращення | `lab05/02_indexes.sql`, `03_explain_after.sql` | прискорення 6,3× / 1,5× / 1,5× |
| Два представлення | `lab05/04_views.sql` | `v_active_orders`, `v_service_stats` |
| Тригер логування вставки/оновлення | `lab05/05_trigger_log.sql` | історія цін послуг |
| Користувач з обмеженими правами | `lab05/06_limited_user.sql` | `report_viewer`, права на рівні стовпців |
| **Рівень 2** | | |
| Складне представлення, оновлюване через RULES | `lab05/07_rules_view.sql` | `v_order_card` (3 таблиці) |
| Тригер валідації перед вставкою | `lab05/08_validation_trigger.sql` | 5 правил для оплат |
| Система логування `audit_log` | `lab05/09_audit_log.sql` | INSERT/UPDATE/DELETE, 6 таблиць |
| Часткові індекси | `lab05/10_partial_indexes.sql` | у 12–15 разів швидше, у 50–160 разів менші |
| `pg_dump` і відновлення | `lab05/11_backup_restore.sh` | дані та об'єкти збігаються |
| **Рівень 3** | | |
| Матеріалізоване представлення з автооновленням | `lab05/12_materialized_view.sql` | 154 мс → 0,8 мс |
| Каскадні тригери | `lab05/13_cascade_triggers.sql` | оплата → замовлення → клієнт → лояльність |
| Ієрархія ролей | `lab05/14_roles.sql` | користувач → модератор → адміністратор |
| Процедура обслуговування | `lab05/15_maintenance.sql` | ANALYZE, вибірковий REINDEX, REFRESH, журнал |
| Скрипт моніторингу | `lab05/16_monitoring.sql`, `scripts/monitor.ps1` | 7 розділів звіту, pg_stat_statements |

## Середовище і підготовка даних

Скрипти ЛР4 (`database/01…07`) скопійовано без змін. Вони створюють 13 таблиць, процедури, тригери, представлення і журнал. Контейнер `lab05_db` запускається з `shared_preload_libraries=pg_stat_statements`, бо це розширення потрібне для моніторингу.

На 30 замовленнях з ЛР4 будь-який запит виконується за частки мілісекунди. Тоді планувальник завжди обирає послідовне сканування і різниці від індексів не видно. Тому скрипт `database/08_bulk_data.sql` генерує дані за 4 роки роботи автосервісу:

| Таблиця | Рядків |
|---|---|
| clients | 20 012 |
| cars | 30 015 |
| orders | 300 025 |
| order_services | 600 041 |
| payments | 283 862 |

Генерація відтворювана (`setseed`), а тригери під час масового завантаження вимкнено (`session_replication_role = replica`). Усі скрипти ЛР5 запускаються по черзі командою `sh scripts/run_all.sh`, яка зберігає вивід у `docs/output/`. Зображення в `docs/screenshots/` згенеровано з цього виводу (`tools/render_output.py`).

```powershell
docker compose up -d          # база + 08_bulk_data.sql (~1 хв при першому запуску)
sh scripts/run_all.sh         # усі завдання ЛР5, вивід у docs/output/
powershell -File scripts/monitor.ps1   # звіт моніторингу в monitoring/
```

---

## Рівень 1

### 1. Аналіз продуктивності (EXPLAIN ANALYZE)

Проаналізовано три типові запити застосунку. Щоб плани можна було порівнювати, паралельні воркери вимкнено.

1. **Пошук замовлень за словом у скарзі** (`complaint ILIKE '%кондиціонер%'`) з п'ятьма з'єднаннями і сортуванням.
2. **Замовлення механіка за квартал** із сумою робіт: `orders` ⨝ `cars` ⨝ `clients` ⨝ `order_services`, `GROUP BY`.
3. **Виручка за місяцями і способами оплати** за рік: агрегування ~66 тис. оплат.

Фрагменти планів **до** оптимізації:

```
Запит 1:  ->  Seq Scan on orders o  (actual time=0.018..196.572 rows=2746 loops=1)
              Filter: (complaint ~~* '%кондиціонер%' AND created_at >= '2026-06-01')
              Rows Removed by Filter: 297279
          Execution Time: 210.185 ms
Запит 2:  ->  Bitmap Index Scan on idx_orders_mechanic  (rows=33237)   -- усі замовлення механіка за 4 роки
          ->  Bitmap Heap Scan on orders o  (rows=2131)                  -- з них лише 2131 за квартал
          Execution Time: 105.985 ms
Запит 3:  ->  Bitmap Heap Scan on payments  (rows=65876)                 -- читання рядків таблиці
          Execution Time: 45.478 ms
```

Що показав аналіз:

- **Запит 1.** B-tree індекс не прискорює `ILIKE` з `%` на початку, тому PostgreSQL читає всі 300 тис. замовлень і відкидає 99 % з них.
- **Запит 2.** Індекс тільки за `mechanic_id` повертає 33 тис. рядків за 4 роки, хоча потрібні лише 2,1 тис. за квартал.
- **Запит 3.** Для кожної оплати доводиться читати сторінку таблиці.

![EXPLAIN до](screenshots/01_explain_before.png)

### 2. Індекси та перевірка покращення

```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;
-- 1) GIN за триграмами: пошук підрядка ILIKE '%...%'
CREATE INDEX idx_orders_complaint_trgm ON orders USING gin (complaint gin_trgm_ops);
-- 2) складений індекс: механік + дата (відбір кварталу і порядок сортування)
CREATE INDEX idx_orders_mechanic_created ON orders (mechanic_id, created_at DESC);
-- 3) покривний індекс: усі стовпці запиту є в індексі → Index Only Scan
CREATE INDEX idx_payments_paid_cover ON payments (paid_at) INCLUDE (method, amount);
VACUUM ANALYZE orders;  VACUUM ANALYZE payments;   -- статистика і карта видимості
```

| Запит | План до | План після | До, мс | Після, мс | Прискорення |
|---|---|---|---|---|---|
| 1. Пошук у скарзі | Seq Scan (300 тис. рядків) | Bitmap Index Scan `idx_orders_complaint_trgm` | 210,2 | 33,3 | **6,3×** |
| 2. Механік за квартал | Bitmap за `mechanic_id` (33 тис.) | Bitmap за `(mechanic_id, created_at)` (2,1 тис.) | 106,0 | 72,4 | **1,5×** |
| 3. Виручка за рік | Bitmap Heap Scan | **Index Only Scan** `idx_payments_paid_cover` | 45,5 | 30,1 | **1,5×** |

Пояснення до запитів 2 і 3:

- **Запит 2.** Вибірка з `orders` скоротилася з 26,2 до 1,5 мс. Решту часу займає хеш-з'єднання з `order_services` (600 тис. рядків). Його обирає планувальник, бо 2 тис. окремих звернень до первинного ключа він оцінює як дорожчі.
- **Запит 3.** Після створення покривного індексу таблиця `payments` у запиті не читається взагалі. Тепер основну частину часу займає групування (`HashAggregate`).

Розміри нових індексів: 16 МБ (GIN), 9 МБ, 11 МБ.

![EXPLAIN після](screenshots/03_explain_after.png)

### 3. Представлення

```sql
-- Активні замовлення (черга робіт): клієнт, авто, механік, скільки днів у роботі
CREATE OR REPLACE VIEW v_active_orders AS
SELECT o.order_id, status_title(o.status) AS status, o.created_at::date AS created,
       (CURRENT_DATE - o.created_at::date) AS days_in_work,
       cl.last_name || ' ' || cl.first_name AS client, cl.phone,
       b.name || ' ' || m.name || ', ' || c.plate_number AS car,
       me.last_name || ' ' || left(me.first_name, 1) || '.' AS mechanic, o.complaint
FROM orders o JOIN cars c ON c.car_id = o.car_id JOIN clients cl ON cl.client_id = c.client_id
JOIN models m ON m.model_id = c.model_id JOIN brands b ON b.brand_id = m.brand_id
JOIN mechanics me ON me.mechanic_id = o.mechanic_id
WHERE o.status IN ('new', 'in_progress');

-- Популярність і виручка послуг (лише виконані замовлення)
CREATE OR REPLACE VIEW v_service_stats AS
SELECT s.service_id, s.name AS service, s.category, count(*) AS times_done,
       sum(os.quantity * os.price) AS revenue, round(avg(os.price), 2) AS avg_price,
       max(o.completed_at)::date AS last_done
FROM services s JOIN order_services os ON os.service_id = s.service_id
JOIN orders o ON o.order_id = os.order_id AND o.status = 'done'
GROUP BY s.service_id, s.name, s.category;
```

Замість з'єднання шести таблиць застосунок виконує `SELECT * FROM v_active_orders ORDER BY days_in_work DESC`. Через представлення ж надаються права: див. п. 5.

![Представлення](screenshots/04_views.png)

### 4. Тригер логування

Кожна нова послуга і кожна зміна її ціни записується в `service_price_history`: стара ціна, нова ціна, зміна у відсотках, користувач і час. Тригер `AFTER INSERT OR UPDATE OF price` спрацьовує лише тоді, коли змінюється ціна. Додаткова перевірка `IS DISTINCT FROM` не записує в історію `UPDATE`, який не змінив значення.

```sql
CREATE OR REPLACE FUNCTION trg_log_service_price() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO service_price_history (service_id, operation, new_price) VALUES (NEW.service_id, TG_OP, NEW.price);
    ELSIF NEW.price IS DISTINCT FROM OLD.price THEN
        INSERT INTO service_price_history (service_id, operation, old_price, new_price, change_pct)
        VALUES (NEW.service_id, TG_OP, OLD.price, NEW.price, round((NEW.price - OLD.price) * 100 / OLD.price, 2));
    END IF;
    RETURN NULL;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER service_price_log AFTER INSERT OR UPDATE OF price ON services
FOR EACH ROW EXECUTE FUNCTION trg_log_service_price();
```

Перевірка: додано послугу, а ціни категорії «ТО» підвищено на 10 %. В історії з'явилися 4 записи.

![Тригер логування](screenshots/05_trigger_log.png)

### 5. Користувач з обмеженими правами

`report_viewer` — аналітик. Він може читати лише представлення-звіти і довідник послуг, а з таблиці `clients` бачить тільки ПІБ (права на рівні стовпців, без телефонів і e-mail). Змінювати дані він не може, а одночасних з'єднань дозволено не більше трьох.

```sql
CREATE ROLE report_viewer LOGIN PASSWORD '***' CONNECTION LIMIT 3;
GRANT CONNECT ON DATABASE autoservice TO report_viewer;
GRANT USAGE ON SCHEMA public TO report_viewer;
GRANT SELECT ON v_service_stats, v_active_orders, services TO report_viewer;
GRANT SELECT (client_id, last_name, first_name) ON clients TO report_viewer;
```

Перевірка з'єднанням від імені `report_viewer`:

- Представлення і дозволені стовпці читаються.
- `SELECT phone FROM clients`, читання `payments` і `UPDATE services` завершуються помилкою `permission denied`.

![Обмежений користувач](screenshots/06_limited_user_test.png)

---

## Рівень 2

### 1. Представлення, оновлюване через правила (RULES)

`v_order_card` — «картка замовлення» з трьох таблиць (`orders` ⨝ `cars` ⨝ `clients`). Таке представлення PostgreSQL автоматично не оновлює, тому правила визначають, куди саме записувати зміни.

```sql
CREATE OR REPLACE RULE v_order_card_update AS ON UPDATE TO v_order_card
DO INSTEAD (
    UPDATE orders  SET mileage = NEW.mileage, complaint = NEW.complaint
     WHERE order_id = OLD.order_id AND (mileage, complaint) IS DISTINCT FROM (NEW.mileage, NEW.complaint);
    UPDATE cars    SET color = NEW.color WHERE car_id = OLD.car_id AND color IS DISTINCT FROM NEW.color;
    UPDATE clients SET phone = NEW.phone, email = NEW.email
     WHERE client_id = OLD.client_id AND (phone, email) IS DISTINCT FROM (NEW.phone, NEW.email);
);
-- DELETE через картку не видаляє, а скасовує нове замовлення
CREATE OR REPLACE RULE v_order_card_delete AS ON DELETE TO v_order_card
DO INSTEAD UPDATE orders SET status = 'cancelled' WHERE order_id = OLD.order_id AND status = 'new';
```

Як працюють правила:

- Один `UPDATE v_order_card` змінив пробіг і скаргу в `orders`, колір у `cars` і контакти в `clients`.
- `DELETE` перевів замовлення 23 у статус «Скасовано».
- Статус, ПІБ і номер авто через картку змінити не можна.

Документація PostgreSQL рекомендує замість правил тригери `INSTEAD OF`. Правила використано, бо цього вимагає завдання.

![RULES](screenshots/07_rules_view.png)

### 2. Тригер валідації

`BEFORE INSERT OR UPDATE` на `payments` відхиляє оплату, якщо:

- замовлення має статус «Нове» або «Скасовано»;
- сума більша за непогашений залишок (`order_total()` мінус уже сплачене; при `UPDATE` поточний рядок не враховується);
- дата оплати в майбутньому або раніша за створення замовлення.

Помилка генерується з кодом `check_violation`, текстом українською і підказкою (`HINT`), тож застосунок може показати її користувачеві без змін.

| Тест | Результат |
|---|---|
| 500 грн за замовлення «У роботі» | вставлено |
| 999 999 грн (переплата) | відхилено: «сума перевищує залишок 7100 грн» |
| оплата нового замовлення | відхилено: «статус Нове» |
| оплата скасованого замовлення | відхилено: «статус Скасовано» |
| дата через 3 дні | відхилено: «дата поза межами» |
| спосіб `bitcoin` | відхилено CHECK-обмеженням таблиці |

![Валідація](screenshots/08_validation_test.png)

### 3. Система логування `audit_log`

```sql
CREATE TABLE audit_log (
    audit_id BIGSERIAL PRIMARY KEY,
    operation VARCHAR(6) NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    table_name VARCHAR(63) NOT NULL, record_id TEXT,
    changed_at TIMESTAMP NOT NULL DEFAULT clock_timestamp(),
    changed_by VARCHAR(63) NOT NULL DEFAULT session_user,
    old_values JSONB, new_values JSONB, changed_fields TEXT[]
);
```

Тригер `trg_audit_log()` один на всі таблиці: назва ключового стовпця передається аргументом (`TG_ARGV[0]`). Тригери підключено в циклі `DO` до `clients`, `cars`, `orders`, `payments`, `services` і `parts`.

Що записується для кожної операції:

- **UPDATE:** старі й нові значення рядка та масив змінених полів. `UPDATE` без фактичних змін не логується.
- **INSERT і DELETE:** відповідно лише нові або лише старі значення.

Функція має атрибут `SECURITY DEFINER`, тому зміни, які зробили користувачі без доступу до журналу, теж потрапляють у нього. У полі `changed_by` записується `session_user` — фактичний обліковий запис.

![audit_log](screenshots/09_audit_log.png)

### 4. Часткові індекси

```sql
-- черга активних замовлень механіка: лише ~0,4 % рядків
CREATE INDEX idx_orders_active_mechanic ON orders (mechanic_id, created_at)
WHERE status IN ('new', 'in_progress');
-- звіт про великі оплати: лише ~1,8 % рядків
CREATE INDEX idx_payments_big ON payments (paid_at, amount) WHERE amount >= 6000;
```

| Індекс | До, мс | Після, мс | Записів | Розмір | Повний аналог |
|---|---|---|---|---|---|
| `idx_orders_active_mechanic` | 2,54 (BitmapAnd двох індексів) | 0,20 | 1 252 | 56 kB | 9 264 kB |
| `idx_payments_big` | 3,28 (6 тис. рядків за місяць) | 0,21 | 5 110 | 176 kB | 8 752 kB |

Частковий індекс у 50–165 разів менший за повний, швидше оновлюється і повністю вміщується в кеш. Використовується він лише тоді, коли умова `WHERE` запиту збігається з умовою індексу або є її частиною.

![Часткові індекси](screenshots/10_partial_indexes.png)

### 5. Резервне копіювання та відновлення

Скрипт `lab05/11_backup_restore.sh` (`docker exec lab05_db sh /lab05/11_backup_restore.sh`) виконує:

1. `pg_dump -Fc -Z 6` — повна копія в стисненому custom-форматі: 17,1 МБ за 3,7 с.
2. `pg_dump --schema-only` — схема як SQL-скрипт, а також окрема копія двох таблиць (`-t`).
3. `createdb autoservice_restore` + `pg_restore -j 2 --no-owner` — відновлення у два потоки за 3,7 с.
4. Перевірка: в оригіналі й копії однакова кількість рядків у 6 таблицях, а контрольні суми оплат збігаються (623 219 830,00). Відновлено 24 тригери, 8 представлень і 49 індексів.

![Backup](screenshots/11_backup_restore.png)

---

## Рівень 3

### 1. Матеріалізоване представлення з автоматичним оновленням

`mv_monthly_revenue` — виручка за місяцями і способами оплати: кількість оплат, кількість механіків, сума, середній чек. Унікальний індекс `(month, method)` дає змогу виконувати `REFRESH ... CONCURRENTLY`, тож читачів під час оновлення не блокує.

```sql
CREATE OR REPLACE FUNCTION trg_refresh_mv_monthly_revenue() RETURNS TRIGGER AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_revenue;
    RETURN NULL;
END; $$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER payments_refresh_mv AFTER INSERT OR UPDATE OR DELETE ON payments
FOR EACH STATEMENT EXECUTE FUNCTION trg_refresh_mv_monthly_revenue();
```

Результати:

- Агрегування з таблиць триває 154,4 мс, а читання готових 142 рядків з MV — 0,8 мс.
- Після вставки оплати 2500 грн у MV автоматично з'явився рядок «грудень 2026 / cash».

Тригер працює на рівні оператора (`FOR EACH STATEMENT`), тому масова вставка оновлює MV один раз, а не для кожного рядка. Для дуже інтенсивного запису краще оновлювати MV за розкладом — це робить процедура обслуговування.

![MV](screenshots/12_materialized_view.png)

### 2. Каскадні тригери

Бізнес-правило таке: оплата змінює оплачену суму замовлення, витрати клієнта і його рівень у програмі лояльності.

```
INSERT/UPDATE/DELETE payments
  └─ payments_cascade (AFTER, row)          → UPDATE orders.paid_total
       └─ orders_cascade_paid (BEFORE)      → is_paid; UPDATE clients.total_spent += різниця
            └─ clients_loyalty (BEFORE)     → loyalty_level (standard / silver ≥ 8000 / gold ≥ 20000 / platinum ≥ 50000)
                                              + запис у loyalty_history при зміні рівня
```

Для цього до таблиць додано поля:

- `orders.paid_total` і `orders.is_paid`;
- `clients.total_spent` і `clients.loyalty_level`.

Тригер ЛР4 `trg_orders_before_update` забороняв будь-які зміни закритого замовлення. Тепер він дозволяє змінювати лише службові поля оплати: порівнюються рядки без цих полів (`to_jsonb(NEW) - 'paid_total' - ...`).

Як каскад відпрацював у тесті:

- **Оплата 4600 грн.** Одна вставка закрила борг замовлення 19 (`is_paid = t`) і збільшила витрати клієнта з 17 220 до 21 820 грн. Рівень лояльності змінився з silver на gold, і це записано в історію.
- **Видалення оплати (повернення коштів).** Ланцюжок відпрацював у зворотному напрямку: клієнт повернувся на рівень silver.

Журнал `audit_log` зафіксував усі три рівні каскаду.

![Каскад](screenshots/13_cascade_test.png)

### 3. Ієрархія ролей

| Група (NOLOGIN) | Успадковує | Права | Обліковий запис |
|---|---|---|---|
| `svc_user` | — | SELECT довідників (марки, моделі, послуги, механіки) і звітів `v_service_stats`, `mv_monthly_revenue` | `olena_user` |
| `svc_moderator` | `svc_user` | + SELECT клієнтів, авто, замовлень, оплат; INSERT/UPDATE клієнтів, авто, замовлень, робіт, оплат; UPDATE `v_order_card`; послідовності. **Без DELETE** | `petro_moder` |
| `svc_admin` | `svc_moderator` | + ALL на всі таблиці та послідовності, CREATE у схемі, `pg_read_all_stats`, права за замовчуванням на нові таблиці; виконання `maintain_database()` | `taras_admin` (CREATEROLE) |

Права надаються групам, а облікові записи лише входять у групи (`GRANT svc_moderator TO petro_moder`). Щоб надати права новому модератору, достатньо однієї команди.

Ієрархію побудовано рекурсивним запитом по `pg_auth_members`, а матрицю прав — функцією `has_table_privilege()` з урахуванням успадкування. Перевірка виконувалася реальними з'єднаннями від імені кожного облікового запису (`\c autoservice petro_moder`):

| Обліковий запис | Що дозволено | Що відхилено |
|---|---|---|
| `olena_user` | читати довідники | читати клієнтів; змінювати ціни |
| `petro_moder` | читати послуги (успадковано); додати клієнта; змінити картку замовлення | видалити клієнта; змінити ціни; читати `audit_log` |
| `taras_admin` | видалити клієнта; створити таблицю; бачити в журналі, хто додав і хто видалив клієнта | — |

Під час перевірки знайдено помилку. Тригер журналу з ЛР4 (`trg_audit`) виконувався з правами користувача, тому модератор не міг змінити жодної таблиці (`permission denied for table activity_log`). Функцію перевизначено як `SECURITY DEFINER`.

![Ролі](screenshots/14_roles.png)
![Перевірка ролей](screenshots/14_roles_test.png)

### 4. Процедура автоматизованого обслуговування

`CALL maintain_database(p_reindex_min_mb => 5, p_dry_run => false)` виконує чотири кроки:

1. `ANALYZE` кожної таблиці та запис у журнал кількості змін з минулого аналізу.
2. `REINDEX TABLE` **лише** для таблиць, у яких індекси більші за 5 МБ, а частка змінених рядків (`n_tup_upd + n_tup_del`) перевищує 10 %. Інші таблиці записуються в журнал як `SKIP REINDEX` з причиною.
3. `REFRESH MATERIALIZED VIEW mv_monthly_revenue`.
4. Запис кожного кроку з тривалістю в `maintenance_log`, підсумок у `NOTICE`.

Режим `p_dry_run` лише показує, що буде зроблено, нічого не виконуючи.

`VACUUM` неможливо виконати всередині процедури, бо він не працює в транзакції. Тому `scripts/maintenance.ps1` спочатку запускає `vacuumdb`, а потім процедуру.

Тест: після масового оновлення 120 тис. замовлень індекси `orders` займали 127 МБ, а після процедури — 53 МБ. Перебудовано лише `orders`; для `payments` і `order_services` змін не було, тому вони пропущені. Загальний час — 3,5 с.

![Обслуговування](screenshots/15_maintenance.png)

### 5. Моніторинг продуктивності

`lab05/16_monitoring.sql` формує звіт із 7 розділів:

1. Загальний стан: розмір БД, з'єднання, коміти та відкати, **cache hit ratio** (98,9 %), тимчасові файли.
2. Таблиці з найбільшою кількістю рядків, прочитаних послідовними скануваннями, і частка індексних сканувань — це кандидати на індекси.
3. Найактивніші індекси.
4. **Невикористовувані індекси** (`idx_scan = 0`, крім PK/UNIQUE) з розміром — кандидати на видалення.
5. **Найповільніші запити** з `pg_stat_statements`: виклики, загальний, середній і максимальний час, частка кешу.
6. Найбільші таблиці: дані окремо від індексів.
7. Запити, що виконуються довше 1 с.

`scripts/monitor.ps1` запускає звіт і зберігає його з датою в `monitoring/`. З ключем `-Reset` після звіту обнуляється `pg_stat_statements`. Скрипт можна додати в Планувальник завдань (команда в коментарі скрипта).

Що показав звіт після тестового навантаження (`lab05/16_workload.sql`, 3 повтори):

- Найповільніший запит — `v_service_stats` (124 мс): агрегування 600 тис. рядків робіт. Його варто перенести в матеріалізоване представлення, як зроблено для виручки.
- `services` має 300 тис. послідовних сканувань. Це тригер ЛР4 `trg_fill_item_price`, який під час генерації даних шукав ціну послуги. Для таблиці з 16 рядків послідовне сканування оптимальне.
- Невикористовувані індекси `idx_orders_completed_at` (6 МБ) і `idx_order_services_srv` (4 МБ) варто переглянути після тривалішого моніторингу.

![Моніторинг](screenshots/16_monitoring.png)

---

## Висновки та рекомендації

1. **EXPLAIN ANALYZE** показує, де саме витрачається час: `Rows Removed by Filter: 297279` одразу вказав на потрібний індекс для пошуку в скарзі. Індекс має відповідати запиту:
   - для `ILIKE '%…%'` — GIN за триграмами (у 6,3 раза швидше);
   - для фільтра «механік + період» — складений індекс у тому ж порядку стовпців;
   - для звіту — покривний `INCLUDE`, який дає Index Only Scan без читання таблиці.
2. **Часткові індекси** для «гарячих» підмножин (активні замовлення, великі оплати) у 50–165 разів менші за повні і прискорюють запит у 12–15 разів. Умова запиту має збігатися з умовою індексу.
3. **Індекси мають ціну:** 3 нові індекси додали 36 МБ, а кожна вставка в `orders` тепер оновлює на 3 індекси більше. Моніторинг показує невикористовувані індекси, які варто видалити.
4. **Представлення** спрощують запити і є зручним рівнем надання прав. Складні представлення стають оновлюваними через правила або тригери `INSTEAD OF`. **Матеріалізоване представлення** пришвидшує звіт у ~190 разів, але потребує оновлення: тригер на рівні оператора або розклад.
5. **Тригери** забезпечують цілісність незалежно від застосунку: валідація оплат, повний аудит, каскадна бізнес-логіка. Тригерні функції, що пишуть у службові таблиці, мають бути `SECURITY DEFINER`, інакше обмежені ролі не зможуть працювати.
6. **Права** варто надавати групам-ролям з ієрархією та на рівні стовпців, а не окремим користувачам.
7. **Резервні копії** у custom-форматі стиснені й відновлюються паралельно. Копію обов'язково перевіряти відновленням і звіркою даних.

Рекомендації для промислової експлуатації:

- оновлювати MV за розкладом (`pg_cron`) замість тригера на кожну оплату;
- регулярно запускати `scripts/monitor.ps1` і `scripts/maintenance.ps1`;
- для point-in-time recovery налаштувати архівування WAL (`archive_mode`, `pg_basebackup`).

## Відповіді на контрольні запитання

1. **EXPLAIN і EXPLAIN ANALYZE.** `EXPLAIN` показує план і **оцінки** вартості без виконання запиту. Він безпечний для `UPDATE`/`DELETE` і для дуже довгих запитів. `EXPLAIN ANALYZE` **виконує** запит і показує фактичний час і кількість рядків. Ним перевіряють точність оцінок і реальний ефект індексу; для змін даних його запускають у транзакції з `ROLLBACK`.
2. **Типи індексів:**
   - **B-tree** — рівність, діапазони, сортування (більшість випадків);
   - **Hash** — лише рівність;
   - **GIN** — масиви, JSONB, повнотекстовий пошук і триграми (`ILIKE '%…%'`);
   - **GiST/SP-GiST** — геодані, діапазони, найближчі сусіди;
   - **BRIN** — дуже великі таблиці, де дані фізично впорядковані (журнали за часом).
3. **Часткові індекси** містять лише рядки, що задовольняють умову `WHERE`. Найбільший виграш вони дають, коли запити звертаються до невеликої «гарячої» частки рядків: активні замовлення, неоплачені рахунки, `deleted = false`.
4. **VIEW і MATERIALIZED VIEW.** VIEW — збережений запит, який виконується при кожному зверненні, тож дані завжди актуальні (наприклад, `v_active_orders`). MATERIALIZED VIEW зберігає результат на диску: читається він миттєво, але потребує `REFRESH` (наприклад, місячна виручка, дашборди).
5. **Життєвий цикл тригера:** подія (INSERT/UPDATE/DELETE/TRUNCATE) → **BEFORE** (може змінити `NEW` або скасувати операцію, повернувши `NULL`) → зміна рядка → **AFTER** (бачить остаточний результат; використовується для журналів і каскадів). **INSTEAD OF** спрацьовує для представлень і замінює операцію. Тригер може працювати для кожного рядка (`FOR EACH ROW`) або один раз на оператор (`FOR EACH STATEMENT`).
6. **Обмеження прав** реалізує принцип найменших привілеїв: захищає персональні дані, запобігає випадковим або зловмисним змінам і обмежує наслідки витоку пароля. Рівні гранулярності: кластер (атрибути ролі), база, схема, таблиця/представлення, **стовпець**, рядок (RLS), функція, послідовність.
7. **Логічне і фізичне копіювання.** Логічне (`pg_dump`) зберігає SQL або архів об'єктів: копіювати можна окремі таблиці, переносити між версіями, але відновлення повільне. Фізичне (`pg_basebackup` + WAL) копіює файли кластера: відновлюється швидко, підтримує PITR, але лише цілий кластер тієї ж версії.
8. **Каскадні тригери** — тригер змінює іншу таблицю, і там спрацьовує її тригер. Потрібні, коли одна подія має узгоджено змінити кілька таблиць. Приклад з цієї роботи: оплата → `orders.paid_total` → `clients.total_spent` → рівень лояльності.
9. **Вплив індексів на зміну даних.** Кожен `INSERT`/`UPDATE`/`DELETE` змінює і всі індекси таблиці. Тому зайві індекси сповільнюють запис, займають диск і кеш, а також унеможливлюють HOT-оновлення.
10. **Point-in-time recovery** — відновлення стану на будь-який момент: базова фізична копія (`pg_basebackup`) + безперервний архів WAL (`wal_level = replica`, `archive_mode = on`, `archive_command`). Під час відновлення WAL програються до `recovery_target_time` (параметри в `postgresql.conf` і файл `recovery.signal`).
