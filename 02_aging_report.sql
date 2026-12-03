-- AR aging report as of :as_of
-- Open invoice = issued on/before :as_of and not paid by :as_of.
WITH open_inv AS (
    SELECT i.customer_id,
           i.amount,
           julianday(:as_of) - julianday(i.due_date) AS dpd
    FROM invoices i
    LEFT JOIN payments p ON p.invoice_id = i.invoice_id
    WHERE i.invoice_date <= :as_of
      AND (p.payment_date IS NULL OR p.payment_date > :as_of)
)
SELECT c.customer_id,
       c.customer_name,
       c.sector,
       c.credit_limit,
       ROUND(SUM(CASE WHEN o.dpd <= 0               THEN o.amount ELSE 0 END), 2) AS current_amt,
       ROUND(SUM(CASE WHEN o.dpd BETWEEN 1  AND 30  THEN o.amount ELSE 0 END), 2) AS dpd_1_30,
       ROUND(SUM(CASE WHEN o.dpd BETWEEN 31 AND 60  THEN o.amount ELSE 0 END), 2) AS dpd_31_60,
       ROUND(SUM(CASE WHEN o.dpd BETWEEN 61 AND 90  THEN o.amount ELSE 0 END), 2) AS dpd_61_90,
       ROUND(SUM(CASE WHEN o.dpd > 90               THEN o.amount ELSE 0 END), 2) AS dpd_90_plus,
       ROUND(SUM(o.amount), 2)                                                     AS total_open,
       MAX(o.dpd)                                                                  AS oldest_dpd
FROM customers c
JOIN open_inv o ON o.customer_id = c.customer_id
GROUP BY c.customer_id
ORDER BY total_open DESC;
