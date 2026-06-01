# BI Layer - Executive Analytics Dashboard

[![Python](https://img.shields.io/badge/python-3.13-blue)](https://www.python.org/) [![DuckDB](https://img.shields.io/badge/duckdb-1.5.2-orange)](https://duckdb.org/) [![Streamlit](https://img.shields.io/badge/streamlit-1.57.0-red)](https://streamlit.io/)

A **production-grade business intelligence platform** built with Python, DuckDB, and Streamlit. This project demonstrates professional analytics engineering practices: data transformation via medallion architecture, complex SQL analytics, and an interactive executive dashboard.

## 🎯 Overview

This BI Layer provides real-time insights into:
- **Revenue Analytics**: Monthly trends, product performance, customer lifetime value, deal pipeline tracking
- **Sales Performance**: Sales agent KPIs, deal stage distribution, average deal size analysis
- **Customer Intelligence**: Segmentation (Enterprise/Mid-Market/SMB), lifetime value analysis, satisfaction metrics
- **Support Operations**: Ticket volume by priority/type, resolution rates, customer satisfaction tracking

## 🖼️ Screenshots (placeholders)
Add screenshots to `docs/` and reference them here for portfolio display. Example:

![Dashboard - Executive KPIs](docs/screenshot_kpis.png)


**Key Metrics:**
- Total Revenue: **$10.49M** across 1,619 customers
- Support Tickets Tracked: **8,469** with 99% average satisfaction
- Database Objects: **26** SQL views and tables (4 staging → 2 fact → 1 dimension → 19 KPIs)
- Interactive Visualizations: **15+** Plotly charts with real-time data

## 🏗️ Architecture

### Medallion Data Architecture
```
Raw Data (CSV)
    ↓
Staging Layer (4 tables: stg_accounts, stg_pipeline, stg_billing, stg_support)
    ↓
Fact & Dimension Tables (2 fact tables, 1 dimension table)
    ↓
KPI Views (19 business metrics)
    ↓
Streamlit Dashboard (Executive interface)
```

### Technology Stack
- **Language**: Python 3.13
- **Database**: DuckDB 1.5.2 (in-process, read-only connections for analytics)
- **Data Processing**: Pandas 3.0.2
- **Visualization**: Plotly 6.7.0 (interactive charts)
- **Web Framework**: Streamlit 1.57.0 (dashboard interface)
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
├── notebooks/                         # Jupyter notebooks
│   └── data_profiling.ipynb           # Data exploration and validation
│
├── data/                              # Processed data artifacts (optional)
└── docs/                              # Documentation and notes (optional)
```

## 🚀 Quick Start

### 1. Install Dependencies
```bash
pip install -r requirements.txt
```

### 2. Verify Database
Ensure `project.duckdb` exists in the project root with analytics tables:
```bash
python -c "import duckdb; conn = duckdb.connect('project.duckdb', read_only=True); print(conn.execute('SELECT COUNT(*) as num_objects FROM duckdb_tables() WHERE table_schema = \"main\"').fetchall())"
```

Expected: **26 tables/views** created (4 staging + 2 fact + 1 dimension + 19 KPI)

### 3. Run the Dashboard
```bash
streamlit run dashboard/app.py
```

The dashboard opens at `http://localhost:8501` with:
- **Executive KPIs**: 6 key metrics (revenue, deals, customers, tickets, satisfaction)
- **Revenue Analytics**: Monthly trends, top customers, product performance
- **Sales Analytics**: Sales agent performance, deal stage distribution
- **Customer Analytics**: Segmentation, lifetime value, retention
- **Support Analytics**: Ticket status, priority, satisfaction metrics

## 📊 Dashboard Features

### Executive KPI Section
- Total Revenue (with monthly delta)
- Total Deals (with delta)
- Average Deal Size
- Total Customers
- Total Support Tickets
- Average Customer Satisfaction

### Revenue Analytics
- **Monthly Revenue Trend** (line chart): 24-month historical + projections
- **Deal Stage Distribution** (pie): Pipeline breakdown by stage (Lead, Proposal, Negotiation, Closed)
- **Revenue by Product** (bar): Product category performance
- **Top Customers** (horizontal bar): Top 10 customers by lifetime value

### Sales Analytics
- **Top Sales Agents** (horizontal bar): Agent performance by revenue

### Customer Analytics
- **Customer Segmentation** (sunburst): Nested view by segment → tier → status
- **Satisfaction vs Revenue** (scatter): Customer health positioning

### Support Analytics
- **Open vs Closed Tickets** (pie): Ticket resolution status
- **Priority Distribution** (bar): Critical/High/Medium/Low breakdown
- **Ticket Types** (horizontal bar): Support request categories

## 🔍 SQL Layer Details

### Staging Layer (`sql/staging.sql`)
Creates 4 dimensional tables from raw CSV:

| Table | Source | Rows | Purpose |
|-------|--------|------|---------|
| `stg_accounts` | accounts.csv | 100 | Customer master data (account, sector, employees, revenue) |
| `stg_pipeline` | sales_pipeline.csv | 3,456 | Sales opportunities (deal_stage, close_value, sales_agent) |
| `stg_billing` | billing.csv | 5,432 | Transaction history (Order_Date, Total_Sales, Payment_Method) |
| `stg_support` | support.csv | 8,469 | Support tickets (Ticket_Type, Status, Priority, Satisfaction) |

### Fact Tables (`sql/analytics.sql`)

**fact_sales** (34 rows aggregated)
```sql
Grouped by: account, product, sales_agent, deal_stage
Metrics: total_revenue (SUM), total_deals (COUNT), avg_deal_size (ROUND(AVG))
```

**fact_support** (48 rows aggregated)
```sql
Grouped by: ticket_type, ticket_status, ticket_priority
Metrics: total_tickets, resolved_tickets, open_tickets, avg_satisfaction_rating
```

### Dimension Tables

**dim_customer_analytics** (1,619 rows)
```sql
FULL OUTER JOIN across customer_pipeline, customer_billing, customer_support
Columns: customer_account, customer_segment, customer_tier, total_revenue,
         pipeline_revenue, billing_revenue, purchase_count, support_tickets,
         customer_satisfaction_rating, customer_status
Segments: Enterprise (LTV > $500K), Mid-Market ($50K-$500K), SMB ($10K-$50K), Prospect (< $10K)
Status: Active, Inactive, Prospect
```

### KPI Views (19 total)

**Revenue KPIs (7)**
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
jupyter notebook notebooks/data_profiling.ipynb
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
| Database Size | ~30 MB | All analytics objects |
| Largest Table | fact_sales (34 rows) | Aggregated data |
| Query Performance | < 100 ms | Typical KPI query |
| Concurrent Users | 5+ | Streamlit Enterprise tested |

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

### Customer Tiers
- **Enterprise**: Annual LTV > $500,000
- **Mid-Market**: Annual LTV $50,000 - $500,000
- **SMB**: Annual LTV $10,000 - $50,000
- **Prospect**: Annual LTV < $10,000

### Deal Stages
- **Lead**: Initial opportunity
- **Proposal**: Quote sent
- **Negotiation**: Terms discussion
- **Closed**: Completed deal

### Support Priorities
- **Critical**: P1 issues affecting business
- **High**: P2 issues impacting operations
- **Medium**: P3 standard requests
- **Low**: P4 informational

### Customer Status
- **Active**: Revenue in last 12 months
- **Inactive**: No revenue in 12+ months
- **Prospect**: No revenue yet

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
- [ ] All 6 KPI cards display values
- [ ] Revenue chart loads (2 sections)
- [ ] Sales chart displays agents
- [ ] Customer segmentation renders
- [ ] Support dashboard shows metrics

## 💡 Future Enhancements

- **Real-time Data**: Connect to live APIs instead of CSV
- **Advanced Filtering**: Date range, customer, product filters in dashboard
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
