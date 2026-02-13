#!/bin/bash
# ============================================================================
# ML Jobs DAG PoC - Deployment Script
# ============================================================================
# This script deploys the ML Jobs DAG PoC to Snowflake:
# 1. Creates infrastructure (database, schema, stages, compute pool)
# 2. Uploads Python code to stage
# 3. Creates stored procedures and DAG tasks
# ============================================================================

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}/ml_project"
SQL_FILE="${SCRIPT_DIR}/infrastructure/setup.sql"

# Snowflake settings (can be overridden via environment variables)
SF_CONNECTION="${SF_CONNECTION:-aws_syd}"
SF_DATABASE="${SF_DATABASE:-ML_JOBS_POC}"
SF_SCHEMA="${SF_SCHEMA:-PUBLIC}"
SF_WAREHOUSE="${SF_WAREHOUSE:-COMPUTE_WH}"

echo "============================================================================"
echo "ML Jobs DAG PoC - Deployment"
echo "============================================================================"
echo ""

# ----------------------------------------------------------------------------
# Helper functions
# ----------------------------------------------------------------------------

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_snow_cli() {
    if ! command -v snow &> /dev/null; then
        log_error "Snowflake CLI (snow) not found. Please install it first."
        log_info "Install with: pip install snowflake-cli-labs"
        exit 1
    fi
    log_info "Snowflake CLI found: $(snow --version)"
}

# ----------------------------------------------------------------------------
# Step 1: Verify prerequisites
# ----------------------------------------------------------------------------

log_info "Step 1: Verifying prerequisites..."
check_snow_cli

if [ ! -d "${PROJECT_DIR}" ]; then
    log_error "Project directory not found: ${PROJECT_DIR}"
    exit 1
fi

if [ ! -f "${SQL_FILE}" ]; then
    log_error "SQL setup file not found: ${SQL_FILE}"
    exit 1
fi

log_info "Prerequisites verified."
echo ""

# ----------------------------------------------------------------------------
# Step 2: Create database and schema
# ----------------------------------------------------------------------------

log_info "Step 2: Creating database and schema..."

snow sql -q "CREATE DATABASE IF NOT EXISTS ${SF_DATABASE};" -c "${SF_CONNECTION}" || {
    log_error "Failed to create database"
    exit 1
}

snow sql -q "CREATE SCHEMA IF NOT EXISTS ${SF_DATABASE}.${SF_SCHEMA};" -c "${SF_CONNECTION}" || {
    log_error "Failed to create schema"
    exit 1
}

log_info "Database and schema created."
echo ""

# ----------------------------------------------------------------------------
# Step 3: Create stages
# ----------------------------------------------------------------------------

log_info "Step 3: Creating stages..."

snow sql -q "CREATE STAGE IF NOT EXISTS ${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE DIRECTORY = (ENABLE = TRUE);" -c "${SF_CONNECTION}" || {
    log_error "Failed to create code stage"
    exit 1
}

snow sql -q "CREATE STAGE IF NOT EXISTS ${SF_DATABASE}.${SF_SCHEMA}.ML_PAYLOAD_STAGE DIRECTORY = (ENABLE = TRUE);" -c "${SF_CONNECTION}" || {
    log_error "Failed to create payload stage"
    exit 1
}

log_info "Stages created."
echo ""

# ----------------------------------------------------------------------------
# Step 4: Upload Python code to stage
# ----------------------------------------------------------------------------

log_info "Step 4: Uploading Python code to stage..."

# Upload entire ml_project directory recursively
snow stage copy "${PROJECT_DIR}" "@${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project" \
    --recursive \
    --overwrite \
    -c "${SF_CONNECTION}" || {
    log_error "Failed to upload code to stage"
    exit 1
}

log_info "Code uploaded to stage."

# List uploaded files
log_info "Listing uploaded files:"
snow sql -q "LIST @${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project;" -c "${SF_CONNECTION}"
echo ""

# ----------------------------------------------------------------------------
# Step 5: Create compute pool
# ----------------------------------------------------------------------------

log_info "Step 5: Creating compute pool..."

snow sql -q "
CREATE COMPUTE POOL IF NOT EXISTS ML_JOBS_POC_POOL
    MIN_NODES = 1
    MAX_NODES = 2
    INSTANCE_FAMILY = CPU_X64_S
    AUTO_RESUME = TRUE
    AUTO_SUSPEND_SECS = 300;
" -c "${SF_CONNECTION}" || {
    log_warn "Failed to create compute pool. You may need ACCOUNTADMIN privileges."
    log_warn "Continuing with deployment..."
}

echo ""

# ----------------------------------------------------------------------------
# Step 6: Create stored procedures
# ----------------------------------------------------------------------------

log_info "Step 6: Creating stored procedures..."

# Create Job 1 procedure
snow sql -q "
CREATE OR REPLACE PROCEDURE ${SF_DATABASE}.${SF_SCHEMA}.RUN_JOB1_TRAINING()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.10'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python')
HANDLER = 'run_job'
AS
\$\$
def run_job(session):
    from snowflake.ml.jobs import submit_from_stage
    
    print('Submitting Job 1: Training...')
    
    job = submit_from_stage(
        stage_name='@${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project',
        entrypoint='job1_train.py',
        compute_pool='ML_JOBS_POC_POOL',
        stage_imports=['@${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project'],
        pip_requirements=['scikit-learn', 'numpy'],
        session=session,
    )
    
    job_id = job.id
    print(f'Job 1 submitted with ID: {job_id}')
    
    print('Waiting for Job 1 to complete...')
    final_status = job.wait()
    
    print(f'Job 1 completed with status: {final_status}')
    
    if final_status != 'DONE':
        logs = job.get_logs()
        raise Exception(f'Job 1 failed with status {final_status}. Logs: {logs}')
    
    return f'Job 1 completed successfully. Job ID: {job_id}'
\$\$;
" -c "${SF_CONNECTION}" || {
    log_error "Failed to create Job 1 procedure"
    exit 1
}

# Create Job 2 procedure
snow sql -q "
CREATE OR REPLACE PROCEDURE ${SF_DATABASE}.${SF_SCHEMA}.RUN_JOB2_EVALUATION()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.10'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python')
HANDLER = 'run_job'
AS
\$\$
def run_job(session):
    from snowflake.ml.jobs import submit_from_stage
    
    print('Submitting Job 2: Evaluation...')
    
    job = submit_from_stage(
        stage_name='@${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project',
        entrypoint='job2_evaluate.py',
        compute_pool='ML_JOBS_POC_POOL',
        stage_imports=['@${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE/ml_project'],
        pip_requirements=['scikit-learn', 'numpy'],
        session=session,
    )
    
    job_id = job.id
    print(f'Job 2 submitted with ID: {job_id}')
    
    print('Waiting for Job 2 to complete...')
    final_status = job.wait()
    
    print(f'Job 2 completed with status: {final_status}')
    
    if final_status != 'DONE':
        logs = job.get_logs()
        raise Exception(f'Job 2 failed with status {final_status}. Logs: {logs}')
    
    return f'Job 2 completed successfully. Job ID: {job_id}'
\$\$;
" -c "${SF_CONNECTION}" || {
    log_error "Failed to create Job 2 procedure"
    exit 1
}

log_info "Stored procedures created."
echo ""

# ----------------------------------------------------------------------------
# Step 7: Create DAG tasks
# ----------------------------------------------------------------------------

log_info "Step 7: Creating DAG tasks..."

# Root task
snow sql -q "
CREATE OR REPLACE TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_DAG_ROOT
    WAREHOUSE = ${SF_WAREHOUSE}
    SCHEDULE = 'USING CRON 0 2 * * * America/Los_Angeles'
AS
    SELECT 'ML DAG Started at ' || CURRENT_TIMESTAMP()::STRING AS status;
" -c "${SF_CONNECTION}" || {
    log_error "Failed to create root task"
    exit 1
}

# Job 1 task
snow sql -q "
CREATE OR REPLACE TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_JOB1_TASK
    WAREHOUSE = ${SF_WAREHOUSE}
    AFTER ${SF_DATABASE}.${SF_SCHEMA}.ML_DAG_ROOT
AS
    CALL ${SF_DATABASE}.${SF_SCHEMA}.RUN_JOB1_TRAINING();
" -c "${SF_CONNECTION}" || {
    log_error "Failed to create Job 1 task"
    exit 1
}

# Job 2 task
snow sql -q "
CREATE OR REPLACE TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_JOB2_TASK
    WAREHOUSE = ${SF_WAREHOUSE}
    AFTER ${SF_DATABASE}.${SF_SCHEMA}.ML_JOB1_TASK
AS
    CALL ${SF_DATABASE}.${SF_SCHEMA}.RUN_JOB2_EVALUATION();
" -c "${SF_CONNECTION}" || {
    log_error "Failed to create Job 2 task"
    exit 1
}

log_info "DAG tasks created."
echo ""

# ----------------------------------------------------------------------------
# Step 8: Resume tasks
# ----------------------------------------------------------------------------

log_info "Step 8: Resuming tasks..."

snow sql -q "ALTER TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_JOB2_TASK RESUME;" -c "${SF_CONNECTION}" || true
snow sql -q "ALTER TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_JOB1_TASK RESUME;" -c "${SF_CONNECTION}" || true
snow sql -q "ALTER TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_DAG_ROOT RESUME;" -c "${SF_CONNECTION}" || true

log_info "Tasks resumed."
echo ""

# ----------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------

echo "============================================================================"
echo -e "${GREEN}Deployment Complete!${NC}"
echo "============================================================================"
echo ""
echo "Infrastructure created:"
echo "  - Database: ${SF_DATABASE}"
echo "  - Schema: ${SF_DATABASE}.${SF_SCHEMA}"
echo "  - Code Stage: @${SF_DATABASE}.${SF_SCHEMA}.ML_CODE_STAGE"
echo "  - Payload Stage: @${SF_DATABASE}.${SF_SCHEMA}.ML_PAYLOAD_STAGE"
echo "  - Compute Pool: ML_JOBS_POC_POOL"
echo ""
echo "DAG Structure:"
echo "  ML_DAG_ROOT --> ML_JOB1_TASK --> ML_JOB2_TASK"
echo "  (trigger)       (training)       (evaluation)"
echo ""
echo "Next steps:"
echo "  1. Verify compute pool is ready:"
echo "     snow sql -q \"DESCRIBE COMPUTE POOL ML_JOBS_POC_POOL;\" -c ${SF_CONNECTION}"
echo ""
echo "  2. Manually trigger the DAG:"
echo "     snow sql -q \"EXECUTE TASK ${SF_DATABASE}.${SF_SCHEMA}.ML_DAG_ROOT;\" -c ${SF_CONNECTION}"
echo ""
echo "  3. Check task history:"
echo "     snow sql -q \"SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY()) WHERE NAME LIKE 'ML_%' ORDER BY SCHEDULED_TIME DESC LIMIT 10;\" -c ${SF_CONNECTION}"
echo ""
echo "  4. View results in payload stage:"
echo "     snow sql -q \"LIST @${SF_DATABASE}.${SF_SCHEMA}.ML_PAYLOAD_STAGE;\" -c ${SF_CONNECTION}"
echo ""
