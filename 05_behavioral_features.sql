-- Customer-level behavioral features as of :as_of (12-month lookback)
-- plus a forward default flag over (:as_of, :perf_end].
--
-- Default event = an invoice reaches 90+ days past due inside the performance window.
-- Customers already 90+ DPD at :as_of are flagged so they can be excluded from model development.
WITH inv AS (
    SELECT i.invoice_id, i.customer_id, i.invoice_date, i.due_date, i.amount,
           p.payment_date
    FROM invoices i
    LEFT JOIN payments p ON p.invoice_id = i.invoice_id
),
matured AS (   -- invoices that came due in the lookback window
    SELECT customer_id, due_date, amount,
           MAX(0, julianday(COALESCE(MIN(payment_date, :as_of), :as_of)) - julianday(due_date)) AS days_late
    FROM inv
    WHERE due_date >  date(:as_of, '-12 months')
      AND due_date <= :as_of
),
pay_beh AS (
    SELECT customer_id,
           COUNT(*)                                                        AS inv_count_12m,
           AVG(days_late)                                                  AS avg_days_late_12m,
           AVG(CASE WHEN due_date > date(:as_of, '-3 months') THEN days_late END) AS avg_days_late_3m,
           MAX(days_late)                                                  AS max_days_late_12m,
           AVG(CASE WHEN days_late > 15 THEN 1.0 ELSE 0 END)               AS pct_paid_15plus_late,
           SUM(amount * days_late) / SUM(amount)                           AS wtd_days_late_12m
    FROM matured
    GROUP BY customer_id
),
exposure AS (
    SELECT customer_id,
           SUM(CASE WHEN invoice_date <= :as_of AND (payment_date IS NULL OR payment_date > :as_of)
                    THEN amount ELSE 0 END)                                             AS open_ar,
           SUM(CASE WHEN invoice_date <= :as_of AND (payment_date IS NULL OR payment_date > :as_of)
                     AND due_date < :as_of THEN amount ELSE 0 END)                       AS past_due_ar,
           SUM(CASE WHEN invoice_date > date(:as_of, '-12 months') AND invoice_date <= :as_of
                    THEN amount ELSE 0 END)                                             AS sales_12m,
           MAX(CASE WHEN invoice_date <= :as_of AND (payment_date IS NULL OR payment_date > :as_of)
                    THEN julianday(:as_of) - julianday(due_date) ELSE 0 END)            AS oldest_dpd
    FROM inv
    GROUP BY customer_id
),
fwd AS (       -- 90+ DPD event inside the performance window
    SELECT customer_id, 1 AS default_flag
    FROM inv
    WHERE date(due_date, '+90 days') >  :as_of
      AND date(due_date, '+90 days') <= :perf_end
      AND (payment_date IS NULL OR julianday(payment_date) - julianday(due_date) >= 90)
    GROUP BY customer_id
)
SELECT c.customer_id, c.sector, c.region, c.annual_revenue_mm, c.years_in_business,
       c.bureau_score, c.payment_terms_days, c.credit_limit,
       pb.inv_count_12m, pb.avg_days_late_12m, pb.avg_days_late_3m,
       pb.avg_days_late_3m - pb.avg_days_late_12m             AS late_trend_3m_vs_12m,
       pb.max_days_late_12m, pb.pct_paid_15plus_late, pb.wtd_days_late_12m,
       e.open_ar, e.past_due_ar,
       e.past_due_ar / NULLIF(e.open_ar, 0)                   AS pct_past_due,
       e.open_ar / c.credit_limit                             AS limit_utilization,
       e.open_ar / NULLIF(e.sales_12m, 0) * 365               AS dso_days,
       e.oldest_dpd,
       CASE WHEN e.oldest_dpd >= 90 THEN 1 ELSE 0 END         AS in_default_at_asof,
       COALESCE(f.default_flag, 0)                            AS default_flag
FROM customers c
JOIN pay_beh  pb ON pb.customer_id = c.customer_id
JOIN exposure e  ON e.customer_id  = c.customer_id
LEFT JOIN fwd f  ON f.customer_id  = c.customer_id;
