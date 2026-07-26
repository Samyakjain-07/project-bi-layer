# CLAUDE.md — SQL-First BI Reporting Layer (Project 9)

> This file is the single source of truth for Claude Code.
> Read every section before touching any file.
> Your job: build, fix, and complete this project end-to-end so it is
> error-free, fully functional, and deployable to Streamlit Cloud via GitHub.

---

## 1. Project Purpose

A growing SaaS startup has data living in three completely siloed sources:
CRM (customer & deal data), Billing (subscription payments), and Support
(tickets & resolution times). No single source of truth exists. Analysts run
ad-hoc queries on each source separately, producing inconsistent numbers.

This project:
1. Ingests all 3 raw CSV sources into a local DuckDB database
2. Cleans and standardises each source independently
3. Models a star schema — one fact table + dimension tables
4. Builds 5+ documented SQL KPI views using advanced window functions
   (LAG, RANK, DATE_TRUNC, ROW_NUMBER, PARTITION BY)
5. Answers 5 real business questions with SQL + Python
6. Delivers a self-serve Streamlit dashboard with sidebar filters,
   interactive Plotly charts, and a live SQL explorer panel

**Key interview signal this project sends:**
- You understand data modelling (star schema), not just pandas manipulation
- You write production-quality SQL with CTEs and window functions
- You can unify messy multi-source data into a reliable reporting layer
- You deploy, not just notebook

**Portfolio target:** Data Analyst / Business Intelligence Analyst / Data Engineer roles

---

## 2. Tech Stack (exact versions required)

```
python       3.11+
duckdb       0.10.3
pandas       2.2.2
numpy        1.26.4
plotly       5.22.0
streamlit    1.35.0
openpyxl     3.1.4
faker        24.9.0      ← for generating synthetic data if CSVs missing
sqlglot      23.12.2     ← SQL parsing/validation utility
```

Pin all in `requirements.txt`. Streamlit Cloud will install from this.

---

## 3. Required Folder Structure

Create any missing files or folders. Do not delete anything already present.

```
project9-bi-layer/
│
├── CLAUDE.md                        ← this file
├── app.py                           ← Streamlit dashboard (MAIN ENTRY POINT)
├── requirements.txt
├── .gitignore
├── README.md
│
├── data/
│   ├── raw/
│   │   ├── crm.csv                  ← raw CRM data (customers + deals)
│   │   ├── billing.csv              ← raw billing/subscription data
│   │   └── support.csv              ← raw support ticket data
│   └── clean/
│       ├── clean_crm.parquet
│       ├── clean_billing.parquet
│       └── clean_support.parquet
│
├── db/
│   └── project9.duckdb              ← DuckDB database file (committed to git)
│
├── sql/
│   ├── 01_create_raw_tables.sql
│   ├── 02_create_clean_tables.sql
│   ├── 03_dim_customer.sql
│   ├── 04_dim_date.sql
│   ├── 05_fact_transactions.sql
│   ├── 06_kpi_mrr.sql
│   ├── 07_kpi_support.sql
│   ├── 08_kpi_cohort_retention.sql
│   └── 09_kpi_ltv_cac.sql
│
├── src/
│   ├── __init__.py
│   ├── ingest.py                    ← load raw CSVs → DuckDB raw tables
│   ├── clean.py                     ← clean raw tables → parquet + DuckDB clean tables
│   ├── model.py                     ← create star schema views in DuckDB
│   └── pipeline.py                  ← orchestrates ingest → clean → model in one run
│
├── notebooks/
│   ├── 01_data_profiling.ipynb
│   ├── 02_cleaning.ipynb
│   ├── 03_sql_modeling.ipynb
│   └── 04_eda_business_questions.ipynb
│
└── docs/
    ├── schema_erd.md                ← text-based ERD (draw.io link optional)
    └── cleaning_log.md
```

---

## 4. Dataset Specification

### Option A — Download from Kaggle (preferred)
Use these three public datasets:
- **CRM:** "CRM Sales Opportunities" by innocentmfa on Kaggle
- **Billing:** "E-Commerce Sales Dataset" — use order/transaction columns
- **Support:** "Customer Support Ticket Dataset" by suraj520 on Kaggle

Download, rename, and place as:
- `data/raw/crm.csv`
- `data/raw/billing.csv`
- `data/raw/support.csv`

### Option B — Synthetic data generation (if Kaggle files missing)
If any raw CSV is missing, generate it synthetically using `faker`.
Run `python src/ingest.py --generate` to produce all three CSVs.

#### CRM schema (500 rows minimum)
```
customer_id   : string  "CUST_0001" format
customer_name : string
email         : string
country       : string  (India 40%, USA 30%, UK 15%, others 15%)
signup_date   : date    (2021-01-01 to 2023-12-31)
plan_type     : string  (Basic / Pro / Enterprise, weighted 50/35/15)
deal_value    : float   (monthly contract value $20–$500)
sales_rep     : string
```

#### Billing schema (3000 rows minimum — multiple rows per customer)
```
transaction_id   : string  "TXN_00001" format
customer_id      : string  (FK to CRM, same pool)
amount           : float   (matches plan_type ranges with ±10% noise)
transaction_date : date    (2021-01-01 to 2024-03-31)
status           : string  (Paid 85%, Failed 8%, Refunded 7%)
payment_method   : string  (Card / UPI / Bank Transfer / Wallet)
```

#### Support schema (1500 rows minimum)
```
ticket_id        : string  "TKT_00001" format
customer_id      : string  (FK to CRM)
open_date        : date
close_date       : date    (open_date + 1 to 14 days, nulls if still open)
category         : string  (Billing / Technical / Feature Request / Onboarding)
priority         : string  (Low / Medium / High / Critical)
resolved         : bool
resolution_hrs   : float   (hours to resolve, null if unresolved)
csat_score       : int     (1–5, null 20% of the time)
```

Synthetic generation code template:
```python
from faker import Faker
import pandas as pd, numpy as np, random
from datetime import date, timedelta

fake = Faker()
Faker.seed(42)
random.seed(42)
np.random.seed(42)

def generate_crm(n=500):
    plans = random.choices(['Basic','Pro','Enterprise'], weights=[50,35,15], k=n)
    price_map = {'Basic': (20,80), 'Pro': (80,200), 'Enterprise': (200,500)}
    rows = []
    for i in range(n):
        plan = plans[i]
        lo, hi = price_map[plan]
        rows.append({
            'customer_id': f'CUST_{i+1:04d}',
            'customer_name': fake.company(),
            'email': fake.company_email(),
            'country': random.choices(
                ['India','USA','UK','Germany','Singapore'],
                weights=[40,30,15,10,5])[0],
            'signup_date': fake.date_between(date(2021,1,1), date(2023,12,31)),
            'plan_type': plan,
            'deal_value': round(random.uniform(lo, hi), 2),
            'sales_rep': fake.name(),
        })
    return pd.DataFrame(rows)
# Implement generate_billing() and generate_support() similarly
```

---

## 5. src/ingest.py

Responsibilities:
1. If `--generate` flag passed: generate synthetic CSVs and save to `data/raw/`
2. Connect to `db/project9.duckdb`
3. Load each CSV into a raw DuckDB table using `read_csv_auto`
4. Print row counts for each table as confirmation

```python
import duckdb, pandas as pd, os, argparse

DB_PATH = "db/project9.duckdb"

def get_conn():
    os.makedirs("db", exist_ok=True)
    return duckdb.connect(DB_PATH)

def load_raw_tables(con):
    tables = {
        "raw_crm":     "data/raw/crm.csv",
        "raw_billing": "data/raw/billing.csv",
        "raw_support": "data/raw/support.csv",
    }
    for table, path in tables.items():
        con.execute(f"DROP TABLE IF EXISTS {table}")
        con.execute(f"""
            CREATE TABLE {table} AS
            SELECT * FROM read_csv_auto('{path}', header=True)
        """)
        count = con.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        print(f"  ✓ {table}: {count:,} rows loaded")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate", action="store_true")
    args = parser.parse_args()
    if args.generate:
        from clean import generate_and_save_csvs
        generate_and_save_csvs()
    con = get_conn()
    load_raw_tables(con)
    con.close()
    print("Ingest complete.")
```

---

## 6. src/clean.py

Responsibilities:
1. Read each raw DuckDB table into a pandas DataFrame
2. Apply source-specific cleaning
3. Save clean parquet to `data/clean/`
4. Write clean tables back into DuckDB as `clean_crm`, `clean_billing`, `clean_support`
5. Log every cleaning decision

### CRM cleaning rules
```python
def clean_crm(df):
    # 1. Standardise country names: strip, title case
    df['country'] = df['country'].str.strip().str.title()
    # 2. Parse signup_date to datetime
    df['signup_date'] = pd.to_datetime(df['signup_date'], errors='coerce')
    # 3. Drop rows with null customer_id or email
    df.dropna(subset=['customer_id','email'], inplace=True)
    # 4. Deduplicate on customer_id (keep last)
    df.drop_duplicates(subset=['customer_id'], keep='last', inplace=True)
    # 5. Standardise plan_type to title case
    df['plan_type'] = df['plan_type'].str.strip().str.title()
    # 6. Clip deal_value to positive
    df = df[df['deal_value'] > 0]
    return df
```

### Billing cleaning rules
```python
def clean_billing(df):
    # 1. Parse transaction_date
    df['transaction_date'] = pd.to_datetime(df['transaction_date'], errors='coerce')
    # 2. Drop rows with null transaction_id or customer_id
    df.dropna(subset=['transaction_id','customer_id'], inplace=True)
    # 3. Clip amount to positive
    df = df[df['amount'] > 0]
    # 4. Standardise status
    df['status'] = df['status'].str.strip().str.title()
    # 5. Deduplicate on transaction_id
    df.drop_duplicates(subset=['transaction_id'], keep='last', inplace=True)
    return df
```

### Support cleaning rules
```python
def clean_support(df):
    # 1. Parse dates
    df['open_date']  = pd.to_datetime(df['open_date'],  errors='coerce')
    df['close_date'] = pd.to_datetime(df['close_date'], errors='coerce')
    # 2. Compute resolution_hrs where missing but both dates present
    mask = df['resolution_hrs'].isna() & df['close_date'].notna()
    df.loc[mask, 'resolution_hrs'] = (
        (df.loc[mask,'close_date'] - df.loc[mask,'open_date'])
        .dt.total_seconds() / 3600
    ).round(2)
    # 3. Clip csat_score to 1–5
    df['csat_score'] = df['csat_score'].clip(1, 5)
    # 4. Standardise category and priority
    df['category'] = df['category'].str.strip().str.title()
    df['priority']  = df['priority'].str.strip().str.title()
    # 5. Drop rows with null ticket_id or customer_id
    df.dropna(subset=['ticket_id','customer_id'], inplace=True)
    return df
```

After cleaning, write parquet and push back to DuckDB:
```python
def save_clean(con, df, name):
    path = f"data/clean/{name}.parquet"
    os.makedirs("data/clean", exist_ok=True)
    df.to_parquet(path, index=False)
    con.execute(f"DROP TABLE IF EXISTS {name}")
    con.execute(f"CREATE TABLE {name} AS SELECT * FROM read_parquet('{path}')")
    print(f"  ✓ {name}: {len(df):,} clean rows saved")
```

---

## 7. sql/ — Star Schema SQL Views

All views are created inside DuckDB via `src/model.py`.
Also save each as a standalone `.sql` file for the GitHub repo.

### sql/03_dim_customer.sql
```sql
CREATE OR REPLACE VIEW dim_customer AS
SELECT
    c.customer_id,
    c.customer_name,
    c.email,
    c.country,
    c.signup_date,
    c.plan_type,
    c.deal_value,
    c.sales_rep,
    DATE_DIFF('month', c.signup_date, CURRENT_DATE) AS tenure_months
FROM clean_crm c;
```

### sql/04_dim_date.sql
```sql
CREATE OR REPLACE VIEW dim_date AS
SELECT DISTINCT
    DATE_TRUNC('month', transaction_date)        AS month,
    YEAR(transaction_date)                        AS year,
    MONTH(transaction_date)                       AS month_num,
    STRFTIME(transaction_date, '%b %Y')           AS month_label
FROM clean_billing
ORDER BY 1;
```

### sql/05_fact_transactions.sql
```sql
CREATE OR REPLACE VIEW fact_transactions AS
SELECT
    b.transaction_id,
    b.customer_id,
    b.amount,
    b.transaction_date,
    DATE_TRUNC('month', b.transaction_date)       AS month,
    b.status,
    b.payment_method,
    c.plan_type,
    c.country,
    c.signup_date,
    c.deal_value
FROM clean_billing b
LEFT JOIN dim_customer c USING (customer_id)
WHERE b.status = 'Paid';
```

### sql/06_kpi_mrr.sql  ← MOST IMPORTANT VIEW — window functions required
```sql
CREATE OR REPLACE VIEW kpi_mrr AS
SELECT
    month,
    SUM(amount)                                                    AS mrr,
    LAG(SUM(amount)) OVER (ORDER BY month)                         AS prev_mrr,
    ROUND(
        (SUM(amount) - LAG(SUM(amount)) OVER (ORDER BY month))
        / NULLIF(LAG(SUM(amount)) OVER (ORDER BY month), 0) * 100
    , 2)                                                           AS mom_growth_pct,
    SUM(SUM(amount)) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING) AS cumulative_mrr,
    COUNT(DISTINCT customer_id)                                    AS paying_customers,
    ROUND(SUM(amount) / NULLIF(COUNT(DISTINCT customer_id), 0), 2) AS arpu
FROM fact_transactions
GROUP BY month
ORDER BY month;
```

### sql/07_kpi_support.sql
```sql
CREATE OR REPLACE VIEW kpi_support AS
SELECT
    DATE_TRUNC('month', open_date)               AS month,
    COUNT(ticket_id)                             AS total_tickets,
    ROUND(AVG(resolution_hrs), 2)                AS avg_resolution_hrs,
    ROUND(AVG(csat_score), 2)                    AS avg_csat,
    COUNT(CASE WHEN priority = 'Critical' THEN 1 END) AS critical_tickets,
    COUNT(CASE WHEN resolved = true THEN 1 END)  AS resolved_count,
    ROUND(
        COUNT(CASE WHEN resolved = true THEN 1 END) * 100.0
        / NULLIF(COUNT(ticket_id), 0)
    , 1)                                         AS resolution_rate_pct
FROM clean_support
GROUP BY 1
ORDER BY 1;
```

### sql/08_kpi_cohort_retention.sql
```sql
CREATE OR REPLACE VIEW kpi_cohort_retention AS
WITH cohort_base AS (
    SELECT
        customer_id,
        DATE_TRUNC('month', signup_date) AS cohort_month
    FROM dim_customer
),
activity AS (
    SELECT
        customer_id,
        DATE_TRUNC('month', transaction_date) AS activity_month
    FROM fact_transactions
),
cohort_activity AS (
    SELECT
        c.cohort_month,
        a.activity_month,
        DATE_DIFF('month', c.cohort_month, a.activity_month) AS month_number,
        COUNT(DISTINCT a.customer_id) AS active_customers
    FROM cohort_base c
    LEFT JOIN activity a USING (customer_id)
    GROUP BY 1, 2, 3
),
cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT customer_id) AS cohort_size
    FROM cohort_base GROUP BY 1
)
SELECT
    ca.cohort_month,
    ca.month_number,
    ca.active_customers,
    cs.cohort_size,
    ROUND(ca.active_customers * 100.0 / cs.cohort_size, 1) AS retention_pct
FROM cohort_activity ca
JOIN cohort_size cs USING (cohort_month)
WHERE ca.month_number >= 0
ORDER BY 1, 2;
```

### sql/09_kpi_ltv_cac.sql
```sql
CREATE OR REPLACE VIEW kpi_ltv_cac AS
SELECT
    plan_type,
    COUNT(DISTINCT customer_id)                              AS customer_count,
    ROUND(AVG(deal_value), 2)                                AS avg_deal_value,
    ROUND(AVG(
        (SELECT SUM(amount) FROM fact_transactions f
         WHERE f.customer_id = d.customer_id)
    ), 2)                                                    AS avg_total_revenue,
    ROUND(AVG(deal_value) * 24, 2)                           AS estimated_ltv_24m,
    ROUND(AVG(deal_value) * 24
        / NULLIF(AVG(deal_value) * 0.3, 0), 2)               AS ltv_cac_ratio
FROM dim_customer d
GROUP BY plan_type
ORDER BY estimated_ltv_24m DESC;
```

---

## 8. src/model.py

Reads all SQL files and executes them against DuckDB in order:

```python
import duckdb, os
from ingest import get_conn

SQL_FILES = [
    "sql/03_dim_customer.sql",
    "sql/04_dim_date.sql",
    "sql/05_fact_transactions.sql",
    "sql/06_kpi_mrr.sql",
    "sql/07_kpi_support.sql",
    "sql/08_kpi_cohort_retention.sql",
    "sql/09_kpi_ltv_cac.sql",
]

def create_views(con):
    for path in SQL_FILES:
        with open(path) as f:
            sql = f.read()
        con.execute(sql)
        view_name = path.split("/")[-1].replace(".sql","").split("_",1)[1]
        print(f"  ✓ Created view: {view_name}")

if __name__ == "__main__":
    con = get_conn()
    create_views(con)
    con.close()
    print("All SQL views created.")
```

---

## 9. src/pipeline.py — One-Command Project Setup

Running this script builds the entire database from scratch:

```python
"""
Run this once to set up the full project:
    python src/pipeline.py            # if CSVs already in data/raw/
    python src/pipeline.py --generate # generates synthetic data first
"""
import argparse, os, sys
sys.path.insert(0, os.path.dirname(__file__))

from ingest import get_conn, load_raw_tables
from clean  import clean_all_sources
from model  import create_views

def run(generate=False):
    print("\n=== Project 9 — BI Reporting Layer Setup ===\n")

    if generate:
        print("Step 0: Generating synthetic data...")
        from clean import generate_and_save_csvs
        generate_and_save_csvs()

    con = get_conn()

    print("Step 1: Ingesting raw CSVs into DuckDB...")
    load_raw_tables(con)

    print("\nStep 2: Cleaning and standardising data...")
    clean_all_sources(con)

    print("\nStep 3: Creating star schema views...")
    create_views(con)

    print("\n=== Setup complete. Run: streamlit run app.py ===\n")
    con.close()

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate", action="store_true")
    args = parser.parse_args()
    run(generate=args.generate)
```

---

## 10. app.py — Full Streamlit Dashboard Specification

### Page config and DB connection
```python
import streamlit as st
import duckdb, pandas as pd, plotly.express as px, plotly.graph_objects as go
import os, sys

st.set_page_config(
    page_title="BI Reporting Layer",
    page_icon="📊",
    layout="wide",
    initial_sidebar_state="expanded"
)

DB_PATH = "db/project9.duckdb"

@st.cache_resource
def get_conn():
    return duckdb.connect(DB_PATH, read_only=True)

@st.cache_data(ttl=300)
def query(_con, sql):
    return _con.execute(sql).df()
```

### Sidebar filters
```python
with st.sidebar:
    st.title("Filters")
    countries  = query(con, "SELECT DISTINCT country FROM dim_customer ORDER BY 1")
    plans      = query(con, "SELECT DISTINCT plan_type FROM dim_customer ORDER BY 1")
    sel_country = st.multiselect("Country", countries['country'].tolist(), default=[])
    sel_plan    = st.multiselect("Plan Type", plans['plan_type'].tolist(), default=[])
    st.divider()
    st.caption("Data: Synthetic SaaS company · 3 sources unified")
```

Build a `WHERE` clause string from selections and pass into queries.

### Dashboard title
```python
st.title("Business Intelligence — Unified KPI Dashboard")
st.caption("Single source of truth across CRM · Billing · Support")
```

### Section 1 — KPI Metric Cards (4 columns)
Query from views. Display with `st.metric()`:
- **Total MRR** — latest month from `kpi_mrr`
- **MoM Growth %** — latest `mom_growth_pct` from `kpi_mrr`
- **Active Customers** — latest `paying_customers` from `kpi_mrr`
- **Avg CSAT Score** — latest `avg_csat` from `kpi_support`

### Section 2 — MRR Trend (full width)
Query `kpi_mrr`. Plot a Plotly line chart:
- X axis: `month_label`, Y axis: `mrr`
- Add a secondary line for `prev_mrr` (dashed)
- Annotate the MoM growth % on each point using `text` mode
- Title: "Monthly Recurring Revenue — Actuals vs Prior Month"

### Section 3 — Two charts side by side (2 columns)
**Left:** Revenue by Plan Type — bar chart from `fact_transactions`
```sql
SELECT plan_type, SUM(amount) AS total_revenue
FROM fact_transactions GROUP BY plan_type ORDER BY 2 DESC
```

**Right:** Support Volume vs CSAT — dual-axis chart from `kpi_support`
- Bar: `total_tickets` per month
- Line overlay: `avg_csat`
- Use `go.Figure` with two y-axes

### Section 4 — Cohort Retention Heatmap (full width)
Query `kpi_cohort_retention`. Build a pivot table:
- Rows: `cohort_month` (format as "Jan 2022")
- Columns: `month_number` (0, 1, 2 … 12)
- Values: `retention_pct`

Render as Plotly heatmap:
```python
fig = px.imshow(
    pivot_df,
    color_continuous_scale="RdYlGn",
    zmin=0, zmax=100,
    title="Cohort Retention Heatmap (%)",
    labels=dict(x="Month Number", y="Cohort", color="Retention %")
)
```

### Section 5 — LTV:CAC by Plan (full width)
Query `kpi_ltv_cac`. Render a grouped bar chart:
- Groups: plan_type
- Bars: `estimated_ltv_24m` and `avg_deal_value` side by side
- Annotate `ltv_cac_ratio` as text above each group
- Title: "Estimated 24-Month LTV vs Deal Value by Plan"

### Section 6 — Live SQL Explorer (full width, expandable)
```python
with st.expander("🔍 Live SQL Explorer — Run Your Own Query"):
    default_sql = "SELECT * FROM kpi_mrr ORDER BY month DESC LIMIT 10"
    user_sql = st.text_area("Enter SQL query (DuckDB syntax):", value=default_sql, height=120)
    if st.button("Run Query →"):
        try:
            result = query(con, user_sql)
            st.dataframe(result, use_container_width=True)
            csv = result.to_csv(index=False)
            st.download_button("Download results as CSV", csv, "query_result.csv")
            st.caption(f"{len(result):,} rows returned")
        except Exception as e:
            st.error(f"SQL error: {e}")

    st.caption("Available views: dim_customer · dim_date · fact_transactions · "
               "kpi_mrr · kpi_support · kpi_cohort_retention · kpi_ltv_cac")
```

### Section 7 — Schema Reference (sidebar bottom)
```python
with st.sidebar:
    with st.expander("Schema Reference"):
        st.markdown("""
        **fact_transactions**
        transaction_id · customer_id · amount
        transaction_date · month · status
        plan_type · country

        **dim_customer**
        customer_id · customer_name · email
        country · signup_date · plan_type
        deal_value · tenure_months

        **kpi_mrr**
        month · mrr · prev_mrr
        mom_growth_pct · cumulative_mrr
        paying_customers · arpu
        """)
```

---

## 11. Common Errors to Fix

Fix ALL of these wherever found in the codebase:

### Error 1 — DuckDB connection in read_only mode failing to create views
```python
# WRONG — app.py opens read_only but pipeline.py must create views first
# In app.py, ALWAYS use read_only=True
con = duckdb.connect(DB_PATH, read_only=True)

# In pipeline.py and model.py, ALWAYS use read_only=False (default)
con = duckdb.connect(DB_PATH)  # defaults to read_only=False
```

### Error 2 — DuckDB DATE_DIFF syntax
```sql
-- WRONG (MySQL/PostgreSQL syntax)
DATEDIFF(month, signup_date, CURRENT_DATE)

-- CORRECT (DuckDB syntax)
DATE_DIFF('month', signup_date, CURRENT_DATE)
```

### Error 3 — DuckDB STRFTIME format
```sql
-- WRONG
STRFTIME('%b %Y', transaction_date)

-- CORRECT (DuckDB reverses the argument order vs SQLite)
STRFTIME(transaction_date, '%b %Y')
```

### Error 4 — LAG without explicit PARTITION causing NULL on first row
```sql
-- Always handle NULLs from LAG with COALESCE or NULLIF downstream
mom_growth_pct = ROUND(
    (mrr - LAG(mrr) OVER (ORDER BY month))
    / NULLIF(LAG(mrr) OVER (ORDER BY month), 0) * 100
, 2)
-- The first row will have NULL mom_growth_pct — this is correct, do not fill with 0
```

### Error 5 — read_csv_auto failing on mixed types
```sql
-- If DuckDB infers wrong types, force them:
CREATE TABLE raw_billing AS
SELECT * FROM read_csv_auto(
    'data/raw/billing.csv',
    header=True,
    types={'amount': 'DOUBLE', 'transaction_date': 'DATE'}
)
```

### Error 6 — Streamlit caching with DuckDB connection
```python
# WRONG — DuckDB connections are not serialisable by st.cache_data
@st.cache_data
def get_conn():
    return duckdb.connect(...)

# CORRECT — use st.cache_resource for connections
@st.cache_resource
def get_conn():
    return duckdb.connect(DB_PATH, read_only=True)

# CORRECT — use st.cache_data for query results
# Pass connection as first arg with underscore prefix to skip hashing
@st.cache_data(ttl=300)
def query(_con, sql):
    return _con.execute(sql).df()
```

### Error 7 — Plotly dual-axis chart in Streamlit
```python
# WRONG — use_container_width missing
st.plotly_chart(fig)

# CORRECT
st.plotly_chart(fig, use_container_width=True)

# For dual-axis (support chart):
from plotly.subplots import make_subplots
import plotly.graph_objects as go

fig = make_subplots(specs=[[{"secondary_y": True}]])
fig.add_trace(go.Bar(x=df['month'], y=df['total_tickets'], name="Tickets"), secondary_y=False)
fig.add_trace(go.Scatter(x=df['month'], y=df['avg_csat'], name="CSAT", mode='lines+markers'), secondary_y=True)
fig.update_yaxes(title_text="Ticket Volume", secondary_y=False)
fig.update_yaxes(title_text="CSAT Score (1–5)", secondary_y=True)
```

### Error 8 — Cohort pivot failing when month_number has gaps
```python
# After querying kpi_cohort_retention:
pivot = df.pivot_table(
    index='cohort_month', columns='month_number',
    values='retention_pct', aggfunc='first'
)
pivot.index = pivot.index.astype(str).str[:7]  # format as "2022-01"
pivot = pivot.fillna(0)                          # fill missing cohort-months with 0
```

### Error 9 — SQL file execution order matters
```python
# Views depend on each other. Enforce this order:
# 1. clean tables must exist before dim/fact views
# 2. dim_customer must exist before fact_transactions
# 3. fact_transactions must exist before all kpi_ views
# Never execute sql files in glob/alphabetical order — use the explicit list in model.py
```

### Error 10 — f-string SQL injection in explorer
```python
# The SQL explorer runs user-entered SQL — wrap in try/except, never use f-strings
try:
    result = con.execute(user_sql).df()
except duckdb.Error as e:
    st.error(f"SQL error: {e}")
# Do NOT use: con.execute(f"SELECT {user_input} FROM ...")
```

---

## 12. .gitignore

```
venv/
.venv/
__pycache__/
*.pyc
.env
.DS_Store
data/raw/
*.ipynb_checkpoints
.streamlit/secrets.toml
```

**IMPORTANT — What MUST be committed:**
- `db/project9.duckdb` — the database with all tables and views
- `data/clean/*.parquet` — cleaned source files
- `sql/*.sql` — all SQL view definitions
- `requirements.txt`, `app.py`, `src/`, `README.md`

The raw CSVs are gitignored (too large, contain PII conventions).
The pipeline.py + `--generate` flag lets anyone recreate them.

---

## 13. docs/schema_erd.md

Create this text-based ERD as documentation:

```markdown
# Schema ERD — Star Schema

## Fact Table
fact_transactions
├── transaction_id (PK)
├── customer_id (FK → dim_customer)
├── amount
├── transaction_date
├── month (FK → dim_date)
├── status
├── payment_method
├── plan_type
└── country

## Dimension Tables
dim_customer
├── customer_id (PK)
├── customer_name
├── email
├── country
├── signup_date
├── plan_type
├── deal_value
├── sales_rep
└── tenure_months

dim_date
├── month (PK)
├── year
├── month_num
└── month_label

## KPI Views (derived from fact_transactions + dims)
kpi_mrr              → MRR, MoM growth, ARPU, cumulative MRR
kpi_support          → ticket volume, resolution rate, CSAT trend
kpi_cohort_retention → retention % by signup cohort × month number
kpi_ltv_cac          → LTV, CAC proxy, LTV:CAC ratio by plan
```

---

## 14. README.md (Required Sections)

```markdown
# SQL-First BI Reporting Layer — End-to-End Business Intelligence

## Problem Statement
A SaaS startup has customer, billing, and support data in 3 separate systems.
This project unifies them into a single DuckDB database with a star schema,
5 KPI SQL views, and a self-serve Streamlit dashboard.

## Live Demo
🚀 [Open Dashboard](https://YOUR-APP.streamlit.app)

## Tech Stack
DuckDB · SQL (CTEs, Window Functions) · Python · Pandas · Plotly · Streamlit

## Architecture
[paste folder structure from Section 3]

## Star Schema
[paste ERD from docs/schema_erd.md]

## KPI Views Built
| View | Key Metrics |
|------|-------------|
| kpi_mrr | MRR, MoM growth %, ARPU, cumulative revenue |
| kpi_support | Ticket volume, resolution rate, CSAT |
| kpi_cohort_retention | Retention % by cohort × month |
| kpi_ltv_cac | 24-month LTV, LTV:CAC ratio by plan |

## How to Run Locally
```bash
git clone https://github.com/YOUR_USERNAME/project9-bi-layer
cd project9-bi-layer
python -m venv venv && source venv/bin/activate
pip install -r requirements.txt
python src/pipeline.py --generate   # builds DB from scratch
streamlit run app.py
```

## Screenshots
[dashboard screenshot here]
```

---

## 15. requirements.txt

```
duckdb==0.10.3
pandas==2.2.2
numpy==1.26.4
plotly==5.22.0
streamlit==1.35.0
openpyxl==3.1.4
faker==24.9.0
sqlglot==23.12.2
```

---

## 16. Deployment Checklist

Verify every item before `git push`:

- [ ] `python src/pipeline.py --generate` runs with zero errors end-to-end
- [ ] `db/project9.duckdb` exists and is > 0 bytes
- [ ] All 4 KPI views return data: run quick SELECT on each in Python
- [ ] `streamlit run app.py` launches with zero errors in terminal
- [ ] Section 1 KPI cards render correct numbers
- [ ] Section 2 MRR trend chart renders with MoM annotations
- [ ] Section 3 two-column charts both render
- [ ] Section 4 cohort heatmap renders (not blank)
- [ ] Section 5 LTV chart renders
- [ ] Section 6 SQL explorer runs a test query and shows results
- [ ] Sidebar filters update at least one chart when changed
- [ ] No `duckdb.Error` anywhere in the app when using default queries
- [ ] `db/project9.duckdb` is NOT in .gitignore
- [ ] `data/raw/` IS in .gitignore
- [ ] `requirements.txt` has exact pinned versions
- [ ] README.md is complete with Live Demo placeholder

---

## 17. Git Commit Sequence

```bash
git add src/__init__.py src/ingest.py src/clean.py
git commit -m "feat: data ingestion and cleaning pipeline"

git add sql/
git commit -m "feat: star schema SQL views — dim, fact, KPI views"

git add src/model.py src/pipeline.py
git commit -m "feat: model orchestration — creates all DuckDB views"

git add db/ data/clean/
git commit -m "chore: add database and clean parquet artifacts"

git add app.py
git commit -m "feat: Streamlit BI dashboard with SQL explorer"

git add requirements.txt .gitignore README.md docs/
git commit -m "chore: deployment config, schema ERD, documentation"

git tag v1.0.0
git push origin main --tags
```

---

## 18. Streamlit Cloud Deployment

1. Go to https://share.streamlit.io — sign in with GitHub
2. New app → select repo `project9-bi-layer` → branch `main`
3. Main file path: `app.py`
4. Deploy → wait ~2 min
5. Copy URL → paste into README.md and resume

---

## 19. Final Instruction to Claude Code

1. Read this entire CLAUDE.md first — all 19 sections.
2. Audit what already exists in the project folder vs what is missing.
3. For existing files: trace execution mentally, find every error from Section 11, fix all of them.
4. For missing files: create from scratch using specs in Sections 5–10.
5. Execute this verification sequence mentally before finishing:
   a. `python src/pipeline.py --generate` — must complete with no exceptions
   b. All 4 KPI views must return non-empty DataFrames
   c. `streamlit run app.py` — all 6 dashboard sections must render
   d. SQL explorer must handle a bad query gracefully (try/except)
6. Do NOT ask for permission between steps. Complete everything in one pass.
7. Definition of DONE: `streamlit run app.py` launches a fully working
   multi-section BI dashboard, the DuckDB database is populated, and the
   repo is ready to push to GitHub and deploy on Streamlit Cloud in < 5 minutes.
