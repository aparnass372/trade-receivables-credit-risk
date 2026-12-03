"""
Generate a synthetic commercial trade-receivables portfolio and load it into SQLite.

All data is synthetic. Customer names are invented. The generator is seeded so the
results in the notebook and README are reproducible.

Tables
------
customers         one row per commercial customer (sector, size, bureau score, terms, limit)
invoices          every invoice issued Dec-2024 to Nov-2026
payments          one payment per settled invoice
insurance_policy  trade credit insurance limit approved by the insurer per customer

Usage
-----
python src/generate_data.py            # writes data/*.csv and data/trade_ar.db
"""
from __future__ import annotations

import sqlite3
from pathlib import Path

import numpy as np
import pandas as pd

SEED = 42
N_CUSTOMERS = 1500
START = pd.Timestamp("2024-12-01")
SNAPSHOT = pd.Timestamp("2026-11-30")
ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"

SECTORS = {
    # sector: (share of book, latent-risk shift)
    "Construction & Builders": (0.16, 0.60),
    "Retail": (0.15, 0.45),
    "Energy & Gas": (0.10, 0.25),
    "Wholesale Distribution": (0.20, 0.10),
    "Telecom": (0.14, 0.00),
    "Software & IT Services": (0.15, -0.20),
    "Healthcare": (0.10, -0.30),
}
REGIONS = ["Northeast", "Southeast", "Midwest", "Southwest", "West"]
TERMS = [30, 45, 60]

PREFIX = ["Apex", "Summit", "Harbor", "Keystone", "Pioneer", "Granite", "Bluewater",
          "Ironwood", "Meridian", "Northgate", "Crescent", "Redline", "Silverline",
          "Evergreen", "Lakeshore", "Frontier", "Beacon", "Cobalt", "Atlas", "Vantage",
          "Sterling", "Riverbend", "Oakridge", "Highpoint", "Clearwater", "Bayside",
          "Coastal", "Prairie", "Union", "Liberty", "Cedar", "Falcon", "Horizon",
          "Mosaic", "Quarry", "Stonebridge", "Tidewater", "Westfield", "Copperline", "Elm"]
SUFFIX = {
    "Construction & Builders": ["Builders", "Contracting", "Construction", "Homes", "Development"],
    "Retail": ["Stores", "Retail Group", "Outlets", "Home Goods", "Electronics"],
    "Energy & Gas": ["Energy", "Gas Partners", "Fuels", "Power Services", "Midstream"],
    "Wholesale Distribution": ["Distribution", "Supply Co", "Wholesale", "Logistics", "Trading"],
    "Telecom": ["Telecom", "Wireless", "Communications", "Networks", "Connect"],
    "Software & IT Services": ["Software", "Systems", "Technologies", "Data Labs", "Cloud"],
    "Healthcare": ["Health", "Medical Supply", "Care Partners", "Clinics", "Diagnostics"],
}


def sigmoid(x):
    return 1 / (1 + np.exp(-x))


def build_customers(rng: np.random.Generator) -> pd.DataFrame:
    names, sectors = set(), []
    sector_list = list(SECTORS)
    shares = np.array([SECTORS[s][0] for s in sector_list])
    rows = []
    i = 0
    while len(rows) < N_CUSTOMERS:
        sector = rng.choice(sector_list, p=shares / shares.sum())
        name = f"{rng.choice(PREFIX)} {rng.choice(SUFFIX[sector])} {rng.choice(['LLC', 'Inc', 'Corp', 'LP'])}"
        if name in names:
            continue
        names.add(name)
        i += 1
        years = int(np.clip(rng.gamma(2.2, 9) + 1, 2, 75))
        revenue_mm = float(np.round(np.exp(rng.normal(np.log(80), 1.0)), 1))
        latent = rng.normal() + SECTORS[sector][1] - 0.30 * np.log(years / 12)
        bureau = int(np.clip(round(80 - 9 * latent + rng.normal(0, 6)), 20, 100))
        terms = int(rng.choice(TERMS, p=[0.6, 0.25, 0.15]))
        limit = float(np.clip(round(revenue_mm * 1e6 * rng.uniform(0.008, 0.02) / 5000) * 5000,
                              25_000, 5_000_000))
        rows.append(dict(customer_id=f"C{i:04d}", customer_name=name, sector=sector,
                         region=rng.choice(REGIONS), annual_revenue_mm=revenue_mm,
                         years_in_business=years, bureau_score=bureau,
                         payment_terms_days=terms, credit_limit=limit,
                         onboard_date=str((START - pd.Timedelta(days=int(rng.integers(30, 3000)))).date()),
                         latent_risk=latent))
    return pd.DataFrame(rows)


def build_invoices(cust: pd.DataFrame, rng: np.random.Generator):
    months = pd.date_range(START, SNAPSHOT, freq="MS")
    inv_rows, pay_rows = [], []
    inv_id = pay_id = 0
    for c in cust.itertuples():
        r = c.latent_risk
        # 6-month distress: probability rises steeply with latent risk (~3-4% of book)
        distressed = rng.random() < sigmoid(-4.3 + 1.35 * r)
        distress_start = (pd.Timestamp("2026-01-15") + pd.Timedelta(days=int(rng.integers(0, 200)))
                          if distressed else None)
        # a few healthy names have a temporary wobble that cures (false alarms)
        # credit team puts the account on order hold 30-75 days into distress
        hold_date = distress_start + pd.Timedelta(days=int(rng.integers(30, 76))) if distressed else None
        wobble = (not distressed) and rng.random() < 0.06
        wobble_start = pd.Timestamp("2025-09-01") + pd.Timedelta(days=int(rng.integers(0, 330))) if wobble else None

        base_mu = max(0.0, 3 + 9 * r)
        sd = 4 + 3 * abs(r)
        monthly_sales = c.credit_limit * rng.uniform(0.35, 0.75) * 30 / (c.payment_terms_days + base_mu + 10)
        n_per_month = max(1.0, rng.uniform(1.5, 7))

        for m in months:
            for _ in range(rng.poisson(n_per_month)):
                inv_date = m + pd.Timedelta(days=int(rng.integers(0, 28)))
                if inv_date > SNAPSHOT or (distressed and inv_date > hold_date):
                    continue
                amount = round(monthly_sales / n_per_month * rng.lognormal(0, 0.35), 2)
                due = inv_date + pd.Timedelta(days=c.payment_terms_days)
                mu = base_mu
                unpaid = False
                if distressed and inv_date >= distress_start - pd.Timedelta(days=60):
                    stress_days = (inv_date - (distress_start - pd.Timedelta(days=60))).days
                    mu = base_mu + min(85, 0.55 * stress_days + 10)
                    unpaid = inv_date >= distress_start and rng.random() < 0.75
                    if unpaid and rng.random() < 0.35:  # partial cure: paid very late after collections
                        unpaid, mu = False, 140
                if wobble and wobble_start <= inv_date <= wobble_start + pd.Timedelta(days=75):
                    mu = base_mu + 22
                days_late = max(0, int(round(rng.normal(mu, sd + 0.15 * mu))))
                if rng.random() < 0.00015:  # disputed invoice, paid very late
                    days_late = int(rng.integers(95, 160))
                if rng.random() < 0.55 and days_late <= 3:  # most good payers pay on time
                    days_late = 0
                pay_date = due + pd.Timedelta(days=days_late)
                inv_id += 1
                inv_rows.append(dict(invoice_id=f"INV{inv_id:07d}", customer_id=c.customer_id,
                                     invoice_date=str(inv_date.date()), due_date=str(due.date()),
                                     amount=amount))
                if not unpaid and pay_date <= SNAPSHOT:
                    pay_id += 1
                    pay_rows.append(dict(payment_id=f"PAY{pay_id:07d}", invoice_id=f"INV{inv_id:07d}",
                                         payment_date=str(pay_date.date()), amount=amount))
    return pd.DataFrame(inv_rows), pd.DataFrame(pay_rows)


def build_insurance(cust: pd.DataFrame, rng: np.random.Generator) -> pd.DataFrame:
    """Insurer approves cover per buyer. Weak bureau scores get reduced or no cover."""
    rows = []
    for c in cust.itertuples():
        if c.bureau_score >= 80:
            pct = rng.uniform(0.5, 0.9)
        elif c.bureau_score >= 65:
            pct = rng.uniform(0.25, 0.6)
        elif c.bureau_score >= 50:
            pct = rng.uniform(0.0, 0.3)
        else:
            pct = 0.0
        insured = round(c.credit_limit * pct / 5000) * 5000
        rows.append(dict(customer_id=c.customer_id, insured_limit=float(insured),
                         indemnity_pct=0.90, status="Approved" if insured > 0 else "Declined"))
    return pd.DataFrame(rows)


def main():
    rng = np.random.default_rng(SEED)
    DATA.mkdir(exist_ok=True)
    cust = build_customers(rng)
    inv, pay = build_invoices(cust, rng)
    ins = build_insurance(cust, rng)
    cust_out = cust.drop(columns="latent_risk")  # latent risk is never exposed to the model

    for df, name in [(cust_out, "customers"), (inv, "invoices"), (pay, "payments"), (ins, "insurance_policy")]:
        df.to_csv(DATA / f"{name}.csv", index=False)

    db = DATA / "trade_ar.db"
    db.unlink(missing_ok=True)
    con = sqlite3.connect(db)
    con.executescript((ROOT / "sql" / "01_schema.sql").read_text())
    cust_out.to_sql("customers", con, if_exists="append", index=False)
    inv.to_sql("invoices", con, if_exists="append", index=False)
    pay.to_sql("payments", con, if_exists="append", index=False)
    ins.to_sql("insurance_policy", con, if_exists="append", index=False)
    con.commit()
    con.close()
    print(f"customers={len(cust_out):,} invoices={len(inv):,} payments={len(pay):,} -> {db}")


if __name__ == "__main__":
    main()
