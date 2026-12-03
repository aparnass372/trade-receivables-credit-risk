-- Trade receivables data model (SQLite)

CREATE TABLE customers (
    customer_id         TEXT PRIMARY KEY,
    customer_name       TEXT NOT NULL,
    sector              TEXT NOT NULL,
    region              TEXT NOT NULL,
    annual_revenue_mm   REAL,
    years_in_business   INTEGER,
    bureau_score        INTEGER,          -- Paydex-style 1-100 external payment score
    payment_terms_days  INTEGER NOT NULL, -- Net 30 / 45 / 60
    credit_limit        REAL NOT NULL,
    onboard_date        TEXT
);

CREATE TABLE invoices (
    invoice_id    TEXT PRIMARY KEY,
    customer_id   TEXT NOT NULL REFERENCES customers(customer_id),
    invoice_date  TEXT NOT NULL,
    due_date      TEXT NOT NULL,
    amount        REAL NOT NULL
);

CREATE TABLE payments (
    payment_id    TEXT PRIMARY KEY,
    invoice_id    TEXT NOT NULL REFERENCES invoices(invoice_id),
    payment_date  TEXT NOT NULL,
    amount        REAL NOT NULL
);

CREATE TABLE insurance_policy (
    customer_id    TEXT PRIMARY KEY REFERENCES customers(customer_id),
    insured_limit  REAL NOT NULL,   -- buyer limit approved by the trade credit insurer
    indemnity_pct  REAL NOT NULL,   -- share of an insured loss the policy pays
    status         TEXT NOT NULL
);

CREATE INDEX ix_inv_customer ON invoices(customer_id);
CREATE INDEX ix_inv_dates    ON invoices(invoice_date, due_date);
CREATE INDEX ix_pay_invoice  ON payments(invoice_id);
