"""
Configuration settings for ML Jobs PoC.
Centralized configuration for database, stages, and model parameters.
"""
from dataclasses import dataclass
from typing import Dict, Any


@dataclass
class Config:
    """Configuration settings for ML Jobs."""
    
    # Database settings
    DATABASE: str = "ML_JOBS_POC"
    SCHEMA: str = "PUBLIC"
    
    # Stage settings
    CODE_STAGE: str = "@ML_JOBS_POC.PUBLIC.ML_CODE_STAGE"
    PAYLOAD_STAGE: str = "@ML_JOBS_POC.PUBLIC.ML_PAYLOAD_STAGE"
    
    # Compute Pool
    COMPUTE_POOL: str = "ML_JOBS_POC_POOL"
    
    # Model settings
    MODEL_NAME: str = "poc_model"
    MODEL_VERSION: str = "v1"
    
    # Training parameters
    TRAIN_TEST_SPLIT: float = 0.2
    RANDOM_STATE: int = 42
    
    # Feature columns (customize based on your data)
    FEATURE_COLUMNS: tuple = (
        "feature_1",
        "feature_2", 
        "feature_3",
    )
    TARGET_COLUMN: str = "target"
    
    # Output filenames
    TRAINING_METRICS_FILE: str = "training_metrics.json"
    EVALUATION_RESULTS_FILE: str = "evaluation_results.json"
    
    @classmethod
    def get_full_table_name(cls, table_name: str) -> str:
        """Get fully qualified table name."""
        return f"{cls.DATABASE}.{cls.SCHEMA}.{table_name}"
    
    @classmethod
    def get_model_params(cls) -> Dict[str, Any]:
        """Get default model hyperparameters."""
        return {
            "n_estimators": 100,
            "max_depth": 10,
            "min_samples_split": 2,
            "min_samples_leaf": 1,
            "random_state": cls.RANDOM_STATE,
        }
    
    @classmethod
    def get_job_spec(cls) -> Dict[str, Any]:
        """Get ML Job specification template."""
        return {
            "compute_pool": cls.COMPUTE_POOL,
            "stage_name": cls.CODE_STAGE,
            "payload_stage": cls.PAYLOAD_STAGE,
        }
