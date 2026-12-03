-- Top-20 obligor concentration as of :as_of, with insurance cover and running share of book
WITH open_ar AS (
    SELECT i.customer_id, SUM(i.amount) AS open_ar
    FROM invoices i
    LEFT JOIN payments p ON p.invoice_id = i.invoice_id
    WHERE i.invoice_date <= :as_of
      AND (p.payment_date IS NULL OR p.payment_date > :as_of)
    GROUP BY i.customer_id
),
ranked AS (
    SELECT c.customer_id, c.customer_name, c.sector, c.credit_limit,
           o.open_ar,
           ip.insured_limit,
           RANK() OVER (ORDER BY o.open_ar DESC)                           AS exposure_rank,
           o.open_ar / SUM(o.open_ar) OVER ()                              AS share_of_book,
           SUM(o.open_ar) OVER (ORDER BY o.open_ar DESC) / SUM(o.open_ar) OVER () AS cumulative_share
    FROM open_ar o
    JOIN customers c         ON c.customer_id = o.customer_id
    JOIN insurance_policy ip ON ip.customer_id = o.customer_id
)
SELECT exposure_rank, customer_id, customer_name, sector,
       ROUND(open_ar, 0)                                   AS open_ar,
       ROUND(credit_limit, 0)                              AS credit_limit,
       ROUND(insured_limit, 0)                             AS insured_limit,
       ROUND(100 * MIN(open_ar, insured_limit) / open_ar, 1) AS pct_insured,
       ROUND(100 * share_of_book, 2)                       AS pct_of_book,
       ROUND(100 * cumulative_share, 1)                    AS cumulative_pct
FROM ranked
WHERE exposure_rank <= 20
ORDER BY exposure_rank;
