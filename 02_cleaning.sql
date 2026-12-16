-- =====================================================================
-- ShopEasy | 02_cleaning.sql
-- Cleans the 4 raw_ tables (never edited) into typed *_final tables.
-- Run AFTER 01_load_raw.sql. Run the whole file, then check the counts at the end.
-- Expected final counts: customers 450 | products 56 | orders 3000 | order_items 7159
-- Missing values appear in 4 forms: NULL, '', 'N/A', 'NULL'  -> all treated as missing.
-- =====================================================================
USE shopeasy;
SET FOREIGN_KEY_CHECKS = 0;   -- lets the script be re-run (tables are dropped and rebuilt)

-- ---------------------------------------------------------------------
-- 0. PROFILING (examples): look before you clean
-- ---------------------------------------------------------------------
-- SELECT COUNT(*), COUNT(DISTINCT customer_id) FROM raw_customers;     -- 478 rows, duplicates exist
-- SELECT city, COUNT(*) FROM raw_customers GROUP BY city;              -- Hyd, Bangalore, Bombay ...
-- SELECT status, COUNT(*) FROM raw_orders GROUP BY status;             -- 19 spellings for 5 statuses

-- =====================================================================
-- 1. CUSTOMERS
-- =====================================================================

-- 1a. Remove exact duplicate rows (8) with ROW_NUMBER
DROP TABLE IF EXISTS clean_customers_1;
CREATE TABLE clean_customers_1 AS
SELECT customer_id, customer_name, email, phone, city, state, gender, signup_date
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (
           PARTITION BY customer_id, customer_name, email, phone, city, state, gender, signup_date
           ORDER BY customer_id) AS rn
  FROM raw_customers r
) x
WHERE rn = 1;                                   -- 470 rows

-- 1b. Same person under a new customer_id (same email). Keep the lowest ID.
--     Customers with a missing email are never merged (no proof they are the same person).
DROP TABLE IF EXISTS customer_id_map;
CREATE TABLE customer_id_map AS
SELECT CAST(customer_id AS UNSIGNED) AS old_customer_id,
       CAST(FIRST_VALUE(customer_id) OVER (
              PARTITION BY person_key
              ORDER BY CAST(customer_id AS UNSIGNED)) AS UNSIGNED) AS customer_id
FROM (
  SELECT customer_id,
         CASE WHEN UPPER(TRIM(email)) IN ('', 'N/A', 'NULL') OR email IS NULL
              THEN CONCAT('#', customer_id)
              ELSE LOWER(TRIM(email)) END AS person_key
  FROM clean_customers_1
) k;

-- 1c. Standardise every column
DROP TABLE IF EXISTS clean_customers_2;
CREATE TABLE clean_customers_2 AS
SELECT
  m.customer_id,
  -- name: collapse spaces, then Capitalise first and last word
  CONCAT(UPPER(LEFT(SUBSTRING_INDEX(nm, ' ', 1), 1)),  LOWER(SUBSTRING(SUBSTRING_INDEX(nm, ' ', 1), 2)), ' ',
         UPPER(LEFT(SUBSTRING_INDEX(nm, ' ', -1), 1)), LOWER(SUBSTRING(SUBSTRING_INDEX(nm, ' ', -1), 2))) AS customer_name,
  -- email: lower + trim; invalid or missing -> NULL
  CASE WHEN LOWER(TRIM(c.email)) REGEXP '^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$'
       THEN LOWER(TRIM(c.email)) END AS email,
  -- phone: keep digits; drop 91 country code; must end up with exactly 10 digits
  CASE WHEN LENGTH(REGEXP_REPLACE(c.phone, '[^0-9]', '')) = 10
            THEN REGEXP_REPLACE(c.phone, '[^0-9]', '')
       WHEN LENGTH(REGEXP_REPLACE(c.phone, '[^0-9]', '')) = 12
            AND REGEXP_REPLACE(c.phone, '[^0-9]', '') LIKE '91%'
            THEN SUBSTRING(REGEXP_REPLACE(c.phone, '[^0-9]', ''), 3) END AS phone,
  -- city: map spelling variants to one name
  CASE LOWER(TRIM(c.city))
       WHEN 'hyd' THEN 'Hyderabad'     WHEN 'hyderabad' THEN 'Hyderabad'
       WHEN 'bangalore' THEN 'Bengaluru' WHEN 'bengaluru' THEN 'Bengaluru'
       WHEN 'bombay' THEN 'Mumbai'     WHEN 'mumbai' THEN 'Mumbai'
       WHEN 'madras' THEN 'Chennai'    WHEN 'chennai' THEN 'Chennai'
       WHEN 'new delhi' THEN 'Delhi'   WHEN 'delhi' THEN 'Delhi'
       WHEN 'calcutta' THEN 'Kolkata'  WHEN 'kolkata' THEN 'Kolkata'
       ELSE CONCAT(UPPER(LEFT(TRIM(c.city), 1)), LOWER(SUBSTRING(TRIM(c.city), 2))) END AS city,
  CASE LOWER(TRIM(c.gender))
       WHEN 'm' THEN 'Male'   WHEN 'male' THEN 'Male'
       WHEN 'f' THEN 'Female' WHEN 'female' THEN 'Female'
       WHEN 'other' THEN 'Other' END AS gender,
  -- signup_date: 3 mixed formats
  CASE WHEN TRIM(c.signup_date) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN STR_TO_DATE(TRIM(c.signup_date), '%Y-%m-%d')
       WHEN TRIM(c.signup_date) REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN STR_TO_DATE(TRIM(c.signup_date), '%d/%m/%Y')
       WHEN TRIM(c.signup_date) REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN STR_TO_DATE(TRIM(c.signup_date), '%d-%m-%Y')
  END AS signup_date_raw
FROM (SELECT *, REGEXP_REPLACE(TRIM(customer_name), ' +', ' ') AS nm FROM clean_customers_1) c
JOIN customer_id_map m ON m.old_customer_id = CAST(c.customer_id AS UNSIGNED)
WHERE m.old_customer_id = m.customer_id;        -- keep only the surviving ID of each person  (450 rows)

-- 1d. Final table: typed, primary key. State is derived from the cleaned city.
DROP TABLE IF EXISTS customers_final;
CREATE TABLE customers_final (
  customer_id   INT PRIMARY KEY,
  customer_name VARCHAR(100),
  email         VARCHAR(150),
  phone         VARCHAR(10),
  city          VARCHAR(50),
  state         VARCHAR(50),
  gender        VARCHAR(10),
  signup_date   DATE
);
INSERT INTO customers_final
SELECT customer_id, customer_name, email, phone, city,
       CASE city
            WHEN 'Hyderabad' THEN 'Telangana'  WHEN 'Warangal' THEN 'Telangana'
            WHEN 'Bengaluru' THEN 'Karnataka'
            WHEN 'Mumbai' THEN 'Maharashtra'   WHEN 'Pune' THEN 'Maharashtra'
            WHEN 'Chennai' THEN 'Tamil Nadu'   WHEN 'Delhi' THEN 'Delhi'
            WHEN 'Kolkata' THEN 'West Bengal'  WHEN 'Ahmedabad' THEN 'Gujarat'
            WHEN 'Jaipur' THEN 'Rajasthan' END,
       gender,
       CASE WHEN signup_date_raw >= '2020-01-01' AND signup_date_raw <= CURDATE() THEN signup_date_raw END
FROM clean_customers_2;

-- =====================================================================
-- 2. PRODUCTS
-- =====================================================================

-- 2a. Duplicate products (same name ignoring case/spaces) -> keep the lowest product_id
DROP TABLE IF EXISTS product_id_map;
CREATE TABLE product_id_map AS
SELECT product_id AS old_product_id,
       FIRST_VALUE(product_id) OVER (PARTITION BY LOWER(TRIM(product_name)) ORDER BY product_id) AS product_id
FROM raw_products;

-- 2b. Final table
DROP TABLE IF EXISTS products_final;
CREATE TABLE products_final (
  product_id   VARCHAR(10) PRIMARY KEY,
  product_name VARCHAR(100),
  category     VARCHAR(50),
  price        DECIMAL(10,2),
  cost         DECIMAL(10,2)
);
INSERT INTO products_final
SELECT p.product_id,
       -- names typed in ALL CAPS or all lower case get Capitalised words; others are only trimmed
       CASE WHEN BINARY nm = BINARY UPPER(nm) OR BINARY nm = BINARY LOWER(nm) THEN
              CONCAT_WS(' ',
                CONCAT(UPPER(LEFT(SUBSTRING_INDEX(nm, ' ', 1), 1)), LOWER(SUBSTRING(SUBSTRING_INDEX(nm, ' ', 1), 2))),
                CONCAT(UPPER(LEFT(SUBSTRING_INDEX(SUBSTRING_INDEX(nm, ' ', 2), ' ', -1), 1)),
                       LOWER(SUBSTRING(SUBSTRING_INDEX(SUBSTRING_INDEX(nm, ' ', 2), ' ', -1), 2))),
                CASE WHEN LENGTH(nm) - LENGTH(REPLACE(nm, ' ', '')) >= 2
                     THEN CONCAT(UPPER(LEFT(SUBSTRING_INDEX(nm, ' ', -1), 1)), LOWER(SUBSTRING(SUBSTRING_INDEX(nm, ' ', -1), 2))) END)
            ELSE nm END AS product_name,
       CASE WHEN LOWER(TRIM(p.category)) IN ('', 'n/a', 'null') OR p.category IS NULL THEN NULL
            WHEN LOWER(TRIM(p.category)) IN ('home & kitchen', 'home&kitchen') THEN 'Home & Kitchen'
            WHEN LOWER(TRIM(p.category)) IN ('grocery', 'groceries') THEN 'Grocery'
            ELSE CONCAT(UPPER(LEFT(TRIM(p.category), 1)), LOWER(SUBSTRING(TRIM(p.category), 2))) END AS category,
       -- price: strip 'Rs.', 'INR', commas; guard with REGEXP before CAST; valid range 0 < price <= 10000
       CASE WHEN pc REGEXP '^[0-9]+(\\.[0-9]+)?$' AND CAST(pc AS DECIMAL(10,2)) > 0 AND CAST(pc AS DECIMAL(10,2)) <= 10000
            THEN CAST(pc AS DECIMAL(10,2)) END AS price,
       CASE WHEN cc REGEXP '^[0-9]+(\\.[0-9]+)?$' AND CAST(cc AS DECIMAL(10,2)) > 0
            THEN CAST(cc AS DECIMAL(10,2)) END AS cost
FROM (
  SELECT r.*,
         REGEXP_REPLACE(TRIM(product_name), ' +', ' ') AS nm,
         REGEXP_REPLACE(REPLACE(REPLACE(UPPER(price), 'RS.', ''), 'INR', ''), '[ ,]', '') AS pc,
         REGEXP_REPLACE(REPLACE(REPLACE(UPPER(cost),  'RS.', ''), 'INR', ''), '[ ,]', '') AS cc
  FROM raw_products r
) p
JOIN product_id_map m ON m.old_product_id = p.product_id
WHERE m.old_product_id = m.product_id;          -- 56 rows

-- =====================================================================
-- 3. ORDERS
-- =====================================================================
DROP TABLE IF EXISTS clean_orders_1;
CREATE TABLE clean_orders_1 AS                  -- 3a. exact duplicates (30) removed
SELECT order_id, customer_id, order_date, status, payment_method, delivery_date
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY order_id, customer_id, order_date, status, payment_method, delivery_date
                            ORDER BY order_id) AS rn
  FROM raw_orders r
) x
WHERE rn = 1;                                   -- 3000 rows

DROP TABLE IF EXISTS clean_orders_2;
CREATE TABLE clean_orders_2 AS                  -- 3b. standardise
SELECT
  TRIM(o.order_id) AS order_id,
  m.customer_id,                                -- NULL when the customer does not exist (orphan)
  CASE WHEN od REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN STR_TO_DATE(LEFT(od, 10), '%Y-%m-%d')
       WHEN od REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN STR_TO_DATE(od, '%d/%m/%Y')
       WHEN od REGEXP '^[0-9]{2}-[A-Za-z]{3}-[0-9]{4}$' THEN STR_TO_DATE(od, '%d-%b-%Y') END AS order_date_raw,
  CASE LOWER(TRIM(o.status))
       WHEN 'delivered' THEN 'Delivered' WHEN 'deliverd' THEN 'Delivered'
       WHEN 'cancelled' THEN 'Cancelled' WHEN 'canceled' THEN 'Cancelled'
       WHEN 'returned'  THEN 'Returned'  WHEN 'return'   THEN 'Returned'
       WHEN 'pending'   THEN 'Pending'   WHEN 'shipped'  THEN 'Shipped' END AS status,
  CASE LOWER(TRIM(o.payment_method))
       WHEN 'upi' THEN 'UPI'
       WHEN 'credit card' THEN 'Credit Card' WHEN 'cc' THEN 'Credit Card'
       WHEN 'debit card'  THEN 'Debit Card'  WHEN 'dc' THEN 'Debit Card'
       WHEN 'cod' THEN 'COD' WHEN 'cash on delivery' THEN 'COD'
       WHEN 'net banking' THEN 'Net Banking' WHEN 'netbanking' THEN 'Net Banking' END AS payment_method,
  CASE WHEN dd REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN STR_TO_DATE(dd, '%Y-%m-%d')
       WHEN dd REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN STR_TO_DATE(dd, '%d/%m/%Y') END AS delivery_date_raw
FROM (SELECT *, TRIM(order_date) AS od, TRIM(delivery_date) AS dd FROM clean_orders_1) o
LEFT JOIN customer_id_map m
       ON o.customer_id REGEXP '^[0-9]+$' AND m.old_customer_id = CAST(o.customer_id AS UNSIGNED);

DROP TABLE IF EXISTS orders_final;
CREATE TABLE orders_final (
  order_id       VARCHAR(12) PRIMARY KEY,
  customer_id    INT NULL,
  order_date     DATE,
  status         VARCHAR(12),
  payment_method VARCHAR(15),
  delivery_date  DATE,
  CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers_final(customer_id)
);
INSERT INTO orders_final
SELECT order_id, customer_id,
       CASE WHEN order_date_raw >= '2020-01-01' AND order_date_raw <= CURDATE() THEN order_date_raw END,
       status, payment_method,
       -- delivery date only for Delivered/Returned orders, and never before the order date
       CASE WHEN status IN ('Delivered', 'Returned')
             AND (order_date_raw IS NULL OR delivery_date_raw >= order_date_raw)
            THEN delivery_date_raw END
FROM clean_orders_2;

-- =====================================================================
-- 4. ORDER ITEMS
-- =====================================================================
DROP TABLE IF EXISTS clean_order_items_1;
CREATE TABLE clean_order_items_1 AS             -- 4a. exact duplicates (40) removed
SELECT item_id, order_id, product_id, quantity, unit_price, discount_pct
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY item_id, order_id, product_id, quantity, unit_price, discount_pct
                            ORDER BY item_id) AS rn
  FROM raw_order_items r
) x
WHERE rn = 1;                                   -- 7174 rows

DROP TABLE IF EXISTS order_items_final;
CREATE TABLE order_items_final (
  item_id      INT PRIMARY KEY,
  order_id     VARCHAR(12) NOT NULL,
  product_id   VARCHAR(10) NULL,
  quantity     INT,
  unit_price   DECIMAL(10,2),
  discount_pct DECIMAL(5,2),
  CONSTRAINT fk_items_order   FOREIGN KEY (order_id)   REFERENCES orders_final(order_id),
  CONSTRAINT fk_items_product FOREIGN KEY (product_id) REFERENCES products_final(product_id)
);
INSERT INTO order_items_final
SELECT CAST(i.item_id AS UNSIGNED),
       TRIM(i.order_id),
       pm.product_id,                           -- NULL when the product does not exist
       CASE WHEN q REGEXP '^[0-9]+$' AND CAST(q AS UNSIGNED) BETWEEN 1 AND 100 THEN CAST(q AS UNSIGNED)
            WHEN q = 'ONE' THEN 1 WHEN q = 'TWO' THEN 2 WHEN q = 'THREE' THEN 3 END AS quantity,
       -- unit price: parse text, else fall back to the product's price
       COALESCE(CASE WHEN up REGEXP '^[0-9]+(\\.[0-9]+)?$' THEN CAST(up AS DECIMAL(10,2)) END, pf.price) AS unit_price,
       CASE WHEN dp REGEXP '^[0-9]+(\\.[0-9]+)?$' AND CAST(dp AS DECIMAL(5,2)) BETWEEN 0 AND 100
            THEN CAST(dp AS DECIMAL(5,2)) END AS discount_pct
FROM (
  SELECT c.*,
         UPPER(TRIM(quantity)) AS q,
         REGEXP_REPLACE(REPLACE(UPPER(unit_price), 'RS.', ''), '[ ,]', '') AS up,
         REPLACE(TRIM(discount_pct), '%', '') AS dp
  FROM clean_order_items_1 c
) i
JOIN orders_final o ON o.order_id = TRIM(i.order_id)       -- drops the 15 items of non-existent orders
LEFT JOIN product_id_map pm ON pm.old_product_id = TRIM(i.product_id)
LEFT JOIN products_final pf ON pf.product_id = pm.product_id;   -- 7159 rows

-- =====================================================================
-- 5. VIEW used by every analysis (one definition of revenue)
-- =====================================================================
DROP VIEW IF EXISTS vw_sales;
CREATE VIEW vw_sales AS
SELECT i.item_id, i.order_id, o.order_date, o.status, o.payment_method, o.delivery_date,
       c.customer_id, c.city, p.product_id, p.product_name, p.category, p.cost,
       i.quantity, i.unit_price, i.discount_pct,
       i.quantity * i.unit_price * (1 - COALESCE(i.discount_pct, 0) / 100) AS line_revenue
FROM order_items_final i
JOIN orders_final o            ON o.order_id = i.order_id
LEFT JOIN customers_final c    ON c.customer_id = o.customer_id
LEFT JOIN products_final p     ON p.product_id = i.product_id;

-- =====================================================================
-- 6. CLEANING LOG
-- =====================================================================
DROP TABLE IF EXISTS cleaning_log;
CREATE TABLE cleaning_log (
  log_id INT AUTO_INCREMENT PRIMARY KEY,
  table_name VARCHAR(30), issue VARCHAR(100), rows_affected INT, action_taken VARCHAR(150)
);
INSERT INTO cleaning_log (table_name, issue, rows_affected, action_taken) VALUES
('customers',   'exact duplicate rows',                  8,   'removed with ROW_NUMBER'),
('customers',   'same person, different customer_id',   20,  'kept lowest ID; built customer_id_map'),
('customers',   'missing or invalid email',             52,  'set to NULL; valid emails lowercased and trimmed'),
('customers',   'phone too short or missing',           35,  'set to NULL; 415 others standardised to 10 digits'),
('products',    'duplicate products',                   3,   'merged; built product_id_map'),
('products',    'invalid price (<=0 or >10000)',        5,   'set to NULL'),
('orders',      'exact duplicate rows',                 30,  'removed with ROW_NUMBER'),
('orders',      'missing or impossible order_date',     41,  'set to NULL'),
('orders',      'customer_id not in customers',         136, 'set to NULL'),
('order_items', 'exact duplicate rows',                 40,  'removed with ROW_NUMBER'),
('order_items', 'item belongs to a non-existent order', 15,  'rows dropped'),
('order_items', 'invalid quantity (missing, <=0, 999)', 95,  'set to NULL; word quantities converted'),
('order_items', 'invalid or missing discount',          727, 'set to NULL; treated as 0 in revenue'),
('order_items', 'product_id not in products',           25,  'set to NULL');

-- =====================================================================
-- 7. TIDY UP temporary stages
-- =====================================================================
DROP TABLE IF EXISTS clean_customers_1, clean_customers_2, clean_orders_1, clean_orders_2, clean_order_items_1;

-- =====================================================================
-- 8. FINAL CHECK  (expect 450 | 56 | 3000 | 7159)
-- =====================================================================
SELECT 'customers' AS tbl, COUNT(*) AS n FROM customers_final
UNION ALL SELECT 'products',    COUNT(*) FROM products_final
UNION ALL SELECT 'orders',      COUNT(*) FROM orders_final
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items_final;

SET FOREIGN_KEY_CHECKS = 1;
