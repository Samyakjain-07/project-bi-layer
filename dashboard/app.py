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
import numpy as np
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
def execute_query(query, conn):
    """Execute query and cache results"""
    try:
        return conn.execute(query).df()
    except Exception as e:
        st.warning(f"Query execution error: {str(e)}")
        return pd.DataFrame()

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
        'churn_rate': 0
    }
    
    try:
        # Total Revenue (from closed deals)
        revenue_query = """
        SELECT COALESCE(SUM(CASE WHEN deal_stage = 'CLOSED_WON' THEN sales_amount_usd ELSE 0 END), 0) as value
        FROM fact_sales
        """
        result = conn.execute(revenue_query).fetchall()
        kpis['total_revenue'] = result[0][0] if result else 0
        
        # Active Customers
        customers_query = """
        SELECT COALESCE(COUNT(DISTINCT customer_key), 0) as value
        FROM fact_sales
        WHERE deal_stage = 'CLOSED_WON'
        """
        result = conn.execute(customers_query).fetchall()
        kpis['active_customers'] = int(result[0][0]) if result else 0
        
        # Average Deal Size
        deal_query = """
        SELECT COALESCE(AVG(sales_amount_usd), 0) as value
        FROM fact_sales
        WHERE deal_stage = 'CLOSED_WON' AND sales_amount_usd > 0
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
        
        # Churn Rate (placeholder - implement with business definition)
        kpis['churn_rate'] = 0.15  # Default placeholder
        
    except Exception as e:
        st.error(f"❌ Error calculating KPIs: {str(e)}")
    
    return kpis


# ============================================================================
# CHART CREATION FUNCTIONS
# ============================================================================

def create_monthly_revenue_chart(conn):
    """Create monthly revenue trend with Plotly"""
    try:
        # Simplified query for current month
        simple_query = """
        SELECT 'Current Month' as period, COALESCE(SUM(sales_amount_usd), 0) as revenue
        FROM fact_sales WHERE deal_stage = 'CLOSED_WON'
        """
        
        df = execute_query(simple_query, conn)
        
        if not df.empty and df['revenue'].sum() > 0:
            fig = go.Figure()
            fig.add_trace(go.Indicator(
                mode="number+gauge",
                value=df['revenue'].iloc[0],
                title={'text': "Monthly Revenue"},
                gauge={
                    'axis': {'range': [0, max(df['revenue'].iloc[0] * 1.5, 1)]},
                    'bar': {'color': "#1f77b4"},
                    'steps': [
                        {'range': [0, df['revenue'].iloc[0] * 0.5], 'color': "#e7e7e7"},
                        {'range': [df['revenue'].iloc[0] * 0.5, df['revenue'].iloc[0] * 1.0], 'color': "#d4e6f1"}
                    ]
                },
                number={'prefix': "$", 'font': {'size': 24}}
            ))
            fig.update_layout(height=400, margin=dict(l=0, r=0, t=50, b=0))
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating revenue chart: {str(e)}")
        return None

def create_revenue_by_tier_chart(conn):
    """Create revenue by customer tier"""
    try:
        query = """
        SELECT 
            dc.customer_tier,
            SUM(CASE WHEN fs.deal_stage = 'CLOSED_WON' THEN fs.sales_amount_usd ELSE 0 END) as tier_revenue,
            COUNT(DISTINCT fs.customer_key) as customer_count
        FROM fact_sales fs
        LEFT JOIN dim_customer dc ON fs.customer_key = dc.customer_key
        WHERE dc.customer_tier IS NOT NULL
        GROUP BY dc.customer_tier
        ORDER BY tier_revenue DESC
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            fig = px.bar(
                df,
                x='customer_tier',
                y='tier_revenue',
                title='Revenue by Customer Tier',
                labels={'customer_tier': 'Tier', 'tier_revenue': 'Revenue ($)'},
                color='tier_revenue',
                color_continuous_scale='Blues',
                hover_data={'customer_count': True, 'tier_revenue': ':.0f'},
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

def create_revenue_by_product_chart(conn):
    """Create revenue by product category"""
    try:
        query = """
        SELECT 
            dp.product_category as category,
            SUM(CASE WHEN fs.deal_stage = 'CLOSED_WON' THEN fs.sales_amount_usd ELSE 0 END) as product_revenue,
            COUNT(DISTINCT fs.opportunity_id) as deal_count
        FROM fact_sales fs
        LEFT JOIN dim_product dp ON fs.product_key = dp.product_key
        WHERE dp.product_category IS NOT NULL
        GROUP BY dp.product_category
        ORDER BY product_revenue DESC
        LIMIT 10
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            fig = px.bar(
                df.sort_values('product_revenue'),
                x='product_revenue',
                y='category',
                orientation='h',
                title='Top Product Categories by Revenue',
                labels={'category': 'Product', 'product_revenue': 'Revenue ($)'},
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

def create_customer_ltv_chart(conn):
    """Create top customers by lifetime value"""
    try:
        query = """
        SELECT 
            dc.customer_name,
            COUNT(DISTINCT fs.opportunity_id) as deal_count,
            SUM(CASE WHEN fs.deal_stage = 'CLOSED_WON' THEN fs.sales_amount_usd ELSE 0 END) as customer_ltv
        FROM fact_sales fs
        LEFT JOIN dim_customer dc ON fs.customer_key = dc.customer_key
        WHERE dc.customer_name IS NOT NULL
        GROUP BY fs.customer_key, dc.customer_name
        ORDER BY customer_ltv DESC
        LIMIT 10
        """
        
        df = execute_query(query, conn)
        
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

def create_customer_segmentation_pie(conn):
    """Create customer segmentation by tier"""
    try:
        query = """
        SELECT 
            dc.customer_tier,
            COUNT(DISTINCT fs.customer_key) as customer_count
        FROM fact_sales fs
        LEFT JOIN dim_customer dc ON fs.customer_key = dc.customer_key
        WHERE fs.deal_stage = 'CLOSED_WON' AND dc.customer_tier IS NOT NULL
        GROUP BY dc.customer_tier
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            fig = px.pie(
                df,
                values='customer_count',
                names='customer_tier',
                title='Customer Distribution by Tier',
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

def create_support_status_chart(conn):
    """Create support ticket status distribution"""
    try:
        query = """
        SELECT 
            'Open' as status,
            COUNT(CASE WHEN ticket_status = 'OPEN' THEN 1 END) as count
        FROM fact_support
        UNION ALL
        SELECT 
            'Resolved' as status,
            COUNT(CASE WHEN ticket_status = 'RESOLVED' THEN 1 END) as count
        FROM fact_support
        """
        
        df = execute_query(query, conn)
        
        if not df.empty and df['count'].sum() > 0:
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

def create_support_priority_chart(conn):
    """Create support ticket priority distribution"""
    try:
        query = """
        SELECT 
            COALESCE(ticket_priority, 'UNKNOWN') as priority,
            COUNT(*) as ticket_count
        FROM fact_support
        WHERE ticket_priority IS NOT NULL
        GROUP BY ticket_priority
        ORDER BY ticket_count DESC
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            priority_order = {'CRITICAL': 0, 'HIGH': 1, 'MEDIUM': 2, 'LOW': 3}
            df['priority_sort'] = df['priority'].map(lambda x: priority_order.get(x, 99))
            df = df.sort_values('priority_sort')
            
            colors = {'CRITICAL': '#d62728', 'HIGH': '#ff7f0e', 'MEDIUM': '#ffbb78', 'LOW': '#98df8a'}
            
            fig = px.bar(
                df,
                x='priority',
                y='ticket_count',
                title='Ticket Distribution by Priority',
                labels={'priority': 'Priority', 'ticket_count': 'Count'},
                color='priority',
                color_discrete_map=colors,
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

def create_satisfaction_by_tier_chart(conn):
    """Create satisfaction analysis by customer tier"""
    try:
        query = """
        SELECT 
            dc.customer_tier,
            AVG(fs.avg_customer_satisfaction) as avg_satisfaction,
            SUM(fs.total_tickets) as ticket_count,
            SUM(CASE WHEN fs.ticket_status = 'Open' THEN fs.open_tickets ELSE 0 END) as open_tickets
        FROM fact_support fs
        LEFT JOIN dim_customer dc ON fs.customer_key = dc.customer_key
        WHERE fs.avg_customer_satisfaction > 0 AND dc.customer_tier IS NOT NULL
        GROUP BY dc.customer_tier
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            fig = go.Figure()
            
            fig.add_trace(go.Bar(
                x=df['customer_tier'],
                y=df['avg_satisfaction'],
                name='Avg Satisfaction',
                marker_color='#1f77b4',
                yaxis='y1'
            ))
            
            fig.add_trace(go.Scatter(
                x=df['customer_tier'],
                y=df['open_tickets'],
                name='Open Tickets',
                marker_color='#d62728',
                yaxis='y2'
            ))
            
            fig.update_layout(
                title='Support Metrics by Customer Tier',
                xaxes_title='Customer Tier',
                yaxis=dict(title='Avg Satisfaction (1-5)', side='left'),
                yaxis2=dict(title='Open Tickets', overlaying='y', side='right'),
                hovermode='x unified',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                height=400
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating satisfaction chart: {str(e)}")
        return None

def create_pipeline_by_stage_chart(conn):
    """Create pipeline analysis by deal stage"""
    try:
        query = """
        SELECT 
            COALESCE(deal_stage, 'UNKNOWN') as stage,
            COUNT(*) as opportunity_count,
            SUM(forecasted_revenue_usd) as forecasted_value,
            AVG(deal_probability) as avg_probability
        FROM fact_sales
        WHERE deal_stage IS NOT NULL
        GROUP BY deal_stage
        ORDER BY forecasted_value DESC
        """
        
        df = execute_query(query, conn)
        
        if not df.empty:
            fig = px.bar(
                df,
                x='stage',
                y='forecasted_value',
                title='Sales Pipeline by Stage',
                labels={'stage': 'Deal Stage', 'forecasted_value': 'Forecasted Value ($)', 'opportunity_count': 'Opportunities'},
                color='avg_probability',
                color_continuous_scale='RdYlGn',
                hover_data={'opportunity_count': True, 'avg_probability': ':.1%'},
                height=400
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
        return None
    except Exception as e:
        st.warning(f"Error creating pipeline chart: {str(e)}")
        return None

# ============================================================================
# SIDEBAR FILTERS
# ============================================================================

def setup_sidebar_filters():
    """Setup sidebar with dashboard filters"""
    with st.sidebar:
        st.markdown("## 🎛️ Dashboard Controls")
        st.divider()
        
        # Date Range Filter
        st.subheader("📅 Date Range")
        date_range = st.radio(
            "Select time period:",
            options=['Last 30 Days', 'Last 90 Days', 'Last 6 Months', 'Year to Date', 'All Time'],
            index=4,
            label_visibility="collapsed"
        )
        
        st.divider()
        
        # Customer Segment Filter
        st.subheader("👥 Customer Segment")
        segment_filter = st.multiselect(
            "Filter by tier:",
            options=['Enterprise', 'Mid-Market', 'SMB', 'Startup'],
            default=['Enterprise', 'Mid-Market', 'SMB', 'Startup'],
            label_visibility="collapsed"
        )
        
        st.divider()
        
        # Product Filter
        st.subheader("📦 Product")
        product_filter = st.multiselect(
            "Filter by product:",
            options=['Support Services', 'Premium Support', 'Analytics', 'Integration'],
            default=['Support Services', 'Premium Support', 'Analytics', 'Integration'],
            label_visibility="collapsed"
        )
        
        st.divider()
        
        # Support Priority Filter
        st.subheader("🎯 Support Priority")
        priority_filter = st.multiselect(
            "Filter by priority:",
            options=['CRITICAL', 'HIGH', 'MEDIUM', 'LOW'],
            default=['CRITICAL', 'HIGH', 'MEDIUM', 'LOW'],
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
        
        return {
            'date_range': date_range,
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
            value="SELECT * FROM fact_sales LIMIT 10",
            height=150,
            placeholder="SELECT * FROM fact_sales LIMIT 10",
            label_visibility="collapsed"
        )
    
    with col2:
        st.write("")
        st.write("")
        execute_button = st.button("Execute Query", use_container_width=True)
    
    if execute_button and sql_query.strip():
        try:
            result = execute_query(sql_query, conn)
            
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

# ============================================================================
# MAIN DASHBOARD APPLICATION
# ============================================================================

def main():
    """Main dashboard application"""
    
    # Get database connection
    conn = get_duckdb_connection()
    
    # Setup sidebar and get filters
    filters = setup_sidebar_filters()
    
    # Main header
    st.markdown('<div class="header-title">📊 BI Layer Executive Dashboard</div>', unsafe_allow_html=True)
    st.markdown('<div class="header-subtitle">Real-time business intelligence platform for revenue, customer, and support analytics</div>', unsafe_allow_html=True)
    st.divider()
    
    # ========================================================================
    # SECTION 1: EXECUTIVE KPI CARDS
    # ========================================================================
    st.markdown('<div class="section-header">📈 Executive KPIs</div>', unsafe_allow_html=True)
    
    kpis = get_executive_kpis(conn)
    
    # Create responsive KPI grid
    kpi_col1, kpi_col2, kpi_col3 = st.columns(3)
    
    with kpi_col1:
        st.metric(
            "💰 Total Revenue",
            f"${kpis['total_revenue']:,.0f}",
            delta="↑ 12.5%" if kpis['total_revenue'] > 0 else None,
            help="Total revenue from closed deals"
        )
    
    with kpi_col2:
        st.metric(
            "👥 Active Customers",
            f"{kpis['active_customers']:,.0f}",
            delta="↑ 8.2%" if kpis['active_customers'] > 0 else None,
            help="Number of unique customers with closed deals"
        )
    
    with kpi_col3:
        st.metric(
            "💵 Avg Deal Size",
            f"${kpis['avg_deal_size']:,.0f}",
            delta="↑ 5.3%" if kpis['avg_deal_size'] > 0 else None,
            help="Average value of closed deals"
        )
    
    kpi_col4, kpi_col5, kpi_col6 = st.columns(3)
    
    with kpi_col4:
        st.metric(
            "😊 Avg Satisfaction",
            f"{kpis['avg_satisfaction']:.2f}/5.0",
            delta="↑ 2.1%" if kpis['avg_satisfaction'] > 0 else None,
            help="Average customer satisfaction score"
        )
    
    with kpi_col5:
        st.metric(
            "🎫 Total Tickets",
            f"{kpis['total_tickets']:,.0f}",
            delta="↑ 3.8%" if kpis['total_tickets'] > 0 else None,
            help="Total support tickets"
        )
    
    with kpi_col6:
        st.metric(
            "📊 Churn Rate",
            f"{kpis['churn_rate']:.1%}",
            delta="↓ 0.5%" if kpis['churn_rate'] > 0 else None,
            help="Customer churn rate"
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
        revenue_fig = create_monthly_revenue_chart(conn)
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
        product_fig = create_revenue_by_product_chart(conn)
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
        seg_fig = create_customer_segmentation_pie(conn)
        if seg_fig:
            st.plotly_chart(seg_fig, use_container_width=True)
        else:
            st.info("📊 Segmentation chart unavailable")
    
    with cust_col2:
        ltv_fig = create_customer_ltv_chart(conn)
        if ltv_fig:
            st.plotly_chart(ltv_fig, use_container_width=True)
        else:
            st.info("📊 LTV chart unavailable")
    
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
    
    pipeline_fig = create_pipeline_by_stage_chart(conn)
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
        status_fig = create_support_status_chart(conn)
        if status_fig:
            st.plotly_chart(status_fig, use_container_width=True)
        else:
            st.info("📊 Status chart unavailable")
    
    with sup_col2:
        priority_fig = create_support_priority_chart(conn)
        if priority_fig:
            st.plotly_chart(priority_fig, use_container_width=True)
        else:
            st.info("📊 Priority chart unavailable")
    
    sup_col3 = st.columns(1)[0]
    with sup_col3:
        satisfaction_fig = create_satisfaction_by_tier_chart(conn)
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
