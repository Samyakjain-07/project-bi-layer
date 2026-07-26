# BI Layer - Executive Analytics Dashboard

[![Python](https://img.shields.io/badge/python-3.13-blue)](https://www.python.org/) [![DuckDB](https://img.shields.io/badge/duckdb-1.5.5-orange)](https://duckdb.org/) [![Streamlit](https://img.shields.io/badge/streamlit-1.60.0-red)](https://streamlit.io/)

A **production-grade business intelligence platform** built with Python, DuckDB, and Streamlit. It unifies three siloed sources — CRM (accounts/pipeline), billing, and support tickets — into one DuckDB analytics layer with a documented SQL model (staging → fact/dimension → KPI views using window functions) and a self-serve dashboard with real sidebar filters and a live SQL explorer.

## 🚀 Live Demo
[Open Dashboard](https://YOUR-APP.streamlit.app) — replace with your Streamlit Cloud URL after deploying (see "Deployment Options" below).

## 🎯 Overview

This BI Layer provides real-time insights into:
- **Revenue Analytics**: Real month-over-month revenue trend (LAG-based growth %), top customers, product performance
- **Cohort Retention**: First-purchase-month cohorts, retention % by months-since-first-purchase (heatmap)
- **Sales Pipeline**: Full funnel across all deal stages (Won / Lost / Engaging / Prospecting)
- **Customer Intelligence**: Segmentation by real tier (Enterprise / Mid-Market / Prospect), lifetime value, churn risk
- **Support Operations**: Ticket volume by priority/type, resolution rates, customer satisfaction tracking

## 🖼️ Screenshots (placeholders)
Add screenshots to `docs/` and reference them here for portfolio display. Example:

![Dashboard - Executive KPIs](docs/screenshot_kpis.png)


**Key Metrics** (from the live database — regenerate with `python init_db.py` and re-check if source CSVs change):
- Total Revenue: **$10,005,534** across 2,547 closed (Won) deals, 85 active customers
- Support Tickets Tracked: **8,469**, average CSAT **3.00 / 5.0**
- Database Objects: **36** SQL views and tables (4 raw → 4 staging → 2 fact → 1 dimension → 25 KPI views)
- Interactive Visualizations: **16** Plotly charts across 6 dashboard sections, plus a live SQL explorer

## 🏗️ Architecture

### Medallion Data Architecture
```
Raw Data (CSV)
    ↓
Staging Layer (4 tables: stg_accounts, stg_pipeline, stg_billing, stg_support)
    ↓
Fact & Dimension Tables (2 fact tables, 1 dimension table)
    ↓
KPI Views (25 business metrics — incl. LAG/RANK/ROW_NUMBER/DATE_TRUNC window functions)
    ↓
Streamlit Dashboard (Executive interface with real sidebar filters)
```

### Technology Stack
- **Language**: Python 3.13
- **Database**: DuckDB 1.5.5 (in-process, read-only connections for analytics)
- **Data Processing**: Pandas 3.0.5
- **Visualization**: Plotly 6.9.0 (interactive charts)
- **Web Framework**: Streamlit 1.60.0 (dashboard interface)
- **Storage**: CSV (raw data) + DuckDB (analytics)

## 📁 Project Structure

```
project-bi-layer/
├── README.md                           # This file
├── requirements.txt                    # Python dependencies
├── project.duckdb                      # Analytics database
│
├── raw/                               # Raw data (CSV files)
│   ├── billing/billing.csv            # Transaction data
│   ├── crm/                           # Customer relationship data
│   │   ├── accounts.csv               # Customer accounts
│   │   ├── products.csv               # Product catalog
│   │   ├── sales_pipeline.csv         # Sales opportunities
│   │   └── sales_teams.csv            # Sales team info
│   └── support/support.csv            # Support tickets
│
├── sql/                               # SQL transformations
│   ├── staging.sql                    # Create staging tables from raw CSV
│   └── analytics.sql                  # Create fact/dimension/KPI objects
│
├── dashboard/                         # Streamlit application
│   └── app.py                         # Main dashboard (run with: streamlit run dashboard/app.py)
│
├── notebooks/                         # Jupyter notebooks, in pipeline order
│   ├── 01_data_profiling.ipynb        # Data exploration and validation
│   ├── 02_data_cleaning.ipynb         # Cleaning transformations
│   └── 03_eda_analysis.ipynb          # Exploratory analysis / business questions
│
├── scripts/                           # Dev utilities
│   ├── run_dashboard.ps1              # Windows launcher (creates .venv if missing, runs streamlit)
│   └── verify_env.py                  # Environment/package sanity check
│
└── docs/                              # Documentation (architecture, deployment, ERD, etc.)
```

## 🚀 Quick Start

### 1. Install Dependencies
```bash
pip install -r requirements.txt
```

### 2. Verify Database
If `project.duckdb` is missing or you changed the source CSVs, rebuild it (rebuilds all raw/staging/fact/KPI objects from `raw/*.csv` via `sql/staging.sql` + `sql/analytics.sql`):
```bash
python init_db.py
```

Then confirm the object count (36 tables/views: 4 raw + 4 staging + 2 fact + 1 dimension + 25 KPI):
```bash
python -c "import duckdb; conn = duckdb.connect('project.duckdb', read_only=True); print(len(conn.execute(\"SELECT table_name FROM information_schema.tables WHERE table_schema = 'main'\").fetchall()))"
```

### 3. Run the Dashboard
```bash
streamlit run dashboard/app.py
```

The dashboard opens at `http://localhost:8501` with 6 sections plus a sidebar of real, data-driven filters (Date Range, Customer Segment, Product, Support Priority):

## 📊 Dashboard Features

### 1. Executive KPIs
Total Revenue (with real MoM delta), Active Customers, Avg Deal Size, Avg Satisfaction, Total Tickets, At-Risk Customers (from `kpi_customer_churn_risk`).

### 2. Revenue Analytics
- **Monthly Revenue — Actuals vs Prior Month** (line chart): real MRR-style trend from `kpi_revenue_trend_mom`, with `LAG()`-based MoM growth % annotated on each point
- **Top Customers by Revenue** (bar): from `fact_sales`
- **Top Product Categories by Revenue** (horizontal bar): from `fact_sales`, respects the Product filter

### 3. Cohort Retention
- **Cohort Retention Heatmap**: customers grouped by first-purchase month, retention % by months-since-first-purchase, from `kpi_cohort_retention` (`DATE_DIFF`/`DATE_TRUNC`)

### 4. Customer Analytics
- **Customer Segmentation by Tier** (donut): real tiers from `dim_customer_analytics.customer_tier`, respects the Customer Segment filter
- **Top 10 Customers by Lifetime Value** (horizontal bar): combined pipeline + billing revenue, respects the Customer Segment filter

### 5. Sales Pipeline
- **Sales Pipeline Funnel by Stage** (bar): all 4 real deal stages (Won / Lost / Engaging / Prospecting) from `stg_pipeline`, respects the Product filter

### 6. Support Operations
- **Ticket Status Distribution** (pie): Open vs Resolved
- **Ticket Distribution by Priority** (bar): real Critical/High/Medium/Low breakdown, respects the Support Priority filter
- **Support Operations Summary** (bar): ticket volume + satisfaction snapshot

### SQL Query Explorer
Free-form, read-only SQL against any table/view in the database, with CSV download and graceful error handling for invalid queries.

## 🔍 SQL Layer Details

### Staging Layer (`sql/staging.sql`)
Creates 4 dimensional tables from raw CSV:

| Table | Source | Rows | Purpose |
|-------|--------|------|---------|
| `stg_accounts` | accounts.csv | 85 | Customer master data (account, sector, employees, revenue) |
| `stg_pipeline` | sales_pipeline.csv | 8,800 | Sales opportunities (deal_stage, close_value, sales_agent) |
| `stg_billing` | billing.csv | 2,000 | Transaction history (Order_Date, Total_Sales, Payment_Method) |
| `stg_support` | support.csv | 8,469 | Support tickets (Ticket_Type, Status, Priority, Satisfaction) |

### Fact Tables (`sql/analytics.sql`)

**fact_sales** (2,547 rows aggregated — Won deals only; other stages have no `close_value`)
```sql
Grouped by: account, product, sales_agent, deal_stage
Metrics: total_revenue (SUM), total_deals (COUNT), avg_deal_size (ROUND(AVG))
```

**fact_support** (60 rows aggregated)
```sql
Grouped by: ticket_type, ticket_status, ticket_priority
Metrics: total_tickets, resolved_tickets, open_tickets, avg_satisfaction_rating
```

### Dimension Tables

**dim_customer_analytics** (9,556 rows; 1,619 with `total_customer_revenue > 0`)
```sql
FULL OUTER JOIN across customer_pipeline, customer_billing, customer_support
Columns: customer_account, customer_segment, customer_tier, total_revenue,
         pipeline_revenue, billing_revenue, purchase_count, support_tickets,
         customer_satisfaction_rating, customer_status
Tiers: Enterprise, Mid-Market, Prospect (assigned by a tier CTE in sql/analytics.sql)
Status: Active, Inactive, Prospect
```

### KPI Views (25 total)

**Revenue KPIs (9)**
- `kpi_revenue_trend_mom`: Real monthly revenue trend — `LAG()` MoM growth %, running `SUM() OVER (... ROWS UNBOUNDED PRECEDING)` cumulative revenue
- `kpi_cohort_retention`: First-purchase cohort retention % by month number (`DATE_DIFF`, `DATE_TRUNC`)
- `kpi_total_revenue`: Total across all customers
- `kpi_customer_monthly_revenue_trend`: 24-month history with growth %
- `kpi_customer_top_customers_ltv`: Top 10 by lifetime value
- `kpi_revenue_by_product`: Product category performance
- `kpi_deal_stage_distribution`: Pipeline breakdown
- `kpi_top_sales_agents`: Agent rankings by revenue
- `kpi_average_deal_size`: Average transaction value

**Support KPIs (6)**
- `kpi_support_total_tickets`: Volume metrics
- `kpi_support_open_vs_closed`: Status breakdown with % open
- `kpi_support_priority_distribution`: Critical/High/Medium/Low split
- `kpi_support_satisfaction_by_type`: Satisfaction ratings by ticket type
- `kpi_support_ticket_types`: Distribution across ticket categories
- `kpi_support_resolution_rate`: Performance rating (% resolved)

**Customer KPIs (8)**
- `kpi_customer_monthly_trend`: Trend analysis
- `kpi_customer_top_customers_ltv`: Top customers
- `kpi_customer_clv_segmentation`: Revenue by segment
- `kpi_customer_repeat_customers`: Repeat purchase analysis
- `kpi_customer_support_engagement`: Support interaction metrics
- `kpi_customer_satisfaction_metrics`: Satisfaction by segment
- `kpi_customer_churn_risk`: Churn indicators

**Executive KPIs (3)**
- `kpi_executive_customer_summary`: 6-metric executive overview
- `kpi_executive_revenue_quality`: Revenue concentration analysis
- `kpi_executive_customer_health`: Health score + satisfaction + retention

## 💻 Running the Data Pipeline

### Option 1: Streamlit Dashboard (Recommended)
```bash
streamlit run dashboard/app.py
```
The dashboard auto-loads data from `project.duckdb` on startup.

### Option 2: Manual SQL Execution
```bash
# Execute staging transformations
python -c "
import duckdb
conn = duckdb.connect('project.duckdb')
with open('sql/staging.sql') as f:
    conn.execute(f.read())
"

# Execute analytics layer
python -c "
import duckdb
conn = duckdb.connect('project.duckdb')
with open('sql/analytics.sql') as f:
    conn.execute(f.read())
"

# Query results
python -c "
import duckdb
conn = duckdb.connect('project.duckdb', read_only=True)
df = conn.execute('SELECT * FROM kpi_total_revenue').df()
print(df)
"
```

### Option 3: Interactive Analysis
```bash
jupyter notebook notebooks/01_data_profiling.ipynb
```

## 🔧 Configuration & Customization

### Modify Data Sources
Edit `sql/staging.sql` to point to different CSV files or data sources:
```sql
-- Change file path
CREATE OR REPLACE TABLE stg_accounts AS
SELECT * FROM read_csv_auto('path/to/new_accounts.csv');
```

### Add New KPIs
Add new views to `sql/analytics.sql`:
```sql
CREATE OR REPLACE VIEW kpi_custom_metric AS
SELECT 
    dimension_field,
    COUNT(*) as metric_count,
    SUM(value) as total_value
FROM fact_sales
GROUP BY 1
ORDER BY 2 DESC;
```

### Customize Dashboard Charts
Modify `dashboard/app.py`:
```python
def create_custom_chart(conn):
    data = conn.execute('SELECT * FROM kpi_custom_metric').df()
    fig = px.bar(data, x='dimension_field', y='metric_count', title='Custom Metric')
    return fig
```

## 📈 Performance Metrics

| Metric | Value | Notes |
|--------|-------|-------|
| Dashboard Load Time | < 2 sec | With cached data |
| Database Size | ~5 MB | All analytics objects |
| Largest Table | dim_customer_analytics (9,556 rows) | Customer-grain dimension |
| Query Performance | < 100 ms | Typical KPI query |

## 🐛 Troubleshooting

### Dashboard won't start
```bash
# Check Python environment
python --version  # Should be 3.10+

# Verify packages
pip list | grep -E "(streamlit|duckdb|plotly)"

# Reinstall if needed
pip install --upgrade streamlit duckdb plotly pandas
```

### Database connection errors
```bash
# Verify database exists
ls -la project.duckdb

# Check analytics layer
python -c "
import duckdb
conn = duckdb.connect('project.duckdb', read_only=True)
tables = conn.execute('SHOW TABLES').df()
print(f'Found {len(tables)} objects')
"
```

### Missing data in charts
```bash
# Verify staging data
python -c "
import duckdb
conn = duckdb.connect('project.duckdb', read_only=True)
for tbl in ['stg_accounts', 'stg_pipeline', 'stg_billing', 'stg_support']:
    count = conn.execute(f'SELECT COUNT(*) as cnt FROM {tbl}').fetchall()[0][0]
    print(f'{tbl}: {count} rows')
"

# Regenerate analytics layer if needed
python -c "
import duckdb
conn = duckdb.connect('project.duckdb')
with open('sql/analytics.sql') as f:
    for stmt in f.read().split(';'):
        if stmt.strip():
            conn.execute(stmt)
"
```

## 📚 Data Dictionary

### Customer Tiers (real values in `dim_customer_analytics.customer_tier`)
- **Enterprise**, **Mid-Market**, **Prospect** — assigned in the `dim_customer_analytics` CTE in `sql/analytics.sql`. (No "SMB" tier exists in this dataset.)

### Deal Stages (real values in `stg_pipeline.deal_stage`)
- **Won**: Closed with recorded `close_value`
- **Lost**: Closed with no revenue
- **Engaging**: Actively worked, not yet closed
- **Prospecting**: Early-stage, not yet closed

### Support Priorities
- **Critical**: P1 issues affecting business
- **High**: P2 issues impacting operations
- **Medium**: P3 standard requests
- **Low**: P4 informational

### Customer Status (`dim_customer_analytics.customer_status`)
- **Active**: Billing purchase within the last 3 months
- **Inactive**: No purchase in the last 3+ months
- **Prospect**: No revenue yet (no closed deal, no billing history)

## 🚀 Deployment Options

### Local Streamlit Cloud
```bash
streamlit run dashboard/app.py
# Open http://localhost:8501
```

### Docker Container
```dockerfile
FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY . .
EXPOSE 8501
CMD ["streamlit", "run", "dashboard/app.py"]
```

### Streamlit Cloud (Public)
1. Push project to GitHub
2. Deploy at [share.streamlit.io](https://share.streamlit.io)
3. Connect to repository and select `dashboard/app.py`

### Cloud Data Warehouse Integration
- **Snowflake**: Modify `get_duckdb_connection()` to use Snowflake connector
- **BigQuery**: Change to `google-cloud-bigquery` client
- **Redshift**: Use `redshift-connector` instead of DuckDB

## 📋 Validation Checklist

Use this checklist to validate the project setup:

- [ ] Python 3.13+ installed: `python --version`
- [ ] Dependencies installed: `pip list | grep -E "(streamlit|duckdb|plotly)"`
- [ ] Database exists: `ls -la project.duckdb`
- [ ] Staging tables present: `SELECT COUNT(*) FROM stg_accounts`
- [ ] Fact tables created: `SELECT COUNT(*) FROM fact_sales`
- [ ] KPI views accessible: `SELECT * FROM kpi_total_revenue`
- [ ] Dashboard starts: `streamlit run dashboard/app.py`
- [ ] All 6 executive KPI cards display non-zero values
- [ ] Revenue trend chart renders with MoM % annotations
- [ ] Cohort retention heatmap renders (not blank)
- [ ] Customer segmentation and LTV charts render
- [ ] Sales pipeline funnel shows all 4 deal stages
- [ ] Support dashboard shows metrics
- [ ] Sidebar filters (segment/product/priority) change the corresponding charts when toggled
- [ ] SQL Explorer runs the default query and handles an invalid query gracefully

## 💡 Future Enhancements

- **Real-time Data**: Connect to live APIs instead of CSV
- **Export Functionality**: PDF reports, Excel downloads
- **Predictive Analytics**: Revenue forecasting, churn prediction
- **Automated Refresh**: Scheduled data pipeline runs
- **Role-based Access**: Different views for Sales, Support, Finance
- **Performance Monitoring**: Query optimization, execution tracking
- **Mobile Optimization**: Responsive design for tablets/phones

## 📞 Support & Documentation

For issues or questions:
1. Check **Troubleshooting** section above
2. Review SQL queries in `sql/analytics.sql` for logic
3. Examine dashboard code in `dashboard/app.py`
4. Check Streamlit docs: https://docs.streamlit.io
5. DuckDB documentation: https://duckdb.org/docs

## 📄 License

This project is provided as-is for educational and portfolio purposes.

---

**Last Updated**: 2026 | **Python**: 3.13 | **DuckDB**: 1.5.2 | **Streamlit**: 1.57.0
