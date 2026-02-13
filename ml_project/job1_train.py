"""
Job 1: Data Preparation and Model Training

This ML Job demonstrates:
- Hierarchical imports from the package
- Data loading from Snowflake
- Model training with scikit-learn
- Saving model and metrics to stage
"""
import sys
import json
from datetime import datetime

import numpy as np
from sklearn.model_selection import train_test_split
from sklearn.ensemble import RandomForestClassifier
from sklearn.preprocessing import StandardScaler

# Hierarchical imports from our package
from config.config import Config
from utils.helpers.data_helper import (
    get_session,
    load_data,
    save_results,
    save_model,
)


def prepare_data(df):
    """
    Prepare data for training.
    
    Args:
        df: Snowpark DataFrame
    
    Returns:
        X_train, X_test, y_train, y_test arrays
    """
    print("Preparing data for training...")
    
    # Convert to pandas for sklearn
    pdf = df.to_pandas()
    
    # Extract features and target
    feature_cols = list(Config.FEATURE_COLUMNS)
    target_col = Config.TARGET_COLUMN
    
    # Handle case where columns might not exist (for demo purposes)
    available_cols = [c for c in feature_cols if c in pdf.columns]
    if not available_cols:
        # Generate synthetic features for demo
        print("Generating synthetic features for demonstration...")
        n_samples = len(pdf) if len(pdf) > 0 else 1000
        np.random.seed(Config.RANDOM_STATE)
        X = np.random.randn(n_samples, 3)
        y = (X[:, 0] + X[:, 1] > 0).astype(int)
    else:
        X = pdf[available_cols].values
        y = pdf[target_col].values if target_col in pdf.columns else np.random.randint(0, 2, len(X))
    
    # Split data
    X_train, X_test, y_train, y_test = train_test_split(
        X, y,
        test_size=Config.TRAIN_TEST_SPLIT,
        random_state=Config.RANDOM_STATE,
    )
    
    print(f"Training samples: {len(X_train)}, Test samples: {len(X_test)}")
    return X_train, X_test, y_train, y_test


def train_model(X_train, y_train):
    """
    Train a RandomForest classifier.
    
    Args:
        X_train: Training features
        y_train: Training labels
    
    Returns:
        Trained model and scaler
    """
    print("Training model...")
    
    # Scale features
    scaler = StandardScaler()
    X_train_scaled = scaler.fit_transform(X_train)
    
    # Get model parameters from config
    model_params = Config.get_model_params()
    
    # Train model
    model = RandomForestClassifier(**model_params)
    model.fit(X_train_scaled, y_train)
    
    # Calculate training accuracy
    train_accuracy = model.score(X_train_scaled, y_train)
    print(f"Training accuracy: {train_accuracy:.4f}")
    
    return model, scaler, train_accuracy


def main():
    """Main entry point for Job 1."""
    print("=" * 60)
    print("ML Job 1: Data Preparation and Model Training")
    print(f"Started at: {datetime.utcnow().isoformat()}")
    print("=" * 60)
    
    try:
        session = get_session()
        print(f"Connected to Snowflake")
        
        # For demo: create synthetic data if no table exists
        # In production, you would load from an actual table
        print("\nStep 1: Loading/Generating data...")
        np.random.seed(Config.RANDOM_STATE)
        n_samples = 1000
        
        # Generate synthetic dataset
        X = np.random.randn(n_samples, 3)
        y = (X[:, 0] + X[:, 1] > 0).astype(int)
        
        # Split
        X_train, X_test, y_train, y_test = train_test_split(
            X, y,
            test_size=Config.TRAIN_TEST_SPLIT,
            random_state=Config.RANDOM_STATE,
        )
        
        print(f"Data loaded: {n_samples} samples")
        print(f"  Training: {len(X_train)}, Test: {len(X_test)}")
        
        # Train model
        print("\nStep 2: Training model...")
        model, scaler, train_accuracy = train_model(X_train, y_train)
        
        # Save model
        print("\nStep 3: Saving model to stage...")
        model_path = save_model(model, Config.MODEL_NAME)
        scaler_path = save_model(scaler, f"{Config.MODEL_NAME}_scaler")
        
        # Save test data for Job 2
        test_data = {
            "X_test": X_test.tolist(),
            "y_test": y_test.tolist(),
        }
        save_results(test_data, "test_data.json")
        
        # Save training metrics
        print("\nStep 4: Saving training metrics...")
        metrics = {
            "job_name": "job1_train",
            "model_name": Config.MODEL_NAME,
            "model_version": Config.MODEL_VERSION,
            "training_samples": len(X_train),
            "test_samples": len(X_test),
            "train_accuracy": float(train_accuracy),
            "model_params": Config.get_model_params(),
            "model_path": model_path,
            "scaler_path": scaler_path,
            "completed_at": datetime.utcnow().isoformat(),
            "status": "SUCCESS",
        }
        save_results(metrics, Config.TRAINING_METRICS_FILE)
        
        print("\n" + "=" * 60)
        print("Job 1 completed successfully!")
        print(f"Training accuracy: {train_accuracy:.4f}")
        print(f"Model saved to: {model_path}")
        print("=" * 60)
        
        return 0
        
    except Exception as e:
        print(f"\nERROR: Job 1 failed with error: {e}")
        import traceback
        traceback.print_exc()
        
        # Save error state
        error_metrics = {
            "job_name": "job1_train",
            "status": "FAILED",
            "error": str(e),
            "failed_at": datetime.utcnow().isoformat(),
        }
        try:
            save_results(error_metrics, Config.TRAINING_METRICS_FILE)
        except:
            pass
        
        return 1


if __name__ == "__main__":
    sys.exit(main())
