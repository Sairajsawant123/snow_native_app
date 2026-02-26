# app/streamlit_app.py

import streamlit as st
from snowflake.snowpark.context import get_active_session
from snowflake.permissions import request_reference
import pandas as pd
import json

session = get_active_session()

st.set_page_config(
    page_title="Domo Data Connector",
    page_icon="📊",
    layout="wide"
)

st.title("📊 Domo Data Connector for Snowflake")
st.markdown("Fetch data from Domo APIs and store it directly in Snowflake")

# ============================================
# CONFIGURATION SECTION
# ============================================
with st.expander("🔧 Step 1: Configure Domo Connection", expanded=True):
    st.markdown("""
    To connect to Domo, you need:
    1. **Domo Client ID and Client Secret** (from developer.domo.com) [citation:1][citation:2]
    2. **Network access** to api.domo.com
    """)
    
    col1, col2 = st.columns(2)
    
    with col1:
        st.subheader("🔑 API Credentials")
        if st.button("Add Domo API Credentials", use_container_width=True):
            request_reference('domo_api_secret')
            st.info("Enter your Domo Client ID and Client Secret")
        
        st.caption("""
        **How to get credentials:** [citation:1]
        1. Go to developer.domo.com
        2. Navigate to Manage Client IDs
        3. Create a new client with 'Application' scope
        4. Copy Client ID and Secret
        """)
    
    with col2:
        st.subheader("🌐 Network Access")
        if st.button("Configure Domo Network Access", use_container_width=True):
            request_reference('domo_eai')
            st.info("Allow access to api.domo.com:443")
    
    # Show connection status
    st.divider()
    st.subheader("📡 Connection Status")
    st.info("""
    ✅ Supported Domo APIs include: [citation:5][citation:6]
    - Dataset management (/v1/datasets)
    - Data queries (/v1/query/execute)
    - Stream operations (/v1/streams)
    - User management (/v1/users)
    """)

# ============================================
# DATA FETCHING SECTION
# ============================================
st.header("📥 Step 2: Fetch Data from Domo")

# Create tabs for different Domo operations
tab1, tab2, tab3 = st.tabs(["📁 Datasets", "🔍 SQL Query", "⚙️ Advanced API"])

with tab1:
    st.subheader("List or Fetch Domo Datasets")
    
    col1, col2 = st.columns([2, 1])
    
    with col1:
        dataset_action = st.radio(
            "Choose action:",
            ["List all datasets", "Get specific dataset", "Export dataset data"]
        )
        
        if dataset_action == "List all datasets":
            endpoint = "/v1/datasets"
            limit = st.number_input("Limit results", min_value=1, max_value=500, value=50)
            endpoint += f"?limit={limit}"
            
        elif dataset_action == "Get specific dataset":
            dataset_id = st.text_input("Dataset ID", placeholder="e.g., 12345678-1234-1234-1234-123456789012")
            endpoint = f"/v1/datasets/{dataset_id}"
            
        else:  # Export dataset data
            dataset_id = st.text_input("Dataset ID", placeholder="Enter dataset ID to export")
            include_csv = st.checkbox("Include CSV download link", value=False)
            endpoint = f"/v1/datasets/{dataset_id}/data"
            if include_csv:
                endpoint += "?includeCsv=true"
    
    with col2:
        table_name = st.text_input(
            "Target Snowflake Table",
            value="domo_datasets",
            key="dataset_table"
        )
    
    if st.button("🚀 Fetch Datasets", type="primary", use_container_width=True):
        with st.spinner("Fetching from Domo..."):
            try:
                result = session.sql(
                    f"CALL core.fetch_domo_data('{endpoint}', '{table_name}')"
                ).collect()
                
                st.success(result[0][0])
                
                # Show preview
                preview_df = session.sql(f"SELECT * FROM {table_name} LIMIT 10").to_pandas()
                st.dataframe(preview_df, use_container_width=True)
                
                # Show count
                count = session.sql(f"SELECT COUNT(*) FROM {table_name}").collect()[0][0]
                st.metric("Total records", count)
                
            except Exception as e:
                st.error(f"Error: {str(e)}")

with tab2:
    st.subheader("Run SQL Query on Domo Data")
    st.markdown("Execute SQL queries directly against Domo datasets [citation:5]")
    
    col1, col2 = st.columns([3, 1])
    
    with col1:
        sql_query = st.text_area(
            "SQL Query",
            value="SELECT * FROM table LIMIT 100",
            height=100,
            help="Use standard SQL syntax"
        )
        
        # Wrap query in Domo's query endpoint format
        payload = json.dumps({
            "sql": sql_query
        })
    
    with col2:
        query_table = st.text_input(
            "Target Table",
            value="domo_query_results",
            key="query_table"
        )
    
    if st.button("🚀 Execute Query", type="primary"):
        with st.spinner("Executing query on Domo..."):
            try:
                result = session.sql(
                    f"CALL core.fetch_domo_data('/v1/query/execute', '{query_table}', 'POST', '{payload}')"
                ).collect()
                
                st.success(result[0][0])
                
                # Show results
                preview_df = session.sql(f"SELECT * FROM {query_table} LIMIT 10").to_pandas()
                st.dataframe(preview_df, use_container_width=True)
                
            except Exception as e:
                st.error(f"Error: {str(e)}")

with tab3:
    st.subheader("Advanced Domo API Call")
    st.markdown("Call any Domo API endpoint directly [citation:6]")
    
    col1, col2 = st.columns(2)
    
    with col1:
        adv_endpoint = st.text_input(
            "API Endpoint",
            value="/v1/users",
            help="Full endpoint path starting with /v1/"
        )
        
        http_method = st.selectbox(
            "HTTP Method",
            ["GET", "POST", "PUT", "DELETE"]
        )
    
    with col2:
        adv_table = st.text_input(
            "Target Table",
            value="domo_api_response",
            key="adv_table"
        )
        
        if http_method in ["POST", "PUT"]:
            payload_input = st.text_area(
                "JSON Payload",
                value='{}',
                height=150
            )
        else:
            payload_input = None
    
    if st.button("🚀 Call Domo API", type="primary"):
        with st.spinner("Calling Domo API..."):
            try:
                if payload_input:
                    result = session.sql(
                        f"CALL core.fetch_domo_data('{adv_endpoint}', '{adv_table}', '{http_method}', '{payload_input}')"
                    ).collect()
                else:
                    result = session.sql(
                        f"CALL core.fetch_domo_data('{adv_endpoint}', '{adv_table}', '{http_method}', NULL)"
                    ).collect()
                
                st.success(result[0][0])
                
                # Show preview
                preview_df = session.sql(f"SELECT * FROM {adv_table} LIMIT 10").to_pandas()
                st.dataframe(preview_df, use_container_width=True)
                
            except Exception as e:
                st.error(f"Error: {str(e)}")

# ============================================
# DOCUMENTATION SIDEBAR
# ============================================
with st.sidebar:
    st.image("https://www.snowflake.com/wp-content/uploads/2022/07/Snowflake_Logo-768x203.png", width=200)
    st.header("📚 Domo API Guide")
    
    st.subheader("Common Domo Endpoints")
    st.markdown("""
    **Dataset APIs** [citation:5][citation:6]
    - `GET /v1/datasets` - List all datasets
    - `GET /v1/datasets/{id}` - Get dataset metadata
    - `GET /v1/datasets/{id}/data` - Export dataset data
    - `POST /v1/datasets` - Create new dataset
    
    **Query API** [citation:5]
    - `POST /v1/query/execute` - Run SQL query
    
    **Stream APIs**
    - `GET /v1/streams` - List streams
    - `POST /v1/streams` - Create stream
    
    **User APIs**
    - `GET /v1/users` - List users
    - `POST /v1/users` - Create user
    """)
    
    st.divider()
    
    st.subheader("🔐 Getting Credentials")
    st.markdown("""
    1. Go to [developer.domo.com](https://developer.domo.com)
    2. Click "Manage Client IDs"
    3. Create new client with scope "Application"
    4. Save Client ID and Secret [citation:1]
    """)