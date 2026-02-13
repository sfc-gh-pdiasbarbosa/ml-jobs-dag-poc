# ML Jobs DAG PoC

A proof-of-concept demonstrating how to orchestrate Snowflake ML Jobs using native Snowflake Tasks in a DAG pattern.

## Overview

This project shows how to:
- Structure a Python ML project with hierarchical imports for Snowflake ML Jobs
- Use `submit_from_stage()` to run ML Jobs from code stored in a Snowflake stage
- Orchestrate multiple ML Jobs sequentially using Snowflake Tasks (DAG)
- Pass artifacts (models, metrics, data) between jobs via a payload stage

## Architecture

```
┌─────────────┐     ┌─────────────┐     ┌─────────────┐
│ ML_DAG_ROOT │────▶│ ML_JOB1_TASK│────▶│ ML_JOB2_TASK│
│  (trigger)  │     │ (training)  │     │ (evaluate)  │
└─────────────┘     └─────────────┘     └─────────────┘
                           │                   │
                           ▼                   ▼
                    ┌─────────────────────────────┐
                    │    ML_PAYLOAD_STAGE         │
                    │  - poc_model.pkl            │
                    │  - training_metrics.json    │
                    │  - test_data.json           │
                    │  - evaluation_results.json  │
                    └─────────────────────────────┘
```

## Project Structure

```
ml_jobs_dag_poc/
├── ml_project/                    # Python code uploaded to stage
│   ├── __init__.py
│   ├── config/
│   │   ├── __init__.py
│   │   └── config.py              # Configuration settings
│   ├── utils/
│   │   ├── __init__.py
│   │   └── helpers/
│   │       ├── __init__.py
│   │       └── data_helper.py     # Data loading/saving utilities
│   ├── procedures/                # Stored procedure handlers (no inline Python)
│   │   ├── __init__.py
│   │   ├── proc_job1.py           # Handler for RUN_JOB1_TRAINING()
│   │   └── proc_job2.py           # Handler for RUN_JOB2_EVALUATION()
│   ├── job1_train.py              # Job 1: Data prep & model training
│   └── job2_evaluate.py           # Job 2: Model evaluation
├── infrastructure/
│   └── setup.sql                  # SQL for manual setup
├── deploy.sh                      # Automated deployment script
└── README.md
```

## Prerequisites

- Snowflake account with ML Jobs enabled (Container Runtime)
- Snowflake CLI (`snow`) installed: `pip install snowflake-cli-labs`
- A configured Snowflake connection

## Quick Start

### 1. Deploy

```bash
# Clone the repo
git clone https://github.com/sfc-gh-pdiasbarbosa/ml-jobs-dag-poc.git
cd ml-jobs-dag-poc

# Deploy with default connection
./deploy.sh

# Or specify a connection
SF_CONNECTION=my_connection ./deploy.sh
```

### 2. Trigger the DAG

```bash
snow sql -q "EXECUTE TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT;" -c <connection>
```

### 3. Monitor Execution

```bash
# Check task history
snow sql -q "
SELECT NAME, STATE, SCHEDULED_TIME, COMPLETED_TIME 
FROM TABLE(ML_JOBS_POC.INFORMATION_SCHEMA.TASK_HISTORY(
    SCHEDULED_TIME_RANGE_START => DATEADD('hour', -1, CURRENT_TIMESTAMP())
)) 
WHERE NAME LIKE 'ML_%' 
ORDER BY SCHEDULED_TIME DESC;" -c <connection>

# View output files
snow sql -q "LIST @ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE;" -c <connection>
```

## Infrastructure Created

| Resource | Name | Description |
|----------|------|-------------|
| Database | `ML_JOBS_POC` | Main database |
| Schema | `PUBLIC` | Default schema |
| Stage | `ML_CODE_STAGE` | Python code storage |
| Stage | `ML_PAYLOAD_STAGE` | Model artifacts & results |
| Compute Pool | `ML_JOBS_POC_POOL` | CPU_X64_S, 1-2 nodes |
| Procedure | `RUN_JOB1_TRAINING()` | Submits training job |
| Procedure | `RUN_JOB2_EVALUATION()` | Submits evaluation job |
| Task | `ML_DAG_ROOT` | DAG trigger (scheduled daily 2 AM PT) |
| Task | `ML_JOB1_TASK` | Training task |
| Task | `ML_JOB2_TASK` | Evaluation task |

## Key Implementation Details

### Stored Procedures with IMPORTS (No Inline Python)

Stored procedures reference Python files from stage using `IMPORTS` instead of inline code.
This approach is required when inline Python is not allowed:

```sql
-- Procedure imports handler from stage file
CREATE OR REPLACE PROCEDURE RUN_JOB1_TRAINING()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.10'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python')
IMPORTS = ('@ML_CODE_STAGE/ml_project/procedures/proc_job1.py')
HANDLER = 'proc_job1.run_job';
```

The handler file (`proc_job1.py`) contains the actual logic:

```python
# ml_project/procedures/proc_job1.py
from snowflake.ml.jobs import submit_from_stage

def run_job(session) -> str:
    job = submit_from_stage(
        '@ML_CODE_STAGE/ml_project/',
        'ML_JOBS_POC_POOL',
        entrypoint='job1_train.py',
        stage_name='ML_PAYLOAD_STAGE',
        pip_requirements=['scikit-learn', 'numpy'],
        session=session,
    )
    job.wait()
    return f'Job completed: {job.id}'
```

### submit_from_stage() API

The correct API signature for `submit_from_stage()`:

```python
from snowflake.ml.jobs import submit_from_stage

job = submit_from_stage(
    '@STAGE/path/to/code/',      # source (positional) - stage path with code
    'COMPUTE_POOL_NAME',          # compute_pool (positional)
    entrypoint='script.py',       # entry point script
    stage_name='PAYLOAD_STAGE',   # stage for job artifacts
    pip_requirements=['pkg1'],    # additional pip packages
    session=session,              # Snowpark session
)

# Wait for completion
status = job.wait()  # Returns 'DONE' on success
```

### Hierarchical Imports

The project demonstrates hierarchical imports that work within ML Jobs:

```python
# In job1_train.py
from config.config import Config
from utils.helpers.data_helper import load_data, save_model
```

### Passing Data Between Jobs

Jobs communicate via the payload stage:
1. **Job 1** saves: `poc_model.pkl`, `poc_model_scaler.pkl`, `test_data.json`, `training_metrics.json`
2. **Job 2** loads these artifacts and saves: `evaluation_results.json`

## Customization

### Change Schedule

Edit the root task schedule:

```sql
ALTER TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT SET SCHEDULE = 'USING CRON 0 6 * * * America/New_York';
```

### Add More Jobs

1. Create a new Python script in `ml_project/`
2. Create a new stored procedure following the pattern in `setup.sql`
3. Create a new task with `AFTER` dependency on the previous task

## Cleanup

```sql
-- Suspend tasks first
ALTER TASK ML_JOBS_POC.PUBLIC.ML_DAG_ROOT SUSPEND;
ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB1_TASK SUSPEND;
ALTER TASK ML_JOBS_POC.PUBLIC.ML_JOB2_TASK SUSPEND;

-- Drop everything
DROP DATABASE ML_JOBS_POC;
DROP COMPUTE POOL ML_JOBS_POC_POOL;
```

## References

- [Snowflake ML Jobs Documentation](https://docs.snowflake.com/en/developer-guide/snowflake-ml/ml-jobs/overview)
- [Orchestrating ML Pipelines with ML Jobs](https://medium.com/snowflake/orchestrating-production-ml-pipelines-in-snowflake-via-ml-jobs-46def153f546)
