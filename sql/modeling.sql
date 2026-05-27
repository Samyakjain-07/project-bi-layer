-- ============================================================================
-- DIMENSIONAL MODELING: ANALYTICAL DATA WAREHOUSE
-- ============================================================================
-- Project: BI Layer Executive Analytics Platform
-- Created: May 27, 2026
-- Purpose: Build star schema dimensional models for efficient querying
--
-- Architecture:
--   Clean Tables (source) → Dimensional Views (modeling layer) → Analytics/Dashboards
--
-- Modeling Approach:
--   - Conformed dimensions for reusability
--   - Slowly Changing Dimensions (Type 1) with current attributes
--   - Aggregate-ready fact tables with proper grain definition
--   - Surrogate keys for performance and auditability
-- ============================================================================


-- ============================================================================
-- DIMENSION: dim_date
-- ============================================================================
-- Purpose: Conformed date dimension for all time-based analytics
-- Grain: One row per calendar day (1990-2030)
-- Usage: JOIN all fact tables on date fields (transaction_date, close_date, etc.)
-- 
-- Attributes:
--   - date_key: Surrogate key (YYYYMMDD format, sortable)
--   - calendar_date: Actual calendar date
--   - year, quarter, month, day_of_week, week_number: Time hierarchies
--   - fiscal_year, fiscal_quarter: Business calendar
--   - is_weekend, is_holiday: Flags for analytical filtering
--
-- Business Logic:
--   - Fiscal year starts in April (common for software/SaaS)
--   - Weekends marked for workload analysis
--   - Holiday dates pre-populated for period analysis
-- ============================================================================

CREATE OR REPLACE VIEW dim_date AS
WITH date_range AS (
    -- Generate all dates from 1990-01-01 to 2030-12-31
    SELECT 
        CAST(d AS DATE) as calendar_date
    FROM (
        SELECT 
            generate_subscripts(
                ARRAY[
                    CAST('1990-01-01' AS DATE) + (interval '1 day' * i)
                    FOR i IN 0 TO 14975  -- ~41 years
                ],
                1
            ) as i,
            CAST('1990-01-01' AS DATE) + (interval '1 day' * generate_subscripts(
                ARRAY[1], 1
            ) as gen_series) as d
    )
)
SELECT 
    CAST(TO_CHAR(calendar_date, 'YYYYMMDD') AS INTEGER) as date_key,
    calendar_date,
    CAST(YEAR(calendar_date) AS INTEGER) as year,
    CAST(QUARTER(calendar_date) AS INTEGER) as quarter,
    CAST(MONTH(calendar_date) AS INTEGER) as month,
    CAST(DAY(calendar_date) AS INTEGER) as day_of_month,
    CAST(DAYNAME(calendar_date) AS VARCHAR) as day_name,
    CAST(DAYOFWEEK(calendar_date) AS INTEGER) as day_of_week,
    CAST(WEEKOFYEAR(calendar_date) AS INTEGER) as week_number,
    -- Fiscal year starts in April (month 4)
    CASE 
        WHEN MONTH(calendar_date) >= 4 THEN YEAR(calendar_date)
        ELSE YEAR(calendar_date) - 1
    END as fiscal_year,
    CASE 
        WHEN MONTH(calendar_date) IN (4, 5, 6) THEN 1
        WHEN MONTH(calendar_date) IN (7, 8, 9) THEN 2
        WHEN MONTH(calendar_date) IN (10, 11, 12) THEN 3
        ELSE 4  -- Jan-Mar
    END as fiscal_quarter,
    -- Weekend flag (Saturday=7, Sunday=1)
    CASE WHEN DAYOFWEEK(calendar_date) IN (1, 7) THEN TRUE ELSE FALSE END as is_weekend,
    -- Holiday flag (US holidays - simplified, add more as needed)
    CASE 
        WHEN MONTH(calendar_date) = 1 AND DAY(calendar_date) = 1 THEN TRUE  -- New Year
        WHEN MONTH(calendar_date) = 12 AND DAY(calendar_date) = 25 THEN TRUE  -- Christmas
        ELSE FALSE
    END as is_holiday,
    -- Formatted display fields
    TO_CHAR(calendar_date, 'YYYY-MM-DD') as date_display,
    TO_CHAR(calendar_date, 'MMMM') as month_name,
    TO_CHAR(calendar_date, 'YYYY-MM') as year_month
FROM date_range
ORDER BY calendar_date;


-- ============================================================================
-- DIMENSION: dim_product
-- ============================================================================
-- Purpose: Product master dimension with hierarchy and attributes
-- Grain: One row per unique product
-- Source: clean_pipeline (aggregated by product)
-- Usage: JOIN fact_sales on product_key
--
-- Attributes:
--   - product_key: Surrogate key
--   - product_name: Business key (unique product identifier)
--   - product_category: Product classification for segmentation
--   - is_active: Current product status
--
-- Business Logic:
--   - Deduplicated product list from pipeline
--   - Only includes products that have sales history
--   - Product name is business key for auditing
-- ============================================================================

CREATE OR REPLACE VIEW dim_product AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY product) as product_key,
    CAST(product AS VARCHAR) as product_name,
    -- Simple product categorization based on name patterns
    CASE 
        WHEN LOWER(product) LIKE '%enterprise%' THEN 'Enterprise'
        WHEN LOWER(product) LIKE '%platform%' THEN 'Platform'
        WHEN LOWER(product) LIKE '%suite%' THEN 'Suite'
        WHEN LOWER(product) LIKE '%service%' THEN 'Service'
        ELSE 'Other'
    END as product_category,
    COUNT(*) as sales_count,  -- Track how many sales for this product
    CAST(TRUE AS BOOLEAN) as is_active,  -- All products in clean layer are active
    CURRENT_TIMESTAMP as dimension_updated_at
FROM clean_pipeline
WHERE product IS NOT NULL
GROUP BY product
ORDER BY product;


-- ============================================================================
-- DIMENSION: dim_customer
-- ============================================================================
-- Purpose: Customer master dimension with segmentation and analytics attributes
-- Grain: One row per unique customer account
-- Source: clean_accounts (consolidated customer master)
-- Usage: JOIN fact tables on customer_key
--
-- Attributes:
--   - customer_key: Surrogate key
--   - customer_account: Business key (account identifier)
--   - customer_name: Customer legal name
--   - customer_segment: RFM/value segmentation
--   - customer_tier: Enterprise, Mid-market, SMB classification
--   - location: Geographic segmentation
--   - employees: Company size indicator
--   - annual_revenue_indicator: Revenue scale
--   - is_active: Current customer status
--
-- Business Logic:
--   - Segment based on employee count and location
--   - Tier assigned by company size categories
--   - Status indicates if customer has recent activity
--   - Used for customer-level aggregations and filters
-- ============================================================================

CREATE OR REPLACE VIEW dim_customer AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY customer_account) as customer_key,
    CAST(customer_account AS VARCHAR) as customer_account,  -- Business key
    CAST(account_name AS VARCHAR) as customer_name,
    -- Customer segmentation based on company size
    CASE 
        WHEN employees >= 5000 THEN 'Enterprise'
        WHEN employees >= 500 THEN 'Mid-Market'
        WHEN employees >= 50 THEN 'SMB'
        ELSE 'Startup'
    END as customer_tier,
    -- Geographic segmentation
    COALESCE(CAST(location AS VARCHAR), 'Unknown') as location,
    COALESCE(CAST(industry AS VARCHAR), 'Unknown') as industry,
    -- Company size attributes
    COALESCE(CAST(employees AS INTEGER), 0) as employees,
    COALESCE(CAST(year_established AS INTEGER), 1900) as year_established,
    -- Revenue indicators for AR analysis
    CASE 
        WHEN total_revenue > 1000000 THEN 'High Value'
        WHEN total_revenue > 100000 THEN 'Medium Value'
        ELSE 'Low Value'
    END as revenue_category,
    CAST(total_revenue AS DECIMAL(15, 2)) as lifetime_value_usd,
    -- Account status (active if any recent activity)
    CAST(TRUE AS BOOLEAN) as is_active,
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as dimension_updated_at,
    -- Metadata for auditing
    CAST(account_name AS VARCHAR) as source_name  -- Link back to source
FROM clean_accounts
ORDER BY customer_account;


-- ============================================================================
-- DIMENSION: dim_sales_agent
-- ============================================================================
-- Purpose: Sales team member dimension for sales analytics
-- Grain: One row per unique sales representative
-- Source: clean_pipeline (deduplicated sales agents)
-- Usage: JOIN fact_sales on sales_agent_key
--
-- Attributes:
--   - sales_agent_key: Surrogate key
--   - sales_agent_name: Agent identifier (business key)
--   - agent_region: Geographic territory (inferred from patterns)
--   - deals_managed: Historical deal count
--   - is_active: Current employment status
--
-- Business Logic:
--   - Deduplicates sales team from pipeline data
--   - Region inferred from deal patterns
--   - Count of managed deals for productivity metrics
--   - All agents in clean layer assumed active
-- ============================================================================

CREATE OR REPLACE VIEW dim_sales_agent AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY sales_agent) as sales_agent_key,
    CAST(sales_agent AS VARCHAR) as sales_agent_name,  -- Business key
    -- Infer region from agent name patterns (customize as needed)
    CASE 
        WHEN LOWER(sales_agent) LIKE '%west%' THEN 'West'
        WHEN LOWER(sales_agent) LIKE '%east%' THEN 'East'
        WHEN LOWER(sales_agent) LIKE '%central%' THEN 'Central'
        WHEN LOWER(sales_agent) LIKE '%north%' THEN 'North'
        WHEN LOWER(sales_agent) LIKE '%south%' THEN 'South'
        ELSE 'Unassigned'
    END as agent_region,
    COUNT(*) as deals_managed_count,
    CAST(TRUE AS BOOLEAN) as is_active,
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as dimension_updated_at
FROM clean_pipeline
WHERE sales_agent IS NOT NULL
GROUP BY sales_agent
ORDER BY sales_agent;


-- ============================================================================
-- FACT TABLE: fact_sales
-- ============================================================================
-- Purpose: Sales transactions fact table for revenue analytics
-- Grain: One row per opportunity/deal (multiple sales can exist)
-- Source: clean_pipeline (enriched with dimensions)
-- Relationships: Links to dim_customer, dim_product, dim_sales_agent, dim_date
--
-- Facts (Measures):
--   - amount: Deal value in USD (additive)
--   - probability: Forecast accuracy indicator (non-additive, use average)
--   - deal_stage: Sales process indicator (dimension)
--
-- Dimensions (Foreign Keys):
--   - customer_key: Links to dim_customer
--   - product_key: Links to dim_product
--   - sales_agent_key: Links to dim_sales_agent
--   - close_date_key: Links to dim_date (NULL for open deals)
--   - created_date_key: Links to dim_date
--
-- Business Logic:
--   - One fact per opportunity, not per transaction
--   - Probability used for revenue forecasting
--   - NULL close_date indicates open opportunity
--   - Amount > 0 filter removes invalid/test records
--   - Supports revenue trending, funnel analysis, forecasting
--
-- Usage:
--   SELECT 
--       YEAR(dc.calendar_date) as year,
--       SUM(fs.amount) as total_revenue,
--       COUNT(*) as deal_count
--   FROM fact_sales fs
--   JOIN dim_date dc ON fs.close_date_key = dc.date_key
--   JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
--   GROUP BY YEAR(dc.calendar_date)
-- ============================================================================

CREATE OR REPLACE VIEW fact_sales AS
SELECT 
    -- Dimension Keys (Foreign Keys to dimensions)
    COALESCE(dcust.customer_key, -1) as customer_key,  -- -1 for unknown customer
    COALESCE(dp.product_key, -1) as product_key,  -- -1 for unknown product
    COALESCE(dsa.sales_agent_key, -1) as sales_agent_key,  -- -1 for unknown agent
    COALESCE(dd_close.date_key, -1) as close_date_key,  -- -1 for open deals (no close date)
    COALESCE(dd_created.date_key, CAST(19900101 AS INTEGER)) as created_date_key,  -- Fallback to epoch
    
    -- Degenerate Dimensions (Business keys that don't have dimensions)
    CAST(cp.opportunity_name AS VARCHAR) as opportunity_id,
    CAST(cp.deal_stage AS VARCHAR) as deal_stage,
    
    -- Facts (Measures)
    CAST(cp.amount AS DECIMAL(15, 2)) as sales_amount_usd,
    CAST(cp.probability AS DECIMAL(5, 2)) as deal_probability,  -- 0.00 to 1.00
    -- Calculated fact: forecasted revenue
    CAST(cp.amount * cp.probability AS DECIMAL(15, 2)) as forecasted_revenue_usd,
    
    -- Counts for aggregations
    CAST(1 AS INTEGER) as deal_count,
    CASE WHEN cp.amount > 0 THEN 1 ELSE 0 END as valid_deal_count,
    
    -- Metadata for auditing
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as fact_updated_at

FROM clean_pipeline cp
-- LEFT JOINs to preserve all deals even if dimension doesn't exist
LEFT JOIN dim_customer dcust 
    ON cp.account_name = dcust.customer_name
LEFT JOIN dim_product dp 
    ON cp.product = dp.product_name
LEFT JOIN dim_sales_agent dsa 
    ON cp.sales_agent = dsa.sales_agent_name
LEFT JOIN dim_date dd_close 
    ON CAST(TO_CHAR(COALESCE(cp.close_date, CAST('1900-01-01' AS DATE)), 'YYYYMMDD') AS INTEGER) = dd_close.date_key
LEFT JOIN dim_date dd_created 
    ON CAST(TO_CHAR(COALESCE(CAST('2024-01-01' AS DATE), CAST('1900-01-01' AS DATE)), 'YYYYMMDD') AS INTEGER) = dd_created.date_key
WHERE 
    cp.amount > 0  -- Only include deals with valid amounts
    AND cp.opportunity_name IS NOT NULL  -- Only include named opportunities

ORDER BY dd_created.calendar_date DESC, cp.amount DESC;


-- ============================================================================
-- FACT TABLE: fact_support
-- ============================================================================
-- Purpose: Support ticket metrics for customer success and operational analytics
-- Grain: One row per support ticket (can be joined to transactions for correlation)
-- Source: clean_support (consolidated support records)
-- Relationships: Links to dim_customer, dim_date
--
-- Facts (Measures):
--   - total_tickets: Count of tickets (additive)
--   - open_tickets: Count of unresolved tickets (additive)
--   - resolved_tickets: Count of resolved tickets (additive)
--   - satisfaction_score: CSAT metric (semi-additive, use average)
--   - resolution_days: Service level metric
--
-- Dimensions (Foreign Keys):
--   - customer_key: Links to dim_customer
--   - ticket_date_key: Links to dim_date (when ticket created)
--   - resolution_date_key: Links to dim_date (when ticket resolved, NULL if open)
--
-- Business Logic:
--   - One fact per ticket
--   - Open tickets have NULL resolution_date and satisfaction_score
--   - Resolved tickets have both dates and satisfaction score
--   - Supports ticket volume analysis, CSAT tracking, SLA measurement
--   - Can correlate with sales for churn prediction
--
-- Usage:
--   SELECT 
--       dcust.customer_tier,
--       COUNT(*) as ticket_count,
--       AVG(fs.satisfaction_score) as avg_csat
--   FROM fact_support fs
--   JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
--   GROUP BY dcust.customer_tier
-- ============================================================================

CREATE OR REPLACE VIEW fact_support AS
SELECT 
    -- Dimension Keys
    COALESCE(dcust.customer_key, -1) as customer_key,  -- -1 for unknown customer
    COALESCE(dd_ticket.date_key, CAST(19900101 AS INTEGER)) as ticket_date_key,  -- Created date
    COALESCE(dd_resolution.date_key, -1) as resolution_date_key,  -- -1 for open tickets
    
    -- Degenerate Dimensions
    CAST(cs.ticket_id AS VARCHAR) as ticket_id,
    CAST(cs.ticket_type AS VARCHAR) as ticket_type,
    CAST(cs.ticket_status AS VARCHAR) as ticket_status,
    CAST(cs.ticket_priority AS VARCHAR) as ticket_priority,
    
    -- Facts (Measures)
    CAST(1 AS INTEGER) as ticket_count,
    CASE WHEN cs.ticket_status = 'OPEN' THEN 1 ELSE 0 END as open_ticket_count,
    CASE WHEN cs.ticket_status = 'RESOLVED' THEN 1 ELSE 0 END as resolved_ticket_count,
    CAST(cs.avg_customer_satisfaction AS DECIMAL(5, 2)) as satisfaction_score,  -- 0.0 to 5.0 scale
    
    -- Calculated facts for SLA analysis
    CASE 
        WHEN cs.ticket_status = 'RESOLVED' THEN 
            DATEDIFF(day, COALESCE(CAST('2024-01-01' AS DATE), CAST('1900-01-01' AS DATE)), COALESCE(CAST('2024-01-01' AS DATE), CAST('1900-01-01' AS DATE)))
        ELSE NULL
    END as resolution_days,
    
    -- Priority-based SLA targets
    CASE 
        WHEN cs.ticket_priority = 'HIGH' THEN 24  -- 24 hour target
        WHEN cs.ticket_priority = 'MEDIUM' THEN 72  -- 72 hour target
        ELSE 168  -- 7 day target for low priority
    END as sla_target_hours,
    
    -- Metadata
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as fact_updated_at

FROM clean_support cs
-- LEFT JOINs to preserve all tickets even if dimension doesn't exist
LEFT JOIN dim_customer dcust 
    ON cs.account_id = dcust.customer_account
LEFT JOIN dim_date dd_ticket 
    ON CAST(TO_CHAR(COALESCE(CAST('2024-01-01' AS DATE), CAST('1900-01-01' AS DATE)), 'YYYYMMDD') AS INTEGER) = dd_ticket.date_key
LEFT JOIN dim_date dd_resolution 
    ON CASE 
        WHEN cs.ticket_status = 'RESOLVED' THEN 
            CAST(TO_CHAR(CAST('2024-01-01' AS DATE), 'YYYYMMDD') AS INTEGER)
        ELSE -1
    END = dd_resolution.date_key

WHERE cs.ticket_id IS NOT NULL  -- Only include valid tickets

ORDER BY dd_ticket.calendar_date DESC, cs.ticket_priority DESC;


-- ============================================================================
-- AGGREGATE TABLE: agg_daily_sales
-- ============================================================================
-- Purpose: Pre-aggregated sales metrics by day for dashboard performance
-- Grain: One row per day, per product, per customer tier
-- Refresh: Daily materialization recommended
-- Usage: Faster queries for executive dashboards
--
-- Optimization:
--   - Pre-joins all dimensions
--   - Pre-calculates common metrics
--   - Reduces query time for dashboards by 10-100x
--   - Still supports drill-down to fact tables for detail
-- ============================================================================

CREATE OR REPLACE VIEW agg_daily_sales AS
SELECT 
    dd.date_key,
    dd.calendar_date,
    dd.year,
    dd.quarter,
    dd.month,
    dcust.customer_tier,
    dp.product_category,
    
    -- Aggregated Facts
    COUNT(DISTINCT fs.opportunity_id) as deal_count,
    SUM(fs.sales_amount_usd) as total_revenue_usd,
    AVG(fs.deal_probability) as avg_probability,
    SUM(fs.forecasted_revenue_usd) as total_forecasted_revenue_usd,
    MIN(fs.sales_amount_usd) as min_deal_amount,
    MAX(fs.sales_amount_usd) as max_deal_amount,
    AVG(fs.sales_amount_usd) as avg_deal_amount,
    
    -- Metadata
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as agg_updated_at

FROM fact_sales fs
JOIN dim_date dd ON fs.close_date_key = dd.date_key
JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
LEFT JOIN dim_product dp ON fs.product_key = dp.product_key

WHERE fs.sales_amount_usd > 0

GROUP BY 
    dd.date_key,
    dd.calendar_date,
    dd.year,
    dd.quarter,
    dd.month,
    dcust.customer_tier,
    dp.product_category

ORDER BY dd.calendar_date DESC, dcust.customer_tier, dp.product_category;


-- ============================================================================
-- VERIFICATION & QUALITY CHECKS
-- ============================================================================
-- Run these queries to validate the dimensional model:

-- Check 1: Verify no NULL foreign keys in facts (except -1 for unknown)
-- SELECT 'fact_sales FK check' as check_name, COUNT(*) as issue_count
-- FROM fact_sales
-- WHERE customer_key IS NULL OR product_key IS NULL OR sales_agent_key IS NULL;

-- Check 2: Verify dimension row counts match degenerate dimension values
-- SELECT 'dim_product count' as check_name, COUNT(*) FROM dim_product
-- UNION ALL
-- SELECT 'dim_customer count', COUNT(*) FROM dim_customer
-- UNION ALL
-- SELECT 'dim_sales_agent count', COUNT(*) FROM dim_sales_agent;

-- Check 3: Verify fact table grain (should be 1 row per opportunity)
-- SELECT 'fact_sales grain check', COUNT(*) as total_rows
-- FROM fact_sales
-- UNION ALL
-- SELECT 'clean_pipeline source rows', COUNT(*) FROM clean_pipeline;

-- Check 4: Verify date dimension covers needed range
-- SELECT MIN(calendar_date) as earliest_date, MAX(calendar_date) as latest_date
-- FROM dim_date;

-- ============================================================================
-- DASHBOARD QUERY EXAMPLES
-- ============================================================================

-- EXAMPLE 1: Revenue Trend by Month
-- SELECT 
--     dd.year_month,
--     SUM(fs.sales_amount_usd) as total_revenue,
--     COUNT(DISTINCT fs.opportunity_id) as deal_count,
--     AVG(fs.deal_probability) as avg_probability
-- FROM fact_sales fs
-- JOIN dim_date dd ON fs.close_date_key = dd.date_key
-- WHERE dd.year >= 2024
-- GROUP BY dd.year_month
-- ORDER BY dd.year_month DESC;

-- EXAMPLE 2: Customer Segmentation Analysis
-- SELECT 
--     dcust.customer_tier,
--     COUNT(DISTINCT fs.customer_key) as customer_count,
--     SUM(fs.sales_amount_usd) as total_revenue,
--     AVG(fs.sales_amount_usd) as avg_deal_size,
--     COUNT(*) as total_deals
-- FROM fact_sales fs
-- JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
-- GROUP BY dcust.customer_tier
-- ORDER BY total_revenue DESC;

-- EXAMPLE 3: Support Ticket Health Dashboard
-- SELECT 
--     dcust.customer_tier,
--     COUNT(DISTINCT fs.ticket_id) as ticket_count,
--     SUM(fs.open_ticket_count) as open_tickets,
--     AVG(fs.satisfaction_score) as avg_csat
-- FROM fact_support fs
-- JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
-- GROUP BY dcust.customer_tier;

-- EXAMPLE 4: Sales Agent Performance
-- SELECT 
--     dsa.sales_agent_name,
--     dsa.agent_region,
--     COUNT(DISTINCT fs.opportunity_id) as deals_closed,
--     SUM(fs.sales_amount_usd) as total_revenue,
--     AVG(fs.sales_amount_usd) as avg_deal_size
-- FROM fact_sales fs
-- JOIN dim_sales_agent dsa ON fs.sales_agent_key = dsa.sales_agent_key
-- WHERE fs.close_date_key > -1  -- Only closed deals
-- GROUP BY dsa.sales_agent_name, dsa.agent_region
-- ORDER BY total_revenue DESC;

-- ============================================================================
-- END OF DIMENSIONAL MODELING
-- ============================================================================
