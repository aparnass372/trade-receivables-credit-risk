-- Worst delinquency bucket per customer at every month-end (input to roll-rate analysis)
WITH RECURSIVE month_end(me) AS (
    SELECT date('2025-01-31')
    UNION ALL
    SELECT date(me, '+1 day', '+1 month', '-1 day') FROM month_end WHERE me < date('2026-11-30')
),
open_inv AS (
    SELECT m.me, i.customer_id,
           MAX(julianday(m.me) - julianday(i.due_date)) AS worst_dpd
    FROM month_end m
    JOIN invoices i       ON i.invoice_date <= m.me
    LEFT JOIN payments p  ON p.invoice_id = i.invoice_id
    WHERE (p.payment_date IS NULL OR p.payment_date > m.me)
      AND i.invoice_date > date(m.me, '-12 months')
    GROUP BY m.me, i.customer_id
)
SELECT me AS month_end, customer_id,
       CASE WHEN worst_dpd <= 0  THEN 'Current'
            WHEN worst_dpd <= 30 THEN '1-30'
            WHEN worst_dpd <= 60 THEN '31-60'
            WHEN worst_dpd <= 90 THEN '61-90'
            ELSE '90+' END AS bucket
FROM open_inv
ORDER BY customer_id, me;
