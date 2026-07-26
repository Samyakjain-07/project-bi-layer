-- ============================================================================
-- REVENUE ANALYTICS LAYER
-- DuckDB SQL Analytics Layer for Sales Performance Analysis
-- ============================================================================

-- ============================================================================
-- FACT TABLE: fact_sales
-- ============================================================================
-- Purpose: Aggregated sales metrics by account, product, sales agent, and deal stage
-- This fact table consolidates pipeline and billing data for multi-dimensional analysis
-- ============================================================================

CREATE OR REPLACE TABLE fact_sales AS
SELECT
    -- Dimension Keys
    COALESCE(p.account, 'Unknown') AS account,
    COALESCE(p.product, 'Unknown') AS product,
    COALESCE(p.sales_agent, 'Unknown') AS sales_agent,
    COALESCE(p.deal_stage, 'Unknown') AS deal_stage,
    
    -- Revenue Metrics
    COALESCE(SUM(p.close_value), 0) AS total_revenue,
    
    -- Deal Metrics
    COUNT(DISTINCT p.opportunity_id) AS total_deals,
    
    -- Average Metrics
    CASE 
        WHEN COUNT(DISTINCT p.opportunity_id) > 0 
        THEN ROUND(COALESCE(SUM(p.close_value), 0) / COUNT(DISTINCT p.opportunity_id), 2)
        ELSE 0
    END AS avg_deal_size
    
FROM stg_pipeline p
WHERE p.close_value IS NOT NULL 
    AND p.close_value > 0
    AND p.deal_stage IS NOT NULL

GROUP BY
    COALESCE(p.account, 'Unknown'),
    COALESCE(p.product, 'Unknown'),
    COALESCE(p.sales_agent, 'Unknown'),
    COALESCE(p.deal_stage, 'Unknown')

ORDER BY total_revenue DESC;


-- ============================================================================
-- KPI QUERIES
-- ============================================================================

-- KPI 1: Total Revenue Across All Sales
-- Business Logic: Sum of all closed deal values to measure total company revenue
-- ============================================================================

CREATE OR REPLACE VIEW kpi_total_revenue AS
SELECT
    'Total Revenue' AS metric,
    ROUND(SUM(total_revenue), 2) AS revenue_amount
FROM fact_sales;


-- KPI 2: Top Revenue Accounts (by total revenue generated)
-- Business Logic: Identify highest-performing accounts to prioritize relationship investment
-- ============================================================================

CREATE OR REPLACE VIEW kpi_top_revenue_accounts AS
SELECT
    account,
    ROUND(SUM(total_revenue), 2) AS account_revenue,
    SUM(total_deals) AS deal_count,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_value,
    RANK() OVER (ORDER BY SUM(total_revenue) DESC) AS revenue_rank
FROM fact_sales
WHERE account != 'Unknown'
GROUP BY account
ORDER BY account_revenue DESC
LIMIT 20;


-- KPI 3: Top Sales Agents (by revenue generated)
-- Business Logic: Measure individual sales rep performance to identify top performers and coaching opportunities
-- ============================================================================

CREATE OR REPLACE VIEW kpi_top_sales_agents AS
SELECT
    sales_agent,
    ROUND(SUM(total_revenue), 2) AS agent_revenue,
    SUM(total_deals) AS deals_closed,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_value,
    RANK() OVER (ORDER BY SUM(total_revenue) DESC) AS performance_rank
FROM fact_sales
WHERE sales_agent != 'Unknown'
GROUP BY sales_agent
ORDER BY agent_revenue DESC
LIMIT 20;


-- KPI 4: Revenue by Product Category
-- Business Logic: Analyze product mix and revenue contribution to inform product strategy
-- ============================================================================

CREATE OR REPLACE VIEW kpi_revenue_by_product AS
SELECT
    product,
    ROUND(SUM(total_revenue), 2) AS product_revenue,
    SUM(total_deals) AS product_deals,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_size,
    ROUND(
        100 * SUM(total_revenue) / 
        (SELECT SUM(total_revenue) FROM fact_sales WHERE product != 'Unknown'),
        2
    ) AS revenue_percentage,
    RANK() OVER (ORDER BY SUM(total_revenue) DESC) AS product_rank
FROM fact_sales
WHERE product != 'Unknown'
GROUP BY product
ORDER BY product_revenue DESC;


-- KPI 5: Deal Stage Distribution (pipeline health)
-- Business Logic: Understand sales pipeline composition and identify bottlenecks at each stage
-- ============================================================================

CREATE OR REPLACE VIEW kpi_deal_stage_distribution AS
SELECT
    deal_stage,
    SUM(total_deals) AS deal_count,
    ROUND(SUM(total_revenue), 2) AS stage_revenue,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_size,
    ROUND(
        100 * SUM(total_deals) / 
        (SELECT SUM(total_deals) FROM fact_sales WHERE deal_stage != 'Unknown'),
        2
    ) AS percent_of_pipeline,
    ROUND(
        100 * SUM(total_revenue) / 
        (SELECT SUM(total_revenue) FROM fact_sales WHERE deal_stage != 'Unknown'),
        2
    ) AS revenue_contribution
FROM fact_sales
WHERE deal_stage != 'Unknown'
GROUP BY deal_stage
ORDER BY stage_revenue DESC;


-- KPI 6: Average Deal Size (overall and by dimension)
-- Business Logic: Monitor deal quality and identify upsell opportunities or pricing effectiveness
-- ============================================================================

CREATE OR REPLACE VIEW kpi_average_deal_size AS
SELECT
    'Overall Average Deal Size' AS category,
    NULL::VARCHAR AS dimension_value,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_size,
    SUM(total_deals) AS total_deals,
    ROUND(SUM(total_revenue), 2) AS total_revenue

FROM fact_sales

UNION ALL

SELECT
    'By Product' AS category,
    product AS dimension_value,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_size,
    SUM(total_deals) AS total_deals,
    ROUND(SUM(total_revenue), 2) AS total_revenue
FROM fact_sales
WHERE product != 'Unknown'
GROUP BY product

UNION ALL

SELECT
    'By Sales Agent' AS category,
    sales_agent AS dimension_value,
    ROUND(AVG(avg_deal_size), 2) AS avg_deal_size,
    SUM(total_deals) AS total_deals,
    ROUND(SUM(total_revenue), 2) AS total_revenue
FROM fact_sales
WHERE sales_agent != 'Unknown'
GROUP BY sales_agent

ORDER BY category, total_revenue DESC;


-- ============================================================================
-- SUPPORT ANALYTICS LAYER
-- DuckDB SQL Analytics Layer for Customer Support Performance Analysis
-- ============================================================================

-- ============================================================================
-- FACT TABLE: fact_support
-- ============================================================================
-- Purpose: Aggregated support metrics by ticket type, status, and priority
-- Consolidates support ticket data for multi-dimensional analysis
-- Handles quoted column names from source staging table
-- ============================================================================

CREATE OR REPLACE TABLE fact_support AS
SELECT
    -- Dimension Keys
    COALESCE("Ticket Type", 'Unknown') AS ticket_type,
    COALESCE("Ticket Status", 'Unknown') AS ticket_status,
    COALESCE("Ticket Priority", 'Unknown') AS ticket_priority,
    
    -- Ticket Count Metrics
    COUNT(DISTINCT "Ticket ID") AS total_tickets,
    
    -- Status-based Metrics using CASE WHEN logic
    COUNT(DISTINCT CASE 
        WHEN "Ticket Status" = 'Closed' OR "Ticket Status" = 'Resolved'
        THEN "Ticket ID" 
    END) AS resolved_tickets,
    
    COUNT(DISTINCT CASE 
        WHEN "Ticket Status" IN ('Open', 'Pending', 'In Progress')
        THEN "Ticket ID" 
    END) AS open_tickets,
    
    -- Satisfaction Metrics
    COALESCE(
        ROUND(AVG(CAST("Customer Satisfaction Rating" AS DOUBLE)), 2),
        0
    ) AS avg_customer_satisfaction
    
FROM stg_support

GROUP BY
    COALESCE("Ticket Type", 'Unknown'),
    COALESCE("Ticket Status", 'Unknown'),
    COALESCE("Ticket Priority", 'Unknown')

ORDER BY total_tickets DESC;


-- ============================================================================
-- SUPPORT KPI QUERIES
-- ============================================================================

-- KPI 1: Total Support Tickets
-- Business Logic: Overall volume of support requests to measure support workload
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_total_tickets AS
SELECT
    'Total Support Tickets' AS metric,
    SUM(total_tickets)::INTEGER AS ticket_count
FROM fact_support;


-- KPI 2: Open vs Closed Ticket Status Distribution
-- Business Logic: Monitor ticket resolution health and identify backlog issues
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_open_vs_closed AS
SELECT
    ticket_status,
    SUM(total_tickets) AS ticket_count,
    ROUND(
        100 * SUM(total_tickets) / 
        (SELECT SUM(total_tickets) FROM fact_support),
        2
    ) AS percent_of_total,
    CASE 
        WHEN ticket_status IN ('Closed', 'Resolved') THEN 'Closed'
        WHEN ticket_status IN ('Open', 'Pending', 'In Progress') THEN 'Open'
        ELSE 'Other'
    END AS status_category
FROM fact_support
GROUP BY ticket_status
ORDER BY ticket_count DESC;


-- KPI 3: Ticket Priority Distribution
-- Business Logic: Identify urgent issues and resource allocation needs
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_priority_distribution AS
SELECT
    ticket_priority,
    SUM(total_tickets) AS priority_ticket_count,
    ROUND(
        100 * SUM(total_tickets) / 
        (SELECT SUM(total_tickets) FROM fact_support WHERE ticket_priority != 'Unknown'),
        2
    ) AS percent_of_tickets,
    ROUND(AVG(avg_customer_satisfaction), 2) AS avg_satisfaction,
    CASE 
        WHEN ticket_priority = 'Critical' THEN 1
        WHEN ticket_priority = 'High' THEN 2
        WHEN ticket_priority = 'Medium' THEN 3
        WHEN ticket_priority = 'Low' THEN 4
        ELSE 5
    END AS priority_order
FROM fact_support
WHERE ticket_priority != 'Unknown'
GROUP BY ticket_priority
ORDER BY priority_order;


-- KPI 4: Average Customer Satisfaction by Ticket Type
-- Business Logic: Identify support areas with satisfaction issues requiring improvement
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_satisfaction_by_type AS
SELECT
    ticket_type,
    COUNT(DISTINCT ticket_status) AS status_count,
    SUM(total_tickets) AS total_tickets,
    ROUND(AVG(avg_customer_satisfaction), 2) AS avg_satisfaction_rating,
    ROUND(
        SUM(resolved_tickets)::DOUBLE / SUM(total_tickets),
        4
    ) AS resolution_rate,
    RANK() OVER (ORDER BY AVG(avg_customer_satisfaction) DESC) AS satisfaction_rank
FROM fact_support
WHERE ticket_type != 'Unknown'
GROUP BY ticket_type
ORDER BY avg_satisfaction_rating DESC;


-- KPI 5: Most Common Ticket Types (Volume Analysis)
-- Business Logic: Identify high-volume support areas for process improvement and training
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_ticket_types AS
SELECT
    ticket_type,
    SUM(total_tickets) AS ticket_volume,
    ROUND(
        100 * SUM(total_tickets) / 
        (SELECT SUM(total_tickets) FROM fact_support WHERE ticket_type != 'Unknown'),
        2
    ) AS volume_percentage,
    ROUND(AVG(avg_customer_satisfaction), 2) AS avg_satisfaction,
    ROUND(
        SUM(resolved_tickets)::DOUBLE / SUM(total_tickets),
        4
    ) AS resolution_rate,
    RANK() OVER (ORDER BY SUM(total_tickets) DESC) AS volume_rank
FROM fact_support
WHERE ticket_type != 'Unknown'
GROUP BY ticket_type
ORDER BY ticket_volume DESC;


-- KPI 6: Ticket Resolution Rate Analysis
-- Business Logic: Measure support team efficiency and identify bottlenecks
-- ============================================================================

CREATE OR REPLACE VIEW kpi_support_resolution_rate AS
SELECT
    ticket_type,
    ticket_priority,
    SUM(total_tickets) AS total_tickets,
    SUM(resolved_tickets) AS resolved_tickets,
    SUM(open_tickets) AS open_tickets,
    ROUND(
        100 * SUM(resolved_tickets)::DOUBLE / SUM(total_tickets),
        2
    ) AS resolution_rate_percent,
    ROUND(AVG(avg_customer_satisfaction), 2) AS avg_satisfaction,
    CASE 
        WHEN ROUND(100 * SUM(resolved_tickets)::DOUBLE / SUM(total_tickets), 2) >= 90 THEN 'Excellent'
        WHEN ROUND(100 * SUM(resolved_tickets)::DOUBLE / SUM(total_tickets), 2) >= 75 THEN 'Good'
        WHEN ROUND(100 * SUM(resolved_tickets)::DOUBLE / SUM(total_tickets), 2) >= 60 THEN 'Fair'
        ELSE 'Needs Improvement'
    END AS performance_rating
FROM fact_support
WHERE ticket_type != 'Unknown' AND ticket_priority != 'Unknown'
GROUP BY ticket_type, ticket_priority
ORDER BY resolution_rate_percent DESC;


-- ============================================================================
-- CUSTOMER ANALYTICS LAYER
-- DuckDB SQL Analytics Layer for Customer-Level Insights and Executive KPIs
-- ============================================================================

-- ============================================================================
-- DIMENSION TABLE: dim_customer_analytics
-- ============================================================================
-- Purpose: 360-degree customer view with aggregated metrics across revenue, support, and engagement
-- Consolidates data from accounts, pipeline, billing, and support tables
-- Provides foundation for customer segmentation and lifetime value analysis
-- ============================================================================

CREATE OR REPLACE TABLE dim_customer_analytics AS
WITH customer_pipeline AS (
    -- Aggregate pipeline/deal data by account
    SELECT
        account,
        COUNT(DISTINCT opportunity_id) AS pipeline_deals,
        COALESCE(SUM(CASE WHEN deal_stage IN ('Won', 'Closed') THEN close_value ELSE 0 END), 0) AS pipeline_revenue
    FROM stg_pipeline
    WHERE close_value IS NOT NULL AND close_value > 0
    GROUP BY account
),
customer_billing AS (
    -- Aggregate billing transaction data by customer name
    SELECT
        Customer_Name,
        COUNT(DISTINCT order_date) AS purchase_count,
        COALESCE(SUM(CAST(revenue AS DOUBLE)), 0) AS billing_revenue,
        COALESCE(AVG(CAST(revenue AS DOUBLE)), 0) AS avg_order_value,
        MAX(order_date) AS last_purchase_date
    FROM stg_billing
    WHERE Customer_Name IS NOT NULL
    GROUP BY Customer_Name
),
customer_support AS (
    -- Aggregate support data by customer
    SELECT
        "Customer Name",
        COUNT(DISTINCT "Ticket ID") AS support_ticket_count,
        AVG(CAST("Customer Satisfaction Rating" AS DOUBLE)) AS avg_satisfaction_rating
    FROM stg_support
    WHERE "Customer Name" IS NOT NULL
    GROUP BY "Customer Name"
),
account_info AS (
    -- Account/sector information
    SELECT
        account,
        sector,
        year_established,
        employees,
        office_location,
        subsidiary_of
    FROM stg_accounts
)

SELECT
    COALESCE(cp.account, cb.Customer_Name, 'Unknown') AS customer_account,
    COALESCE(ai.sector, 'Unknown') AS customer_segment,
    COALESCE(ai.year_established, 0) AS year_established,
    COALESCE(ai.employees, 0) AS employees,
    COALESCE(ai.office_location, 'Unknown') AS location,
    
    -- Unified Revenue Metrics
    (COALESCE(cp.pipeline_revenue, 0) + COALESCE(cb.billing_revenue, 0)) AS total_customer_revenue,
    COALESCE(cp.pipeline_revenue, 0) AS pipeline_revenue_booked,
    COALESCE(cb.billing_revenue, 0) AS billing_revenue_received,
    
    -- Transaction Metrics
    COALESCE(cp.pipeline_deals, 0) AS total_deals,
    COALESCE(cb.purchase_count, 0) AS purchase_count,
    COALESCE(cb.avg_order_value, 0) AS avg_order_value,
    
    -- Support Metrics
    COALESCE(cs.support_ticket_count, 0) AS total_support_tickets,
    -- NULL (not 0) when the customer never opened a ticket — 0 would read as
    -- "worst possible satisfaction" when it really means "no data"
    cs.avg_satisfaction_rating AS customer_satisfaction_rating,
    
    -- Engagement Status
    CASE 
        WHEN cb.last_purchase_date >= DATE_TRUNC('month', CURRENT_DATE) - INTERVAL '3 months'
        THEN 'Active'
        WHEN cb.last_purchase_date IS NOT NULL
        THEN 'Inactive'
        ELSE 'Prospect'
    END AS customer_status,
    
    -- Customer Lifecycle Stage
    CASE 
        WHEN (COALESCE(cp.pipeline_revenue, 0) + COALESCE(cb.billing_revenue, 0)) > 100000 
        THEN 'Enterprise'
        WHEN (COALESCE(cp.pipeline_revenue, 0) + COALESCE(cb.billing_revenue, 0)) > 50000 
        THEN 'Mid-Market'
        WHEN (COALESCE(cp.pipeline_revenue, 0) + COALESCE(cb.billing_revenue, 0)) > 10000 
        THEN 'SMB'
        ELSE 'Prospect'
    END AS customer_tier

FROM customer_pipeline cp
FULL OUTER JOIN customer_billing cb ON cp.account = cb.Customer_Name
FULL OUTER JOIN customer_support cs ON COALESCE(cp.account, cb.Customer_Name) = cs."Customer Name"
LEFT JOIN account_info ai ON cp.account = ai.account

ORDER BY total_customer_revenue DESC;


-- ============================================================================
-- CUSTOMER KPI QUERIES
-- ============================================================================

-- KPI 1: Total Customer Revenue (ARR - Annual Recurring Revenue Proxy)
-- Business Logic: Aggregate revenue across all customers to measure total addressable market
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_total_revenue AS
SELECT
    'Total Customer Revenue' AS metric,
    ROUND(SUM(total_customer_revenue), 2) AS total_revenue,
    COUNT(DISTINCT customer_account) AS active_customers,
    ROUND(AVG(total_customer_revenue), 2) AS avg_customer_value
FROM dim_customer_analytics
WHERE total_customer_revenue > 0;


-- KPI 2: Monthly Revenue Trend Analysis
-- Business Logic: Track revenue velocity and identify growth/decline patterns
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_monthly_revenue_trend AS
SELECT
    DATE_TRUNC('month', CAST(order_date AS DATE)) AS revenue_month,
    COUNT(DISTINCT Customer_Name) AS customers_transacted,
    COUNT(*) AS transaction_count,
    ROUND(SUM(CAST(revenue AS DOUBLE)), 2) AS monthly_revenue,
    ROUND(AVG(CAST(revenue AS DOUBLE)), 2) AS avg_transaction_value,
    ROUND(
        SUM(CAST(revenue AS DOUBLE)) / COUNT(DISTINCT Customer_Name),
        2
    ) AS revenue_per_customer
FROM stg_billing
WHERE Customer_Name IS NOT NULL AND revenue IS NOT NULL
GROUP BY DATE_TRUNC('month', CAST(order_date AS DATE))
ORDER BY revenue_month DESC;


-- KPI 3: Top Customers by Lifetime Value
-- Business Logic: Identify VIP customers for retention and upsell focus
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_top_customers_ltv AS
SELECT
    customer_account,
    customer_segment,
    customer_tier,
    customer_status,
    ROUND(total_customer_revenue, 2) AS customer_ltv,
    pipeline_revenue_booked,
    billing_revenue_received,
    total_deals,
    purchase_count,
    ROUND(avg_order_value, 2) AS avg_order_value,
    total_support_tickets,
    ROUND(customer_satisfaction_rating, 2) AS satisfaction_rating,
    RANK() OVER (ORDER BY total_customer_revenue DESC) AS customer_rank
FROM dim_customer_analytics
WHERE total_customer_revenue > 0
ORDER BY customer_ltv DESC
LIMIT 50;


-- KPI 4: Customer Lifetime Value (CLV) Segmentation
-- Business Logic: Categorize customers by revenue potential for resource allocation
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_clv_segmentation AS
SELECT
    customer_tier,
    COUNT(DISTINCT customer_account) AS customer_count,
    ROUND(SUM(total_customer_revenue), 2) AS segment_total_revenue,
    ROUND(AVG(total_customer_revenue), 2) AS avg_clv,
    ROUND(MIN(total_customer_revenue), 2) AS min_clv,
    ROUND(MAX(total_customer_revenue), 2) AS max_clv,
    ROUND(
        100 * SUM(total_customer_revenue) / 
        (SELECT SUM(total_customer_revenue) FROM dim_customer_analytics),
        2
    ) AS revenue_contribution_percent,
    ROUND(AVG(customer_satisfaction_rating), 2) AS avg_satisfaction
FROM dim_customer_analytics
WHERE total_customer_revenue > 0
GROUP BY customer_tier
ORDER BY segment_total_revenue DESC;


-- KPI 5: Repeat Customer Analysis (Loyalty Metrics)
-- Business Logic: Measure customer stickiness and identify at-risk customers
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_repeat_customers AS
SELECT
    customer_account,
    customer_segment,
    customer_status,
    purchase_count,
    CASE 
        WHEN purchase_count = 1 THEN 'One-time Buyer'
        WHEN purchase_count BETWEEN 2 AND 5 THEN 'Repeat (2-5x)'
        WHEN purchase_count BETWEEN 6 AND 10 THEN 'Loyal (6-10x)'
        ELSE 'High-frequency (10+x)'
    END AS repeat_customer_category,
    ROUND(total_customer_revenue, 2) AS customer_revenue,
    ROUND(avg_order_value, 2) AS avg_order_value,
    total_support_tickets,
    ROUND(customer_satisfaction_rating, 2) AS satisfaction_rating,
    RANK() OVER (ORDER BY purchase_count DESC) AS repeat_rank
FROM dim_customer_analytics
WHERE purchase_count > 0
ORDER BY purchase_count DESC;


-- KPI 6: Customer Support Engagement Metrics
-- Business Logic: Correlate support engagement with satisfaction and loyalty
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_support_engagement AS
SELECT
    customer_account,
    customer_segment,
    customer_tier,
    total_support_tickets,
    ROUND(customer_satisfaction_rating, 2) AS satisfaction_rating,
    ROUND(total_customer_revenue, 2) AS customer_revenue,
    ROUND(
        CASE 
            WHEN total_support_tickets > 0 
            THEN total_customer_revenue / total_support_tickets 
            ELSE total_customer_revenue 
        END,
        2
    ) AS revenue_per_support_ticket,
    CASE
        -- customer_satisfaction_rating is on the raw 1-5 CSAT scale, not 0-1
        WHEN customer_satisfaction_rating >= 4.5 THEN 'Very Satisfied'
        WHEN customer_satisfaction_rating >= 3.5 THEN 'Satisfied'
        WHEN customer_satisfaction_rating >= 2.5 THEN 'Neutral'
        ELSE 'Dissatisfied'
    END AS satisfaction_level,
    purchase_count,
    RANK() OVER (ORDER BY total_support_tickets DESC) AS support_intensity_rank
FROM dim_customer_analytics
WHERE total_support_tickets > 0
ORDER BY total_support_tickets DESC;


-- KPI 7: Customer Satisfaction Metrics and Health Score
-- Business Logic: Identify at-risk customers and satisfaction drivers
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_satisfaction_metrics AS
SELECT
    customer_segment,
    customer_tier,
    COUNT(DISTINCT customer_account) AS customer_count,
    ROUND(AVG(customer_satisfaction_rating), 2) AS avg_satisfaction_rating,
    ROUND(MIN(customer_satisfaction_rating), 2) AS min_satisfaction,
    ROUND(MAX(customer_satisfaction_rating), 2) AS max_satisfaction,
    ROUND(SUM(total_customer_revenue), 2) AS segment_revenue,
    ROUND(AVG(total_customer_revenue), 2) AS avg_customer_revenue,
    ROUND(
        CASE
            -- customer_satisfaction_rating is on the raw 1-5 CSAT scale, not 0-1
            WHEN AVG(customer_satisfaction_rating) >= 4.5
            THEN 90
            WHEN AVG(customer_satisfaction_rating) >= 3.5
            THEN 75
            WHEN AVG(customer_satisfaction_rating) >= 2.5
            THEN 50
            ELSE 25
        END,
        0
    ) AS health_score,
    CASE
        WHEN AVG(customer_satisfaction_rating) >= 4.5 THEN 'Healthy'
        WHEN AVG(customer_satisfaction_rating) >= 3.5 THEN 'At Risk'
        ELSE 'Critical'
    END AS segment_health
FROM dim_customer_analytics
WHERE total_support_tickets > 0
GROUP BY customer_segment, customer_tier
ORDER BY health_score DESC, segment_revenue DESC;


-- KPI 8: Customer Churn Risk Indicators
-- Business Logic: Identify inactive customers with high support needs
-- ============================================================================

CREATE OR REPLACE VIEW kpi_customer_churn_risk AS
SELECT
    customer_account,
    customer_segment,
    customer_status,
    customer_tier,
    ROUND(total_customer_revenue, 2) AS customer_ltv,
    purchase_count,
    total_support_tickets,
    ROUND(customer_satisfaction_rating, 2) AS satisfaction_rating,
    -- customer_satisfaction_rating is on the raw 1-5 CSAT scale (NULL if the
    -- customer never opened a ticket — treated as "unknown", not "dissatisfied")
    CASE
        WHEN customer_status = 'Inactive' AND customer_satisfaction_rating IS NOT NULL
             AND customer_satisfaction_rating < 3.5
        THEN 'High Risk'
        WHEN customer_status = 'Inactive'
        THEN 'Medium Risk'
        WHEN customer_status = 'Active' AND total_support_tickets > 5
             AND customer_satisfaction_rating IS NOT NULL AND customer_satisfaction_rating < 3.5
        THEN 'High Risk'
        WHEN customer_status = 'Active' AND total_support_tickets > 10
        THEN 'Medium Risk'
        ELSE 'Low Risk'
    END AS churn_risk_level,
    RANK() OVER (ORDER BY total_customer_revenue DESC) AS value_rank
FROM dim_customer_analytics
WHERE total_customer_revenue > 0
ORDER BY
    CASE
        WHEN customer_status = 'Inactive' AND customer_satisfaction_rating IS NOT NULL
             AND customer_satisfaction_rating < 3.5 THEN 1
        WHEN customer_status = 'Inactive' THEN 2
        WHEN customer_status = 'Active' AND total_support_tickets > 5
             AND customer_satisfaction_rating IS NOT NULL AND customer_satisfaction_rating < 3.5 THEN 3
        ELSE 4
    END,
    total_customer_revenue DESC;


-- ============================================================================
-- EXECUTIVE DASHBOARD KPI VIEWS
-- ============================================================================

-- EXECUTIVE KPI 1: Customer Metrics Summary Dashboard
-- Business Logic: C-suite overview of customer portfolio health and growth
-- ============================================================================

CREATE OR REPLACE VIEW kpi_executive_customer_summary AS
SELECT
    'Total Active Customers' AS kpi_name,
    COUNT(DISTINCT customer_account)::VARCHAR AS kpi_value
FROM dim_customer_analytics
WHERE customer_status = 'Active'

UNION ALL

SELECT
    'Total Customers (All)',
    COUNT(DISTINCT customer_account)::VARCHAR
FROM dim_customer_analytics
WHERE total_customer_revenue > 0

UNION ALL

SELECT
    'Total Revenue (LTM)',
    ROUND(SUM(total_customer_revenue), 0)::VARCHAR
FROM dim_customer_analytics

UNION ALL

SELECT
    'Average Customer LTV',
    ROUND(AVG(total_customer_revenue), 0)::VARCHAR
FROM dim_customer_analytics
WHERE total_customer_revenue > 0

UNION ALL

SELECT
    'Enterprise Customers (>$100K LTV)',
    COUNT(DISTINCT customer_account)::VARCHAR
FROM dim_customer_analytics
WHERE customer_tier = 'Enterprise'

UNION ALL

SELECT
    'At-Risk Customers',
    COUNT(DISTINCT customer_account)::VARCHAR
FROM dim_customer_analytics
WHERE customer_status = 'Inactive' AND total_customer_revenue > 0;


-- EXECUTIVE KPI 2: Revenue Quality and Diversification
-- Business Logic: Assess revenue concentration risk and customer portfolio balance
-- ============================================================================

CREATE OR REPLACE VIEW kpi_executive_revenue_quality AS
WITH ranked_customers AS (
    SELECT 
        customer_account,
        total_customer_revenue,
        ROW_NUMBER() OVER (ORDER BY total_customer_revenue DESC) AS customer_rank,
        COUNT(*) OVER () AS total_customer_count
    FROM dim_customer_analytics
    WHERE total_customer_revenue > 0
)
SELECT
    'Top 10% Customers Revenue %' AS metric,
    ROUND(
        100 * SUM(CASE 
            WHEN customer_rank <= CEIL(0.1 * total_customer_count)
            THEN total_customer_revenue ELSE 0 
        END) / SUM(total_customer_revenue),
        2
    )::VARCHAR AS metric_value
FROM ranked_customers

UNION ALL

SELECT
    'Customer Concentration (Top 20%)',
    ROUND(
        100 * SUM(CASE 
            WHEN customer_rank <= CEIL(0.2 * total_customer_count)
            THEN total_customer_revenue ELSE 0 
        END) / SUM(total_customer_revenue),
        2
    )::VARCHAR
FROM ranked_customers;


-- EXECUTIVE KPI 3: Customer Health Scorecard
-- Business Logic: Balanced view of portfolio health across revenue, satisfaction, and engagement
-- ============================================================================

CREATE OR REPLACE VIEW kpi_executive_customer_health AS
-- customer_satisfaction_rating is on the raw 1-5 CSAT scale (NULL if the
-- customer never opened a ticket — excluded from satisfaction-based cuts, not
-- counted as dissatisfied)
SELECT
    COUNT(DISTINCT CASE WHEN customer_satisfaction_rating >= 4.0 THEN customer_account END) AS highly_satisfied_customers,
    COUNT(DISTINCT CASE WHEN customer_status = 'Active' THEN customer_account END) AS active_customers,
    COUNT(DISTINCT CASE WHEN purchase_count > 1 THEN customer_account END) AS repeat_customers,
    ROUND(AVG(customer_satisfaction_rating), 2) AS portfolio_avg_satisfaction,
    ROUND(SUM(total_customer_revenue), 0) AS total_portfolio_revenue,
    ROUND(
        100 * COUNT(DISTINCT CASE WHEN churn_risk = 'High' THEN customer_account END) /
        COUNT(DISTINCT customer_account),
        2
    ) AS percent_high_risk
FROM (
    SELECT
        customer_account,
        customer_satisfaction_rating,
        customer_status,
        purchase_count,
        total_customer_revenue,
        CASE
            WHEN customer_status = 'Inactive' AND customer_satisfaction_rating IS NOT NULL
                 AND customer_satisfaction_rating < 3.5 THEN 'High'
            ELSE 'Other'
        END AS churn_risk
    FROM dim_customer_analytics
    WHERE total_customer_revenue > 0
);


-- ============================================================================
-- SUGGESTED ADVANCED EXECUTIVE KPI EXTENSIONS
-- ============================================================================
-- These KPIs are recommended for implementation on the executive dashboard:
--
-- 1. NET REVENUE RETENTION (NRR)
--    Tracks existing customer expansion and churn
--    SELECT: Prior Period Revenue vs Current Period Revenue by customer
--
-- 2. CUSTOMER ACQUISITION COST (CAC) and PAYBACK PERIOD
--    Efficiency metric for sales/marketing ROI
--    Requires: Sales spend allocation data
--
-- 3. MAGIC NUMBER (Revenue Growth / Sales & Marketing Spend)
--    Measures efficiency of customer acquisition
--    Industry benchmark: > 0.75 is healthy
--
-- 4. RULE OF 40 (Growth Rate + Profit Margin)
--    Balanced growth and profitability metric
--    Target: Score > 40 indicates healthy business
--
-- 5. QUICK RATIO (Quick ARR / Total Expenses)
--    Liquidity-like metric for SaaS
--
-- 6. CUSTOMER EXPANSION/UPSELL VELOCITY
--    Average $ increase per customer year-over-year
--
-- 7. PRODUCT-SPECIFIC REVENUE BY CUSTOMER
--    Product stickiness and feature adoption
--    Requires: Detailed product usage data
--
-- 8. GEOGRAPHIC REVENUE HEATMAP
--    Performance by region to guide expansion
--    Pivot: Location vs Revenue/Satisfaction/Churn
--
-- 9. SECTOR-BASED COMPETITIVE BENCHMARKING
--    Industry vertical performance analysis
--    Identifies best/worst performing sectors
--
-- 10. PREDICTIVE CHURN SCORING
--     ML-ready dataset of churn indicators
--     Features: Support tickets, satisfaction, inactivity, deal size
--


-- ============================================================================
-- REVENUE TREND LAYER
-- Month-over-month revenue trend with window-function growth metrics
-- ============================================================================

-- KPI: Monthly Revenue Trend with MoM Growth
-- Business Logic: Track revenue velocity month over month. Uses LAG() to compare
-- each month against the prior month and a running window SUM() for cumulative
-- revenue, matching the "actuals vs prior period" view execs expect.
-- ============================================================================

CREATE OR REPLACE VIEW kpi_revenue_trend_mom AS
WITH monthly AS (
    SELECT
        DATE_TRUNC('month', CAST(order_date AS DATE)) AS month,
        ROUND(SUM(CAST(revenue AS DOUBLE)), 2) AS revenue,
        COUNT(DISTINCT Customer_Name) AS active_customers
    FROM stg_billing
    WHERE order_date IS NOT NULL AND revenue IS NOT NULL
    GROUP BY 1
)
SELECT
    month,
    STRFTIME(month, '%b %Y') AS month_label,
    revenue,
    active_customers,
    LAG(revenue) OVER (ORDER BY month) AS prior_month_revenue,
    ROUND(
        (revenue - LAG(revenue) OVER (ORDER BY month))
        / NULLIF(LAG(revenue) OVER (ORDER BY month), 0) * 100
    , 2) AS mom_growth_pct,
    ROUND(
        SUM(revenue) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING)
    , 2) AS cumulative_revenue,
    ROUND(revenue / NULLIF(active_customers, 0), 2) AS revenue_per_customer
FROM monthly
ORDER BY month;


-- ============================================================================
-- COHORT RETENTION LAYER
-- ============================================================================

-- KPI: First-Purchase Cohort Retention
-- Business Logic: Group customers into cohorts by the month of their first
-- billing transaction (no CRM signup date is available in this dataset, so
-- first purchase month is used as the cohort anchor), then measure what
-- percentage of each cohort is still transacting N months later.
-- ============================================================================

CREATE OR REPLACE VIEW kpi_cohort_retention AS
WITH customer_first_purchase AS (
    SELECT
        Customer_Name,
        MIN(DATE_TRUNC('month', CAST(order_date AS DATE))) AS cohort_month
    FROM stg_billing
    WHERE Customer_Name IS NOT NULL AND order_date IS NOT NULL
    GROUP BY Customer_Name
),
customer_activity AS (
    SELECT DISTINCT
        Customer_Name,
        DATE_TRUNC('month', CAST(order_date AS DATE)) AS activity_month
    FROM stg_billing
    WHERE Customer_Name IS NOT NULL AND order_date IS NOT NULL
),
cohort_activity AS (
    SELECT
        fp.cohort_month,
        DATE_DIFF('month', fp.cohort_month, a.activity_month) AS month_number,
        COUNT(DISTINCT a.Customer_Name) AS active_customers
    FROM customer_first_purchase fp
    JOIN customer_activity a ON a.Customer_Name = fp.Customer_Name
    GROUP BY 1, 2
),
cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT Customer_Name) AS cohort_size
    FROM customer_first_purchase
    GROUP BY 1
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
-- ============================================================================
