"""
BI Layer Dashboard - Executive Intelligence Platform (Refactored)
Professional Streamlit Dashboard for Revenue, Sales, Customer, and Support Analytics
Built on DuckDB Analytics Layer with Pandas and Plotly

DEPLOYMENT NOTES:
- This app expects project.duckdb in the parent directory or specified by DB_PATH
- All queries are read-only (safe for cloud deployment)
- Requires Python 3.10+ and packages in requirements.txt
- For Streamlit Cloud: Add project.duckdb to .gitignore or use external data source
"""

import streamlit as st
import duckdb
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
from plotly.subplots import make_subplots
from datetime import datetime, timedelta
import warnings
import os
from pathlib import Path

warnings.filterwarnings('ignore')

# ============================================================================
# PAGE CONFIGURATION
# ============================================================================

st.set_page_config(
    page_title="BI Layer Executive Dashboard",
    page_icon="📊",
    layout="wide",
    initial_sidebar_state="expanded"
)

# Custom styling
st.markdown("""
    <style>
    .metric-card {
        background-color: #f0f2f6;
        padding: 20px;
        border-radius: 8px;
        border-left: 4px solid #1f77b4;
    }
    .header-title {
        color: #0a0e27;
        font-size: 32px;
        font-weight: bold;
        margin-bottom: 10px;
    }
    .header-subtitle {
        color: #6c757d;
        font-size: 16px;
        margin-bottom: 20px;
    }
    .section-header {
        color: #0a0e27;
        font-size: 22px;
        font-weight: bold;
        margin-top: 30px;
        margin-bottom: 20px;
        border-bottom: 3px solid #1f77b4;
        padding-bottom: 10px;
    }
    .insight-box {
        background-color: #e7f3ff;
        border-left: 4px solid #0066cc;
        padding: 15px;
        border-radius: 4px;
        margin-bottom: 15px;
    }
    .kpi-card {
        background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
        color: white;
        padding: 20px;
        border-radius: 8px;
        text-align: center;
        margin-bottom: 10px;
    }
    .stMetricValue {
        font-size: 28px;
    }
    </style>
""", unsafe_allow_html=True)

# ============================================================================
# DATABASE CONNECTION WITH CACHING
# ============================================================================

@st.cache_resource
def get_database_path():
    """Get database path - relative to project root"""
    # Try multiple path strategies for different deployment environments
    
    # Strategy 1: Check environment variable (Streamlit Cloud)
    if 'DB_PATH' in os.environ:
        return os.environ['DB_PATH']
    
    # Strategy 2: Relative path from app.py location (dashboard/app.py)
    app_dir = Path(__file__).parent  # dashboard/
    project_root = app_dir.parent     # project root
    db_path = project_root / 'project.duckdb'
    
    if db_path.exists():
        return str(db_path)
    
    # Strategy 3: Current working directory (fallback)
    local_db = Path.cwd() / 'project.duckdb'
    if local_db.exists():
        return str(local_db)
    
    # Strategy 4: Return default (will fail with helpful error)
    return 'project.duckdb'

@st.cache_resource
def get_duckdb_connection():
    """Establish and cache DuckDB connection (read-only)"""
    try:
        db_path = get_database_path()
        
        # Verify database file exists
        if not Path(db_path).exists():
            st.error(f"❌ Database not found at {db_path}")
            st.error("""
            **Deployment Setup Required:**
            - Ensure project.duckdb is in the project root directory
            - For Streamlit Cloud: Set DB_PATH environment variable to your database location
            - See deployment guide in docs/STREAMLIT_DEPLOYMENT.md
            """)
            st.stop()
        
        conn = duckdb.connect(db_path, read_only=True)
        
        # Test connection with simple query
        try:
            conn.execute("SELECT 1").fetchall()
        except Exception as test_error:
            st.error(f"❌ Database connection test failed: {str(test_error)}")
            st.stop()
        
        return conn
        
    except Exception as e:
        st.error(f"❌ Database connection error: {str(e)}")
        st.error("""
        **Troubleshooting:**
        - Verify project.duckdb exists and is readable
        - Check database file permissions
        - Ensure DuckDB version matches requirements.txt (>=1.5.2)
        """)
        st.stop()


# ============================================================================
# DATA LOADING FUNCTIONS WITH CACHING
# ============================================================================

@st.cache_data(ttl=300)
def execute_query(query: str):
    """Execute query and cache results (query string only — never pass conn to cache_data)."""
    try:
        conn = get_duckdb_connection()
        return conn.execute(query).df()
    except Exception as e:
        st.warning(f"Query execution error: {str(e)}")
        return pd.DataFrame()


def run_user_query(query: str) -> pd.DataFrame:
    """Run ad-hoc SQL without caching (SQL explorer)."""
    conn = get_duckdb_connection()
    return conn.execute(query).df()

# ============================================================================
# KPI CALCULATION FUNCTIONS
# ============================================================================

def get_executive_kpis(conn):
    """Get core executive KPIs from analytics layer"""
    kpis = {
        'total_revenue': 0,
        'active_customers': 0,
        'avg_deal_size': 0,
        'avg_satisfaction': 0,
        'total_tickets': 0,
        'churn_rate': 0,
        'revenue_mom_growth_pct': None
    }

    try:
        # Total Revenue (from fact_sales aggregated table)
        revenue_query = """
        SELECT COALESCE(SUM(total_revenue), 0) as value
        FROM fact_sales
        WHERE deal_stage = 'Won'
        """
        result = conn.execute(revenue_query).fetchall()
        kpis['total_revenue'] = result[0][0] if result else 0
        
        # Active Customers (unique accounts with closed deals)
        customers_query = """
        SELECT COALESCE(COUNT(DISTINCT account), 0) as value
        FROM fact_sales
        WHERE deal_stage = 'Won' AND account != 'Unknown'
        """
        result = conn.execute(customers_query).fetchall()
        kpis['active_customers'] = int(result[0][0]) if result else 0
        
        # Average Deal Size (pre-calculated in fact_sales)
        deal_query = """
        SELECT COALESCE(AVG(avg_deal_size), 0) as value
        FROM fact_sales
        WHERE deal_stage = 'Won' AND avg_deal_size > 0
        """
        result = conn.execute(deal_query).fetchall()
        kpis['avg_deal_size'] = result[0][0] if result else 0
        
        # Average Satisfaction (from fact_support KPI view)
        satisfaction_query = """
        SELECT COALESCE(AVG(avg_customer_satisfaction), 0) as value
        FROM fact_support
        WHERE avg_customer_satisfaction > 0
        """
        result = conn.execute(satisfaction_query).fetchall()
        kpis['avg_satisfaction'] = result[0][0] if result else 0
        
        # Total Support Tickets
        tickets_query = """
        SELECT COALESCE(SUM(total_tickets), 0) as value
        FROM fact_support
        """
        result = conn.execute(tickets_query).fetchall()
        kpis['total_tickets'] = int(result[0][0]) if result else 0
        
        # Churn Rate — share of revenue-generating customers classified High/Medium
        # Risk by kpi_customer_churn_risk (inactive or low-satisfaction + high ticket volume)
        churn_query = """
        SELECT
            COALESCE(COUNT(CASE WHEN churn_risk_level IN ('High Risk', 'Medium Risk') THEN 1 END), 0) AS at_risk,
            COALESCE(COUNT(*), 0) AS total
        FROM kpi_customer_churn_risk
        """
        result = conn.execute(churn_query).fetchall()
        at_risk, total = (result[0][0], result[0][1]) if result else (0, 0)
        kpis['churn_rate'] = (at_risk / total) if total > 0 else 0

        # Revenue MoM growth — latest month from the real revenue trend view
        mom_query = """
        SELECT mom_growth_pct
        FROM kpi_revenue_trend_mom
        ORDER BY month DESC
        LIMIT 1
        """
        result = conn.execute(mom_query).fetchall()
        kpis['revenue_mom_growth_pct'] = result[0][0] if result and result[0][0] is not None else None

    except Exception as e:
        st.error(f"❌ Error calculating KPIs: {str(e)}")
    
    return kpis


# ============================================================================
# CHART CREATION FUNCTIONS
# ============================================================================

def create_monthly_revenue_chart(conn, date_cutoff=None):
    """Create monthly revenue trend (actuals vs prior month) with MoM growth annotations"""
    try:
        query = "SELECT * FROM kpi_revenue_trend_mom"
        if date_cutoff:
            query += f" WHERE month >= DATE '{date_cutoff}'"
        query += " ORDER BY month"

        df = execute_query(query)

        if not df.empty:
            fig = go.Figure()
            fig.add_trace(go.Scatter(
                x=df['month_label'], y=df['revenue'],
                mode='lines+markers+text',
                name='Revenue',
                line=dict(color='#1f77b4', width=3),
                text=[f"{v:+.1f}%" if pd.notna(v) else "" for v in df['mom_growth_pct']],
                textposition='top center'
            ))
            fig.add_trace(go.Scatter(
                x=df['month_label'], y=df['prior_month_revenue'],
                mode='lines',
                name='Prior Month',
                line=dict(color='#999999', width=2, dash='dash')
            ))
            fig.update_layout(
                title="Monthly Revenue — Actuals vs Prior Month",
                xaxis_title="Month", yaxis_title="Revenue ($)",
                height=400,
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                hovermode='x unified'
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating revenue chart: {str(e)}")
        return None

def create_revenue_by_tier_chart(conn):
    """Create revenue by customer tier - using aggregated fact_sales"""
    try:
        query = """
        SELECT 
            account as customer,
            total_revenue,
            total_deals,
            avg_deal_size
        FROM fact_sales
        WHERE deal_stage = 'Won' AND account != 'Unknown'
        ORDER BY total_revenue DESC
        LIMIT 10
        """
        
        df = execute_query(query)
        
        if not df.empty:
            fig = px.bar(
                df,
                x='customer',
                y='total_revenue',
                title='Top Customers by Revenue',
                labels={'customer': 'Customer', 'total_revenue': 'Revenue ($)'},
                color='total_revenue',
                color_continuous_scale='Blues',
                hover_data={'total_deals': True, 'avg_deal_size': ':.0f'},
                height=400
            )
            fig.update_layout(
                hovermode='x unified',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating tier chart: {str(e)}")
        return None

def create_revenue_by_product_chart(conn, product_filter=None):
    """Create revenue by product category"""
    try:
        query = """
        SELECT
            product,
            SUM(total_revenue) as product_revenue,
            SUM(total_deals) as deal_count,
            AVG(avg_deal_size) as avg_deal_size
        FROM fact_sales
        WHERE deal_stage = 'Won' AND product != 'Unknown'
        """
        if product_filter:
            in_list = ", ".join(f"'{p}'" for p in product_filter)
            query += f" AND product IN ({in_list})"
        query += " GROUP BY product ORDER BY product_revenue DESC LIMIT 10"

        df = execute_query(query)
        
        if not df.empty:
            fig = px.bar(
                df.sort_values('product_revenue'),
                x='product_revenue',
                y='product',
                orientation='h',
                title='Top Product Categories by Revenue',
                labels={'product': 'Product', 'product_revenue': 'Revenue ($)'},
                color='product_revenue',
                color_continuous_scale='Greens',
                height=400
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating product chart: {str(e)}")
        return None

def create_customer_ltv_chart(conn, segment_filter=None):
    """Create top customers by lifetime value (dim_customer_analytics — combines pipeline + billing revenue)"""
    try:
        query = """
        SELECT
            customer_account as customer_name,
            total_deals as deal_count,
            total_customer_revenue as customer_ltv
        FROM dim_customer_analytics
        WHERE total_customer_revenue > 0
        """
        if segment_filter:
            in_list = ", ".join(f"'{s}'" for s in segment_filter)
            query += f" AND customer_tier IN ({in_list})"
        query += " ORDER BY customer_ltv DESC LIMIT 10"

        df = execute_query(query)

        if not df.empty:
            fig = px.bar(
                df.sort_values('customer_ltv'),
                x='customer_ltv',
                y='customer_name',
                orientation='h',
                title='Top 10 Customers by Lifetime Value',
                labels={'customer_name': 'Customer', 'customer_ltv': 'LTV ($)', 'deal_count': 'Deals'},
                color='customer_ltv',
                color_continuous_scale='Viridis',
                hover_data={'deal_count': True},
                height=400
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating LTV chart: {str(e)}")
        return None

def create_customer_segmentation_pie(conn, segment_filter=None):
    """Create customer segmentation by tier (dim_customer_analytics)"""
    try:
        query = """
        SELECT
            customer_tier AS segment,
            COUNT(DISTINCT customer_account) AS customer_count
        FROM dim_customer_analytics
        WHERE total_customer_revenue > 0
        """
        if segment_filter:
            in_list = ", ".join(f"'{s}'" for s in segment_filter)
            query += f" AND customer_tier IN ({in_list})"
        query += " GROUP BY customer_tier"

        df = execute_query(query)

        if not df.empty:
            fig = px.pie(
                df,
                values='customer_count',
                names='segment',
                title='Customer Segmentation by Tier',
                hole=0.3,
                height=400,
                color_discrete_sequence=['#1f77b4', '#ff7f0e', '#2ca02c', '#d62728']
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating segmentation chart: {str(e)}")
        return None

def create_support_status_chart(conn, priority_filter=None):
    """Create support ticket status distribution"""
    try:
        query = """
        SELECT
            SUM(open_tickets) as open_count,
            SUM(resolved_tickets) as resolved_count
        FROM fact_support
        WHERE 1=1
        """
        if priority_filter:
            in_list = ", ".join(f"'{p}'" for p in priority_filter)
            query += f" AND ticket_priority IN ({in_list})"

        result = conn.execute(query).fetchall()
        if result and (result[0][0] or result[0][1]):
            open_count = result[0][0] or 0
            resolved_count = result[0][1] or 0
            
            df = pd.DataFrame({
                'status': ['Open', 'Resolved'],
                'count': [open_count, resolved_count]
            })
            
            fig = px.pie(
                df,
                values='count',
                names='status',
                title='Ticket Status Distribution',
                color_discrete_map={'Open': '#ef553b', 'Resolved': '#00cc96'},
                height=400
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating status chart: {str(e)}")
        return None

def create_support_priority_chart(conn, priority_filter=None):
    """Create support ticket priority distribution from real ticket_priority breakdown"""
    try:
        query = """
        SELECT
            ticket_priority AS priority,
            SUM(total_tickets) AS ticket_count
        FROM fact_support
        WHERE ticket_priority != 'Unknown'
        """
        if priority_filter:
            in_list = ", ".join(f"'{p}'" for p in priority_filter)
            query += f" AND ticket_priority IN ({in_list})"
        query += " GROUP BY ticket_priority"

        df = execute_query(query)

        if not df.empty:
            colors = {'Critical': '#d62728', 'High': '#ff7f0e', 'Medium': '#ffbb78', 'Low': '#98df8a'}

            fig = px.bar(
                df,
                x='priority',
                y='ticket_count',
                title='Ticket Distribution by Priority',
                labels={'priority': 'Priority', 'ticket_count': 'Count'},
                color='priority',
                color_discrete_map=colors,
                category_orders={'priority': ['Critical', 'High', 'Medium', 'Low']},
                height=400
            )
            fig.update_layout(
                hovermode='x unified',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating priority chart: {str(e)}")
        return None

def create_satisfaction_by_tier_chart(conn, priority_filter=None):
    """Create satisfaction and support metrics"""
    try:
        query = """
        SELECT
            SUM(total_tickets) as total_tickets,
            SUM(open_tickets) as open_tickets,
            SUM(resolved_tickets) as resolved_tickets,
            AVG(avg_customer_satisfaction) as avg_satisfaction
        FROM fact_support
        WHERE 1=1
        """
        if priority_filter:
            in_list = ", ".join(f"'{p}'" for p in priority_filter)
            query += f" AND ticket_priority IN ({in_list})"

        result = conn.execute(query).fetchall()
        
        if result and result[0][3]:  # Check if avg_satisfaction exists
            total_tickets = result[0][0] or 0
            open_tickets = result[0][1] or 0
            resolved_tickets = result[0][2] or 0
            avg_satisfaction = result[0][3] or 0
            
            df = pd.DataFrame({
                'metric': ['Total Tickets', 'Open', 'Resolved', 'Avg Satisfaction'],
                'value': [total_tickets, open_tickets, resolved_tickets, avg_satisfaction * 100]
            })
            
            fig = px.bar(
                df,
                x='metric',
                y='value',
                title='Support Operations Summary',
                labels={'metric': 'Metric', 'value': 'Count / Score'},
                color='value',
                color_continuous_scale='Reds',
                height=400
            )
            fig.update_layout(
                hovermode='x unified',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating satisfaction chart: {str(e)}")
        return None

def create_pipeline_by_stage_chart(conn, product_filter=None):
    """Create pipeline funnel analysis by deal stage (all stages — Won/Lost/Engaging/Prospecting).
    Sourced from stg_pipeline directly, since fact_sales only retains closed-value (Won) rows."""
    try:
        query = """
        SELECT
            deal_stage,
            COUNT(DISTINCT opportunity_id) as opportunity_count,
            COALESCE(SUM(CASE WHEN deal_stage = 'Won' THEN close_value ELSE 0 END), 0) as stage_revenue,
            COALESCE(AVG(CASE WHEN deal_stage = 'Won' THEN close_value END), 0) as avg_size
        FROM stg_pipeline
        WHERE deal_stage IS NOT NULL
        """
        if product_filter:
            in_list = ", ".join(f"'{p}'" for p in product_filter)
            query += f" AND product IN ({in_list})"
        query += " GROUP BY deal_stage ORDER BY opportunity_count DESC"

        df = execute_query(query)

        if not df.empty:
            fig = px.bar(
                df,
                x='deal_stage',
                y='opportunity_count',
                title='Sales Pipeline Funnel by Stage',
                labels={'deal_stage': 'Deal Stage', 'opportunity_count': 'Opportunities', 'stage_revenue': 'Won Revenue ($)'},
                color='opportunity_count',
                color_continuous_scale='Blues',
                hover_data={'stage_revenue': ':.0f', 'avg_size': ':.0f'},
                height=400
            )
            fig.update_layout(
                hovermode='x unified',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating pipeline chart: {str(e)}")
        return None

def create_cohort_retention_heatmap(conn):
    """Create cohort retention heatmap (first-purchase-month cohorts, from kpi_cohort_retention)"""
    try:
        df = execute_query("SELECT * FROM kpi_cohort_retention")

        if df.empty:
            return None

        pivot = df.pivot_table(
            index='cohort_month', columns='month_number',
            values='retention_pct', aggfunc='first'
        )
        pivot.index = pivot.index.astype(str).str[:7]
        pivot = pivot.fillna(0)

        fig = px.imshow(
            pivot,
            color_continuous_scale='RdYlGn',
            zmin=0, zmax=100,
            title='Cohort Retention Heatmap — % of First-Purchase Cohort Still Active by Month',
            labels=dict(x='Months Since First Purchase', y='Cohort (First Purchase Month)', color='Retention %'),
            aspect='auto',
            text_auto='.0f'
        )
        fig.update_layout(height=450, paper_bgcolor='white')
        return fig
    except Exception as e:
        st.warning(f"Error creating cohort heatmap: {str(e)}")
        return None

# ============================================================================
# SIDEBAR FILTERS
# ============================================================================

def get_filter_options(conn):
    """Pull real distinct filter values from the database (never hardcode fake options)"""
    options = {'segments': [], 'products': [], 'priorities': [], 'max_order_date': None}
    try:
        options['segments'] = execute_query(
            "SELECT DISTINCT customer_tier FROM dim_customer_analytics "
            "WHERE customer_tier IS NOT NULL ORDER BY 1"
        )['customer_tier'].tolist()
        options['products'] = execute_query(
            "SELECT DISTINCT product FROM fact_sales "
            "WHERE product IS NOT NULL AND product != 'Unknown' ORDER BY 1"
        )['product'].tolist()
        options['priorities'] = execute_query(
            "SELECT DISTINCT ticket_priority FROM fact_support "
            "WHERE ticket_priority IS NOT NULL AND ticket_priority != 'Unknown' ORDER BY 1"
        )['ticket_priority'].tolist()
        max_date_df = execute_query("SELECT MAX(order_date) AS max_date FROM stg_billing")
        if not max_date_df.empty:
            options['max_order_date'] = max_date_df['max_date'].iloc[0]
    except Exception as e:
        st.warning(f"Could not load filter options: {str(e)}")
    return options


def setup_sidebar_filters(conn):
    """Setup sidebar with dashboard filters, populated from real distinct DB values"""
    filter_options = get_filter_options(conn)

    with st.sidebar:
        st.markdown("## 🎛️ Dashboard Controls")
        st.divider()

        # Date Range Filter — anchored to the latest transaction date in the data
        # (not today's date, since this is a historical dataset)
        st.subheader("📅 Date Range")
        date_range = st.radio(
            "Select time period:",
            options=['Last 30 Days', 'Last 90 Days', 'Last 6 Months', 'Year to Date', 'All Time'],
            index=4,
            label_visibility="collapsed",
            help="Applies to the revenue trend and cohort retention views (the only views with per-transaction dates)."
        )

        st.divider()

        # Customer Segment Filter
        st.subheader("👥 Customer Segment")
        segment_filter = st.multiselect(
            "Filter by tier:",
            options=filter_options['segments'],
            default=filter_options['segments'],
            label_visibility="collapsed"
        )

        st.divider()

        # Product Filter
        st.subheader("📦 Product")
        product_filter = st.multiselect(
            "Filter by product:",
            options=filter_options['products'],
            default=filter_options['products'],
            label_visibility="collapsed"
        )

        st.divider()

        # Support Priority Filter
        st.subheader("🎯 Support Priority")
        priority_filter = st.multiselect(
            "Filter by priority:",
            options=filter_options['priorities'],
            default=filter_options['priorities'],
            label_visibility="collapsed"
        )

        st.divider()

        # Dashboard Info
        st.subheader("ℹ️ About")
        st.info("""
        **BI Layer Executive Dashboard**

        Real-time business intelligence platform providing insights across:
        - 📊 Revenue & Sales Performance
        - 👥 Customer Analytics & Segmentation
        - 🎫 Support Operations
        - 💰 Unit Economics

        **Data Source:** DuckDB Analytics Layer
        **Last Updated:** Real-time
        """)

        # Refresh button
        st.divider()
        if st.button("🔄 Refresh Dashboard", use_container_width=True):
            st.cache_data.clear()
            st.rerun()

        date_cutoff = None
        max_date = filter_options['max_order_date']
        if max_date is not None:
            if date_range == 'Last 30 Days':
                date_cutoff = (max_date - timedelta(days=30)).strftime('%Y-%m-%d')
            elif date_range == 'Last 90 Days':
                date_cutoff = (max_date - timedelta(days=90)).strftime('%Y-%m-%d')
            elif date_range == 'Last 6 Months':
                date_cutoff = (max_date - timedelta(days=182)).strftime('%Y-%m-%d')
            elif date_range == 'Year to Date':
                date_cutoff = max_date.replace(month=1, day=1).strftime('%Y-%m-%d')

        return {
            'date_range': date_range,
            'date_cutoff': date_cutoff,
            'segments': segment_filter,
            'products': product_filter,
            'priorities': priority_filter
        }

# ============================================================================
# SQL EXPLORER SECTION
# ============================================================================

def show_sql_explorer(conn):
    """Show SQL query explorer section"""
    st.markdown('<div class="section-header">🔍 SQL Query Explorer</div>', unsafe_allow_html=True)
    
    st.info("Execute custom SQL queries against the DuckDB analytics layer. All queries are read-only.")
    
    col1, col2 = st.columns([3, 1])
    
    with col1:
        sql_query = st.text_area(
            "SQL Query",
            value="SELECT * FROM kpi_revenue_trend_mom ORDER BY month DESC LIMIT 10",
            height=150,
            placeholder="SELECT * FROM kpi_revenue_trend_mom ORDER BY month DESC LIMIT 10",
            label_visibility="collapsed"
        )
    
    with col2:
        st.write("")
        st.write("")
        execute_button = st.button("Execute Query", use_container_width=True)
    
    if execute_button and sql_query.strip():
        try:
            result = run_user_query(sql_query)
            
            if not result.empty:
                st.success(f"✓ Query executed successfully ({len(result)} rows)")
                st.dataframe(result, use_container_width=True, height=400)
                
                # Download option
                csv = result.to_csv(index=False)
                st.download_button(
                    label="📥 Download as CSV",
                    data=csv,
                    file_name=f"query_result_{datetime.now().strftime('%Y%m%d_%H%M%S')}.csv",
                    mime="text/csv",
                    use_container_width=True
                )
            else:
                st.warning("Query executed but returned no results")
        except Exception as e:
            st.error(f"❌ Query error: {str(e)}")

    st.caption(
        "Key tables/views: raw_accounts · raw_pipeline · raw_billing · raw_support · "
        "stg_accounts · stg_pipeline · stg_billing · stg_support · "
        "fact_sales · fact_support · dim_customer_analytics · "
        "kpi_revenue_trend_mom · kpi_cohort_retention · kpi_customer_churn_risk · "
        "kpi_customer_top_customers_ltv · kpi_support_priority_distribution · +20 more kpi_* views"
    )

# ============================================================================
# MAIN DASHBOARD APPLICATION
# ============================================================================

def main():
    """Main dashboard application"""
    
    # Get database connection
    conn = get_duckdb_connection()
    
    # Setup sidebar and get filters
    filters = setup_sidebar_filters(conn)
    
    # Main header
    st.markdown('<div class="header-title">📊 BI Layer Executive Dashboard</div>', unsafe_allow_html=True)
    st.markdown('<div class="header-subtitle">Real-time business intelligence platform for revenue, customer, and support analytics</div>', unsafe_allow_html=True)
    st.divider()
    
    # ========================================================================
    # SECTION 1: EXECUTIVE KPI CARDS
    # ========================================================================
    st.markdown('<div class="section-header">📈 Executive KPIs</div>', unsafe_allow_html=True)
    
    kpis = get_executive_kpis(conn)

    revenue_delta = (
        f"{kpis['revenue_mom_growth_pct']:+.1f}% MoM"
        if kpis['revenue_mom_growth_pct'] is not None else None
    )

    # Create responsive KPI grid
    kpi_col1, kpi_col2, kpi_col3 = st.columns(3)

    with kpi_col1:
        st.metric(
            "💰 Total Revenue",
            f"${kpis['total_revenue']:,.0f}",
            delta=revenue_delta,
            help="Total revenue from closed (Won) deals. Delta is real month-over-month billing revenue growth from kpi_revenue_trend_mom."
        )

    with kpi_col2:
        st.metric(
            "👥 Active Customers",
            f"{kpis['active_customers']:,.0f}",
            help="Number of unique customers with closed (Won) deals"
        )

    with kpi_col3:
        st.metric(
            "💵 Avg Deal Size",
            f"${kpis['avg_deal_size']:,.0f}",
            help="Average value of closed (Won) deals"
        )

    kpi_col4, kpi_col5, kpi_col6 = st.columns(3)

    with kpi_col4:
        st.metric(
            "😊 Avg Satisfaction",
            f"{kpis['avg_satisfaction']:.2f}/5.0",
            help="Average customer satisfaction score"
        )

    with kpi_col5:
        st.metric(
            "🎫 Total Tickets",
            f"{kpis['total_tickets']:,.0f}",
            help="Total support tickets"
        )

    with kpi_col6:
        st.metric(
            "📊 At-Risk Customers",
            f"{kpis['churn_rate']:.1%}",
            help="Share of revenue-generating customers flagged High/Medium churn risk (kpi_customer_churn_risk: inactive or low-satisfaction + high ticket volume)"
        )
    
    st.divider()
    
    # ========================================================================
    # SECTION 2: REVENUE ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">💰 Revenue Analytics</div>', unsafe_allow_html=True)
    
    insight_col = st.columns(1)[0]
    with insight_col:
        st.markdown("""
        <div class="insight-box">
        <b>📌 Insight:</b> Monitor monthly revenue trends, customer tier profitability, and product category performance.
        Revenue concentrated in top-value customers and tiers requires targeted retention strategies.
        </div>
        """, unsafe_allow_html=True)
    
    rev_col1, rev_col2, rev_col3 = st.columns([1.5, 1, 1])
    
    with rev_col1:
        revenue_fig = create_monthly_revenue_chart(conn, date_cutoff=filters['date_cutoff'])
        if revenue_fig:
            st.plotly_chart(revenue_fig, use_container_width=True)
        else:
            st.info("📊 Revenue chart unavailable")

    with rev_col2:
        tier_fig = create_revenue_by_tier_chart(conn)
        if tier_fig:
            st.plotly_chart(tier_fig, use_container_width=True)
        else:
            st.info("📊 Tier chart unavailable")

    with rev_col3:
        product_fig = create_revenue_by_product_chart(conn, product_filter=filters['products'])
        if product_fig:
            st.plotly_chart(product_fig, use_container_width=True)
        else:
            st.info("📊 Product chart unavailable")

    st.divider()

    # ========================================================================
    # SECTION 3: CUSTOMER ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">👥 Customer Analytics</div>', unsafe_allow_html=True)

    insight_col = st.columns(1)[0]
    with insight_col:
        st.markdown("""
        <div class="insight-box">
        <b>📌 Insight:</b> Customer segmentation reveals tier distribution and value concentration.
        Focus retention efforts on high-value customers and expansion revenue opportunities within Mid-Market and Enterprise tiers.
        </div>
        """, unsafe_allow_html=True)

    cust_col1, cust_col2 = st.columns(2)

    with cust_col1:
        seg_fig = create_customer_segmentation_pie(conn, segment_filter=filters['segments'])
        if seg_fig:
            st.plotly_chart(seg_fig, use_container_width=True)
        else:
            st.info("📊 Segmentation chart unavailable")

    with cust_col2:
        ltv_fig = create_customer_ltv_chart(conn, segment_filter=filters['segments'])
        if ltv_fig:
            st.plotly_chart(ltv_fig, use_container_width=True)
        else:
            st.info("📊 LTV chart unavailable")

    st.divider()

    # ========================================================================
    # SECTION 3b: COHORT RETENTION
    # ========================================================================
    st.markdown('<div class="section-header">📆 Cohort Retention</div>', unsafe_allow_html=True)

    insight_col = st.columns(1)[0]
    with insight_col:
        st.markdown("""
        <div class="insight-box">
        <b>📌 Insight:</b> Each row is a cohort of customers grouped by their first purchase month.
        Each column shows what percentage of that cohort was still transacting N months later —
        a fast-fading heatmap signals weak repeat-purchase behavior worth investigating.
        </div>
        """, unsafe_allow_html=True)

    cohort_fig = create_cohort_retention_heatmap(conn)
    if cohort_fig:
        st.plotly_chart(cohort_fig, use_container_width=True)
    else:
        st.info("📊 Cohort retention heatmap unavailable")

    st.divider()
    
    # ========================================================================
    # SECTION 4: SALES PIPELINE
    # ========================================================================
    st.markdown('<div class="section-header">📊 Sales Pipeline</div>', unsafe_allow_html=True)
    
    insight_col = st.columns(1)[0]
    with insight_col:
        st.markdown("""
        <div class="insight-box">
        <b>📌 Insight:</b> Pipeline analysis by deal stage tracks sales funnel health and forecasted revenue.
        Focus on stages with lower probability or high deal count to improve conversion rates.
        </div>
        """, unsafe_allow_html=True)
    
    pipeline_fig = create_pipeline_by_stage_chart(conn, product_filter=filters['products'])
    if pipeline_fig:
        st.plotly_chart(pipeline_fig, use_container_width=True)
    else:
        st.info("📊 Pipeline chart unavailable")
    
    st.divider()
    
    # ========================================================================
    # SECTION 5: SUPPORT ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">🎫 Support Operations</div>', unsafe_allow_html=True)
    
    insight_col = st.columns(1)[0]
    with insight_col:
        st.markdown("""
        <div class="insight-box">
        <b>📌 Insight:</b> Support metrics track operational efficiency, ticket volume, and customer satisfaction.
        CRITICAL and HIGH priority tickets require immediate attention to maintain satisfaction scores.
        </div>
        """, unsafe_allow_html=True)
    
    sup_col1, sup_col2 = st.columns(2)
    
    with sup_col1:
        status_fig = create_support_status_chart(conn, priority_filter=filters['priorities'])
        if status_fig:
            st.plotly_chart(status_fig, use_container_width=True)
        else:
            st.info("📊 Status chart unavailable")

    with sup_col2:
        priority_fig = create_support_priority_chart(conn, priority_filter=filters['priorities'])
        if priority_fig:
            st.plotly_chart(priority_fig, use_container_width=True)
        else:
            st.info("📊 Priority chart unavailable")

    sup_col3 = st.columns(1)[0]
    with sup_col3:
        satisfaction_fig = create_satisfaction_by_tier_chart(conn, priority_filter=filters['priorities'])
        if satisfaction_fig:
            st.plotly_chart(satisfaction_fig, use_container_width=True)
        else:
            st.info("📊 Satisfaction chart unavailable")
    
    st.divider()
    
    # ========================================================================
    # SECTION 6: SQL EXPLORER
    # ========================================================================
    show_sql_explorer(conn)
    
    st.divider()
    
    # ========================================================================
    # FOOTER
    # ========================================================================
    col1, col2, col3 = st.columns(3)
    with col1:
        st.caption("📊 BI Layer Dashboard v2.0 (Refactored)")
    with col2:
        st.caption(f"🕐 Last updated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S UTC')}")
    with col3:
        st.caption("⚙️ Powered by DuckDB, Streamlit & Plotly")

# ============================================================================
# ENTRY POINT
# ============================================================================

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        import traceback
        st.error(f"❌ Dashboard Error: {str(e)}")
        st.error(traceback.format_exc())
        st.stop()
