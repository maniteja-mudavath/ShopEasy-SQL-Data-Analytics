# ShopEasy: End-to-End SQL Data Cleaning & Analytics (MySQL)

> Cleaning a deliberately messy 4-table e-commerce dataset (~10,800 raw rows) and turning it into business insights, using only SQL.

**Tools:** MySQL 8 · MySQL Workbench · Claude (AI assistant)
**Dataset:** simulated online-store data with planted data-quality problems (see [Dataset](#dataset))

---

## Why this project

Real data is never clean. This project shows the full analyst workflow on realistic, messy data:

1. **Load** raw data safely, without losing anything
2. **Profile** it to find what is wrong
3. **Clean** it step by step, checking row counts after every step
4. **Model** it with primary and foreign keys
5. **Analyse** it to answer business questions
6. **Document** every decision and assumption

Everything is written in SQL. No spreadsheets and no manual edits.

---

## Skills demonstrated

| Area | What I used |
|---|---|
| Joins | `INNER JOIN`, `LEFT JOIN`, 4-table joins, anti-joins to find orphan records |
| Aggregation | `GROUP BY`, `HAVING`, `SUM`, `AVG`, conditional counts with `CASE WHEN` |
| CTEs and subqueries | multi-step CTE chains, scalar subqueries |
| Window functions | `ROW_NUMBER` (deduplication), `FIRST_VALUE` (ID maps), `LAG`, running `SUM() OVER`, `RANK`, `NTILE` |
| Data cleaning | `TRIM`, `LOWER`, `REPLACE`, `SUBSTRING_INDEX`, `CONCAT`, `REGEXP`, `REGEXP_REPLACE`, `COALESCE` |
| Dates | `STR_TO_DATE` (3 mixed formats), `DATE_FORMAT`, `DATEDIFF`, `CURDATE` |
| Database design | data types, primary keys, foreign keys, views |
| Validation | row-count checks at every step, before/after comparisons, foreign keys as a final test |

---

## Dataset

A simulated e-commerce store (customers in 10 Indian cities, 56 products in 7 categories, 3,000 orders from Jan 2024 to Dec 2025). **The data is synthetic.** It was generated with an AI-written script that plants realistic problems on purpose, so I could practise a full cleaning workflow. The business results below describe this dataset only and are not real market findings.

| Raw table | Rows | Description |
|---|---|---|
| `raw_customers` | 478 | name, email, phone, city, state, gender, signup date |
| `raw_products` | 59 | name, category, price, cost |
| `raw_orders` | 3,030 | customer, order date, status, payment method, delivery date |
| `raw_order_items` | 7,214 | order, product, quantity, unit price, discount % |

### Data-quality problems I found and fixed

| Problem | Example | Where |
|---|---|---|
| Exact duplicate rows | same row twice | all 4 tables |
| Same person, different ID | same email, new `customer_id` | customers |
| Missing values in 4 forms | `NULL`, `''`, `N/A`, text `NULL` | most columns |
| Inconsistent spelling and case | `Hyd`, `Bangalore`, `Bombay`, `MALE`, `f`, `Deliverd`, `CC` | city, gender, status, payment |
| Mixed date formats | `2024-03-05`, `05/03/2024`, `05-Mar-2024` | customers, orders |
| Numbers stored as text | `Rs. 1,299`, `INR 499`, `10%` | price, discount |
| Impossible values | negative or zero price, quantity 999, year 1900 or 2099 | products, items, dates |
| Logic errors | delivery date before order date; cancelled order with a delivery date | orders |
| Orphan records | order for a customer that doesn't exist | orders, items |
| Broken emails and phones | no `@`, 9-digit phone | customers |

---

## Approach

**Principles I followed**

- **Raw tables are never edited.** All raw columns are loaded as `TEXT`, so bad values cannot be rejected or silently changed. Cleaning happens in new tables.
- **One problem at a time, with a count check after each step.** If a count was wrong, I investigated before moving on.
- **No guessing.** Values that cannot be proven are set to `NULL` instead of being invented, and each decision is logged below.
- **The database enforces the result.** Final tables have primary keys and foreign keys, so any leftover duplicate or orphan row would cause an error.

**Pipeline**

```
raw_* (TEXT)  →  profile  →  clean_* (step by step)  →  *_final (typed, keyed)  →  vw_sales (view)  →  analysis
```

### Row counts

| Table | Raw | After cleaning |
|---|---|---|
| Customers | 478 | **450** (8 exact duplicates, 20 same-person duplicates removed) |
| Products | 59 | **56** (3 duplicate products merged) |
| Orders | 3,030 | **3,000** (30 exact duplicates removed) |
| Order items | 7,214 | **7,159** (40 duplicates and 15 items with no matching order removed) |

### Cleaning log

| Table | Issue | Rows affected | Action |
|---|---|---|---|
| customers | exact duplicate rows | 8 | removed with `ROW_NUMBER` |
| customers | same person, different `customer_id` | 20 | kept lowest ID; built `customer_id_map` |
| customers | missing or invalid email | 52 | set to `NULL`; valid emails lowercased and trimmed |
| customers | phone too short or missing | 35 | set to `NULL`; 415 others standardised to 10 digits |
| customers | city, gender, name, state, date formats | all rows | standardised with `CASE WHEN`, `TRIM`, `STR_TO_DATE`; state derived from city (0 conflicts with existing values) |
| products | duplicate products | 3 | merged; built `product_id_map` |
| products | invalid price (≤ 0 or > 10,000) | 5 | set to `NULL` |
| orders | exact duplicate rows | 30 | removed with `ROW_NUMBER` |
| orders | missing or impossible `order_date` | 41 | set to `NULL` |
| orders | `customer_id` not in customers | 136 | set to `NULL` |
| order_items | exact duplicate rows | 40 | removed with `ROW_NUMBER` |
| order_items | item belongs to a non-existent order | 15 | rows dropped |
| order_items | invalid quantity (missing, ≤ 0, 999) | 95 | set to `NULL`; word quantities (`two`) converted |
| order_items | unit price missing and not fillable | 10 | left `NULL` (otherwise filled from the product price) |
| order_items | invalid or missing discount | 727 | set to `NULL`; treated as 0 in revenue |
| order_items | `product_id` not in products | 25 | set to `NULL` |

---

## Data model

```mermaid
erDiagram
    customers_final ||--o{ orders_final : places
    orders_final ||--|{ order_items_final : contains
    products_final ||--o{ order_items_final : "appears in"

    customers_final {
        int customer_id PK
        varchar customer_name
        varchar email
        varchar phone
        varchar city
        varchar state
        varchar gender
        date signup_date
    }
    orders_final {
        varchar order_id PK
        int customer_id FK
        date order_date
        varchar status
        varchar payment_method
        date delivery_date
    }
    order_items_final {
        int item_id PK
        varchar order_id FK
        varchar product_id FK
        int quantity
        decimal unit_price
        decimal discount_pct
    }
    products_final {
        varchar product_id PK
        varchar product_name
        varchar category
        decimal price
        decimal cost
    }
```

A view, `vw_sales`, joins the four tables and calculates `line_revenue = quantity × unit_price × (1 − discount)`, so every analysis uses one consistent definition of revenue.

---

## Analysis and key insights

All queries are in [`03_analysis.sql`](03_analysis.sql). Revenue is for delivered orders.

**1. Monthly revenue, growth and running total** (`CTE`, `LAG`, `SUM() OVER`)
Revenue peaked in **October 2024 at about ₹9.6 lakh (+35.7% vs September)**. July 2024 also jumped 54.9%. Month-to-month revenue is volatile, with no smooth trend.

**2. Top 3 products in each category** (`RANK`, `PARTITION BY`)
Electronics leads: **Bluetooth Speaker ₹9.2 lakh**, then Mechanical Keyboard and USB-C Cable. Other category leaders: Formal Shirt (Clothing, ₹5.2 lakh), Perfume 50ml (Beauty, ₹2.7 lakh), Wings of Fire (Books, ₹1.0 lakh). Revenue for a merged duplicate product is counted under the product we kept.

**3. Revenue, profit and margin by category** (joins, aggregation)
**Electronics** earns the most revenue (₹53 lakh) and profit (₹13.4 lakh) at a 25.1% margin. **Home & Kitchen** has the best margin (27.4%). About 8% of revenue sits in products whose category was missing in the raw data. Profit is calculated only where product cost is known.

**4. Cancellation and return rate by payment method** (`CASE WHEN`, `HAVING`)
Among known methods, **Debit Card** has the highest cancellation rate (9.6%) and **UPI** the lowest (6.1%). The gaps are modest and some groups are small, so I do not conclude that payment method drives cancellations. 102 orders have no payment method recorded.

**5. Customer segments by spend** (`NTILE`, CTE)
The **top 25% of customers generate 46.7% of revenue** and the top 50% generate about 74%. A top-quartile customer spends about **5.6×** as much as a bottom-quartile customer (₹63,909 vs ₹11,313).

**6. Repeat vs one-time customers** (subquery, `CASE WHEN`)
Only **3.8%** of customers bought once, and **48%** are regular buyers (4 to 6 orders). This repeat rate is higher than in typical real e-commerce, because the data is simulated.

**7. Delivery time by city** (`DATEDIFF`, joins)
Average delivery takes **5.6 to 6.4 days** in cities with at least 100 delivered orders (Chennai fastest, Kolkata slowest). Jaipur looks slowest (7.9 days) but has only 9 orders, so I treat it as unreliable.

---

## How I used AI

I used **Claude** as a learning and drafting assistant, and I validated its output myself.

| How I used it | How I checked it |
|---|---|
| Explaining SQL concepts (window functions, collations, `REGEXP`) | tested each idea on small examples before using it |
| Drafting queries from my table schema | compared row counts and totals against the raw tables |
| Debugging errors (a missing quote, a space before a function bracket, a wrong table name) | read the exact MySQL error and fixed the cause |
| Generating the simulated dataset with planted problems | profiled the data first to find the problems myself |

**Things the AI got wrong, and how they were resolved**

| What went wrong | How it was found and fixed |
|---|---|
| The first same-person duplicate query only compared emails containing `@`, so 2 duplicates with broken emails stayed (**452 rows instead of 450**) | I compared row counts after the step, tested the cause with a query, and widened the matching rule to all non-blank emails (result: 450) |
| It suggested spotting hidden trailing spaces with a `GROUP BY` under a binary collation, but that collation ignores trailing spaces, so they were merged | the explanation was corrected, and I used `TRIM` plus a `LENGTH(city) <> LENGTH(TRIM(city))` check instead |
| Its time estimate for the Workbench CSV import wizard was far too optimistic; the import stalled on about 1 million rows | I switched to a SQL script that loads the data in one run |

---

## Assumptions and limitations

- The data is **synthetic**, so business numbers describe this dataset only.
- Impossible dates are those before 2020-01-01 or after today. They are set to `NULL`.
- Prices ≤ 0 or > 10,000 are set to `NULL` and never "fixed" by guessing (for example, a negative price is not assumed to be a sign typo).
- A **missing discount is not assumed to be zero in the data**. It stays `NULL` and is treated as 0 only when calculating revenue.
- Profit uses only sales where product cost is known.
- State is derived from the cleaned city, and I verified it did not contradict any state that already existed.
- `delivery_date` is kept only for delivered or returned orders, and only if it is not before the order date.
- Order dates keep the date but not the time, because only some raw rows had a time.

---

## Repository structure

```
├── README.md
├── 01_load_raw.sql        # creates database, raw tables (all TEXT) and loads the data
├── 02_cleaning.sql        # profiling, cleaning steps, final tables, keys, cleaning_log
├── 03_analysis.sql        # vw_sales view and the 7 analysis queries
└── data/
    └── shopeasy_csv_files.zip   # CSV copies of the 4 raw tables
```

## How to run

1. Open MySQL Workbench and connect to a local MySQL 8 server.
2. Run `01_load_raw.sql` (creates the `shopeasy` database and the 4 raw tables).
3. Run `02_cleaning.sql` in order. Each step ends with a check query and the expected result.
4. Run `03_analysis.sql`.

---

## About me

**Mudavath Mani Teja**, B.Tech in Computer Science & Engineering (2026), aspiring Data Analyst.
Skills: SQL, Excel, Power BI, Tableau.
LinkedIn: _[add your link]_ · Email: _[add your email]_

