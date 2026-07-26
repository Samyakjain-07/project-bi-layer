# Dimensional Data Warehouse: Architecture & Design

**Project:** BI Layer Warehouse  
**Modeled:** May 27, 2026  
**Architecture:** Star Schema  
**Database:** DuckDB (In-Process Analytics SQL)  
**Data Grain:** Atomic (Individual Transactions)

> **Implementation status:** this document describes the surrogate-key star
> schema in `sql/modeling.sql` + `sql/kpi_views.sql`. `init_db.py` does not
> execute those files — the live pipeline runs `sql/staging.sql` +
> `sql/analytics.sql`, which use a simpler flat-aggregate design (no
> surrogate keys, no `dim_date`/`dim_product`). Read this as the dimensional
> design reference, not as a description of what the running dashboard
> queries today.

---

## Executive Summary

This document outlines the dimensional data warehouse architecture supporting multi-functional analytics across sales, customer relationship management, and support operations. The warehouse follows the **Kimball dimensional modeling methodology**, organizing data into conformed dimensions and atomic fact tables to enable fast, intuitive analytical querying.

**Key Design Decisions:**
- **Star Schema:** Conformed dimensions surround atomic fact tables for efficient joins and dimensional analysis
- **Surrogate Keys:** Business-independent uniqueness enabling slow-change dimension handling
- **Grain Definition:** Atomic level (individual transactions/tickets) enables flexible aggregation
- **Clean/Staging Layers:** Medallion architecture (Raw → Staging → Clean → Analytics)

**Core Metrics Supported:**
- Revenue recognition and forecasting (sales opportunities, closed deals)
- Customer lifetime value and health scoring
- Support ticket resolution and SLA compliance
- Sales team performance and pipeline management

---

## Warehouse Architecture

### Three-Layer Medallion Pattern

```
┌─────────────────────────────────────────────────────────────────────┐
│                        GOLD LAYER (ANALYTICS)                       │
│  Dimensions (dim_*) + Facts (fact_*) + Aggregates (agg_*) + KPIs   │
│                    ↑ Accessible to BI Tools & Dashboards            │
├─────────────────────────────────────────────────────────────────────┤
│                    SILVER LAYER (STAGING)                           │
│  Light Transformations (stg_*) + Business Rules Applied            │
│  ↑ Sources from Raw, feeds Gold                                    │
├─────────────────────────────────────────────────────────────────────┤
│                      BRONZE LAYER (RAW)                             │
│  CSV Extracts (raw_*) → No Transformation, Audit Trail             │
│  ↑ Sources: External Systems (CRM, Billing, Support)              │
└─────────────────────────────────────────────────────────────────────┘
```

### Layer Responsibilities

**Bronze (Raw):** Immutable copies of source system extracts. Enables:
- Traceability to original data
- Rollback capability if transformations fail
- Investigation of data quality issues at source

**Silver (Staging):** Light business rule application, type conversion, null handling. Enables:
- Separation of raw vs. transformed responsibility
- Staging area for data quality checks
- Lineage tracking and transformation auditing

**Gold (Analytics):** Conformed dimensions + atomic facts + KPI views. Enables:
- BI tool and dashboard access
- Consistent dimensional analysis
- Executive KPI reporting

---

## Star Schema Design

### Architecture Overview

```
                        CONFORMED DIMENSIONS
                                │
                ┌───────────────┼───────────────┐
                │               │               │
           dim_date         dim_customer    dim_product
        (1990-2030)          (Master)      (Catalog)
                │               │               │
                └───────────────┼───────────────┘
                                │
                        fact_sales (Primary)
                    (Opportunity Level Grain)
                        │
            ┌───────────┼───────────┐
            │           │           │
        dim_sales_agent │      fact_support
                        │    (Ticket Level Grain)
                        │
            agg_daily_sales (Pre-Aggregated)
            (Sales+Product+Customer Daily)
```

### Why Star Schema?

**Dimensional Model Benefits:**

1. **Fast Queries:** Simple JOIN operations on dimensions
   - Typical query: 1 fact table + 3-4 dimension tables
   - Pre-aggregated tables for dashboard quick-response

2. **Business Intuition:** Organized around business processes
   - Dimensions = "Perspectives" (When/Where/Who/What/How)
   - Facts = "Measurements" (Revenue, Count, Time)
   - Analysts think in dimensions naturally

3. **Flexible Drill-Down:** Attributes organized hierarchically
   - Customer tier → industry → company size
   - Date → year → month → day
   - Product → category → sub-category

4. **Conformed Dimensions:** Reused across fact tables
   - dim_customer used in fact_sales AND fact_support
   - dim_date used across all time-based queries
   - Ensures dimensional consistency

5. **Slow-Change Management:** Surrogate keys handle dimension evolution
   - New surrogate key for dimension changes (SCD Type 2 capable)
   - Business key preserved for lookups and validation
   - Historical accuracy without complex queries

6. **Scalability:** Modular design supports new facts/dimensions
   - Add new dimension without modifying existing schema
   - Create new fact table without reimodeling dimensions
   - Dimensions remain stable as business grows

---

## Dimension Tables

### dim_date: Universal Time Dimension

**Purpose:** Consistent date handling across all time-based queries  
**Grain:** One row per calendar day (1990-2030)  
**Surrogate Key:** date_key (YYYYMMDD format for human readability)

**Attributes:**

| Column | Type | Purpose | Example |
|--------|------|---------|---------|
| date_key | INT | Surrogate key (YYYYMMDD) | 20260527 |
| calendar_date | DATE | Business key (actual date) | 2026-05-27 |
| year | INT | Calendar year | 2026 |
| month | INT | Month number (1-12) | 5 |
| quarter | INT | Quarter (Q1-Q4) | Q2 |
| fiscal_year | INT | Fiscal year (for reporting) | 2026 |
| fiscal_month | INT | Fiscal month sequence | varies |
| fiscal_quarter | INT | Fiscal quarter sequence | varies |
| day_of_week | INT | Day number (1-7, Mon-Sun) | 3 |
| day_of_month | INT | Day of month (1-31) | 27 |
| day_of_year | INT | Day of year (1-365/366) | 147 |
| is_weekday | BOOL | TRUE for Mon-Fri | TRUE |
| is_weekend | BOOL | TRUE for Sat-Sun | FALSE |
| is_holiday | BOOL | Major holidays (US-focused) | FALSE |
| week_number | INT | ISO week (1-53) | 22 |
| year_month | VARCHAR | YYYY-MM format for grouping | 2026-05 |
| year_quarter | VARCHAR | YYYY-Qn format | 2026-Q2 |

**Key Design Decisions:**
- **YYYYMMDD format:** Integer keys for fast joins, human-readable for debugging
- **Fiscal year fields:** Support finance/subscription reporting
- **Holiday flags:** Marketing/support teams segment by holiday periods
- **Extended range (1990-2030):** Handles historical data and forecasts

**Usage:**
```sql
-- Revenue by quarter
SELECT dq.year_quarter, SUM(fs.sales_amount_usd)
FROM fact_sales fs
JOIN dim_date dd ON fs.date_key = dd.date_key
GROUP BY dq.year_quarter
ORDER BY dq.year_quarter DESC;

-- YTD performance
SELECT SUM(sales_amount_usd) as ytd_revenue
FROM fact_sales fs
JOIN dim_date dd ON fs.date_key = dd.date_key
WHERE dd.fiscal_year = 2026;
```

---

### dim_customer: Master Customer Dimension

**Purpose:** Single customer source-of-truth for all customer-related analysis  
**Grain:** One row per unique customer account  
**Surrogate Key:** customer_key (auto-increment integer)  
**Business Key:** customer_account (from source system)

**Attributes:**

| Column | Type | Purpose | Example |
|--------|------|---------|---------|
| customer_key | INT | Surrogate key (PK) | 1, 2, 3... |
| customer_account | VARCHAR | Business key (source ID) | ACC-001 |
| customer_name | VARCHAR | Official company name | Acme Corp |
| customer_tier | VARCHAR | Segmentation (Enterprise/Mid-Market/SMB/Startup) | Enterprise |
| location | VARCHAR | Primary geography | US East |
| industry | VARCHAR | Business vertical (inferred from name) | Manufacturing |
| employee_count_range | VARCHAR | Size category | 1000-5000 |
| annual_revenue_usd | BIGINT | Company financials | 500000000 |
| revenue_category | VARCHAR | Generated segment for reporting | High-Value |
| lifetime_value_usd | BIGINT | Total revenue from customer | 2500000 |
| customer_status | VARCHAR | Active/Inactive/Churned | Active |
| first_contact_date | DATE | First transaction date | 2020-01-15 |
| last_contact_date | DATE | Most recent interaction | 2026-05-10 |
| current_health_score | FLOAT | Composite health (0-100) | 87.5 |
| days_since_contact | INT | Recency metric | 17 |

**Key Design Decisions:**
- **Surrogate key (customer_key):** Enables slow-change dimension evolution
- **Business key (customer_account):** Preserves source system reference
- **Tier segmentation:** Drives dashboard filtering and KPI thresholds
- **Health score:** Pre-calculated composite metric for quick access
- **Recency metrics:** Support churn risk analysis

**Relationships:**
- **Used by:** fact_sales, fact_support, kpi_customer_metrics
- **Joins on:** customer_key (surrogate) or customer_account (natural)

**Usage:**
```sql
-- Customer lifetime value by tier
SELECT customer_tier, COUNT(*), AVG(lifetime_value_usd), MAX(lifetime_value_usd)
FROM dim_customer
GROUP BY customer_tier
ORDER BY AVG(lifetime_value_usd) DESC;

-- At-risk customer detection
SELECT customer_name, customer_account, current_health_score, days_since_contact
FROM dim_customer
WHERE customer_status = 'Active'
  AND current_health_score < 50
  AND days_since_contact > 90
ORDER BY current_health_score ASC;
```

---

### dim_product: Product Catalog Dimension

**Purpose:** Product master for revenue attribution and cross-sell analysis  
**Grain:** One row per unique product  
**Surrogate Key:** product_key (auto-increment)  
**Business Key:** product_name (source product identifier)

**Attributes:**

| Column | Type | Purpose | Example |
|--------|------|---------|---------|
| product_key | INT | Surrogate key (PK) | 1, 2, 3... |
| product_name | VARCHAR | Business key (product ID) | Premium Support |
| product_category | VARCHAR | Product grouping (inferred from name) | Support Services |
| product_subcategory | VARCHAR | Finer categorization | Incident Response |
| sales_count | INT | Total units sold | 1245 |
| is_active | BOOL | Product still sold | TRUE |
| launch_date | DATE | Product introduction date | 2020-03-15 |
| discontinue_date | DATE | Retirement date (if applicable) | NULL |

**Key Design Decisions:**
- **Category inferred from name:** Requires naming convention (e.g., "Support: Incident Response" → Support/Incident Response)
- **sales_count:** Pre-calculated for performance (vs. counting fact rows)
- **Soft delete (discontinue_date):** Allows historical queries without removing data

**Relationships:**
- **Used by:** fact_sales (multiple products per deal), agg_daily_sales
- **Joins on:** product_key

**Usage:**
```sql
-- Cross-sell analysis: Which products sell together?
SELECT p1.product_category, p2.product_category, COUNT(*) as co_sales
FROM fact_sales fs1
JOIN fact_sales fs2 ON fs1.customer_key = fs2.customer_key 
  AND fs1.sales_key < fs2.sales_key  -- Avoid duplicates
JOIN dim_product p1 ON fs1.product_key = p1.product_key
JOIN dim_product p2 ON fs2.product_key = p2.product_key
GROUP BY p1.product_category, p2.product_category
ORDER BY co_sales DESC;

-- Product performance ranking
SELECT product_name, product_category, sales_count, 
       RANK() OVER (PARTITION BY product_category ORDER BY sales_count DESC) as rank_in_category
FROM dim_product
WHERE is_active = TRUE
ORDER BY product_category, rank_in_category;
```

---

### dim_sales_agent: Sales Team Dimension

**Purpose:** Sales team attribution for revenue and performance tracking  
**Grain:** One row per sales agent  
**Surrogate Key:** agent_key (auto-increment)  
**Business Key:** agent_name (source employee ID)

**Attributes:**

| Column | Type | Purpose | Example |
|--------|------|---------|---------|
| agent_key | INT | Surrogate key (PK) | 1, 2, 3... |
| agent_name | VARCHAR | Business key (employee ID) | 001 |
| agent_full_name | VARCHAR | Display name | John Smith |
| region | VARCHAR | Sales territory (inferred/assigned) | US East |
| manager_name | VARCHAR | Reporting manager | Jane Doe |
| team | VARCHAR | Sales team assignment | Enterprise |
| hire_date | DATE | Employment start date | 2019-06-01 |
| active_status | BOOL | Currently employed | TRUE |
| deals_managed_count | INT | Career total opportunities | 156 |
| ytd_deals_closed | INT | Current year closed count | 28 |

**Key Design Decisions:**
- **Region inferred:** Requires name-to-region lookup logic
- **Career metrics:** deals_managed_count for historical context
- **YTD snapshot:** Pre-calculated for quick dashboard access
- **Soft delete (active_status):** Historical performance tracking for departed employees

**Relationships:**
- **Used by:** fact_sales, kpi_sales_agent_performance
- **Joins on:** agent_key

**Usage:**
```sql
-- Sales team performance comparison
SELECT sa.region, sa.team, 
       COUNT(*) as deals_closed,
       SUM(fs.sales_amount_usd) as total_revenue,
       AVG(fs.sales_amount_usd) as avg_deal_size,
       AVG(fs.deal_probability_pct) as avg_probability
FROM fact_sales fs
JOIN dim_sales_agent sa ON fs.agent_key = sa.agent_key
WHERE fs.deal_stage = 'CLOSED_WON'
  AND sa.active_status = TRUE
GROUP BY sa.region, sa.team
ORDER BY total_revenue DESC;
```

---

## Fact Tables

### fact_sales: Opportunity-Level Sales Facts

**Purpose:** Individual sales opportunity transactions, supporting revenue and pipeline analysis  
**Grain:** One row per sales opportunity (regardless of close status)  
**Fact Type:** Transactional (One record per event)

**Surrogate Key:** sales_key (auto-increment)  
**Degenerate Dimensions (Non-FK attributes):**
- opportunity_id: Source system reference
- deal_stage: Current stage in pipeline
- deal_probability_pct: Sales rep's probability estimate

**Foreign Keys (Dimension Links):**

| FK | Dimension | Purpose |
|----|-----------|---------|
| date_key | dim_date | When opportunity was created |
| customer_key | dim_customer | Which customer owns opportunity |
| product_key | dim_product | Which product being sold |
| agent_key | dim_sales_agent | Which sales rep manages deal |

**Additive Measures (Numeric Facts):**

| Column | Type | Purpose | Aggregation |
|--------|------|---------|-------------|
| sales_amount_usd | BIGINT | Deal value | SUM (Revenue metric) |
| deal_probability_pct | FLOAT | Stage-based probability | AVG (Forecast weighting) |
| forecasted_revenue_usd | BIGINT | Amount × Probability | SUM (Pipeline forecast) |
| total_opportunity_value_usd | BIGINT | Pipeline dimension | SUM, AVG, COUNT |

**Semi-Additive Measures:**
- **deal_probability_pct:** Can be averaged across opportunities in a stage, but not across time

**Non-Additive Attributes (For filtering/grouping):**
- created_date: When opportunity created
- expected_close_date: Target close date
- actual_close_date: Actual close (NULL if not closed)
- days_in_pipeline: Duration of opportunity

**Grain Justification:**
- **Why not at deal-product level?** Early designs proposed separate rows per deal-product combination, but source system doesn't support this; single "product" field per deal
- **Why entire opportunity record?** Supports customer-centric analysis (sum all products per customer) and pipeline analysis

**Key Design Decisions:**
- **Atomic grain:** One row per opportunity preserves all opportunities (pipeline + closed)
- **Probability measure:** Pre-calculated to avoid recalculation
- **Both actual and forecasted revenue:** Enables forecast accuracy analysis
- **Degenerate dimensions:** deal_stage and opportunity_id avoid separate dimension tables
- **Created date vs. date_key:** Both tracked to support cohort analysis

**Sample Data Structure:**
```
opportunity_id | customer_key | product_key | agent_key | date_key | sales_amount_usd | deal_stage       | deal_probability_pct | forecasted_revenue_usd
OPP-001        | 5            | 2           | 12        | 20260515 | 250000          | NEGOTIATION      | 75.0                 | 187500
OPP-002        | 5            | 2           | 12        | 20260516 | 250000          | CLOSED_WON       | 100.0                | 250000
OPP-003        | 8            | 1           | 15        | 20260517 | 500000          | PROPOSAL         | 50.0                 | 250000
```

**Usage:**
```sql
-- Current pipeline by stage
SELECT deal_stage, COUNT(*) as deal_count, SUM(forecasted_revenue_usd) as pipeline_value
FROM fact_sales
WHERE deal_stage != 'CLOSED_WON' 
  AND deal_stage != 'CLOSED_LOST'
GROUP BY deal_stage
ORDER BY pipeline_value DESC;

-- Forecast accuracy: Probability estimate vs. actual close rate
SELECT deal_stage, 
       AVG(deal_probability_pct) as avg_probability,
       COUNT(CASE WHEN deal_stage = 'CLOSED_WON' THEN 1 END) / COUNT(*) as actual_close_rate,
       ABS(AVG(deal_probability_pct) - COUNT(CASE WHEN deal_stage = 'CLOSED_WON' THEN 1 END) / COUNT(*) * 100) as forecast_accuracy_error
FROM fact_sales
WHERE created_date >= DATE '2024-01-01'
GROUP BY deal_stage
ORDER BY forecast_accuracy_error DESC;
```

---

### fact_support: Ticket-Level Support Facts

**Purpose:** Support ticket transactions, enabling SLA compliance and support quality analysis  
**Grain:** One row per support ticket  
**Fact Type:** Transactional

**Surrogate Key:** ticket_key (auto-increment)

**Foreign Keys:**

| FK | Dimension | Purpose |
|----|-----------|---------|
| date_key | dim_date | When ticket created |
| customer_key | dim_customer | Which customer reported issue |
| agent_key | dim_sales_agent | Which support agent assigned (optional) |

**Additive Measures:**

| Column | Type | Purpose |
|--------|------|---------|
| ticket_count | INT | Always 1 per row (enables COUNT aggregation) |
| open_count | INT | 1 if status='OPEN', else 0 |
| resolved_count | INT | 1 if status='RESOLVED', else 0 |
| satisfaction_score | FLOAT | Customer satisfaction (1-5 scale) |

**Semi-Additive/Non-Additive:**
- **resolution_days:** Duration to resolve (averageable, not summable)
- **sla_target_hours:** SLA commitment (lookup, not aggregated)
- **ticket_priority:** HIGH/MEDIUM/LOW/CRITICAL (for filtering)
- **support_category:** Issue type for knowledge management

**Grain Justification:**
- **One per ticket:** Enables support volume analysis and ticket-level SLA tracking
- **Not decomposed by incident:** Supports tickets are atomic units; no sub-ticket relationships in source

**Key Design Decisions:**
- **ticket_count = 1:** Enables simple COUNT(*) for volume metrics
- **open_count / resolved_count flags:** Support efficient filtering for open/resolved aggregates
- **satisfaction_score:** Post-resolution survey metric
- **SLA tracking:** resolution_days compared to sla_target_hours

**Sample Data Structure:**
```
ticket_id | customer_key | date_key | ticket_status | priority     | resolution_days | satisfaction_score
TKT-1001  | 5            | 20260520 | RESOLVED      | HIGH         | 2               | 4.5
TKT-1002  | 8            | 20260521 | OPEN          | CRITICAL     | NULL            | NULL
TKT-1003  | 12           | 20260519 | RESOLVED      | MEDIUM       | 5               | 3.0
```

**Usage:**
```sql
-- Support team capacity planning
SELECT sa.team, sa.region,
       COUNT(*) as total_tickets,
       SUM(CASE WHEN ticket_status = 'OPEN' THEN 1 ELSE 0 END) as open_tickets,
       SUM(CASE WHEN ticket_status = 'OPEN' THEN 1 ELSE 0 END) * 1.0 / COUNT(*) as open_rate_pct,
       AVG(CASE WHEN ticket_status = 'RESOLVED' THEN satisfaction_score ELSE NULL END) as avg_satisfaction,
       AVG(CASE WHEN ticket_status = 'RESOLVED' THEN resolution_days ELSE NULL END) as avg_resolution_days
FROM fact_support fs
JOIN dim_sales_agent sa ON fs.agent_key = sa.agent_key
WHERE fs.date_key >= (SELECT CAST(CURRENT_DATE - INTERVAL '90 days' AS INT) FROM dim_date LIMIT 1)
GROUP BY sa.team, sa.region
ORDER BY open_rate_pct DESC;

-- SLA compliance tracking
SELECT EXTRACT(YEAR FROM CURRENT_DATE) as current_year,
       AVG(CASE WHEN resolution_days <= sla_target_hours / 24 THEN 100 ELSE 0 END) as sla_compliance_pct,
       SUM(CASE WHEN resolution_days > sla_target_hours / 24 THEN 1 ELSE 0 END) as sla_misses
FROM fact_support
WHERE ticket_status = 'RESOLVED'
GROUP BY EXTRACT(YEAR FROM CURRENT_DATE);
```

---

## Aggregate Tables

### agg_daily_sales: Pre-Aggregated Daily Sales Metrics

**Purpose:** Pre-aggregated daily sales data for dashboard performance optimization  
**Grain:** One row per day × product category × customer tier combination  
**Fact Type:** Pre-aggregated snapshot

**Dimensions (Grouping Attributes):**
- date_key: Date of aggregation
- product_category: Grouped from dim_product
- customer_tier: Grouped from dim_customer

**Measures (Pre-Aggregated):**
- deal_count: Number of deals
- revenue_usd: Sum of sales_amount_usd
- avg_deal_size_usd: Average deal value
- forecasted_revenue_usd: Sum of forecasted values
- avg_probability_pct: Average deal probability

**Key Design Decision:**
- **Pre-aggregation:** Enables instant dashboard load times for date range selections
- **Moderate grain:** Day × Category × Tier = ~2,000-5,000 rows annually (vs. fact_sales with millions)
- **Materialized view:** Updated nightly via ETL process

**Usage:**
```sql
-- Dashboard: Revenue by product category (fast response)
SELECT dd.year_month, ads.product_category,
       SUM(ads.revenue_usd) as revenue,
       AVG(ads.avg_deal_size_usd) as avg_deal_size
FROM agg_daily_sales ads
JOIN dim_date dd ON ads.date_key = dd.date_key
WHERE dd.fiscal_year = 2026
GROUP BY dd.year_month, ads.product_category
ORDER BY dd.year_month DESC, revenue DESC;
```

---

## KPI Layer

### Seven Advanced KPI Views

The KPI layer provides business metrics calculated using advanced SQL window functions. Each view represents a specific analytical perspective and feeds corresponding dashboard components.

**kpi_monthly_revenue**
- **Grain:** One row per month
- **Key Metrics:** Total revenue, deal count, MoM growth %, YTD total, 3-month average
- **Window Functions:** LAG() for growth, SUM() OVER() for YTD, AVG() OVER() for moving average
- **Usage:** Executive revenue dashboard, trend analysis

**kpi_customer_metrics**
- **Grain:** One row per customer (current snapshot)
- **Key Metrics:** LTV, deal count, health score, quartile, satisfaction
- **Window Functions:** RANK() OVER(), NTILE() for segmentation
- **Usage:** Customer health dashboard, at-risk detection, segmentation reports

**kpi_mrr_tracking**
- **Grain:** One row per month per customer (subscription model)
- **Key Metrics:** Monthly recurring revenue, MRR change, expansion/contraction classification
- **Window Functions:** LAG() for period-over-period comparison
- **Usage:** Subscription revenue dashboard, retention tracking

**kpi_sales_funnel**
- **Grain:** One row per deal stage
- **Key Metrics:** Deal count, stage value, forecasted revenue, conversion rate
- **Window Functions:** SUM() OVER() for total pipeline percentage
- **Usage:** Sales pipeline dashboard, bottleneck identification

**kpi_support_metrics**
- **Grain:** One row per month
- **Key Metrics:** Ticket volume, open count, resolution rate, satisfaction, SLA compliance
- **Window Functions:** LAG() for YoY comparison, AVG() OVER() for trend smoothing
- **Usage:** Support quality dashboard, SLA monitoring

**kpi_sales_agent_performance**
- **Grain:** One row per sales agent
- **Key Metrics:** Revenue, deal count, win rate, performance rank, performance level
- **Window Functions:** RANK() for ranking, DENSE_RANK() for tier assignment
- **Usage:** Team performance dashboard, individual agent scorecards, incentive reporting

**kpi_executive_summary**
- **Grain:** Single row (current snapshot)
- **Key Metrics:** YTD revenue, ARR, open pipeline, customer health, support quality
- **Window Functions:** Multi-dimensional aggregation
- **Usage:** Executive scorecard, strategic dashboard

**KPI Engineering Principles:**
1. **Safe Division:** All percentages use CASE WHEN denominator > 0 to prevent errors
2. **Consistent Aggregation:** Sum/Average/Count matched to business logic
3. **Trend Identification:** Window functions (LAG, moving averages) for analytical insight
4. **Performance Optimization:** Pre-calculated composites (health_score) cached in dimensions
5. **Context Preservation:** Both detail (MoM) and context (YTD, moving average) in single query

---

## Business Relationships

### Primary-Key / Foreign-Key Relationships

**Hierarchical Relationships:**

```
Organization Hierarchy:
  Sales Agent → Region → Sales Team → Company
  Customer → Tier → Industry → Geospace

Time Hierarchy:
  Date → Month → Quarter → Year
  With fiscal period alternatives for revenue recognition

Product Hierarchy:
  Product → Category → Sub-category

Support Hierarchy:
  Support Ticket → Priority → Status → SLA Group
```

### Conformation

**Conformed Dimensions** (Used across multiple fact tables):

| Dimension | fact_sales | fact_support | kpi_* | Notes |
|-----------|-----------|--------------|-------|-------|
| dim_date | ✓ | ✓ | All KPIs | Universal date reference |
| dim_customer | ✓ | ✓ | Customer KPIs | "Who" from customer view |
| dim_product | ✓ | ✗ | ✗ | Sales-specific dimension |
| dim_sales_agent | ✓ | ✓ | Agent KPIs | Sales and support ownership |

**Conformance Benefits:**
- **Same tier values:** Enterprise/Mid-Market/SMB/Startup across sales and support analysis
- **Same customer identifier:** customer_key consistent across all facts
- **Same date keys:** YYYYMMDD format consistent for all joins
- **Simplified BI logic:** Filters (e.g., "show Enterprise customers") apply consistently

### Business Keys

**Primary Business Keys** (Source system identifiers):

| Table | Business Key | Purpose | Immutable |
|-------|--------------|---------|-----------|
| dim_customer | customer_account | CRM system account ID | Yes |
| dim_product | product_name | Internal product SKU | No (products renamed) |
| dim_sales_agent | agent_name | Employee ID / CRM rep ID | Mostly (staff changes) |
| fact_sales | opportunity_id | CRM opportunity ID | Yes |
| fact_support | ticket_id | Support system ticket ID | Yes |

**Design Pattern:**
- **Surrogate key (PK):** Auto-increment integer, database-independent
- **Business key (FK reference):** Source system identifier, enables source traceability
- **Natural key:** Business attributes that uniquely identify row (slow-change indicator)

---

## Data Flow

### ETL Pipeline Flow

```
EXTRACT (Source Systems)
  ├─ CRM API → Accounts, Opportunities, Products, Sales Reps
  ├─ Billing DB → Billing transactions
  └─ Support Platform → Tickets

          ↓

RAW LAYER (Bronze)
  ├─ raw_accounts (CSV import, 0 transformation)
  ├─ raw_sales_pipeline (CSV, as-is)
  ├─ raw_products (CSV, as-is)
  ├─ raw_sales_teams (CSV, as-is)
  ├─ raw_billing (CSV, as-is)
  └─ raw_support (CSV, as-is)

          ↓

STAGING LAYER (Silver)
  ├─ stg_accounts (Light transformations, business rules)
  │   └─ Null handling, type conversion, standardization
  ├─ stg_pipeline (Opportunity staging)
  │   └─ Probability validation, revenue standardization
  ├─ stg_products (Product master prep)
  │   └─ Category inference, deduplication
  ├─ stg_sales_teams (Team structure)
  │   └─ Region mapping, hierarchy validation
  ├─ stg_billing (Transaction staging)
  │   └─ Date validation, amount normalization
  └─ stg_support (Ticket staging)
     └─ Status standardization, SLA mapping

          ↓

CLEAN LAYER (Quality Assurance)
  ├─ clean_accounts (Data quality + transformation)
  │   └─ Duplicate removal, outlier handling, validation
  ├─ clean_pipeline (Opportunity quality)
  │   └─ Missing probability imputation, business key validation
  ├─ clean_products (Product master clean)
  │   └─ Name standardization, category logic
  ├─ clean_sales_teams (Team master clean)
  │   └─ Hierarchy validation, region confirmation
  ├─ clean_billing (Transaction clean)
  │   └─ Type validation, amount verification
  └─ clean_support (Ticket clean)
     └─ Status validation, SLA compliance prep

          ↓

ANALYTICS LAYER (Gold)
  ├─ DIMENSIONS
  │   ├─ dim_date (Generated, 1990-2030, 1 row/day)
  │   ├─ dim_customer (FROM clean_accounts, surrogate key added)
  │   ├─ dim_product (FROM clean_products, category logic)
  │   └─ dim_sales_agent (FROM clean_sales_teams, region inference)
  │
  ├─ FACTS
  │   ├─ fact_sales (FROM clean_pipeline, joined with dims)
  │   │   └─ Grain: One row per opportunity
  │   │   └─ Measures: sales_amount_usd, forecasted_revenue_usd
  │   └─ fact_support (FROM clean_support, joined with dims)
  │       └─ Grain: One row per ticket
  │       └─ Measures: ticket_count, satisfaction_score
  │
  ├─ AGGREGATES
  │   └─ agg_daily_sales (FROM fact_sales, daily pre-agg)
  │       └─ Grain: Day × Product Category × Customer Tier
  │       └─ Pre-aggregated for dashboard performance
  │
  └─ KPIs
      ├─ kpi_monthly_revenue
      ├─ kpi_customer_metrics
      ├─ kpi_mrr_tracking
      ├─ kpi_sales_funnel
      ├─ kpi_support_metrics
      ├─ kpi_sales_agent_performance
      └─ kpi_executive_summary

          ↓

BI TOOLS & DASHBOARDS
  ├─ Streamlit Executive Dashboard (app.py)
  ├─ Tableau / Power BI (external tools)
  ├─ SQL Analysis (Analyst queries)
  └─ Email Reports (Automated)
```

### Data Lineage

**Example: Customer Revenue Analysis**

```
CRM Accounts CSV
      ↓
raw_accounts (0 changes)
      ↓
stg_accounts (null handling, type conversion)
      ↓
clean_accounts (deduplication, validation)
      ↓
dim_customer (business key + surrogate key)
      ↓
fact_sales (joined with customer_key)
      ↓
kpi_customer_metrics (aggregated by customer)
      ↓
Streamlit Dashboard
```

**Audit Trail:**
- Original data preserved in raw_* layer
- All transformations applied in stg_* layer
- Quality validation in clean_* layer
- Dimensional modeling in gold analytics layer
- KPIs derived from facts + dimensions

---

## Why Dimensional Modeling?

### Problem with Normalized Designs

**Third-Normal-Form (3NF) Databases:**
- Optimized for transactional consistency (OLTP)
- Scattered data across many tables
- Complex queries require 10+ joins
- Slow for analytical queries
- Business logic embedded in queries

**Example 3NF Query - Revenue by Customer Tier:**
```sql
SELECT c.tier, SUM(o.amount)
FROM customers c
JOIN accounts a ON c.account_id = a.id
JOIN opportunities o ON a.id = o.account_id
JOIN products p ON o.product_id = p.id
JOIN product_categories pc ON p.category_id = pc.id
JOIN dates d ON o.created_date = d.date
WHERE d.fiscal_year = 2026
GROUP BY c.tier;
```
*(9 tables, 8 joins, business logic in WHERE clause)*

### Dimensional Modeling Solution

**Star Schema Benefits:**

1. **Simplicity:** Fewer joins (typically 1-4 vs. 8+)
   - Easier for BI tools to generate queries
   - Faster for analysts to write and understand
   - Reduced query optimization burden on database

2. **Performance:** Query execution time 10-100x faster
   - Fact tables indexed on Foreign Keys (efficient joins)
   - Dimension tables cached in memory
   - Pre-aggregated tables for dashboard queries
   - Simplified query plans for optimizer

3. **Maintainability:** Business logic centralized in dimensions
   - Tier definitions in dim_customer (not scattered in SQL)
   - Date logic in dim_date (fiscal years, holidays, weekdays)
   - Product categories in dim_product
   - Less SQL duplication across reports

4. **Flexibility:** New metrics without schema changes
   - Add columns to dimensions (new customer attributes)
   - Add columns to facts (new measurements)
   - Create new aggregate tables (new pre-agg views)
   - No impact on existing queries

5. **Conformance:** Consistent definitions across organization
   - "Enterprise tier" means same thing everywhere
   - "Revenue" calculated consistently
   - Same customer_key across sales and support
   - Single source of truth for metrics

### Dimensional vs. Normalized Example

**Star Schema Query - Same Analysis:**
```sql
SELECT dc.customer_tier, SUM(fs.sales_amount_usd) as revenue
FROM fact_sales fs
JOIN dim_customer dc ON fs.customer_key = dc.customer_key
JOIN dim_date dd ON fs.date_key = dd.date_key
WHERE dd.fiscal_year = 2026
GROUP BY dc.customer_tier;
```
*(3 tables, 2 joins, no business logic, 10x faster)*

---

## KPI Engineering Approach

### Definition → Aggregation → Presentation

**Step 1: Define KPI at Atomic Grain**
- What measurement/event triggers this KPI?
- Who/What/When context needed?
- What numerator and denominator?

**Example: Customer Health Score**
- **Numerator:** Multiple components (LTV, CSAT, support health)
- **Denominator:** N/A (composite index, 0-100 scale)
- **Grain:** One per customer
- **Aggregation:** At customer level + quartile segmentation
- **Formula:** 40% LTV quartile + 30% CSAT + 30% support health

**Step 2: Implement Window Functions for Context**

```sql
-- Add ranking for segmentation
RANK() OVER (ORDER BY lifetime_value_usd DESC) as ltv_global_rank,
NTILE(4) OVER (ORDER BY lifetime_value_usd) as ltv_quartile,

-- Add trend analysis
LAG(monthly_revenue) OVER (ORDER BY year, month) as prior_month_revenue,
SUM(revenue) OVER (PARTITION BY year ORDER BY month) as ytd_revenue,
AVG(revenue) OVER (ORDER BY month ROWS 2 PRECEDING TO CURRENT ROW) as three_month_avg,

-- Add safe division
CASE WHEN prior_month_revenue > 0 
  THEN ((monthly_revenue - prior_month_revenue) / prior_month_revenue * 100)
  ELSE NULL 
END as mom_growth_pct
```

**Step 3: Present with Context**
- Display metric + prior period
- Show trend (moving average)
- Display rank/quartile for comparison
- Flag outliers (highest/lowest performers)

### Window Function Selection

**When to use each function:**

| Function | Use Case | Example |
|----------|----------|---------|
| LAG() / LEAD() | Period-over-period comparison | Prior month revenue for growth % |
| RANK() | Competitive positioning | Top 10 customers by LTV |
| DENSE_RANK() | Tier assignment without gaps | Performance levels (Top/Strong/Meets) |
| NTILE(n) | Percentile bucketing | Quartile or decile segments |
| SUM() OVER() | Running totals and % of total | YTD revenue, % of team total |
| AVG() OVER() | Trend smoothing | 3-month or 12-month average |
| ROW_NUMBER() | Deduplication | Latest transaction per customer |

**Safety Patterns:**

```sql
-- Safe growth rate (handles zero-to-zero case)
CASE 
  WHEN LAG(value) > 0 THEN ((value - LAG(value)) / LAG(value) * 100)
  WHEN LAG(value) IS NULL THEN NULL  -- First period
  ELSE 0  -- Zero to positive = growth
END

-- Safe percentage
CASE WHEN total > 0 THEN (part::FLOAT / total * 100) ELSE 0 END

-- Safe average (avoid divide-by-zero)
SUM(measure) / NULLIF(COUNT(*), 0)
```

---

## Analytical Workflow

### Typical Analyst Query Pattern

**1. Start with Fact Table**
```sql
SELECT fs.*, dc.customer_tier, dd.year_month, dp.product_category
FROM fact_sales fs
JOIN dim_customer dc ON fs.customer_key = dc.customer_key
JOIN dim_date dd ON fs.date_key = dd.date_key
JOIN dim_product dp ON fs.product_key = dp.product_key
```

**2. Filter on Dimensions**
```sql
WHERE dd.fiscal_year = 2026
  AND dc.customer_tier = 'Enterprise'
  AND dp.product_category = 'Support Services'
```

**3. Aggregate to Business Grain**
```sql
GROUP BY dc.customer_tier, dd.year_month
ORDER BY dd.year_month DESC
```

**4. Add Window Function Context**
```sql
SELECT customer_tier, year_month, revenue,
       LAG(revenue) OVER (PARTITION BY customer_tier ORDER BY year_month) as prior_month,
       SUM(revenue) OVER (PARTITION BY customer_tier ORDER BY year_month) as ytd
```

**5. Calculate KPIs**
```sql
CASE WHEN prior_month > 0 THEN ((revenue - prior_month) / prior_month * 100) ELSE NULL END as mom_growth_pct
```

### Common Analytical Questions

**Revenue Analytics:**
- "What's our YTD revenue vs. last year?" → kpi_monthly_revenue
- "Which products drive the most revenue?" → fact_sales grouped by dim_product
- "What's our forecast accuracy?" → Compare forecasted_revenue vs. actual

**Customer Analytics:**
- "Who are our at-risk customers?" → kpi_customer_metrics where health_score < 50
- "What's customer lifetime value by tier?" → dim_customer grouped by tier
- "How many customers churned?" → fact_support volume trend analysis

**Sales Analytics:**
- "What's our pipeline by stage?" → fact_sales grouped by deal_stage
- "Who's our top performing rep?" → kpi_sales_agent_performance ranked by revenue
- "What's our conversion rate by stage?" → fact_sales with stage sequencing

**Support Analytics:**
- "What's our SLA compliance?" → kpi_support_metrics SLA_compliance_pct
- "What's customer satisfaction trending?" → kpi_support_metrics avg_satisfaction
- "Which issues are most common?" → fact_support grouped by support_category

---

## ERD Preparation Guidance

### Recommended ERD Structure

**Entity Types:**
1. **Dimension Entities** (Rounded rectangles)
   - dim_date, dim_customer, dim_product, dim_sales_agent
   - Attributes: Surrogate key (PK), Business key (UK), Descriptive attributes

2. **Fact Entities** (Rectangles)
   - fact_sales, fact_support
   - Attributes: Surrogate key (PK), Foreign keys (FKs), Additive measures, Degenerate dims

3. **Aggregate Entities** (Shaded rectangles)
   - agg_daily_sales
   - Show as secondary/supporting entities

4. **KPI Views** (Dotted rectangles)
   - Not traditional tables, but show dependencies
   - Derived from fact + dimension joins

### Relationship Notation

**Cardinality Symbols:**
```
Dimension → Fact: 1-to-N (one customer has many sales opportunities)
Dimension → Dimension: N-to-M (customers in many industries, industries have many products)
```

**Relationship Types:**
- **Primary Keys (PK):** Surrogate keys (customer_key, product_key, date_key)
- **Foreign Keys (FK):** Link facts to dimensions
- **Business Keys (UK):** Natural identifiers (customer_account, opportunity_id)
- **Measures:** Numeric facts (sales_amount_usd, satisfaction_score)

### Join Paths

**Standard Sales Analysis Path:**
```
fact_sales
  ├─ LEFT JOIN dim_customer ON sales.customer_key = dim_customer.customer_key
  ├─ LEFT JOIN dim_product ON sales.product_key = dim_product.product_key
  ├─ LEFT JOIN dim_sales_agent ON sales.agent_key = dim_sales_agent.agent_key
  └─ LEFT JOIN dim_date ON sales.date_key = dim_date.date_key
```

**Support Analysis Path:**
```
fact_support
  ├─ LEFT JOIN dim_customer ON support.customer_key = dim_customer.customer_key
  ├─ LEFT JOIN dim_sales_agent ON support.agent_key = dim_sales_agent.agent_key
  └─ LEFT JOIN dim_date ON support.date_key = dim_date.date_key
```

**Cross-Domain Analysis Path (Sales + Support):**
```
fact_sales fs
  LEFT JOIN fact_support fsup ON fs.customer_key = fsup.customer_key
  LEFT JOIN dim_customer dc ON fs.customer_key = dc.customer_key
```

### ERD Visual Structure

```
                    ┌──────────────┐
                    │  dim_date    │
                    │ (Time Dim)   │
                    └──────┬───────┘
                           │
            ┌──────────────┼──────────────┐
            │              │              │
    ┌───────▼────┐  ┌──────▼────┐ ┌─────▼──────┐
    │dim_customer│  │fact_sales  │ │dim_product │
    │(Who)       │  │(Events)    │ │(What)      │
    └─────────────┘  └────────────┘ └────────────┘
            │              │              │
            └──────────────┼──────────────┘
                           │
                    ┌──────▼────────┐
                    │ agg_daily     │
                    │ _sales        │
                    │(Pre-Agg)      │
                    └───────────────┘
                           │
                    ┌──────▼────────┐
                    │  KPI Views    │
                    │  (Metrics)    │
                    └───────────────┘

────────────────────────────────────────────

                    ┌──────────────┐
                    │  dim_date    │
                    │ (Time Dim)   │
                    └──────┬───────┘
                           │
            ┌──────────────┼──────────────┐
            │              │              │
    ┌───────▼────┐  ┌──────▼──────┐ ┌─────▼─────┐
    │dim_customer│  │fact_support  │ │dim_agent   │
    │(Who)       │  │(Tickets)     │ │(Who)       │
    └─────────────┘  └──────────────┘ └────────────┘
```

### SQL Reconstruction from ERD

Once ERD is visualized, translate to SQL:

```sql
-- From ERD: dim_customer → fact_sales ← dim_date, dim_product, dim_agent
SELECT 
  -- Dimensions
  dc.customer_tier,
  dd.year_month,
  dp.product_category,
  dsa.region,
  -- Measures from facts
  COUNT(*) as deal_count,
  SUM(fs.sales_amount_usd) as revenue,
  AVG(fs.deal_probability_pct) as avg_probability
FROM fact_sales fs
JOIN dim_customer dc ON fs.customer_key = dc.customer_key
JOIN dim_date dd ON fs.date_key = dd.date_key
JOIN dim_product dp ON fs.product_key = dp.product_key
JOIN dim_sales_agent dsa ON fs.agent_key = dsa.agent_key
GROUP BY dc.customer_tier, dd.year_month, dp.product_category, dsa.region;
```

---

## Implementation Checklist

**Phase 1: Foundation (Completed)**
- ✅ Clean data layer (stg_* and clean_* tables)
- ✅ Dimension table definitions (dim_date, dim_customer, dim_product, dim_sales_agent)
- ✅ Fact table designs (fact_sales, fact_support)
- ✅ Aggregate table (agg_daily_sales)

**Phase 2: Analytics (In Progress)**
- ✅ Create SQL views for dimensions and facts (modeling.sql)
- ✅ Create KPI views with window functions (kpi_views.sql)
- ⏳ Execute SQL to materialize tables in DuckDB
- ⏳ Validate row counts and data quality

**Phase 3: BI Layer (Next)**
- ⏳ Update Streamlit dashboard to use KPI views
- ⏳ Add drill-down capabilities from KPI to detail facts
- ⏳ Implement customer segment filtering
- ⏳ Create executive scorecard view

**Phase 4: Governance (Future)**
- ⏳ Document data refresh schedule
- ⏳ Implement data quality monitoring
- ⏳ Create metric change log (audit KPI definitions)
- ⏳ Establish data dictionary (Confluence or similar)

---

## Portfolio Highlights

**Professional Data Engineering Approach:**
- ✅ Medallion architecture (Raw → Staging → Clean → Analytics)
- ✅ Data quality profiling and cleaning documentation
- ✅ Conformed dimensional model with slow-change capability
- ✅ Atomic grain fact tables supporting flexible aggregation
- ✅ Advanced SQL window functions for trend analysis
- ✅ Safe division and NULL handling throughout
- ✅ Pre-aggregated tables for performance optimization
- ✅ Comprehensive documentation with business reasoning

**Business Alignment:**
- ✅ KPIs designed for executive decision-making
- ✅ Health scoring incorporating multiple business dimensions
- ✅ Trend analysis (MoM, YoY, moving averages) built-in
- ✅ Segmentation and ranking for competitive analysis
- ✅ SLA tracking and support quality metrics
- ✅ Pipeline forecasting with probability weighting

**Technical Excellence:**
- ✅ DuckDB in-process SQL engine (no infrastructure)
- ✅ Materialized views in relational model
- ✅ Window functions for computational efficiency
- ✅ Surrogate/business key dual tracking
- ✅ Audit trail through medallion layers
- ✅ Source system lineage preservation

---

## References

**Key Files:**
- [notebooks/02_data_cleaning.ipynb](../notebooks/02_data_cleaning.ipynb) - Data quality and transformation
- [docs/cleaning_log.md](cleaning_log.md) - Cleaning decisions and business reasoning
- [sql/modeling.sql](../sql/modeling.sql) - Dimension and fact table creation
- [sql/kpi_views.sql](../sql/kpi_views.sql) - KPI layer with window functions
- [dashboard/app.py](../dashboard/app.py) - Streamlit dashboard implementation

**Dimensional Modeling Resources:**
- Kimball, Ralph. *The Data Warehouse Toolkit*
- Inmon, William. *Building the Data Warehouse*
- Star schema best practices: conformed dimensions, factless facts, junk dimensions

**SQL Window Functions:**
- LAG/LEAD: Period-over-period analysis
- RANK/DENSE_RANK/ROW_NUMBER: Ranking and segmentation
- SUM/AVG OVER: Aggregation with context
- NTILE: Percentile buckets and quartiles

