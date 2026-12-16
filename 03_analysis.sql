-- =====================================================================
-- ShopEasy | 03_analysis.sql
-- Seven business questions on the cleaned data. Revenue = delivered orders (vw_sales.line_revenue).
-- =====================================================================
USE shopeasy;

-- 1. Monthly revenue, month-over-month growth and running total  (CTE, LAG, SUM() OVER)
WITH monthly AS (
  SELECT DATE_FORMAT(order_date, '%Y-%m') AS ym, SUM(line_revenue) AS revenue
  FROM vw_sales
  WHERE status = 'Delivered' AND order_date IS NOT NULL
  GROUP BY ym
)
SELECT ym,
       ROUND(revenue) AS revenue,
       ROUND((revenue - LAG(revenue) OVER (ORDER BY ym)) / LAG(revenue) OVER (ORDER BY ym) * 100, 1) AS mom_growth_pct,
       ROUND(SUM(revenue) OVER (ORDER BY ym)) AS running_total
FROM monthly
ORDER BY ym;

-- 2. Top 3 products in each category  (CTE, RANK, PARTITION BY)
WITH product_rev AS (
  SELECT category, product_name, SUM(line_revenue) AS revenue
  FROM vw_sales
  WHERE status = 'Delivered' AND category IS NOT NULL
  GROUP BY category, product_name
), ranked AS (
  SELECT *, RANK() OVER (PARTITION BY category ORDER BY revenue DESC) AS rnk
  FROM product_rev
)
SELECT category, rnk, product_name, ROUND(revenue) AS revenue
FROM ranked
WHERE rnk <= 3
ORDER BY category, rnk;

-- 3. Revenue, profit and margin by category  (joins, aggregation; profit only where cost is known)
SELECT category,
       ROUND(SUM(line_revenue)) AS revenue,
       ROUND(SUM(CASE WHEN cost IS NOT NULL THEN quantity * (unit_price * (1 - COALESCE(discount_pct, 0) / 100) - cost) END)) AS profit,
       ROUND(SUM(CASE WHEN cost IS NOT NULL THEN quantity * (unit_price * (1 - COALESCE(discount_pct, 0) / 100) - cost) END)
             / SUM(CASE WHEN cost IS NOT NULL THEN line_revenue END) * 100, 1) AS margin_pct
FROM vw_sales
WHERE status = 'Delivered'
GROUP BY category
ORDER BY revenue DESC;

-- 4. Cancellation and return rate by payment method  (CASE WHEN, HAVING)
SELECT payment_method,
       COUNT(*) AS orders,
       ROUND(SUM(status = 'Cancelled') / COUNT(*) * 100, 1) AS cancel_rate_pct,
       ROUND(SUM(status = 'Returned')  / COUNT(*) * 100, 1) AS return_rate_pct
FROM orders_final
WHERE payment_method IS NOT NULL
GROUP BY payment_method
HAVING COUNT(*) >= 50
ORDER BY cancel_rate_pct DESC;

-- 5. Customer segments by spend  (CTE, NTILE)
WITH spend AS (
  SELECT customer_id, SUM(line_revenue) AS total_spend
  FROM vw_sales
  WHERE status = 'Delivered' AND customer_id IS NOT NULL
  GROUP BY customer_id
), quartiles AS (
  SELECT customer_id, total_spend, NTILE(4) OVER (ORDER BY total_spend DESC) AS quartile
  FROM spend
)
SELECT quartile,
       COUNT(*) AS customers,
       ROUND(AVG(total_spend)) AS avg_spend,
       ROUND(SUM(total_spend) / (SELECT SUM(total_spend) FROM spend) * 100, 1) AS share_of_revenue_pct
FROM quartiles
GROUP BY quartile
ORDER BY quartile;

-- 6. Repeat vs one-time customers  (subquery, CASE WHEN)
SELECT CASE WHEN orders = 1 THEN '1 order (one-time)'
            WHEN orders BETWEEN 2 AND 3 THEN '2-3 orders'
            WHEN orders BETWEEN 4 AND 6 THEN '4-6 orders (regular)'
            ELSE '7+ orders' END AS customer_type,
       COUNT(*) AS customers,
       ROUND(COUNT(*) / SUM(COUNT(*)) OVER () * 100, 1) AS pct_of_customers
FROM (
  SELECT customer_id, COUNT(*) AS orders
  FROM orders_final
  WHERE customer_id IS NOT NULL
  GROUP BY customer_id
) t
GROUP BY customer_type
ORDER BY MIN(orders);

-- 7. Average delivery time by city  (DATEDIFF, joins; small groups shown but flagged)
SELECT c.city,
       COUNT(*) AS delivered_orders,
       ROUND(AVG(DATEDIFF(o.delivery_date, o.order_date)), 1) AS avg_delivery_days,
       CASE WHEN COUNT(*) < 100 THEN 'too few orders' ELSE 'reliable' END AS note
FROM orders_final o
JOIN customers_final c ON c.customer_id = o.customer_id
WHERE o.status = 'Delivered' AND o.delivery_date IS NOT NULL AND o.order_date IS NOT NULL
GROUP BY c.city
ORDER BY avg_delivery_days;
