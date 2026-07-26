#!/usr/bin/env python
"""Initialize database with SQL transformations"""

import duckdb
import sys

def main():
    conn = duckdb.connect('project.duckdb')
    
    # Create raw tables from CSV files
    print('Creating raw tables from CSV files...')
    try:
        conn.execute("""
            CREATE OR REPLACE TABLE raw_accounts AS
            SELECT * FROM read_csv_auto('raw/crm/accounts.csv')
        """)
        print('  ✓ raw_accounts')
        
        conn.execute("""
            CREATE OR REPLACE TABLE raw_pipeline AS
            SELECT * FROM read_csv_auto('raw/crm/sales_pipeline.csv')
        """)
        print('  ✓ raw_pipeline')
        
        conn.execute("""
            CREATE OR REPLACE TABLE raw_billing AS
            SELECT * FROM read_csv_auto('raw/billing/billing.csv')
        """)
        print('  ✓ raw_billing')
        
        conn.execute("""
            CREATE OR REPLACE TABLE raw_support AS
            SELECT * FROM read_csv_auto('raw/support/support.csv')
        """)
        print('  ✓ raw_support')
    except Exception as e:
        print(f'  ✗ Error creating raw tables: {e}')
        sys.exit(1)
    
    # Load and execute staging SQL
    print('Executing staging.sql...')
    try:
        with open('sql/staging.sql', 'r') as f:
            staging_sql = f.read()
            for statement in staging_sql.split(';'):
                if statement.strip():
                    conn.execute(statement)
        print('  ✓ Staging layer created')
    except Exception as e:
        print(f'  ✗ Error in staging: {e}')
        sys.exit(1)
    
    # Load and execute analytics SQL
    print('Executing analytics.sql...')
    try:
        with open('sql/analytics.sql', 'r') as f:
            analytics_sql = f.read()
            for statement in analytics_sql.split(';'):
                if statement.strip():
                    conn.execute(statement)
        print('  ✓ Analytics layer created')
    except Exception as e:
        print(f'  ✗ Error in analytics: {e}')
        sys.exit(1)
    
    # Verify (information_schema.tables covers both base tables and views;
    # duckdb_tables() alone omits views and under-reports what actually exists)
    print('\nVerifying tables and views...')
    result = conn.execute(
        "SELECT table_name FROM information_schema.tables "
        "WHERE table_schema = 'main' ORDER BY table_name"
    ).fetchall()
    table_names = [row[0] for row in result]
    print(f'  ✓ Total objects created: {len(table_names)}')

    # Check key tables/views
    key_tables = ['fact_sales', 'fact_support', 'dim_customer_analytics', 'kpi_total_revenue']

    print('\nKey tables:')
    for tbl in key_tables:
        if tbl in table_names:
            print(f'  ✓ {tbl}')
        else:
            print(f'  ✗ {tbl} (MISSING)')
    
    conn.close()
    print('\n✓ Database initialization complete!')

if __name__ == '__main__':
    main()
