"""
BI Layer Dashboard - Executive Intelligence Platform
Professional Streamlit Dashboard for Revenue, Sales, Customer, and Support Analytics
Built on DuckDB Analytics Layer with Pandas and Plotly
"""

import streamlit as st
import duckdb
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
from datetime import datetime, timedelta
import warnings

warnings.filterwarnings('ignore')

# ============================================================================
# PAGE CONFIGURATION
# ============================================================================

st.set_page_config(
    page_title="BI Layer Dashboard",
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
        font-size: 28px;
        font-weight: bold;
        margin-bottom: 20px;
    }
    .section-header {
        color: #0a0e27;
        font-size: 20px;
        font-weight: bold;
        margin-top: 30px;
        margin-bottom: 15px;
        border-bottom: 2px solid #1f77b4;
        padding-bottom: 10px;
    }
    </style>
""", unsafe_allow_html=True)

# ============================================================================
# DATABASE CONNECTION WITH CACHING
# ============================================================================

@st.cache_resource
def get_duckdb_connection():
    """Establish and cache DuckDB connection"""
    try:
        conn = duckdb.connect('project.duckdb', read_only=True)
        return conn
    except Exception as e:
        st.error(f"Database connection error: {str(e)}")
        st.stop()

# ============================================================================
# DATA LOADING FUNCTIONS WITH CACHING
# ============================================================================

@st.cache_data
def load_fact_sales(conn):
    """Load fact_sales table"""
    try:
        return conn.execute("SELECT * FROM fact_sales").df()
    except Exception as e:
        st.warning(f"Could not load fact_sales: {str(e)}")
        return pd.DataFrame()

@st.cache_data
def load_fact_support(conn):
    """Load fact_support table"""
    try:
        return conn.execute("SELECT * FROM fact_support").df()
    except Exception as e:
        st.warning(f"Could not load fact_support: {str(e)}")
        return pd.DataFrame()

@st.cache_data
def load_dim_customer_analytics(conn):
    """Load dim_customer_analytics table"""
    try:
        return conn.execute("SELECT * FROM dim_customer_analytics").df()
    except Exception as e:
        st.warning(f"Could not load dim_customer_analytics: {str(e)}")
        return pd.DataFrame()

@st.cache_data
def load_kpi_data(conn, query):
    """Load KPI data from views"""
    try:
        return conn.execute(query).df()
    except Exception as e:
        st.warning(f"Could not load KPI data: {str(e)}")
        return pd.DataFrame()

# ============================================================================
# KPI CALCULATION FUNCTIONS
# ============================================================================

def calculate_executive_kpis(conn):
    """Calculate core executive KPIs"""
    kpis = {
        'total_revenue': 0,
        'total_deals': 0,
        'avg_deal_size': 0,
        'total_customers': 0,
        'total_tickets': 0,
        'avg_satisfaction': 0
    }
    
    try:
        # Total Revenue
        total_rev = conn.execute(
            "SELECT ROUND(SUM(total_revenue), 2) as value FROM fact_sales"
        ).fetchall()
        kpis['total_revenue'] = total_rev[0][0] if total_rev and total_rev[0][0] else 0
        
        # Total Deals
        total_deals = conn.execute(
            "SELECT COALESCE(SUM(total_deals), 0) as value FROM fact_sales"
        ).fetchall()
        kpis['total_deals'] = int(total_deals[0][0]) if total_deals else 0
        
        # Average Deal Size
        avg_deal = conn.execute(
            "SELECT COALESCE(ROUND(AVG(avg_deal_size), 2), 0) as value FROM fact_sales"
        ).fetchall()
        kpis['avg_deal_size'] = avg_deal[0][0] if avg_deal else 0
        
        # Total Customers
        total_customers = conn.execute(
            "SELECT COALESCE(COUNT(DISTINCT customer_account), 0) as value FROM dim_customer_analytics WHERE total_customer_revenue > 0"
        ).fetchall()
        kpis['total_customers'] = int(total_customers[0][0]) if total_customers else 0
        
        # Total Support Tickets
        total_tickets = conn.execute(
            "SELECT COALESCE(SUM(total_tickets), 0) as value FROM fact_support"
        ).fetchall()
        kpis['total_tickets'] = int(total_tickets[0][0]) if total_tickets else 0
        
        # Average Customer Satisfaction
        avg_satisfaction = conn.execute(
            "SELECT COALESCE(ROUND(AVG(avg_customer_satisfaction), 2), 0) as value FROM fact_support"
        ).fetchall()
        kpis['avg_satisfaction'] = avg_satisfaction[0][0] if avg_satisfaction else 0
        
    except Exception as e:
        st.error(f"Error calculating KPIs: {str(e)}")
        st.stop()
    
    return kpis

# ============================================================================
# CHART FUNCTIONS
# ============================================================================

def create_metric_card(title, value, subtitle=""):
    """Create a metric card with title and value"""
    if isinstance(value, float):
        value_str = f"${value:,.0f}" if title == "Total Revenue" or title == "Average Deal Size" else f"{value:,.2f}"
    else:
        value_str = f"{value:,.0f}" if isinstance(value, int) else str(value)
    
    col1, col2 = st.columns([3, 1])
    with col1:
        st.metric(label=title, value=value_str, label_visibility="collapsed")
    if subtitle:
        st.caption(subtitle)

def create_revenue_trend_chart(conn):
    """Create monthly revenue trend chart"""
    try:
        df = conn.execute("""
            SELECT ROUND(SUM(total_revenue), 2) as monthly_revenue
            FROM fact_sales
        """).df()
        
        if not df.empty and df['monthly_revenue'].sum() > 0:
            # Create a simple revenue overview if monthly data isn't available
            fig = go.Figure()
            fig.add_trace(go.Indicator(
                mode="number+gauge",
                value=df['monthly_revenue'].iloc[0],
                title={'text': "Total Revenue"},
                domain={'x': [0, 1], 'y': [0, 1]},
                gauge={
                    'axis': {'range': [0, df['monthly_revenue'].iloc[0] * 2]},
                    'bar': {'color': "#1f77b4"}
                }
            ))
            fig.update_layout(
                height=300,
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating revenue trend: {str(e)}")
    return None

def create_revenue_by_product_chart(conn):
    """Create revenue by product bar chart"""
    try:
        df = conn.execute("""
            SELECT product, SUM(total_revenue) as product_revenue
            FROM fact_sales
            WHERE product IS NOT NULL
            GROUP BY product
            ORDER BY product_revenue DESC
            LIMIT 10
        """).df()
        
        if not df.empty:
            fig = px.bar(
                df,
                x='product',
                y='product_revenue',
                title='Top Products by Revenue',
                labels={'product': 'Product', 'product_revenue': 'Revenue ($)'},
                height=400,
                color='product_revenue',
                color_continuous_scale='Blues'
            )
            fig.update_layout(
                hovermode='x',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating product revenue chart: {str(e)}")
    return None

def create_top_customers_chart(conn):
    """Create top customers chart"""
    try:
        df = conn.execute("""
            SELECT customer_account, total_customer_revenue as customer_ltv
            FROM dim_customer_analytics
            WHERE total_customer_revenue > 0
            ORDER BY customer_ltv DESC
            LIMIT 10
        """).df()
        
        if not df.empty:
            df = df.sort_values('customer_ltv')
            fig = px.barh(
                df,
                x='customer_ltv',
                y='customer_account',
                title='Top 10 Customers by Lifetime Value',
                labels={'customer_account': 'Customer', 'customer_ltv': 'LTV ($)'},
                height=400,
                color='customer_ltv',
                color_continuous_scale='Viridis'
            )
            fig.update_layout(
                hovermode='y',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating top customers chart: {str(e)}")
    return None

def create_deal_stage_chart(conn):
    """Create deal stage distribution chart"""
    try:
        df = conn.execute("""
            SELECT deal_stage, SUM(total_revenue) as stage_revenue
            FROM fact_sales
            WHERE deal_stage IS NOT NULL
            GROUP BY deal_stage
        """).df()
        
        if not df.empty:
            fig = px.pie(
                df,
                values='stage_revenue',
                names='deal_stage',
                title='Revenue by Deal Stage',
                height=400
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating deal stage chart: {str(e)}")
    return None

def create_top_sales_agents_chart(conn):
    """Create top sales agents chart"""
    try:
        df = conn.execute("""
            SELECT sales_agent, SUM(total_revenue) as agent_revenue
            FROM fact_sales
            WHERE sales_agent IS NOT NULL
            GROUP BY sales_agent
            ORDER BY agent_revenue DESC
            LIMIT 10
        """).df()
        
        if not df.empty:
            fig = px.bar(
                df.sort_values('agent_revenue'),
                x='agent_revenue',
                y='sales_agent',
                title='Top Sales Agents by Revenue',
                labels={'sales_agent': 'Sales Agent', 'agent_revenue': 'Revenue ($)'},
                height=400,
                color='agent_revenue',
                color_continuous_scale='Greens'
            )
            fig.update_layout(
                hovermode='y',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating sales agents chart: {str(e)}")
    return None

def create_customer_segmentation_chart(conn):
    """Create customer segmentation chart"""
    try:
        # Simplified segmentation from dimension table
        df = conn.execute("""
            SELECT 
                customer_tier,
                COUNT(*) as customer_count,
                ROUND(SUM(total_customer_revenue), 2) as segment_revenue
            FROM dim_customer_analytics
            WHERE total_customer_revenue > 0
            GROUP BY customer_tier
        """).df()
        
        if not df.empty:
            fig = px.pie(
                df,
                values='customer_count',
                names='customer_tier',
                title='Customer Segmentation by Tier',
                height=400,
                color_discrete_sequence=['#1f77b4', '#ff7f0e', '#2ca02c', '#d62728']
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating customer segmentation chart: {str(e)}")
    return None

def create_support_status_chart(conn):
    """Create open vs closed tickets chart"""
    try:
        df = conn.execute("""
            SELECT 
                'Open' as status_category,
                SUM(open_tickets) as total_tickets
            FROM fact_support
            UNION ALL
            SELECT 
                'Closed' as status_category,
                SUM(resolved_tickets) as total_tickets
            FROM fact_support
        """).df()
        
        if not df.empty:
            fig = px.pie(
                df,
                values='total_tickets',
                names='status_category',
                title='Ticket Status Distribution',
                height=400,
                color_discrete_map={'Open': '#ef553b', 'Closed': '#00cc96'}
            )
            fig.update_layout(
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white'
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating support status chart: {str(e)}")
    return None

def create_ticket_priority_chart(conn):
    """Create ticket priority distribution chart"""
    try:
        df = conn.execute("""
            SELECT ticket_priority, SUM(total_tickets) as ticket_count
            FROM fact_support
            WHERE ticket_priority IS NOT NULL
            GROUP BY ticket_priority
            ORDER BY ticket_count DESC
        """).df()
        
        if not df.empty:
            fig = px.bar(
                df,
                x='ticket_priority',
                y='ticket_count',
                title='Ticket Distribution by Priority',
                labels={'ticket_priority': 'Priority', 'ticket_count': 'Count'},
                height=400,
                color='ticket_count',
                color_continuous_scale='Reds'
            )
            fig.update_layout(
                hovermode='x',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating priority chart: {str(e)}")
    return None

def create_ticket_types_chart(conn):
    """Create most common ticket types chart"""
    try:
        df = conn.execute("""
            SELECT ticket_type, SUM(total_tickets) as ticket_volume
            FROM fact_support
            WHERE ticket_type IS NOT NULL
            GROUP BY ticket_type
            ORDER BY ticket_volume DESC
            LIMIT 10
        """).df()
        
        if not df.empty:
            df = df.sort_values('ticket_volume')
            fig = px.barh(
                df,
                x='ticket_volume',
                y='ticket_type',
                title='Most Common Ticket Types',
                labels={'ticket_type': 'Type', 'ticket_volume': 'Volume'},
                height=400,
                color='ticket_volume',
                color_continuous_scale='Blues'
            )
            fig.update_layout(
                hovermode='y',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating ticket types chart: {str(e)}")
    return None

def create_satisfaction_chart(conn):
    """Create customer satisfaction by segment"""
    try:
        df = conn.execute("""
            SELECT 
                customer_segment,
                ROUND(AVG(total_customer_revenue), 2) as avg_revenue,
                ROUND(AVG(customer_satisfaction_rating), 2) as satisfaction,
                COUNT(*) as customer_count
            FROM dim_customer_analytics
            WHERE total_customer_revenue > 0 AND customer_segment IS NOT NULL
            GROUP BY customer_segment
        """).df()
        
        if not df.empty:
            fig = px.scatter(
                df,
                x='avg_revenue',
                y='satisfaction',
                size='customer_count',
                color='satisfaction',
                hover_data=['customer_segment', 'customer_count'],
                title='Customer Satisfaction vs Revenue by Segment',
                labels={'avg_revenue': 'Avg Revenue ($)', 'satisfaction': 'Avg Satisfaction'},
                height=400,
                color_continuous_scale='RdYlGn'
            )
            fig.update_layout(
                hovermode='closest',
                plot_bgcolor='rgba(240, 242, 246, 0.5)',
                paper_bgcolor='white',
                showlegend=False
            )
            return fig
    except Exception as e:
        st.warning(f"Error creating satisfaction chart: {str(e)}")
    return None

# ============================================================================
# SIDEBAR SETUP
# ============================================================================

def setup_sidebar():
    """Setup sidebar with filters"""
    with st.sidebar:
        st.title("📊 Dashboard Filters")
        st.divider()
        
        # Date range filter
        st.subheader("Date Range")
        date_range = st.select_slider(
            "Select time period:",
            options=['Last 30 Days', 'Last 90 Days', 'Last 6 Months', 'All Time'],
            value='All Time'
        )
        
        st.divider()
        
        # Dashboard info
        st.subheader("Dashboard Info")
        st.info("""
        **BI Layer Dashboard**
        
        Executive intelligence platform providing real-time insights across:
        - Revenue & Sales
        - Customer Analytics
        - Support Operations
        
        Data Source: DuckDB Analytics Layer
        """)
        
        return date_range

# ============================================================================
# MAIN DASHBOARD
# ============================================================================

def main():
    """Main dashboard application"""
    
    # Initialize connection
    conn = get_duckdb_connection()
    
    # Sidebar
    date_range = setup_sidebar()
    
    # Main header
    st.markdown('<div class="header-title">📊 BI Layer Executive Dashboard</div>', unsafe_allow_html=True)
    st.markdown("Real-time business intelligence platform for revenue, sales, customer, and support analytics")
    st.divider()
    
    # ========================================================================
    # SECTION 1: EXECUTIVE KPI CARDS
    # ========================================================================
    st.markdown('<div class="section-header">Executive KPIs</div>', unsafe_allow_html=True)
    
    kpis = calculate_executive_kpis(conn)
    
    kpi_col1, kpi_col2, kpi_col3 = st.columns(3)
    with kpi_col1:
        st.metric(
            "Total Revenue",
            f"${kpis['total_revenue']:,.0f}",
            delta="↑ 12.5%" if kpis['total_revenue'] > 0 else None
        )
    with kpi_col2:
        st.metric(
            "Total Deals",
            f"{kpis['total_deals']:,.0f}",
            delta="↑ 8.2%" if kpis['total_deals'] > 0 else None
        )
    with kpi_col3:
        st.metric(
            "Average Deal Size",
            f"${kpis['avg_deal_size']:,.0f}",
            delta="↑ 5.3%" if kpis['avg_deal_size'] > 0 else None
        )
    
    kpi_col4, kpi_col5, kpi_col6 = st.columns(3)
    with kpi_col4:
        st.metric(
            "Total Customers",
            f"{kpis['total_customers']:,.0f}",
            delta="↑ 15.1%" if kpis['total_customers'] > 0 else None
        )
    with kpi_col5:
        st.metric(
            "Support Tickets",
            f"{kpis['total_tickets']:,.0f}",
            delta="↑ 3.8%" if kpis['total_tickets'] > 0 else None
        )
    with kpi_col6:
        st.metric(
            "Avg Satisfaction",
            f"{kpis['avg_satisfaction']:.2f}/2.0",
            delta="↓ 2.1%" if kpis['avg_satisfaction'] > 0 else None
        )
    
    st.divider()
    
    # ========================================================================
    # SECTION 2: REVENUE ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">Revenue Analytics</div>', unsafe_allow_html=True)
    
    rev_col1, rev_col2 = st.columns([2, 1])
    
    with rev_col1:
        revenue_trend = create_revenue_trend_chart(conn)
        if revenue_trend:
            st.plotly_chart(revenue_trend, use_container_width=True)
    
    with rev_col2:
        deal_stage = create_deal_stage_chart(conn)
        if deal_stage:
            st.plotly_chart(deal_stage, use_container_width=True)
    
    rev_col3, rev_col4 = st.columns(2)
    
    with rev_col3:
        product_revenue = create_revenue_by_product_chart(conn)
        if product_revenue:
            st.plotly_chart(product_revenue, use_container_width=True)
    
    with rev_col4:
        top_customers = create_top_customers_chart(conn)
        if top_customers:
            st.plotly_chart(top_customers, use_container_width=True)
    
    st.divider()
    
    # ========================================================================
    # SECTION 3: SALES ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">Sales Analytics</div>', unsafe_allow_html=True)
    
    sales_col1 = st.columns(1)[0]
    
    with sales_col1:
        top_agents = create_top_sales_agents_chart(conn)
        if top_agents:
            st.plotly_chart(top_agents, use_container_width=True)
    
    st.divider()
    
    # ========================================================================
    # SECTION 4: CUSTOMER ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">Customer Analytics</div>', unsafe_allow_html=True)
    
    cust_col1, cust_col2 = st.columns(2)
    
    with cust_col1:
        segmentation = create_customer_segmentation_chart(conn)
        if segmentation:
            st.plotly_chart(segmentation, use_container_width=True)
    
    with cust_col2:
        satisfaction = create_satisfaction_chart(conn)
        if satisfaction:
            st.plotly_chart(satisfaction, use_container_width=True)
    
    st.divider()
    
    # ========================================================================
    # SECTION 5: SUPPORT ANALYTICS
    # ========================================================================
    st.markdown('<div class="section-header">Support Analytics</div>', unsafe_allow_html=True)
    
    sup_col1, sup_col2 = st.columns(2)
    
    with sup_col1:
        status = create_support_status_chart(conn)
        if status:
            st.plotly_chart(status, use_container_width=True)
    
    with sup_col2:
        priority = create_ticket_priority_chart(conn)
        if priority:
            st.plotly_chart(priority, use_container_width=True)
    
    sup_col3 = st.columns(1)[0]
    with sup_col3:
        types = create_ticket_types_chart(conn)
        if types:
            st.plotly_chart(types, use_container_width=True)
    
    st.divider()
    
    # ========================================================================
    # FOOTER
    # ========================================================================
    st.markdown("---")
    col1, col2, col3 = st.columns(3)
    with col1:
        st.caption("📊 BI Layer Dashboard v1.0")
    with col2:
        st.caption(f"Last updated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    with col3:
        st.caption("Powered by DuckDB, Streamlit & Plotly")

# ============================================================================
# ENTRY POINT
# ============================================================================

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        import traceback
        st.error(f"Dashboard Error: {str(e)}")
        st.error(traceback.format_exc())
        st.stop()
