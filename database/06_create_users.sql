-- =====================================================================
-- ЛР4. Автосервіс. 06 — користувачі вебзастосунку (рівень 3)
-- Паролі зберігаються лише у вигляді хешу (werkzeug, алгоритм scrypt).
-- =====================================================================

CREATE TABLE users (
    user_id       SERIAL PRIMARY KEY,
    username      VARCHAR(50) NOT NULL UNIQUE CHECK (username ~ '^[a-zA-Z0-9_.]{3,50}$'),
    password_hash VARCHAR(255) NOT NULL,
    email         VARCHAR(100) NOT NULL UNIQUE CHECK (email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
    role          VARCHAR(20) NOT NULL DEFAULT 'viewer' CHECK (role IN ('admin', 'manager', 'viewer')),
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_login_at TIMESTAMP
);

-- Демонстраційні облікові записи (лише для локального запуску):
--   admin / Admin#2026      — усі права, користувачі, журнал, резервні копії
--   manager / Manager#2026  — робота з даними, замовлення, звіти
--   viewer / Viewer#2026    — лише перегляд
INSERT INTO users (username, password_hash, email, role) VALUES
('admin',   'scrypt:32768:8:1$yNvXc2GIyS3Pj8ck$1ce743c4051fcb543bcd0dfaff2551e650be92a87a164ee9fc027e37766c5c66cffda51ae4da3a55c29c8c7a06c351ea7f5d85cc1cc8f872a572330f668c6c47', 'admin@autoservice.local',   'admin'),
('manager', 'scrypt:32768:8:1$ThlE9X0Y3UdgKkL9$614d8cbb7863a17771c70ab7262ff39dea7cd51be3f5d8928a7fbde1ff91978fe2d3ba9454356c841ac993885eead88e9bdc159f0aa3e752d5263cec0350b6e2', 'manager@autoservice.local', 'manager'),
('viewer',  'scrypt:32768:8:1$POLj86gTop5CeGI2$42e5ff1e72dc32cdbacebd29588ddb9036b6500780c442669e1935a6a77ca7972e3e9c263a9731065db20d4c9337858d656af7f3e7d45b13465d44ce23b830f3', 'viewer@autoservice.local',  'viewer');

-- Облікові записи персоналу (пароль для всіх: Demo#2026), щоб у таблиці було ≥ 10 записів
INSERT INTO users (username, password_hash, email, role) VALUES
('o.kovalchuk', 'scrypt:32768:8:1$KvSvbR3HUGjnGqDR$f52e247fb516ad8b49961b814430dddf56d9fba5592bb3a92e35a6357df92266438412486334ebd96ceb912fd6237f9a46ecf2cdf78aa7bb99cdbd1747d74df8', 'o.kovalchuk@autoservice.local', 'manager'),
('s.bondar', 'scrypt:32768:8:1$6W1Tn6t4VUy0c2LU$5f92b57d28724b071456f87eb5bba5c08ef977f0c70818476ebb93c25c8789d9cd59d1abe9a6282d87f4ca0cadbfd7264b854357260430334539e538ddffc8c1', 's.bondar@autoservice.local', 'viewer'),
('a.melnychuk', 'scrypt:32768:8:1$beBcHYsPatYtKpXS$c49e677639d8fd79839177ff0cfcec34d1ce4526ef992ba1384c5ba342e04cfc01b2a73a51111803b9b014b789ab2666655e9d60d9ada5b9db4bdd005de8eb7b', 'a.melnychuk@autoservice.local', 'viewer'),
('v.tkachuk', 'scrypt:32768:8:1$VZ28JOqPTZgn9GB7$725beb8b15540f9b22dee76d4778c5504be70375b521f9d8e1d8eee4f710f704ca6bc8548f2796c5e5838f75eaf05053211c33134a9b03f1ee618c068abb6b2a', 'v.tkachuk@autoservice.local', 'viewer'),
('r.savchuk', 'scrypt:32768:8:1$3lbOSXDEzEpmW2xa$478e7e88cf0918b785e5c1e622fa286ddbf12508512055cee42d944c2904f485cb158376df3d53ca7a9a4decceb95481b26811b328f5faf42ae5ffd88b8aaabc', 'r.savchuk@autoservice.local', 'viewer'),
('i.polishchuk', 'scrypt:32768:8:1$x8fmX8dVmIjyP9EF$0c5ab50c4fd02d5c6e8ebd4b11c87f273dc591c523afe2d7772f631965fee94dd2e237447d9a442cb9cb1d77cee75a7a499146c26c9807e7d83fba21e7a68c3d', 'i.polishchuk@autoservice.local', 'viewer'),
('accountant', 'scrypt:32768:8:1$6raR6AClcefd8lu0$64e6f9f5a9dbe73dcaeff1cb780558fbbc70e142770d0ed5c8fe1a040ed357d8931c532a275f5db800f39bdc0bb7a0aeb030a6228933b30e7bd960987a04f2b4', 'accountant@autoservice.local', 'manager');
