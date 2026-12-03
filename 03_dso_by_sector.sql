-- Days Sales Outstanding and past-due share by sector as of :as_of
-- DSO = open AR / trailing-12-month sales * 365
WITH sales AS (
    SELECT customer_id, SUM(amount) AS sales_12m
    FROM invoices
    WHERE invoice_date > date(:as_of, '-12 months') AND invoice_date <= :as_of
    GROUP BY customer_id
),
open_ar AS (
    SELECT i.customer_id,
           SUM(i.amount) AS open_ar,
           SUM(CASE WHEN i.due_date < :as_of THEN i.amount ELSE 0 END) AS past_due_ar
    FROM invoices i
    LEFT JOIN payments p ON p.invoice_id = i.invoice_id
    WHERE i.invoice_date <= :as_of
      AND (p.payment_date IS NULL OR p.payment_date > :as_of)
    GROUP BY i.customer_id
)
SELECT c.sector,
       COUNT(DISTINCT c.customer_id)                          AS customers,
       ROUND(SUM(s.sales_12m) / 1e6, 2)                       AS sales_12m_mm,
       ROUND(SUM(o.open_ar) / 1e6, 2)                         AS open_ar_mm,
       ROUND(SUM(o.open_ar) / SUM(s.sales_12m) * 365, 1)      AS dso_days,
       ROUND(AVG(c.payment_terms_days), 1)                    AS avg_terms_days,
       ROUND(100.0 * SUM(o.past_due_ar) / SUM(o.open_ar), 1)  AS pct_past_due
FROM customers c
JOIN sales s   ON s.customer_id = c.customer_id
LEFT JOIN open_ar o ON o.customer_id = c.customer_id
GROUP BY c.sector
ORDER BY dso_days DESC;
