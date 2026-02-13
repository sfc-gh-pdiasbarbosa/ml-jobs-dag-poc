"""
Data loading utilities for ML Jobs.
Demonstrates hierarchical imports in Snowflake ML Jobs.
"""
import os
import json
import pickle
from datetime import datetime
from typing import Any, Dict, Optional

import snowflake.snowpark as snowpark
from snowflake.snowpark import Session


def get_session() -> Session:
    """Get the active Snowpark session from ML Job context."""
    return snowpark.context.get_active_session()


def load_data(
    table_name: str,
    limit: Optional[int] = None,
    session: Optional[Session] = None
) -> snowpark.DataFrame:
    """
    Load data from a Snowflake table.
    
    Args:
        table_name: Fully qualified table name (DB.SCHEMA.TABLE)
        limit: Optional row limit for testing
        session: Optional session, uses active session if not provided
    
    Returns:
        Snowpark DataFrame
    """
    if session is None:
        session = get_session()
    
    df = session.table(table_name)
    
    if limit:
        df = df.limit(limit)
    
    return df


def save_results(
    data: Dict[str, Any],
    filename: str,
    stage_path: str = "@ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE"
) -> str:
    """
    Save results to a stage as JSON.
    
    Args:
        data: Dictionary to save
        filename: Name of the output file
        stage_path: Stage location to save to
    
    Returns:
        Full path to saved file
    """
    session = get_session()
    
    # Add metadata
    data["_saved_at"] = datetime.utcnow().isoformat()
    data["_filename"] = filename
    
    # Write to local temp, then PUT to stage
    local_path = f"/tmp/{filename}"
    with open(local_path, "w") as f:
        json.dump(data, f, indent=2, default=str)
    
    # Upload to stage
    session.file.put(
        local_path,
        stage_path,
        auto_compress=False,
        overwrite=True
    )
    
    full_path = f"{stage_path}/{filename}"
    print(f"Results saved to: {full_path}")
    return full_path


def load_results(
    filename: str,
    stage_path: str = "@ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE"
) -> Dict[str, Any]:
    """
    Load results from a stage JSON file.
    
    Args:
        filename: Name of the file to load
        stage_path: Stage location to load from
    
    Returns:
        Dictionary with loaded data
    """
    session = get_session()
    
    # GET from stage to local
    local_dir = "/tmp/ml_results"
    os.makedirs(local_dir, exist_ok=True)
    
    full_stage_path = f"{stage_path}/{filename}"
    session.file.get(full_stage_path, local_dir)
    
    local_path = f"{local_dir}/{filename}"
    with open(local_path, "r") as f:
        data = json.load(f)
    
    return data


def save_model(
    model: Any,
    model_name: str,
    stage_path: str = "@ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE"
) -> str:
    """
    Save a trained model to stage using pickle.
    
    Args:
        model: The trained model object
        model_name: Name for the model file
        stage_path: Stage location to save to
    
    Returns:
        Full path to saved model
    """
    session = get_session()
    
    filename = f"{model_name}.pkl"
    local_path = f"/tmp/{filename}"
    
    with open(local_path, "wb") as f:
        pickle.dump(model, f)
    
    session.file.put(
        local_path,
        stage_path,
        auto_compress=False,
        overwrite=True
    )
    
    full_path = f"{stage_path}/{filename}"
    print(f"Model saved to: {full_path}")
    return full_path


def load_model(
    model_name: str,
    stage_path: str = "@ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE"
) -> Any:
    """
    Load a trained model from stage.
    
    Args:
        model_name: Name of the model file (without .pkl extension)
        stage_path: Stage location to load from
    
    Returns:
        The loaded model object
    """
    session = get_session()
    
    filename = f"{model_name}.pkl"
    local_dir = "/tmp/ml_models"
    os.makedirs(local_dir, exist_ok=True)
    
    full_stage_path = f"{stage_path}/{filename}"
    session.file.get(full_stage_path, local_dir)
    
    local_path = f"{local_dir}/{filename}"
    with open(local_path, "rb") as f:
        model = pickle.load(f)
    
    return model
