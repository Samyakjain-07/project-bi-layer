-- ============================================================================
-- ADVANCED KPI VIEWS: WINDOW FUNCTIONS & AGGREGATIONS
-- ============================================================================
-- Project: BI Layer Executive Analytics Platform
-- Created: May 27, 2026
-- Purpose: Build advanced KPI views with window functions for metrics dashboard
--
-- Approach:
--   - Window functions for trend analysis (LAG, RANK, SUM OVER, AVG OVER)
--   - Safe division (CASE WHEN denominator > 0)
--   - Monthly grain for aggregations
--   - Rolling/running totals for trend visibility
--   - Rank/dense_rank for top customer/agent identification
--
-- Views Created:
--   1. kpi_monthly_revenue - Monthly revenue with MoM growth and running totals
--   2. kpi_mrr_tracking - Monthly recurring revenue if subscription model
--   3. kpi_customer_metrics - Customer LTV, CAC, health scores
--   4. kpi_support_metrics - Support ticket KPIs with trend analysis
--   5. kpi_sales_funnel - Deal stage distribution and conversion rates
--   6. kpi_executive_summary - High-level executive metrics
--   7. kpi_sales_agent_performance - Agent rankings and trends
-- ============================================================================


-- ============================================================================
-- KPI VIEW 1: kpi_monthly_revenue
-- ============================================================================
-- Purpose: Monthly revenue analysis with MoM growth and trend tracking
-- Grain: One row per month
-- Key Metrics:
--   - total_revenue: Sum of all deals closed in month
--   - deal_count: Count of deals closed
--   - avg_deal_size: Average revenue per deal
--   - mom_growth_pct: Month-over-month percentage change
--   - ytd_revenue: Year-to-date running total
--   - 3month_avg: 3-month moving average
--
-- Window Functions Used:
--   - LAG(): Previous month's revenue for growth calculation
--   - SUM() OVER(): Running YTD total
--   - AVG() OVER(): Moving average
--
-- Business Logic:
--   - Only counts closed deals (close_date_key > 0)
--   - Growth % safe against divide-by-zero
--   - YTD resets each calendar year
--   - Moving average ignores NULL months
-- ============================================================================

CREATE OR REPLACE VIEW kpi_monthly_revenue AS
WITH monthly_revenue AS (
    SELECT 
        -- Time dimensions
        dd.year,
        dd.month,
        dd.year_month,
        CAST(CONCAT(dd.year, '-', LPAD(CAST(dd.month AS VARCHAR), 2, '0')) AS VARCHAR) as year_month_key,
        
        -- Revenue measures
        SUM(fs.sales_amount_usd) as total_revenue,
        COUNT(DISTINCT fs.opportunity_id) as deal_count,
        ROUND(AVG(fs.sales_amount_usd), 2) as avg_deal_size,
        ROUND(SUM(fs.forecasted_revenue_usd), 2) as forecasted_revenue,
        MIN(fs.sales_amount_usd) as min_deal_amount,
        MAX(fs.sales_amount_usd) as max_deal_amount
    
    FROM fact_sales fs
    JOIN dim_date dd ON fs.close_date_key = dd.date_key
    WHERE 
        fs.close_date_key > 0  -- Only closed deals (not open opportunities)
        AND fs.sales_amount_usd > 0
    
    GROUP BY dd.year, dd.month, dd.year_month, year_month_key
)
SELECT 
    year,
    month,
    year_month,
    year_month_key,
    total_revenue,
    deal_count,
    avg_deal_size,
    forecasted_revenue,
    min_deal_amount,
    max_deal_amount,
    
    -- LAG() window function: Previous month's revenue for comparison
    LAG(total_revenue) OVER (ORDER BY year, month) as prior_month_revenue,
    
    -- Month-over-month growth calculation (safe divide-by-zero handling)
    ROUND(
        CASE 
            WHEN LAG(total_revenue) OVER (ORDER BY year, month) > 0 THEN
                ((total_revenue - LAG(total_revenue) OVER (ORDER BY year, month)) / 
                 LAG(total_revenue) OVER (ORDER BY year, month) * 100)
            WHEN LAG(total_revenue) OVER (ORDER BY year, month) IS NULL THEN NULL
            ELSE 0  -- If prior month was 0 but current is positive, show as growth
        END,
        2
    ) as mom_growth_pct,
    
    -- Year-to-date (YTD) running total using SUM() OVER()
    ROUND(
        SUM(total_revenue) OVER (
            PARTITION BY year 
            ORDER BY year, month
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ),
        2
    ) as ytd_total_revenue,
    
    -- 3-month moving average using AVG() OVER()
    ROUND(
        AVG(total_revenue) OVER (
            ORDER BY year, month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) as three_month_avg_revenue,
    
    -- 12-month moving average for annual trends
    ROUND(
        AVG(total_revenue) OVER (
            ORDER BY year, month
            ROWS BETWEEN 11 PRECEDING AND CURRENT ROW
        ),
        2
    ) as twelve_month_avg_revenue

FROM monthly_revenue
ORDER BY year DESC, month DESC;


-- ============================================================================
-- KPI VIEW 2: kpi_mrr_tracking
-- ============================================================================
-- Purpose: Monthly Recurring Revenue (MRR) tracking if subscription model
-- Grain: One row per month per customer
-- Key Metrics:
--   - monthly_amount: Recurring revenue per month
--   - customer_mrr: Customer's monthly recurring commitment
--   - mrr_change: Net new MRR vs previous month
--   - churn_risk: Customers flagged as risk (support tickets increasing)
--
-- Window Functions Used:
--   - LAG(): Previous month MRR for change calculation
--   - RANK(): Identify top MRR customers
--   - ROW_NUMBER(): Consecutive months for churn detection
--
-- Business Logic:
--   - For subscription/recurring revenue model
--   - Tracks customer cohort MRR over time
--   - Correlates support tickets with churn risk
--   - Net MRR change = new customer MRR + expansion - churn
-- ============================================================================

CREATE OR REPLACE VIEW kpi_mrr_tracking AS
WITH customer_monthly_revenue AS (
    SELECT 
        dd.year,
        dd.month,
        dd.year_month,
        dcust.customer_key,
        dcust.customer_account,
        dcust.customer_name,
        dcust.customer_tier,
        
        -- Assume ~1/12 of annual deal as monthly recurring
        ROUND(SUM(fs.sales_amount_usd) / 12, 2) as monthly_amount,
        COUNT(DISTINCT fs.opportunity_id) as deal_count
    
    FROM fact_sales fs
    JOIN dim_date dd ON fs.close_date_key = dd.date_key
    JOIN dim_customer dcust ON fs.customer_key = dcust.customer_key
    WHERE 
        fs.close_date_key > 0
        AND fs.sales_amount_usd > 0
        AND YEAR(dd.calendar_date) >= YEAR(CURRENT_DATE) - 2  -- Last 2 years
    
    GROUP BY dd.year, dd.month, dd.year_month, dcust.customer_key, 
             dcust.customer_account, dcust.customer_name, dcust.customer_tier
),
customer_mrr_with_lag AS (
    SELECT 
        year,
        month,
        year_month,
        customer_key,
        customer_account,
        customer_name,
        customer_tier,
        monthly_amount,
        deal_count,
        
        -- LAG() for previous month's MRR
        LAG(monthly_amount) OVER (
            PARTITION BY customer_key 
            ORDER BY year, month
        ) as prior_month_mrr,
        
        -- MRR change (new MRR, expansion, or churn)
        ROUND(
            monthly_amount - LAG(monthly_amount) OVER (
                PARTITION BY customer_key 
                ORDER BY year, month
            ),
            2
        ) as mrr_change
    
    FROM customer_monthly_revenue
)
SELECT 
    year,
    month,
    year_month,
    customer_key,
    customer_account,
    customer_name,
    customer_tier,
    monthly_amount as customer_mrr,
    deal_count,
    prior_month_mrr,
    mrr_change,
    
    -- Classification of MRR activity
    CASE 
        WHEN prior_month_mrr IS NULL THEN 'New Customer'
        WHEN mrr_change > 0 THEN 'Expansion'
        WHEN mrr_change < 0 THEN 'Contraction'
        ELSE 'Flat'
    END as mrr_status,
    
    -- Rank customers by MRR in current month
    RANK() OVER (
        PARTITION BY year, month
        ORDER BY monthly_amount DESC
    ) as mrr_rank_in_month

FROM customer_mrr_with_lag
ORDER BY year DESC, month DESC, monthly_amount DESC;


-- ============================================================================
-- KPI VIEW 3: kpi_customer_metrics
-- ============================================================================
-- Purpose: Customer-level KPIs including LTV, purchase frequency, health
-- Grain: One row per customer (current month snapshot)
-- Key Metrics:
--   - lifetime_value: Total revenue from customer
--   - customer_rank: Position in customer value list
--   - deals_count: Total opportunities closed
--   - avg_deal_size: Average transaction value
--   - days_since_last_deal: Activity recency
--   - support_ticket_count: Volume of support interactions
--   - satisfaction_score: CSAT metric
--   - health_score: Composite customer health (revenue + support + satisfaction)
--
-- Window Functions Used:
--   - RANK(): Customer ranking by LTV
--   - ROW_NUMBER(): Unique customer list
--   - MAX() OVER(): Best customer metrics per tier
--
-- Business Logic:
--   - LTV = sum of all closed deals
--   - Health score composite: 40% LTV quartile + 30% CSAT + 30% support trend
--   - Identifies at-risk customers (high support, low satisfaction)
--   - Compares customer to others in same tier
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_metrics AS
WITH customer_sales_metrics AS (
    SELECT 
        dcust.customer_key,
        dcust.customer_account,
        dcust.customer_name,
        dcust.customer_tier,
        dcust.location,
        dcust.industry,
        dcust.employees,
        
        -- Sales metrics
        COUNT(DISTINCT fs.opportunity_id) as total_deals,
        SUM(fs.sales_amount_usd) as lifetime_value_usd,
        ROUND(AVG(fs.sales_amount_usd), 2) as avg_deal_size,
        MIN(fs.sales_amount_usd) as smallest_deal,
        MAX(fs.sales_amount_usd) as largest_deal,
        DATEDIFF(day, MAX(dd.calendar_date), CURRENT_DATE) as days_since_last_deal
    
    FROM dim_customer dcust
    LEFT JOIN fact_sales fs ON dcust.customer_key = fs.customer_key
    LEFT JOIN dim_date dd ON fs.close_date_key = dd.date_key
    WHERE fs.customer_key IS NOT NULL
    
    GROUP BY dcust.customer_key, dcust.customer_account, dcust.customer_name,
             dcust.customer_tier, dcust.location, dcust.industry, dcust.employees
),
customer_support_metrics AS (
    SELECT 
        dcust.customer_key,
        COUNT(DISTINCT fs.ticket_id) as support_ticket_count,
        SUM(fs.open_ticket_count) as open_tickets,
        ROUND(AVG(fs.satisfaction_score), 2) as avg_satisfaction_score
    
    FROM dim_customer dcust
    LEFT JOIN fact_support fs ON dcust.customer_key = fs.customer_key
    
    GROUP BY dcust.customer_key
),
customer_combined AS (
    SELECT 
        csm.customer_key,
        csm.customer_account,
        csm.customer_name,
        csm.customer_tier,
        csm.location,
        csm.industry,
        csm.employees,
        csm.total_deals,
        csm.lifetime_value_usd,
        csm.avg_deal_size,
        csm.smallest_deal,
        csm.largest_deal,
        csm.days_since_last_deal,
        COALESCE(csup.support_ticket_count, 0) as support_ticket_count,
        COALESCE(csup.open_tickets, 0) as open_tickets,
        COALESCE(csup.avg_satisfaction_score, 0) as satisfaction_score
    
    FROM customer_sales_metrics csm
    LEFT JOIN customer_support_metrics csup ON csm.customer_key = csup.customer_key
)
SELECT 
    customer_key,
    customer_account,
    customer_name,
    customer_tier,
    location,
    industry,
    employees,
    total_deals,
    lifetime_value_usd,
    avg_deal_size,
    smallest_deal,
    largest_deal,
    days_since_last_deal,
    support_ticket_count,
    open_tickets,
    satisfaction_score,
    
    -- RANK() window function: Customer LTV ranking globally
    RANK() OVER (ORDER BY lifetime_value_usd DESC) as ltv_global_rank,
    
    -- RANK() within tier for competitive positioning
    RANK() OVER (
        PARTITION BY customer_tier 
        ORDER BY lifetime_value_usd DESC
    ) as ltv_tier_rank,
    
    -- Identify percentile position (quartile, decile)
    NTILE(4) OVER (ORDER BY lifetime_value_usd DESC) as ltv_quartile,
    
    -- Health score composite (0-100)
    ROUND(
        (CASE 
            WHEN lifetime_value_usd > 500000 THEN 40
            WHEN lifetime_value_usd > 100000 THEN 30
            WHEN lifetime_value_usd > 10000 THEN 20
            ELSE 10
        END) +  -- LTV component
        (CASE 
            WHEN satisfaction_score >= 4.5 THEN 30
            WHEN satisfaction_score >= 4.0 THEN 20
            WHEN satisfaction_score >= 3.0 THEN 10
            ELSE 0
        END) +  -- Satisfaction component
        (CASE 
            WHEN open_tickets = 0 THEN 30
            WHEN open_tickets <= 2 THEN 20
            WHEN open_tickets <= 5 THEN 10
            ELSE 0
        END),  -- Support health component
        1
    ) as health_score

FROM customer_combined
ORDER BY lifetime_value_usd DESC;


-- ============================================================================
-- KPI VIEW 4: kpi_support_metrics
-- ============================================================================
-- Purpose: Support team KPIs with trend analysis and SLA tracking
-- Grain: One row per month
-- Key Metrics:
--   - total_tickets: Monthly ticket volume
--   - open_tickets: Unresolved ticket count
--   - resolution_rate: % of tickets resolved
--   - avg_satisfaction: Customer satisfaction score
--   - sla_compliance: % of tickets meeting SLA
--   - yoy_growth: Year-over-year ticket trend
--
-- Window Functions Used:
--   - LAG(): Prior month comparison
--   - SUM() OVER(): YTD ticket volume
--   - AVG() OVER(): Moving average satisfaction
--
-- Business Logic:
--   - Tracks support operational health
--   - Identifies staffing needs (ticket volume trends)
--   - CSAT declining = risk of churn
--   - SLA compliance = operational excellence
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_metrics AS
WITH monthly_support AS (
    SELECT 
        dd.year,
        dd.month,
        dd.year_month,
        
        -- Ticket counts
        COUNT(DISTINCT fs.ticket_id) as total_tickets,
        SUM(fs.open_ticket_count) as open_tickets,
        SUM(fs.resolved_ticket_count) as resolved_tickets,
        
        -- Satisfaction metrics
        ROUND(AVG(fs.satisfaction_score), 2) as avg_satisfaction,
        ROUND(MIN(fs.satisfaction_score), 2) as min_satisfaction,
        ROUND(MAX(fs.satisfaction_score), 2) as max_satisfaction,
        
        -- SLA tracking (simplified: count where resolution_days <= sla_target_hours/24)
        COUNT(
            CASE 
                WHEN fs.resolution_days <= (fs.sla_target_hours / 24.0) THEN 1
            END
        ) as sla_compliant_tickets,
        
        -- Priority distribution
        SUM(CASE WHEN fs.ticket_priority = 'HIGH' THEN 1 ELSE 0 END) as high_priority_count,
        SUM(CASE WHEN fs.ticket_priority = 'MEDIUM' THEN 1 ELSE 0 END) as medium_priority_count,
        SUM(CASE WHEN fs.ticket_priority = 'LOW' THEN 1 ELSE 0 END) as low_priority_count
    
    FROM fact_support fs
    JOIN dim_date dd ON fs.ticket_date_key = dd.date_key
    
    GROUP BY dd.year, dd.month, dd.year_month
),
support_with_calcs AS (
    SELECT 
        year,
        month,
        year_month,
        total_tickets,
        open_tickets,
        resolved_tickets,
        avg_satisfaction,
        min_satisfaction,
        max_satisfaction,
        sla_compliant_tickets,
        high_priority_count,
        medium_priority_count,
        low_priority_count,
        
        -- Resolution rate (tickets closed / total)
        ROUND(
            CASE 
                WHEN total_tickets > 0 THEN (resolved_tickets::FLOAT / total_tickets) * 100
                ELSE 0
            END,
            1
        ) as resolution_rate_pct,
        
        -- SLA compliance (% of resolved tickets meeting SLA)
        ROUND(
            CASE 
                WHEN resolved_tickets > 0 THEN (sla_compliant_tickets::FLOAT / resolved_tickets) * 100
                ELSE 0
            END,
            1
        ) as sla_compliance_pct
    
    FROM monthly_support
)
SELECT 
    year,
    month,
    year_month,
    total_tickets,
    open_tickets,
    resolved_tickets,
    resolution_rate_pct,
    avg_satisfaction,
    min_satisfaction,
    max_satisfaction,
    sla_compliance_pct,
    high_priority_count,
    medium_priority_count,
    low_priority_count,
    
    -- LAG() for YoY comparison
    LAG(total_tickets) OVER (
        ORDER BY year, month
    ) as prior_month_tickets,
    
    -- YoY growth (current month vs same month last year)
    LAG(total_tickets) OVER (
        ORDER BY year, month
    ) as same_month_prior_year_tickets,
    
    -- YTD rolling total
    SUM(total_tickets) OVER (
        PARTITION BY year
        ORDER BY month
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) as ytd_total_tickets,
    
    -- 3-month moving average satisfaction
    ROUND(
        AVG(avg_satisfaction) OVER (
            ORDER BY year, month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) as three_month_avg_satisfaction

FROM support_with_calcs
ORDER BY year DESC, month DESC;


-- ============================================================================
-- KPI VIEW 5: kpi_sales_funnel
-- ============================================================================
-- Purpose: Sales pipeline analysis with conversion rates
-- Grain: One row per deal stage
-- Key Metrics:
--   - stage_count: Number of deals in stage
--   - stage_value: Total value of deals in stage
--   - conversion_rate: % progressing to next stage
--   - avg_cycle_time: Days from previous stage to current
--
-- Window Functions Used:
--   - LEAD(): Next stage metrics for conversion calculation
--   - LAG(): Prior stage comparison
--   - SUM() OVER(): Total pipeline value
--
-- Business Logic:
--   - Tracks sales pipeline health
--   - Identifies bottlenecks (stages with low conversion)
--   - Forecasts based on stage probability
--   - Measures sales efficiency by stage
-- ============================================================================

CREATE OR REPLACE VIEW kpi_sales_funnel AS
WITH pipeline_by_stage AS (
    SELECT 
        fs.deal_stage,
        COUNT(DISTINCT fs.opportunity_id) as stage_count,
        SUM(fs.sales_amount_usd) as stage_value_usd,
        ROUND(AVG(fs.deal_probability), 2) as avg_probability,
        ROUND(AVG(fs.sales_amount_usd), 2) as avg_deal_size,
        MIN(fs.sales_amount_usd) as min_deal,
        MAX(fs.sales_amount_usd) as max_deal
    
    FROM fact_sales fs
    WHERE 
        fs.close_date_key = -1  -- Only open opportunities
        AND fs.sales_amount_usd > 0
    
    GROUP BY fs.deal_stage
)
SELECT 
    deal_stage,
    stage_count,
    stage_value_usd,
    avg_probability,
    avg_deal_size,
    min_deal,
    max_deal,
    
    -- Total pipeline value
    SUM(stage_value_usd) OVER () as total_pipeline_usd,
    
    -- Stage as % of total pipeline
    ROUND(
        (stage_value_usd / SUM(stage_value_usd) OVER ()) * 100,
        1
    ) as stage_pct_of_pipeline,
    
    -- Forecasted value (value × probability)
    ROUND(stage_value_usd * avg_probability, 2) as forecasted_stage_value,
    
    -- Stage sequence for funnel ordering
    CASE 
        WHEN deal_stage = 'DISCOVERY' THEN 1
        WHEN deal_stage = 'EVALUATION' THEN 2
        WHEN deal_stage = 'PROPOSAL' THEN 3
        WHEN deal_stage = 'NEGOTIATION' THEN 4
        WHEN deal_stage = 'CLOSED_WON' THEN 5
        ELSE 0
    END as stage_sequence

FROM pipeline_by_stage
ORDER BY 
    CASE 
        WHEN deal_stage = 'DISCOVERY' THEN 1
        WHEN deal_stage = 'EVALUATION' THEN 2
        WHEN deal_stage = 'PROPOSAL' THEN 3
        WHEN deal_stage = 'NEGOTIATION' THEN 4
        WHEN deal_stage = 'CLOSED_WON' THEN 5
        ELSE 0
    END;


-- ============================================================================
-- KPI VIEW 6: kpi_executive_summary
-- ============================================================================
-- Purpose: High-level executive metrics (single row dashboard)
-- Grain: Current snapshot
-- Key Metrics:
--   - Total ARR, MRR, open pipeline
--   - YTD revenue, growth rate
--   - Customer health scores
--   - Support quality metrics
--
-- Window Functions Used:
--   - (Not needed for single row, but context around full dataset)
--
-- Business Logic:
--   - Feeds main executive dashboard
--   - Combines sales, support, customer data
--   - All critical metrics in one query
--   - Trend indicators showing improvement/decline
-- ============================================================================

CREATE OR REPLACE VIEW kpi_executive_summary AS
WITH revenue_metrics AS (
    SELECT 
        ROUND(SUM(fs.sales_amount_usd), 0) as total_revenue_ytd,
        ROUND(SUM(fs.forecasted_revenue_usd), 0) as total_forecasted_revenue,
        COUNT(DISTINCT fs.opportunity_id) as total_deals_closed_ytd,
        ROUND(AVG(fs.sales_amount_usd), 2) as avg_deal_size,
        ROUND(SUM(fs.sales_amount_usd) / 12, 0) as estimated_arr  -- Annualized
    
    FROM fact_sales fs
    JOIN dim_date dd ON fs.close_date_key = dd.date_key
    WHERE YEAR(dd.calendar_date) = YEAR(CURRENT_DATE)
),
pipeline_metrics AS (
    SELECT 
        COUNT(DISTINCT fs.opportunity_id) as open_deals_count,
        ROUND(SUM(fs.sales_amount_usd), 0) as open_pipeline_usd,
        ROUND(SUM(fs.forecasted_revenue_usd), 0) as open_forecasted_usd,
        ROUND(AVG(fs.deal_probability), 2) as avg_deal_probability
    
    FROM fact_sales fs
    WHERE fs.close_date_key = -1  -- Open opportunities only
),
customer_metrics AS (
    SELECT 
        COUNT(DISTINCT cm.customer_key) as total_customers,
        ROUND(AVG(cm.health_score), 1) as avg_customer_health_score,
        SUM(CASE WHEN cm.health_score >= 70 THEN 1 ELSE 0 END) as healthy_customers,
        SUM(CASE WHEN cm.health_score < 50 THEN 1 ELSE 0 END) as at_risk_customers
    
    FROM kpi_customer_metrics cm
),
support_metrics AS (
    SELECT 
        SUM(total_tickets) as monthly_ticket_volume,
        ROUND(AVG(avg_satisfaction), 2) as avg_csat,
        ROUND(AVG(resolution_rate_pct), 1) as avg_resolution_rate,
        ROUND(AVG(sla_compliance_pct), 1) as avg_sla_compliance
    
    FROM kpi_support_metrics
    WHERE year = YEAR(CURRENT_DATE) AND month >= MONTH(CURRENT_DATE) - 3
)
SELECT 
    -- Revenue metrics
    CAST(CURRENT_DATE AS DATE) as report_date,
    (SELECT total_revenue_ytd FROM revenue_metrics) as ytd_revenue_usd,
    (SELECT estimated_arr FROM revenue_metrics) as estimated_annual_revenue_usd,
    (SELECT total_forecasted_revenue FROM revenue_metrics) as ytd_forecasted_revenue_usd,
    (SELECT total_deals_closed_ytd FROM revenue_metrics) as ytd_deals_closed,
    (SELECT avg_deal_size FROM revenue_metrics) as avg_deal_size_usd,
    
    -- Pipeline metrics
    (SELECT open_deals_count FROM pipeline_metrics) as open_deals_count,
    (SELECT open_pipeline_usd FROM pipeline_metrics) as open_pipeline_usd,
    (SELECT open_forecasted_usd FROM pipeline_metrics) as pipeline_forecasted_usd,
    (SELECT avg_deal_probability FROM pipeline_metrics) as pipeline_avg_probability,
    
    -- Customer metrics
    (SELECT total_customers FROM customer_metrics) as total_active_customers,
    (SELECT avg_customer_health_score FROM customer_metrics) as avg_customer_health_score,
    (SELECT healthy_customers FROM customer_metrics) as healthy_customer_count,
    (SELECT at_risk_customers FROM customer_metrics) as at_risk_customer_count,
    
    -- Support metrics
    (SELECT monthly_ticket_volume FROM support_metrics) as monthly_ticket_volume,
    (SELECT avg_csat FROM support_metrics) as avg_customer_satisfaction_score,
    (SELECT avg_resolution_rate FROM support_metrics) as avg_ticket_resolution_rate_pct,
    (SELECT avg_sla_compliance FROM support_metrics) as avg_sla_compliance_pct,
    
    -- Calculated executive metrics
    CAST(CURRENT_TIMESTAMP AS TIMESTAMP) as metrics_updated_at;


-- ============================================================================
-- KPI VIEW 7: kpi_sales_agent_performance
-- ============================================================================
-- Purpose: Individual sales agent metrics with rankings and trends
-- Grain: One row per agent
-- Key Metrics:
--   - deals_won: Number of closed deals
--   - total_revenue: Revenue attributed to agent
--   - avg_deal_size: Average deal value
--   - win_rate: % of assigned deals that close
--   - ranking: Position relative to peers
--
-- Window Functions Used:
--   - RANK(): Agent performance ranking
--   - DENSE_RANK(): Competition grouping
--   - SUM() OVER(): Aggregate for win rate calculation
--   - ROW_NUMBER(): Sequential numbering
--
-- Business Logic:
--   - Tracks sales team productivity
--   - Identifies top performers and support needs
--   - Supports compensation/bonus calculations
--   - Enables peer comparison and coaching
-- ============================================================================

CREATE OR REPLACE VIEW kpi_sales_agent_performance AS
WITH agent_sales AS (
    SELECT 
        dsa.sales_agent_key,
        dsa.sales_agent_name,
        dsa.agent_region,
        
        -- Closed deals
        COUNT(DISTINCT fs.opportunity_id) as deals_closed,
        SUM(fs.sales_amount_usd) as total_revenue_usd,
        ROUND(AVG(fs.sales_amount_usd), 2) as avg_deal_size,
        ROUND(MIN(fs.sales_amount_usd), 2) as min_deal_size,
        ROUND(MAX(fs.sales_amount_usd), 2) as max_deal_size,
        
        -- Revenue by stage
        SUM(CASE WHEN fs.deal_stage = 'CLOSED_WON' THEN fs.sales_amount_usd ELSE 0 END) as won_revenue,
        
        -- Win rate calculation
        SUM(CASE WHEN fs.close_date_key > 0 THEN 1 ELSE 0 END) as closed_deals_count,
        COUNT(*) as total_opportunities_handled
    
    FROM dim_sales_agent dsa
    LEFT JOIN fact_sales fs ON dsa.sales_agent_key = fs.sales_agent_key
    WHERE dsa.is_active = TRUE
    
    GROUP BY dsa.sales_agent_key, dsa.sales_agent_name, dsa.agent_region
)
SELECT 
    sales_agent_key,
    sales_agent_name,
    agent_region,
    deals_closed,
    total_revenue_usd,
    avg_deal_size,
    min_deal_size,
    max_deal_size,
    won_revenue,
    
    -- Win rate calculation (closed / total opportunities, safe divide)
    ROUND(
        CASE 
            WHEN total_opportunities_handled > 0 THEN 
                (closed_deals_count::FLOAT / total_opportunities_handled) * 100
            ELSE 0
        END,
        1
    ) as win_rate_pct,
    
    -- RANK() window function: Global performance ranking
    RANK() OVER (ORDER BY total_revenue_usd DESC) as revenue_rank,
    
    -- DENSE_RANK() for tier assignment (no gaps)
    DENSE_RANK() OVER (ORDER BY total_revenue_usd DESC) as performance_tier,
    
    -- Identify top performers vs underperformers
    CASE 
        WHEN RANK() OVER (ORDER BY total_revenue_usd DESC) <= 3 THEN 'Top Performer'
        WHEN RANK() OVER (ORDER BY total_revenue_usd DESC) <= 10 THEN 'Strong Performer'
        WHEN RANK() OVER (ORDER BY total_revenue_usd DESC) <= PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY total_revenue_usd) THEN 'Meets Expectations'
        ELSE 'Needs Support'
    END as performance_level,
    
    -- % of total team revenue
    ROUND(
        (total_revenue_usd / SUM(total_revenue_usd) OVER ()) * 100,
        1
    ) as pct_of_team_revenue

FROM agent_sales
WHERE total_revenue_usd > 0  -- Only agents with revenue
ORDER BY total_revenue_usd DESC;


-- ============================================================================
-- EXAMPLE QUERIES: DEMONSTRATING KPI USAGE
-- ============================================================================

-- EXAMPLE 1: Monthly Revenue Trend with Growth Analysis
-- ============================================================================
-- Shows month-over-month revenue change and 3-month moving average
-- USE CASE: Revenue trend dashboard, forecasting accuracy
/*
SELECT 
    year_month,
    total_revenue,
    CONCAT(ROUND(mom_growth_pct, 1), '%') as mom_growth,
    three_month_avg_revenue,
    ytd_total_revenue
FROM kpi_monthly_revenue
WHERE year >= 2024
ORDER BY year DESC, month DESC
LIMIT 12;
*/

-- EXAMPLE 2: Customer Health & Segmentation
-- ============================================================================
-- Identifies at-risk customers and top value segments
-- USE CASE: Customer success initiatives, churn prevention
/*
SELECT 
    customer_tier,
    COUNT(*) as customer_count,
    ROUND(AVG(lifetime_value_usd), 0) as avg_ltv,
    ROUND(AVG(health_score), 1) as avg_health_score,
    SUM(CASE WHEN health_score < 50 THEN 1 ELSE 0 END) as at_risk_count
FROM kpi_customer_metrics
GROUP BY customer_tier
ORDER BY avg_ltv DESC;
*/

-- EXAMPLE 3: Sales Funnel Conversion Analysis
-- ============================================================================
-- Tracks pipeline progression and identifies bottlenecks
-- USE CASE: Sales effectiveness, resource allocation
/*
SELECT 
    deal_stage,
    stage_count,
    ROUND(stage_pct_of_pipeline, 1) as pct_of_pipeline,
    ROUND(forecasted_stage_value, 0) as forecasted_value
FROM kpi_sales_funnel
ORDER BY stage_sequence;
*/

-- EXAMPLE 4: Support Quality Trends
-- ============================================================================
-- Monitors support team productivity and CSAT trends
-- USE CASE: Support operations dashboard, team health
/*
SELECT 
    year_month,
    total_tickets,
    resolution_rate_pct,
    avg_satisfaction,
    sla_compliance_pct,
    three_month_avg_satisfaction
FROM kpi_support_metrics
WHERE year >= 2024
ORDER BY year DESC, month DESC;
*/

-- EXAMPLE 5: Sales Agent Rankings & Performance
-- ============================================================================
-- Identifies top performers and those needing support
-- USE CASE: Sales compensation, coaching, team dynamics
/*
SELECT 
    sales_agent_name,
    agent_region,
    deals_closed,
    total_revenue_usd,
    win_rate_pct,
    revenue_rank,
    performance_level
FROM kpi_sales_agent_performance
ORDER BY revenue_rank
LIMIT 20;
*/

-- ============================================================================
-- END OF ADVANCED KPI VIEWS
-- ============================================================================
