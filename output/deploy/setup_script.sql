-- app/setup_script.sql

-- ============================================
-- STEP 1: CREATE APPLICATION ROLES FIRST
-- ============================================
CREATE APPLICATION ROLE IF NOT EXISTS app_admin;
CREATE APPLICATION ROLE IF NOT EXISTS app_user;

-- ============================================
-- STEP 2: CREATE SCHEMA AND GRANT ACCESS
-- ============================================
CREATE OR ALTER VERSIONED SCHEMA core;
GRANT USAGE ON SCHEMA core TO APPLICATION ROLE app_admin;

-- ============================================
-- STEP 3: CREATE CONFIGURATION TABLE
-- ============================================
CREATE TABLE IF NOT EXISTS core.config (
    key STRING,
    value STRING,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);
GRANT SELECT, INSERT, UPDATE ON TABLE core.config TO APPLICATION ROLE app_admin;

-- Insert default config
INSERT INTO core.config (key, value) 
SELECT 'domo_api_host', 'api.domo.com'
WHERE NOT EXISTS (SELECT 1 FROM core.config WHERE key = 'domo_api_host');

-- ============================================
-- STEP 4: CREATE REFERENCE CALLBACK PROCEDURES
-- ============================================

-- This procedure handles binding references
CREATE OR REPLACE PROCEDURE core.register_reference(ref_name STRING, operation STRING, ref_or_alias STRING)
RETURNS STRING
LANGUAGE SQL
AS $$
BEGIN
  CASE (operation)
    WHEN 'ADD' THEN
      SELECT SYSTEM$SET_REFERENCE(:ref_name, :ref_or_alias);
    WHEN 'REMOVE' THEN
      SELECT SYSTEM$REMOVE_REFERENCE(:ref_name);
    ELSE
      RETURN 'Unknown operation: ' || operation;
  END CASE;
  RETURN 'Success';
END;
$$;
GRANT USAGE ON PROCEDURE core.register_reference(STRING, STRING, STRING) TO APPLICATION ROLE app_admin;

-- This procedure configures how the UI presents reference setup
CREATE OR REPLACE PROCEDURE core.get_config_for_ref(ref_name STRING)
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = 3.10
PACKAGES = ('snowflake-snowpark-python')
HANDLER = 'main'
AS $$
import json

def main(session, ref_name):
    if 'secret' in ref_name.lower():
        return json.dumps({
            "type": "CONFIGURATION",
            "payload": {
                "type": "PASSWORD"
            }
        })
    elif 'eai' in ref_name.lower():
        return json.dumps({
            "type": "CONFIGURATION",
            "payload": {
                "host_ports": ["api.domo.com:443"],
                "allowed_secrets": "ALL"
            }
        })
    return json.dumps({"type": "ERROR"})
$$;
GRANT USAGE ON PROCEDURE core.get_config_for_ref(STRING) TO APPLICATION ROLE app_admin;

-- ============================================
-- STEP 5: CREATE DATA FETCH PROCEDURES (WITH DISTINCT NAMES)
-- ============================================

-- Main procedure with all parameters (4 args: endpoint, table, method, payload)
CREATE OR REPLACE PROCEDURE core.fetch_domo_data_advanced(
    endpoint STRING,
    target_table STRING,
    method STRING,
    payload STRING
)
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = 3.10
PACKAGES = ('snowflake-snowpark-python', 'requests')
HANDLER = 'run'
AS
$$
import requests
import json
import base64

def run(session, endpoint: str, target_table: str, method: str, payload: str):
    try:
        # Check if references are bound before using them
        try:
            # Try to get the secret - this will fail if not bound
            cred = session.sql("SELECT SYSTEM$GET_REFERENCE('domo_api_secret') as ref").collect()
            if not cred or not cred[0]['REF']:
                return "Error: Domo API credentials not configured. Please go to the app UI and add your credentials first."
        except:
            return "Error: References not configured. Please set up Domo credentials and network access in the app UI first."
        
        # Now get the actual secret value
        secret_result = session.sql("SELECT SYSTEM$GET_REFERENCE('domo_api_secret') as ref").collect()
        secret_json = json.loads(secret_result[0]['REF'])
        client_id = secret_json['username']
        client_secret = secret_json['password']
        
        # Get OAuth token
        auth_string = f"{client_id}:{client_secret}"
        auth_b64 = base64.b64encode(auth_string.encode()).decode()
        
        auth_response = requests.post(
            'https://api.domo.com/oauth/token',
            headers={
                'Authorization': f'Basic {auth_b64}',
                'Content-Type': 'application/x-www-form-urlencoded'
            },
            data='grant_type=client_credentials',
            timeout=30
        )
        auth_response.raise_for_status()
        access_token = auth_response.json().get('access_token')
        
        if not access_token:
            return "Error: Could not obtain access token from Domo"
        
        # Check EAI by making a test call
        headers = {
            'Authorization': f'Bearer {access_token}',
            'Content-Type': 'application/json',
            'Accept': 'application/json'
        }
        
        full_url = f"https://api.domo.com{endpoint}"
        
        if method.upper() == 'GET':
            response = requests.get(full_url, headers=headers, timeout=60)
        else:
            payload_dict = json.loads(payload) if payload else {}
            response = requests.request(method.upper(), full_url, headers=headers, 
                                      json=payload_dict, timeout=60)
        
        response.raise_for_status()
        data = response.json()
        
        # Process response
        if isinstance(data, dict) and 'rows' in data and 'columns' in data:
            columns = [col['name'] for col in data['columns']]
            rows = data['rows']
            records = []
            for row in rows:
                record = {}
                for i, col in enumerate(columns):
                    record[col] = row[i] if i < len(row) else None
                records.append(record)
            
            df = session.create_dataframe(records)
            df.write.mode('overwrite').save_as_table(target_table)
            return f"Success: Saved {len(records)} rows from query to {target_table}"
        
        elif isinstance(data, list):
            df = session.create_dataframe(data)
            df.write.mode('overwrite').save_as_table(target_table)
            return f"Success: Saved {len(data)} items to {target_table}"
        
        elif isinstance(data, dict):
            df = session.create_dataframe([data])
            df.write.mode('overwrite').save_as_table(target_table)
            return f"Success: Saved data to {target_table}"
        
        else:
            df = session.create_dataframe([{'response_json': json.dumps(data)}])
            df.write.mode('overwrite').save_as_table(target_table)
            return f"Success: Saved raw JSON response to {target_table}"
            
    except requests.exceptions.RequestException as e:
        return f"Error calling Domo API: {str(e)}"
    except Exception as e:
        return f"Error: {str(e)}"
$$;

GRANT USAGE ON PROCEDURE core.fetch_domo_data_advanced(STRING, STRING, STRING, STRING) TO APPLICATION ROLE app_admin;

-- Simple version with just endpoint and table (2 args)
CREATE OR REPLACE PROCEDURE core.fetch_domo_data_simple(endpoint STRING, table_name STRING)
RETURNS STRING
LANGUAGE SQL
AS $$
CALL core.fetch_domo_data_advanced(:endpoint, :table_name, 'GET', NULL);
$$;
GRANT USAGE ON PROCEDURE core.fetch_domo_data_simple(STRING, STRING) TO APPLICATION ROLE app_admin;

-- Create a unified procedure that handles both cases (optional)
CREATE OR REPLACE PROCEDURE core.fetch_domo_data(endpoint STRING, table_name STRING, method STRING DEFAULT 'GET', payload STRING DEFAULT NULL)
RETURNS STRING
LANGUAGE SQL
AS $$
BEGIN
  IF (method = 'GET' AND payload IS NULL) THEN
    CALL core.fetch_domo_data_simple(:endpoint, :table_name);
  ELSE
    CALL core.fetch_domo_data_advanced(:endpoint, :table_name, :method, :payload);
  END IF;
END;
$$;
GRANT USAGE ON PROCEDURE core.fetch_domo_data(STRING, STRING, STRING, STRING) TO APPLICATION ROLE app_admin;

-- ============================================
-- STEP 6: CREATE STREAMLIT VIEW
-- ============================================
-- ============================================
-- STEP 6: CREATE STREAMLIT VIEW
-- ============================================
CREATE OR REPLACE STREAMLIT core.streamlit_app
  FROM '/app/'
  MAIN_FILE = 'streamlit_app.py'
  TITLE = 'Domo Data Connector'
  COMMENT = 'Connect to Domo API and fetch data';

GRANT USAGE ON STREAMLIT core.streamlit_app TO APPLICATION ROLE app_admin;
SELECT 'Domo Native App installed successfully!' as STATUS;