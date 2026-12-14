-- =====================================================================
-- ЛР4. Автосервіс. 01 — структура бази даних (3НФ) та індекси
-- Самойло Тарас, ІПЗ-32
-- =====================================================================

-- Марки автомобілів
CREATE TABLE brands (
    brand_id   SERIAL PRIMARY KEY,
    name       VARCHAR(50) NOT NULL UNIQUE,
    country    VARCHAR(50) NOT NULL
);

-- Моделі (марка винесена окремо: модель -> марка, щоб не було транзитивної залежності в cars)
CREATE TABLE models (
    model_id   SERIAL PRIMARY KEY,
    brand_id   INT NOT NULL REFERENCES brands(brand_id) ON DELETE RESTRICT,
    name       VARCHAR(50) NOT NULL,
    body_type  VARCHAR(20) NOT NULL
               CHECK (body_type IN ('седан', 'хетчбек', 'універсал', 'кросовер', 'позашляховик', 'мінівен', 'пікап')),
    UNIQUE (brand_id, name)
);

-- Клієнти
CREATE TABLE clients (
    client_id     SERIAL PRIMARY KEY,
    last_name     VARCHAR(50) NOT NULL,
    first_name    VARCHAR(50) NOT NULL,
    phone         VARCHAR(13) NOT NULL UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    email         VARCHAR(100) UNIQUE CHECK (email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
    registered_at DATE NOT NULL DEFAULT CURRENT_DATE
);

-- Автомобілі клієнтів
CREATE TABLE cars (
    car_id       SERIAL PRIMARY KEY,
    client_id    INT NOT NULL REFERENCES clients(client_id) ON DELETE RESTRICT,
    model_id     INT NOT NULL REFERENCES models(model_id) ON DELETE RESTRICT,
    vin          CHAR(17) NOT NULL UNIQUE CHECK (vin ~ '^[A-HJ-NPR-Z0-9]{17}$'),
    plate_number VARCHAR(10) NOT NULL UNIQUE,
    year         INT NOT NULL CHECK (year BETWEEN 1950 AND EXTRACT(YEAR FROM CURRENT_DATE)::INT + 1),
    color        VARCHAR(30)
);

-- Механіки
CREATE TABLE mechanics (
    mechanic_id    SERIAL PRIMARY KEY,
    last_name      VARCHAR(50) NOT NULL,
    first_name     VARCHAR(50) NOT NULL,
    phone          VARCHAR(13) NOT NULL UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    specialization VARCHAR(50) NOT NULL,
    hire_date      DATE NOT NULL CHECK (hire_date >= DATE '2000-01-01'),
    hourly_rate    NUMERIC(8, 2) NOT NULL CHECK (hourly_rate > 0),
    is_active      BOOLEAN NOT NULL DEFAULT TRUE
);

-- Каталог послуг
CREATE TABLE services (
    service_id     SERIAL PRIMARY KEY,
    name           VARCHAR(100) NOT NULL UNIQUE,
    category       VARCHAR(30) NOT NULL
                   CHECK (category IN ('ТО', 'Двигун', 'Ходова', 'Гальма', 'Електрика', 'Кузов', 'Шиномонтаж', 'Діагностика')),
    price          NUMERIC(10, 2) NOT NULL CHECK (price > 0),
    duration_hours NUMERIC(4, 1) NOT NULL CHECK (duration_hours > 0 AND duration_hours <= 40)
);

-- Склад запчастин
CREATE TABLE parts (
    part_id     SERIAL PRIMARY KEY,
    name        VARCHAR(100) NOT NULL,
    part_number VARCHAR(30) NOT NULL UNIQUE,
    price       NUMERIC(10, 2) NOT NULL CHECK (price >= 0),
    stock_qty   INT NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
    min_stock   INT NOT NULL DEFAULT 2 CHECK (min_stock >= 0)
);

-- Замовлення-наряди
CREATE TABLE orders (
    order_id     SERIAL PRIMARY KEY,
    car_id       INT NOT NULL REFERENCES cars(car_id) ON DELETE RESTRICT,
    mechanic_id  INT NOT NULL REFERENCES mechanics(mechanic_id) ON DELETE RESTRICT,
    status       VARCHAR(12) NOT NULL DEFAULT 'new'
                 CHECK (status IN ('new', 'in_progress', 'done', 'cancelled')),
    mileage      INT CHECK (mileage >= 0),
    complaint    TEXT,
    created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMP,
    CHECK (completed_at IS NULL OR completed_at >= created_at),
    CHECK ((status = 'done') = (completed_at IS NOT NULL))
);

-- Послуги в замовленні (М:N orders–services). price — ціна на момент замовлення (історична, не залежить від каталогу)
CREATE TABLE order_services (
    order_id   INT NOT NULL REFERENCES orders(order_id) ON DELETE CASCADE,
    service_id INT NOT NULL REFERENCES services(service_id) ON DELETE RESTRICT,
    quantity   INT NOT NULL DEFAULT 1 CHECK (quantity > 0),
    price      NUMERIC(10, 2) NOT NULL CHECK (price >= 0),
    PRIMARY KEY (order_id, service_id)
);

-- Запчастини в замовленні (М:N orders–parts)
CREATE TABLE order_parts (
    order_id INT NOT NULL REFERENCES orders(order_id) ON DELETE CASCADE,
    part_id  INT NOT NULL REFERENCES parts(part_id) ON DELETE RESTRICT,
    quantity INT NOT NULL CHECK (quantity > 0),
    price    NUMERIC(10, 2) NOT NULL CHECK (price >= 0),
    PRIMARY KEY (order_id, part_id)
);

-- Оплати
CREATE TABLE payments (
    payment_id SERIAL PRIMARY KEY,
    order_id   INT NOT NULL REFERENCES orders(order_id) ON DELETE RESTRICT,
    amount     NUMERIC(10, 2) NOT NULL CHECK (amount > 0),
    method     VARCHAR(10) NOT NULL CHECK (method IN ('cash', 'card', 'transfer')),
    paid_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ---------------------------------------------------------------------
-- Індекси
-- ---------------------------------------------------------------------
-- зовнішні ключі (PostgreSQL не створює їх автоматично)
CREATE INDEX idx_models_brand        ON models(brand_id);
CREATE INDEX idx_cars_client         ON cars(client_id);
CREATE INDEX idx_cars_model          ON cars(model_id);
CREATE INDEX idx_orders_car          ON orders(car_id);
CREATE INDEX idx_orders_mechanic     ON orders(mechanic_id);
CREATE INDEX idx_order_services_srv  ON order_services(service_id);
CREATE INDEX idx_order_parts_part    ON order_parts(part_id);
CREATE INDEX idx_payments_order      ON payments(order_id);

-- фільтр списку замовлень за статусом + сортування за датою
CREATE INDEX idx_orders_status_created ON orders(status, created_at DESC);
-- аналітика за періодом
CREATE INDEX idx_orders_completed_at   ON orders(completed_at) WHERE completed_at IS NOT NULL;
CREATE INDEX idx_payments_paid_at      ON payments(paid_at);
-- пошук клієнта за прізвищем без урахування регістру
CREATE INDEX idx_clients_last_name_lower ON clients(lower(last_name) varchar_pattern_ops);
-- частковий індекс: лише запчастини, яких мало на складі
CREATE INDEX idx_parts_low_stock ON parts(part_id) WHERE stock_qty <= min_stock;
