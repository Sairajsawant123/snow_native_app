# Domo Data Connector for Snowflake

This Snowflake Native App connects to Domo's API suite to fetch data directly into your Snowflake tables.

## Features
- 🔑 Secure OAuth2 authentication using Snowflake Secrets
- 🌐 Direct network access to api.domo.com
- 📁 List, fetch, and manage Domo datasets
- 🔍 Execute SQL queries against Domo data
- 📊 Automatic table creation with schema inference
- 🖥️ User-friendly Streamlit interface

## Supported Domo APIs [citation:5][citation:6]
- Dataset API (/v1/datasets)
- Query API (/v1/query/execute)
- Stream API (/v1/streams)
- User API (/v1/users)
- Any custom Domo API endpoint

## Prerequisites
- Domo Developer Account
- Domo Client ID and Client Secret (with Application scope)
- Snowflake account with warehouse

## Installation
1. Install the app from Snowflake Marketplace
2. Add your Domo credentials when prompted
3. Configure network access to api.domo.com
4. Start fetching data!