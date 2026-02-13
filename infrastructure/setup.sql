-- ============================================================================
-- ML Jobs DAG PoC - Infrastructure Setup
-- ============================================================================
-- This script creates all necessary Snowflake objects for the ML Jobs DAG PoC:
-- - Database and Schema
-- - Stages for code and payloads
-- - Compute Pool for ML Jobs
-- - Stored Procedures for each job
-- - DAG with Tasks
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Step 1: Create Database and Schema
-- ----------------------------------------------------------------------------
CREATE DATABASE IF NOT EXISTS ML_JOBS_POC;
USE DATABASE ML_JOBS_POC;
CREATE SCHEMA IF NOT EXISTS PUBLIC;
USE SCHEMA PUBLIC;

-- ----------------------------------------------------------------------------
-- Step 2: Create Stages
-- ----------------------------------------------------------------------------

-- Stage for Python code (uploaded via snow stage copy)
CREATE STAGE IF NOT EXISTS ML_CODE_STAGE
    DIRECTORY = (ENABLE = TRUE)
    COMMENT = 'Stage for ML Job Python code';

-- Stage for ML payloads (models, metrics, intermediate data)
CREATE STAGE IF NOT EXISTS ML_PAYLOAD_STAGE
    DIRECTORY = (ENABLE = TRUE)
    COMMENT = 'Stage for ML Job payloads - models, metrics, results';

-- ----------------------------------------------------------------------------
-- Step 3: Create Compute Pool
-- ----------------------------------------------------------------------------

-- Note: Compute pool creation may require ACCOUNTADMIN or specific privileges
CREATE COMPUTE POOL IF NOT EXISTS ML_JOBS_POC_POOL
    MIN_NODES = 1
    MAX_NODES = 2
    INSTANCE_FAMILY = CPU_X64_S
    AUTO_RESUME = TRUE
    AUTO_SUSPEND_SECS = 300
    COMMENT = 'Compute pool for ML Jobs PoC';

-- Wait for compute pool to be ready (run manually if needed)
-- DESCRIBE COMPUTE POOL ML_JOBS_POC_POOL;

-- ----------------------------------------------------------------------------
-- Step 4: Create Stored Procedures for ML Jobs
-- ----------------------------------------------------------------------------

-- Procedure to run Job 1: Training
CREATE OR REPLACE PROCEDURE ML_JOBS_POC.PUBLIC.RUN_JOB1_TRAINING()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.10'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python')
HANDLER = 'run_job'
AS
$$
def run_job(session):
    from snowflake.ml.jobs import submit_from_stage
    import time
    
    print("Submitting Job 1: Training...")
    
    # Submit the ML Job from stage
    job = submit_from_stage(
        stage_name="@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE/ml_project",
        entrypoint="job1_train.py",
        compute_pool="ML_JOBS_POC_POOL",
        stage_imports=["@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE/ml_project"],
        pip_requirements=["scikit-learn", "numpy"],
        session=session,
    )
    
    job_id = job.id
    print(f"Job 1 submitted with ID: {job_id}")
    
    # Wait for job completion
    print("Waiting for Job 1 to complete...")
    final_status = job.wait()
    
    print(f"Job 1 completed with status: {final_status}")
    
    if final_status != "DONE":
        # Get logs for debugging
        logs = job.get_logs()
        raise Exception(f"Job 1 failed with status {final_status}. Logs: {logs}")
    
    return f"Job 1 completed successfully. Job ID: {job_id}"
$$;


-- Procedure to run Job 2: Evaluation
CREATE OR REPLACE PROCEDURE ML_JOBS_POC.PUBLIC.RUN_JOB2_EVALUATION()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.10'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python')
HANDLER = 'run_job'
AS
$$
def run_job(session):
    from snowflake.ml.jobs import submit_from_stage
    import time
    
    print("Submitting Job 2: Evaluation...")
    
    # Submit the ML Job from stage
    job = submit_from_stage(
        stage_name="@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE/ml_project",
        entrypoint="job2_evaluate.py",
        compute_pool="ML_JOBS_POC_POOL",
        stage_imports=["@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE/ml_project"],
        pip_requirements=["scikit-learn", "numpy"],
        session=session,
    )
    
    job_id = job.id
    print(f"Job 2 submitted with ID: {job_id}")
    
    # Wait for job completion
    print("Waiting for Job 2 to complete...")
    final_status = job.wait()
    
    print(f"Job 2 completed with status: {final_status}")
    
    if final_status != "DONE":
        # Get logs for debugging
        logs = job.get_logs()
        raise Exception(f"Job 2 failed with status {final_status}. Logs: {logs}")
    
    return f"Job 2 completed successfully. Job ID: {job_id}"
$$;


-- ----------------------------------------------------------------------------
-- Step 5: Create DAG with Tasks
-- ----------------------------------------------------------------------------

-- Root task (DAG trigger) - runs on schedule or manually
CREATE OR REPLACE TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT
    WAREHOUSE = COMPUTE_WH  -- Change to your warehouse
    SCHEDULE = 'USING CRON 0 2 * * * America/Los_Angeles'  -- Daily at 2 AM PT
    COMMENT = 'Root task for ML Jobs DAG - triggers the pipeline'
AS
    SELECT 'ML DAG Started at ' || CURRENT_TIMESTAMP()::STRING AS status;


-- Task 1: Training (depends on root)
CREATE OR REPLACE TASK ML_JOBS_POC.PUBLIC.ML_JOB1_TASK
    WAREHOUSE = COMPUTE_WH  -- Change to your warehouse
    AFTER ML_JOBS_POC.PUBLIC.ML_DAG_ROOT
    COMMENT = 'Task to run ML Job 1: Model Training'
AS
    CALL ML_JOBS_POC.PUBLIC.RUN_JOB1_TRAINING();


-- Task 2: Evaluation (depends on Task 1)
CREATE OR REPLACE TASK ML_JOBS_POC.PUBLIC.ML_JOB2_TASK
    WAREHOUSE = COMPUTE_WH  -- Change to your warehouse
    AFTER ML_JOBS_POC.PUBLIC.ML_JOB1_TASK
    COMMENT = 'Task to run ML Job 2: Model Evaluation'
AS
    CALL ML_JOBS_POC.PUBLIC.RUN_JOB2_EVALUATION();


-- ----------------------------------------------------------------------------
-- Step 6: Resume Tasks (Tasks are created in suspended state)
-- ----------------------------------------------------------------------------

-- Resume tasks in reverse dependency order
ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB2_TASK RESUME;
ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB1_TASK RESUME;
ALTER TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT RESUME;


-- ============================================================================
-- Utility Commands (Run manually as needed)
-- ============================================================================

-- View DAG structure
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_DEPENDENTS(
--     TASK_NAME => 'ML_JOBS_POC.PUBLIC.ML_DAG_ROOT',
--     RECURSIVE => TRUE
-- ));

-- Check task history
-- SELECT *
-- FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
--     SCHEDULED_TIME_RANGE_START => DATEADD('hour', -24, CURRENT_TIMESTAMP()),
--     TASK_NAME => 'ML_DAG_ROOT'
-- ))
-- ORDER BY SCHEDULED_TIME DESC;

-- Manually trigger the DAG
-- EXECUTE TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT;

-- Suspend all tasks (for maintenance)
-- ALTER TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT SUSPEND;
-- ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB1_TASK SUSPEND;
-- ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB2_TASK SUSPEND;

-- View compute pool status
-- DESCRIBE COMPUTE POOL ML_JOBS_POC_POOL;
-- SHOW COMPUTE POOLS;

-- List files in stages
-- LIST @ML_JOBS_POC.PUBLIC.ML_CODE_STAGE;
-- LIST @ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE;

-- Clean up (DANGER: removes everything)
-- DROP TASK IF EXISTS ML_JOBS_POC.PUBLIC.ML_JOB2_TASK;
-- DROP TASK IF EXISTS ML_JOBS_POC.PUBLIC.ML_JOB1_TASK;
-- DROP TASK IF EXISTS ML_JOBS_POC.PUBLIC.ML_DAG_ROOT;
-- DROP PROCEDURE IF EXISTS ML_JOBS_POC.PUBLIC.RUN_JOB2_EVALUATION();
-- DROP PROCEDURE IF EXISTS ML_JOBS_POC.PUBLIC.RUN_JOB1_TRAINING();
-- DROP COMPUTE POOL IF EXISTS ML_JOBS_POC_POOL;
-- DROP STAGE IF EXISTS ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE;
-- DROP STAGE IF EXISTS ML_JOBS_POC.PUBLIC.ML_CODE_STAGE;
-- DROP DATABASE IF EXISTS ML_JOBS_POC;
