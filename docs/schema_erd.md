# Analytics Warehouse Schema & ERD Documentation

**Project:** BI Layer Executive Analytics Platform  
**Date:** June 1, 2026  
**Architecture:** Star Schema with Conformed Dimensions  
**Database:** DuckDB (in-process OLAP)

> **Implementation status:** this document describes the conformed star-schema
> design in `sql/modeling.sql` + `sql/kpi_views.sql` (surrogate keys, `dim_date`,
> `dim_product`, `dim_sales_agent`). That design is **not** wired into
> `init_db.py` — the live database is built from `sql/staging.sql` +
> `sql/analytics.sql` instead (flat aggregated `fact_sales`/`fact_support`
> tables, `dim_customer_analytics` with no surrogate keys, no `dim_date`).
> Treat this ERD as design documentation for the dimensional model, not as a
> description of the tables the running dashboard actually queries — see
> `README.md`'s "SQL Layer Details" section for the live schema.

---

## 1. Warehouse Architecture Overview

### Layered Design
```
┌─────────────────────────────────────────────────────────────┐
│                  DATA PRESENTATION LAYER                     │
│  Executive Dashboard (Streamlit) + SQL Explorer              │
│  KPI Views + Executive Reports                               │
└─────────────────────────────────────────────────────────────┘
                            ↑
┌─────────────────────────────────────────────────────────────┐
│                   ANALYTICS LAYER (Views)                    │
│  Fact Tables (fact_sales, fact_support)                      │
│  Conformed Dimensions (dim_date, dim_product, etc.)          │
│  KPI Views (19 advanced metrics with window functions)       │
└─────────────────────────────────────────────────────────────┘
                            ↑
┌─────────────────────────────────────────────────────────────┐
│                    MODELING LAYER (Views)                    │
│  Dimension Views with business logic & SCD Type 1            │
│  Fact table views with degenerate dimensions                 │
│  Surrogate key generation (ROW_NUMBER)                       │
└─────────────────────────────────────────────────────────────┘
                            ↑
┌─────────────────────────────────────────────────────────────┐
│                    STAGING LAYER (Tables)                    │
│  stg_accounts, stg_pipeline, stg_billing, stg_support        │
│  Direct mapping from raw CSV with light transformations      │
└─────────────────────────────────────────────────────────────┘
                            ↑
┌─────────────────────────────────────────────────────────────┐
│                       RAW LAYER (CSV)                        │
│  raw_accounts, raw_pipeline, raw_billing, raw_support        │
│  Immutable source of truth (read-only DuckDB)                │
└─────────────────────────────────────────────────────────────┘
```

### Design Rationale
- **Medallion Architecture:** Clear separation of concerns (raw → staging → modeling → analytics)
- **Star Schema:** Optimized for aggregation queries (OLAP workloads)
- **Conformed Dimensions:** Reusable dimensions across fact tables
- **Surrogate Keys:** Stable row identifiers independent of business logic
- **Read-Only:** DuckDB read-only mode prevents accidental data corruption

---

## 2. Star Schema: Dimensional Model

### Core Entity-Relationship Diagram

```
                          dim_date
                          (Time)
                      ┌────────────┐
                      │  date_key  │
                      │ (YYYYMMDD) │
                      │ calendar   │
                      │ year/month │
                      │fiscal year │
                      └────────────┘
                            ↑
                ┌───────────┼───────────┐
                │           │           │
           (close_date_key) │    (created_date_key)
                │           │           │
    ┌──────────────────────────────────────┐
    │        FACT_SALES                     │
    │   (Sales Transactions)                │
    ├──────────────────────────────────────┤
    │ Keys:                                 │
    │  • customer_key (FK)                  │
    │  • product_key (FK)                   │
    │  • sales_agent_key (FK)               │
    │  • close_date_key (FK)                │
    │  • created_date_key (FK)              │
    │  • opportunity_id (degenerate)        │
    │                                       │
    │ Measures:                             │
    │  • sales_amount_usd (additive)        │
    │  • deal_probability (non-additive)    │
    │  • forecasted_revenue_usd (calc.)     │
    │  • deal_count                         │
    │  • valid_deal_count                   │
    │                                       │
    │ Attributes:                           │
    │  • deal_stage (dimension)             │
    └──────────────────────────────────────┘
           ↑            ↑            ↑
      (customer_key) (product_key) (sales_agent_key)
           │            │            │
    ┌─────────────┐ ┌──────────┐ ┌──────────────┐
    │ DIM_CUSTOMER│ │ DIM_     │ │ DIM_SALES_   │
    │  (Accounts) │ │PRODUCT   │ │ AGENT        │
    ├─────────────┤ ├──────────┤ ├──────────────┤
    │ Keys:       │ │ Keys:    │ │ Keys:        │
    │ • customer_ │ │ • product│ │ • sales_     │
    │   key (SK)  │ │   _key   │ │   agent_key  │
    │ • customer_ │ │ • product│ │ • sales_     │
    │   account   │ │   _name  │ │   agent_name │
    │   (BK)      │ │   (BK)   │ │   (BK)       │
    │             │ │          │ │              │
    │ Attributes: │ │Attributes│ │ Attributes:  │
    │ • name      │ │• category│ │ • region     │
    │ • tier      │ │• is_active
    │ • location  │ │• updated │ │ • deals_     │
    │ • industry  │ │   _at    │ │   managed    │
    │ • employees │ │          │ │ • is_active  │
    │ • LTV       │ │          │ │              │
    │ • is_active │ │          │ │ • updated_at │
    │ • updated   │ │          │ │              │
    │   _at       │ │          │ │              │
    └─────────────┘ └──────────┘ └──────────────┘
    
    
                   dim_date  
                 (Time)
             ┌────────────┐
             │  date_key  │
             │ (YYYYMMDD) │
             └────────────┘
                    ↑
                    │
            (ticket_date_key)
                    │
    ┌──────────────────────────────────────┐
    │        FACT_SUPPORT                   │
    │   (Support Tickets)                   │
    ├──────────────────────────────────────┤
    │ Keys:                                 │
    │  • ticket_date_key (FK to dim_date)   │
    │  • ticket_type (degenerate)           │
    │  • ticket_status (degenerate)         │
    │  • ticket_priority (degenerate)       │
    │                                       │
    │ Measures:                             │
    │  • total_tickets (additive)           │
    │  • resolved_tickets (additive)        │
    │  • open_tickets (additive)            │
    │  • avg_customer_satisfaction          │
    │    (non-additive)                     │
    └──────────────────────────────────────┘
```

### Join Paths for Query Construction

**Revenue Reporting:**
```sql
SELECT
    dd.year,
    dd.month,
    dcust.customer_tier,
    dp.product_category,
    SUM(fs.sales_amount_usd) as revenue,
    COUNT(DISTINCT fs.opportunity_id) as deals
FROM fact_sales fs
JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
JOIN dim_product dp ON fs.product_key = dp.product_key
JOIN dim_sales_agent dsa ON fs.sales_agent_key = dsa.sales_agent_key
JOIN dim_date dd ON fs.close_date_key = dd.date_key
WHERE dd.year = YEAR(CURRENT_DATE)
  AND fs.sales_amount_usd > 0
  AND fs.close_date_key > 0
GROUP BY dd.year, dd.month, dcust.customer_tier, dp.product_category
ORDER BY revenue DESC;
```

**Support Analytics:**
```sql
SELECT
    fs.ticket_priority,
    fs.ticket_type,
    SUM(fs.total_tickets) as ticket_count,
    ROUND(AVG(fs.avg_customer_satisfaction), 2) as avg_satisfaction,
    SUM(fs.resolved_tickets) as resolved,
    SUM(fs.open_tickets) as open
FROM fact_support fs
GROUP BY fs.ticket_priority, fs.ticket_type
ORDER BY fs.ticket_priority;
```

---

## 3. Dimension Tables (Conformed Dimensions)

### 3.1 dim_date (Conformed Time Dimension)

**Purpose:** Single source of truth for all time-based analytics  
**Grain:** One row per calendar day (1990-01-01 to 2030-12-31)  
**Business Key:** calendar_date  
**Source:** Generated dimension (not source data)

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| date_key | INTEGER (YYYYMMDD) | PK | Sortable surrogate key for joins |
| calendar_date | DATE | - | Actual date |
| year | INTEGER | - | Calendar year (for hierarchies) |
| quarter | INTEGER | - | Calendar quarter (1-4) |
| month | INTEGER | - | Calendar month (1-12) |
| day_of_month | INTEGER | - | Day within month |
| day_name | VARCHAR | - | Mon, Tue, Wed... |
| day_of_week | INTEGER | - | 1=Sun, 7=Sat (for weekend flags) |
| week_number | INTEGER | - | ISO week (1-53) |
| fiscal_year | INTEGER | - | Fiscal year (Apr-Mar) |
| fiscal_quarter | INTEGER | - | Fiscal quarter (1-4) |
| is_weekend | BOOLEAN | - | TRUE if Saturday/Sunday |
| is_holiday | BOOLEAN | - | TRUE if US holiday |
| date_display | VARCHAR | - | Formatted YYYY-MM-DD |
| month_name | VARCHAR | - | January, February... |
| year_month | VARCHAR | - | YYYY-MM for grouping |

**Join Strategy:**
- All fact tables use date_key (surrogate) for performance
- Business logic filters on specific hierarchies (fiscal_year, month_name)
- Supports period-over-period analysis (YoY, MoM) via calendar structure

---

### 3.2 dim_customer (Customer Master Dimension)

**Purpose:** Customer segmentation, tier analysis, LTV tracking  
**Grain:** One row per unique customer account  
**Business Key:** customer_account (source identifier)  
**Source:** clean_accounts (staged from raw_accounts)

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| customer_key | INTEGER | PK (SK) | Surrogate key for fact joins |
| customer_account | VARCHAR | - | Business key (account ID) |
| customer_name | VARCHAR | - | Account name (legal entity) |
| customer_tier | VARCHAR | - | Enterprise/Mid-Market/SMB/Startup (based on employees) |
| location | VARCHAR | - | Geographic territory |
| industry | VARCHAR | - | Industry classification |
| employees | INTEGER | - | Company headcount (0-100,000+) |
| year_established | INTEGER | - | Year company founded |
| revenue_category | VARCHAR | - | High/Medium/Low Value (from LTV) |
| lifetime_value_usd | DECIMAL(15,2) | - | Total revenue from customer |
| is_active | BOOLEAN | - | Current customer status |
| dimension_updated_at | TIMESTAMP | - | SCD Type 1 audit date |
| source_name | VARCHAR | - | Link to source system |

**Segmentation Logic:**
```
Tier Assignment:
  employees >= 5000  → Enterprise
  employees >= 500   → Mid-Market
  employees >= 50    → SMB
  employees < 50     → Startup

Revenue Value:
  LTV > $1,000,000   → High Value
  LTV > $100,000     → Medium Value
  LTV < $100,000     → Low Value
```

**Analytical Usage:**
- Customer segmentation reports (mix analysis)
- Tier-based trend analysis (retention by tier)
- LTV profiling and concentration analysis

---

### 3.3 dim_product (Product Master Dimension)

**Purpose:** Product performance tracking, category analysis  
**Grain:** One row per unique product  
**Business Key:** product_name (from pipeline)  
**Source:** clean_pipeline (deduplicated products)

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| product_key | INTEGER | PK (SK) | Surrogate key for fact joins |
| product_name | VARCHAR | - | Product identifier (business key) |
| product_category | VARCHAR | - | Enterprise/Platform/Suite/Service/Other |
| sales_count | INTEGER | - | Number of sales for this product |
| is_active | BOOLEAN | - | Product currently in use |
| dimension_updated_at | TIMESTAMP | - | SCD Type 1 audit date |

**Categorization Logic:**
```
Pattern-based category assignment:
  LOWER(product) LIKE '%enterprise%' → Enterprise
  LOWER(product) LIKE '%platform%'   → Platform
  LOWER(product) LIKE '%suite%'      → Suite
  LOWER(product) LIKE '%service%'    → Service
  Others                             → Other
```

---

### 3.4 dim_sales_agent (Sales Team Dimension)

**Purpose:** Sales rep performance tracking, regional analysis  
**Grain:** One row per unique sales agent  
**Business Key:** sales_agent_name  
**Source:** clean_pipeline (deduplicated agents)

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| sales_agent_key | INTEGER | PK (SK) | Surrogate key for fact joins |
| sales_agent_name | VARCHAR | - | Agent identifier (business key) |
| agent_region | VARCHAR | - | West/East/Central/North/South/Unassigned |
| deals_managed_count | INTEGER | - | Historical deal volume |
| is_active | BOOLEAN | - | Current employment status |
| dimension_updated_at | TIMESTAMP | - | SCD Type 1 audit date |

---

## 4. Fact Tables (Conformed Facts)

### 4.1 fact_sales (Sales & Pipeline Facts)

**Purpose:** Revenue analytics, pipeline tracking, deal forecasting  
**Grain:** One row per opportunity (multiple sales can exist per customer)  
**Additive Measures:** sales_amount_usd, deal_count, valid_deal_count  
**Non-Additive Measures:** deal_probability (use AVG), forecasted_revenue_usd (precalculated)

**Source:** clean_pipeline → modeled into star schema

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| **Keys (Foreign)** | | | |
| customer_key | INTEGER | FK | Links to dim_customer |
| product_key | INTEGER | FK | Links to dim_product |
| sales_agent_key | INTEGER | FK | Links to dim_sales_agent |
| close_date_key | INTEGER | FK | Links to dim_date (NULL = open deal) |
| created_date_key | INTEGER | FK | Links to dim_date (when opportunity created) |
| **Degenerate Dimensions** | | | |
| opportunity_id | VARCHAR | - | Business key (opportunity identifier) |
| deal_stage | VARCHAR | - | Lead/Proposal/Negotiation/Closed Won/Closed Lost |
| **Facts (Measures)** | | | |
| sales_amount_usd | DECIMAL(15,2) | - | Deal value in USD (additive) |
| deal_probability | DECIMAL(5,2) | - | Close probability 0.00-1.00 (non-additive) |
| forecasted_revenue_usd | DECIMAL(15,2) | - | Calculated: amount × probability |
| deal_count | INTEGER | - | 1 per fact row (additive) |
| valid_deal_count | INTEGER | - | 1 if amount > 0 (additive) |

**Constraints & Business Rules:**
- Only includes deals with positive amounts (sales_amount_usd > 0)
- NULL close_date_key indicates open opportunity (can use -1 for analytics)
- Forecasted revenue = sales_amount_usd × deal_probability
- One fact row per opportunity (not per transaction)

**Common Queries:**

*Total Revenue YTD:*
```sql
SELECT SUM(fs.sales_amount_usd) as ytd_revenue
FROM fact_sales fs
JOIN dim_date dd ON fs.close_date_key = dd.date_key
WHERE dd.fiscal_year = YEAR(CURRENT_DATE)
  AND fs.sales_amount_usd > 0;
```

*Pipeline Value by Stage:*
```sql
SELECT
    fs.deal_stage,
    SUM(fs.forecasted_revenue_usd) as forecasted_value,
    COUNT(*) as deal_count,
    ROUND(AVG(fs.deal_probability), 3) as avg_probability
FROM fact_sales fs
GROUP BY fs.deal_stage
ORDER BY forecasted_value DESC;
```

---

### 4.2 fact_support (Support Operations Facts)

**Purpose:** Support ticket tracking, satisfaction analysis, workload measurement  
**Grain:** One row per ticket type + status + priority combination  
**Additive Measures:** total_tickets, resolved_tickets, open_tickets  
**Non-Additive Measures:** avg_customer_satisfaction

**Source:** stg_support → aggregated by ticket dimensions

| Column | Type | Key | Purpose |
|--------|------|-----|---------|
| **Degenerate Dimensions** | | | |
| ticket_type | VARCHAR | - | Bug/Feature Request/General Inquiry/Complaint |
| ticket_status | VARCHAR | - | Open/Pending/In Progress/Resolved/Closed |
| ticket_priority | VARCHAR | - | Critical/High/Medium/Low |
| **Facts (Measures)** | | | |
| total_tickets | INTEGER | - | Total ticket count (additive) |
| resolved_tickets | INTEGER | - | Closed/Resolved count (additive) |
| open_tickets | INTEGER | - | Open/Pending/In Progress count (additive) |
| avg_customer_satisfaction | DECIMAL(5,2) | - | Avg satisfaction rating 1-5 (non-additive) |

**Business Logic:**
```sql
Ticket Status Categorization:
  Resolved Status: 'Closed', 'Resolved'
  Open Status: 'Open', 'Pending', 'In Progress'
  
Resolution Rate = resolved_tickets / total_tickets
Satisfaction Health: avg_customer_satisfaction >= 4.0 (excellent)
```

---

## 5. KPI Analytics Layer (Advanced Views)

### 5.1 Revenue KPIs (6 Views)

**kpi_total_revenue**
```
Metric: Total company revenue across all closed deals
Grain: Single row (aggregated)
Formula: SUM(fact_sales.sales_amount_usd) WHERE sales_amount_usd > 0
Usage: Executive dashboard headline metric
```

**kpi_top_revenue_accounts**
```
Metric: Top 20 accounts ranked by lifetime revenue
Grain: One row per account (ranked)
Dimensions: account, revenue_rank
Measures: total_revenue, deal_count, avg_deal_value
Ranking: RANK() OVER (ORDER BY total_revenue DESC)
Usage: Customer relationship prioritization
```

**kpi_top_sales_agents**
```
Metric: Sales rep performance rankings
Grain: One row per agent
Dimensions: sales_agent, performance_rank
Measures: agent_revenue, deals_closed, avg_deal_value
Window: RANK() OVER (ORDER BY revenue DESC)
Usage: Sales enablement & incentive planning
```

**kpi_revenue_by_product**
```
Metric: Product line contribution analysis
Grain: One row per product
Dimensions: product, product_rank
Measures: product_revenue, product_deals, avg_deal_size, revenue_percentage
Calculation: (product_revenue / total_revenue) × 100
Usage: Product strategy & portfolio management
```

**kpi_deal_stage_distribution**
```
Metric: Sales pipeline composition
Grain: One row per deal stage
Dimensions: deal_stage
Measures: deal_count, stage_revenue, avg_deal_size, 
          percent_of_pipeline, revenue_contribution
Calculation: (stage_deals / total_deals) × 100
Usage: Pipeline health monitoring, conversion analysis
```

**kpi_average_deal_size**
```
Metric: Deal quality tracking (overall + by dimension)
Grain: Overall + by product + by agent (3 sections)
Measures: avg_deal_size, total_deals, total_revenue
Union Structure:
  1. Overall average deal size
  2. By product category
  3. By sales agent
Usage: Deal quality monitoring, upsell opportunity identification
```

### 5.2 Support KPIs (3 Views)

**kpi_support_total_tickets**
```
Metric: Total support workload volume
Grain: Single row (aggregated)
Formula: SUM(fact_support.total_tickets)
Usage: Workload baseline, staffing analysis
```

**kpi_support_open_vs_closed**
```
Metric: Ticket resolution status breakdown
Grain: One row per ticket status
Dimensions: ticket_status, status_category
Measures: ticket_count, percent_of_total
Status Categories: Closed/Open/Other
Usage: Support team efficiency, SLA monitoring
```

**kpi_support_priority_distribution**
```
Metric: Urgent ticket identification
Grain: One row per priority level
Dimensions: ticket_priority, priority_order
Measures: priority_ticket_count, percent_of_tickets, avg_satisfaction
Priority Order: Critical (1) > High (2) > Medium (3) > Low (4)
Usage: Resource allocation, incident management
```

---

## 6. Analytical Workflow: From Raw to Insight

### Data Flow Example: Monthly Revenue Report

**Step 1: Data Ingestion**
```
CSV Source (raw_pipeline, raw_accounts)
      ↓
Staging Layer (stg_pipeline, stg_accounts)
  - Light transformations
  - Data validation
  - Type casting
```

**Step 2: Dimensional Modeling**
```
Staging Tables
      ↓
Dimensions & Facts (modeling layer)
  - Generate surrogate keys (ROW_NUMBER)
  - Create conformed dimensions
  - Build star schema
```

**Step 3: Analytics Layer**
```
Fact Tables (fact_sales)
      ↓
KPI Views (kpi_revenue_by_product, kpi_monthly_revenue)
  - Window functions for trends
  - Aggregations by dimension
  - Safe divide-by-zero handling
```

**Step 4: Presentation**
```
KPI Views
      ↓
Streamlit Dashboard Charts
  - KPI cards (total revenue)
  - Trend charts (monthly MoM)
  - Segment analysis (by product, agent, tier)
      ↓
SQL Explorer (raw query access)
```

### Query Performance Strategy

| Use Case | Recommended Table/View | Join Strategy |
|----------|------------------------|----------------|
| Executive KPIs | KPI views | Pre-aggregated (no joins needed) |
| Monthly Trends | fact_sales + dim_date | Join on close_date_key |
| Segment Analysis | fact_sales + dim_* | Star joins (all dimensions) |
| Custom Drill-down | fact_sales + dim_* | User-defined joins |
| Real-time Dashboard | fact_support | Denormalized fact table |

---

## 7. Business Keys & Auditability

### Surrogate Key Strategy

**Rationale:**
- Surrogate keys (integer, generated) provide stable row identifiers
- Independent of business logic changes
- Better join performance than VARCHAR business keys
- Enable slowly changing dimension tracking

**Implementation:**
```sql
-- Generate surrogate keys using ROW_NUMBER
SELECT
    ROW_NUMBER() OVER (ORDER BY customer_account) as customer_key,
    customer_account,  -- Business key (audit trail)
    ...
FROM clean_accounts
```

### Business Key Mapping (For Auditing)

| Table | Surrogate Key | Business Key | Usage |
|-------|---------------|--------------|-------|
| dim_customer | customer_key | customer_account | Customer ID in source system |
| dim_product | product_key | product_name | Product name from pipeline |
| dim_sales_agent | sales_agent_key | sales_agent_name | Rep name in pipeline |
| dim_date | date_key (YYYYMMDD) | calendar_date | Actual date |
| fact_sales | N/A (no PK) | opportunity_id | Deal ID in source |
| fact_support | N/A (no PK) | ticket_id | Ticket number in source |

---

## 8. Creating ERD Diagrams (Tools & Methods)

### Option 1: Mermaid Diagram (Markdown-Embedded)

```mermaid
erDiagram
    DIM_DATE ||--o{ FACT_SALES : "close_date_key"
    DIM_DATE ||--o{ FACT_SALES : "created_date_key"
    DIM_CUSTOMER ||--o{ FACT_SALES : "customer_key"
    DIM_PRODUCT ||--o{ FACT_SALES : "product_key"
    DIM_SALES_AGENT ||--o{ FACT_SALES : "sales_agent_key"
    DIM_DATE ||--o{ FACT_SUPPORT : "ticket_date_key"
    
    DIM_DATE {
        int date_key
        date calendar_date
        int year
        int month
        int fiscal_year
    }
    
    DIM_CUSTOMER {
        int customer_key
        string customer_account
        string customer_name
        string customer_tier
        decimal lifetime_value_usd
    }
    
    DIM_PRODUCT {
        int product_key
        string product_name
        string product_category
    }
    
    DIM_SALES_AGENT {
        int sales_agent_key
        string sales_agent_name
        string agent_region
    }
    
    FACT_SALES {
        int customer_key
        int product_key
        int sales_agent_key
        int close_date_key
        int created_date_key
        string opportunity_id
        string deal_stage
        decimal sales_amount_usd
        decimal deal_probability
        decimal forecasted_revenue_usd
    }
    
    FACT_SUPPORT {
        int ticket_date_key
        string ticket_type
        string ticket_status
        string ticket_priority
        int total_tickets
        int resolved_tickets
        decimal avg_customer_satisfaction
    }
```

### Option 2: External Tools (Recommended for Portfolios)

| Tool | Format | Pros | Cons |
|------|--------|------|------|
| **Lucidchart** | PNG/SVG | Professional, interactive | Requires account |
| **draw.io** | PNG/SVG/XML | Free, powerful | Needs manual entry |
| **Toad** | Various | Database-aware | Paid ($$$) |
| **Power BI** | PNG | Quick visualization | Overkill for static diagram |
| **Mermaid** | SVG (embedded) | Version control friendly | Limited styling |

### Diagram Elements to Highlight

For portfolio presentation:
1. **Clear cardinality** (one-to-many relationships)
2. **Color coding:** Dimensions (blue), Facts (red), KPIs (green)
3. **Business key callouts** for auditability
4. **Comments** explaining join logic
5. **Data types** for technical depth

---

## 9. Dashboard Consumption Flow

### How the Dashboard Uses This Schema

```
User Opens Dashboard
    ↓
Streamlit Loads KPI Views (cached 300s)
    ↓
Executive KPI Cards
  ├─ Total Revenue → kpi_total_revenue
  ├─ Active Customers → derived from fact_sales (distinct)
  ├─ Avg Deal Size → kpi_average_deal_size
  ├─ Customer Satisfaction → kpi_support_priority_distribution
  └─ Support Tickets → kpi_support_total_tickets
    ↓
Revenue Analytics Section
  ├─ Monthly Trend → fact_sales + dim_date (window functions)
  ├─ By Product → kpi_revenue_by_product
  ├─ By Tier → fact_sales + dim_customer + window functions
  └─ Top Customers → kpi_top_revenue_accounts
    ↓
Sales Analytics Section
  ├─ Pipeline by Stage → kpi_deal_stage_distribution
  └─ Agent Rankings → kpi_top_sales_agents
    ↓
Support Analytics Section
  ├─ Ticket Status → kpi_support_open_vs_closed
  ├─ Priority Distribution → kpi_support_priority_distribution
  └─ Satisfaction Metrics → fact_support grouping
    ↓
User Exploration (Optional)
  └─ Custom SQL Queries → Direct fact table access (read-only)
```

### Caching Strategy

```python
# Streamlit Cache Tiers
@st.cache_resource        # Persistent (connection objects)
  ├─ DuckDB connection
  └─ Database metadata

@st.cache_data(ttl=300)   # 5-minute TTL (KPI queries)
  ├─ kpi_* views
  ├─ fact_* table aggregations
  └─ Dimension lookups

Invalidation triggers:
  - Manual refresh button (user action)
  - TTL expiration (300 seconds)
  - Source data updates (unlikely in BI scenario)
```

---

## 10. Schema Governance & Documentation

### Column Naming Conventions

```
Surrogate Keys:        <entity>_key        (customer_key, product_key)
Business Keys:         <entity>_<id>       (customer_account, product_name)
Foreign Keys:          <entity>_key        (same as surrogate)
Measures (Additive):   <metric>_<unit>     (revenue_usd, deal_count)
Measures (Non-Add):    avg_<metric>        (avg_customer_satisfaction)
Flags:                 is_<attribute>      (is_active, is_weekend)
Dates:                 <action>_date       (close_date, created_date)
Timestamps:            <action>_at         (dimension_updated_at)
```

### Documentation Artifacts

| Artifact | Location | Audience | Purpose |
|----------|----------|----------|---------|
| **Schema ERD** | docs/schema_erd.md | Analytics team | Understand relationships |
| **Column Dictionary** | Column comments in SQL | SQL authors | Define business meaning |
| **KPI Definitions** | In each KPI view (SQL comments) | Dashboard users | Understand metric logic |
| **Join Guide** | This document (Section 2) | Query authors | Build correct aggregations |
| **SLA/Metadata** | README.md | Project stakeholders | Maintenance schedule |

---

## 11. Interview Talking Points (Portfolio)

### Architecture Decisions

**Q: Why star schema?**
A: "Star schema optimizes for OLAP (online analytical processing) workloads—the use case here. Wide fact tables with narrow dimension joins give us fast aggregations. Compared to snowflake, it trades some normalization for query simplicity and caching efficiency."

**Q: Why surrogate keys?**
A: "Surrogate keys (integer ROW_NUMBER) provide stable row identifiers independent of business logic changes. If a customer account number changes, the surrogate key remains constant, maintaining referential integrity. This also improves join performance over VARCHAR business keys."

**Q: Why read-only DuckDB?**
A: "The read_only=True mode prevents accidental data modifications and makes it safe to grant broad access to analysts. All transformations happen during the load phase (staging → modeling → analytics); queries never modify state."

### Dimensional Modeling

**Q: How do you handle slowly changing dimensions (SCDs)?**
A: "Currently using SCD Type 1 (overwrite): when customer tier changes (e.g., SMB → Mid-Market), the dimension is updated in place. For audit trails, we'd add a dimension_updated_at timestamp. If we needed history, we'd implement SCD Type 2 (new rows with effective_date ranges) or Type 3 (previous_value columns)."

**Q: What's the grain of your fact tables?**
A: "fact_sales is one row per opportunity (not per transaction), with measures like sales_amount_usd (additive) and deal_probability (non-additive). fact_support is pre-aggregated one row per ticket type + status + priority combination. This pre-aggregation at the source improves dashboard performance."

### Analytical Workflow

**Q: Walk me through a revenue report query.**
A: "User requests 'YTD revenue by customer tier.' The dashboard queries fact_sales, joins to dim_customer (for tier), joins to dim_date (for fiscal year filter), sums sales_amount_usd grouped by tier. The fact that dimensions are conformed (same dim_customer across both revenue and support analytics) means this pattern scales to any analytical question."

---

## 12. Next Steps: Visualization & Deployment

### ERD Diagram Creation Checklist

- [ ] **Step 1:** Copy Mermaid ERD code above into draw.io or Lucidchart
- [ ] **Step 2:** Enhance with colors:
  - Blue = Dimensions
  - Red = Facts
  - Green = KPI Views
- [ ] **Step 3:** Add business key callouts (e.g., "customer_account is business key")
- [ ] **Step 4:** Export as PNG (1920×1080) and save to `docs/erd_diagram.png`
- [ ] **Step 5:** Reference in README.md: `![Schema ERD](docs/erd_diagram.png)`

### Dashboard Screenshots Checklist

- [ ] **Executive KPI Cards** — Take screenshot of 6 KPI metrics
- [ ] **Revenue Analytics** — Monthly trend + by product charts
- [ ] **Sales Pipeline** — Deal stage distribution + agent rankings
- [ ] **Support Operations** — Ticket status + priority distribution
- [ ] **SQL Explorer** — Custom query example with results
- [ ] Save screenshots to `docs/screenshot_*.png`

### Documentation Integration

```markdown
# README.md Additions

## 🏗️ Data Architecture

See [Schema & ERD Documentation](docs/schema_erd.md) for:
- Medallion architecture (raw → staging → modeling → analytics)
- Star schema diagram with relationships
- Dimension and fact table specifications
- KPI view definitions
- Analytical workflow

## 📊 Visual Architecture

![Data Warehouse ERD](docs/erd_diagram.png)

## 🎯 Dashboard Design

![Executive KPIs](docs/screenshot_kpis.png)
![Revenue Analytics](docs/screenshot_revenue.png)
```

---

## Conclusion

This warehouse demonstrates production-grade BI architecture:
✅ **Modular design** (medallion layers for separation of concerns)  
✅ **Performance optimized** (star schema + pre-aggregated KPI views)  
✅ **Auditable** (surrogate + business keys for traceability)  
✅ **Scalable** (conformed dimensions support any analytical question)  
✅ **Professional** (clear documentation + interview-ready explanations)

**Interview Value:** This schema showcases understanding of dimensional modeling, data architecture tradeoffs, and analytical workflow design—all critical for senior analytics engineering roles.
