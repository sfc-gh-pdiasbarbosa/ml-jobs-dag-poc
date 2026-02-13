"""
Stored Procedure Handler for Job 1: Training

This module is imported by the stored procedure and contains
the handler function for submitting the ML training job.
"""
from snowflake.ml.jobs import submit_from_stage


def run_job(session) -> str:
    """
    Handler function for RUN_JOB1_TRAINING stored procedure.
    
    Submits Job 1 (training) to the ML Jobs compute pool and waits for completion.
    
    Args:
        session: Snowpark session passed by the stored procedure
        
    Returns:
        Status message indicating success or failure
    """
    print('Submitting Job 1: Training...')
    
    job = submit_from_stage(
        '@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE/ml_project/',
        'ML_JOBS_POC_POOL',
        entrypoint='job1_train.py',
        stage_name='ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE',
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
