CREATE OR REPLACE TABLE stg_accounts AS
SELECT
    account,
    sector,
    year_established,
    revenue,
    employees,
    office_location,
    subsidiary_of
FROM raw_accounts;


CREATE OR REPLACE TABLE stg_pipeline AS
SELECT
    opportunity_id,
    sales_agent,
    product,
    account,
    deal_stage,
    engage_date,
    close_date,
    close_value
FROM raw_pipeline;

CREATE OR REPLACE TABLE stg_billing AS
SELECT
    CAST(Order_Date AS DATE) AS order_date,
    Customer_Name,
    Product_Category,
    CAST(Total_Sales AS DOUBLE) AS revenue,
    Payment_Method
FROM raw_billing;

CREATE OR REPLACE TABLE stg_support AS
SELECT DISTINCT
    "Ticket ID",
    "Customer Name",
    "Customer Email",
    "Product Purchased",
    "Date of Purchase",
    "Ticket Type",
    "Ticket Status",
    "Ticket Priority",
    "Customer Satisfaction Rating"
FROM raw_support;
