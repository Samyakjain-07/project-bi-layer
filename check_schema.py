#!/usr/bin/env python
"""Check database views and columns"""

import duckdb

conn = duckdb.connect('project.duckdb', read_only=True)

# Get list of all views
views = conn.execute("SELECT table_name FROM duckdb_tables() WHERE schema_name = 'main' ORDER BY table_name").fetchall()
print('All objects in database:')
for v in views:
    print(f'  - {v[0]}')

# Try to query key views
print('\n=== Checking key views ===')
key_views = [
    'kpi_total_revenue',
    'kpi_revenue_by_product', 
    'kpi_deal_stage_distribution',
    'kpi_top_sales_agents',
    'kpi_customer_top_customers_ltv',
    'kpi_support_open_vs_closed'
]

for view in key_views:
    try:
        result = conn.execute(f'SELECT * FROM {view} LIMIT 1').df()
        cols = result.columns.tolist()
        print(f'✓ {view}')
        print(f'  Columns: {cols}')
    except Exception as e:
        print(f'✗ {view}: {str(e)[:80]}')

conn.close()
