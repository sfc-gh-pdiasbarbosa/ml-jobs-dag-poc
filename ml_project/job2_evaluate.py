"""
Job 2: Model Evaluation

This ML Job demonstrates:
- Loading model artifacts from Job 1
- Evaluating model performance
- Generating classification metrics
- Saving evaluation results to stage
"""
import sys
import json
from datetime import datetime

import numpy as np
from sklearn.metrics import (
    accuracy_score,
    precision_score,
    recall_score,
    f1_score,
    confusion_matrix,
    classification_report,
)

# Hierarchical imports from our package
from config.config import Config
from utils.helpers.data_helper import (
    get_session,
    load_results,
    load_model,
    save_results,
)


def evaluate_model(model, scaler, X_test, y_test):
    """
    Evaluate model performance on test data.
    
    Args:
        model: Trained model
        scaler: Fitted scaler
        X_test: Test features
        y_test: Test labels
    
    Returns:
        Dictionary of evaluation metrics
    """
    print("Evaluating model on test data...")
    
    # Scale test features
    X_test_scaled = scaler.transform(X_test)
    
    # Make predictions
    y_pred = model.predict(X_test_scaled)
    y_proba = model.predict_proba(X_test_scaled)
    
    # Calculate metrics
    metrics = {
        "accuracy": float(accuracy_score(y_test, y_pred)),
        "precision": float(precision_score(y_test, y_pred, average='weighted', zero_division=0)),
        "recall": float(recall_score(y_test, y_pred, average='weighted', zero_division=0)),
        "f1_score": float(f1_score(y_test, y_pred, average='weighted', zero_division=0)),
    }
    
    # Confusion matrix
    cm = confusion_matrix(y_test, y_pred)
    metrics["confusion_matrix"] = cm.tolist()
    
    # Classification report
    report = classification_report(y_test, y_pred, output_dict=True, zero_division=0)
    metrics["classification_report"] = report
    
    # Feature importances (if available)
    if hasattr(model, 'feature_importances_'):
        metrics["feature_importances"] = model.feature_importances_.tolist()
    
    return metrics, y_pred, y_proba


def main():
    """Main entry point for Job 2."""
    print("=" * 60)
    print("ML Job 2: Model Evaluation")
    print(f"Started at: {datetime.utcnow().isoformat()}")
    print("=" * 60)
    
    try:
        session = get_session()
        print(f"Connected to Snowflake")
        
        # Load training metrics from Job 1
        print("\nStep 1: Loading training metrics from Job 1...")
        training_metrics = load_results(Config.TRAINING_METRICS_FILE)
        
        if training_metrics.get("status") != "SUCCESS":
            raise ValueError(f"Job 1 did not complete successfully: {training_metrics.get('status')}")
        
        print(f"  Job 1 completed at: {training_metrics.get('completed_at')}")
        print(f"  Training accuracy: {training_metrics.get('train_accuracy', 'N/A')}")
        
        # Load model and scaler
        print("\nStep 2: Loading trained model...")
        model = load_model(Config.MODEL_NAME)
        scaler = load_model(f"{Config.MODEL_NAME}_scaler")
        print(f"  Model loaded: {Config.MODEL_NAME}")
        
        # Load test data
        print("\nStep 3: Loading test data...")
        test_data = load_results("test_data.json")
        X_test = np.array(test_data["X_test"])
        y_test = np.array(test_data["y_test"])
        print(f"  Test samples: {len(X_test)}")
        
        # Evaluate model
        print("\nStep 4: Evaluating model...")
        eval_metrics, y_pred, y_proba = evaluate_model(model, scaler, X_test, y_test)
        
        # Print results
        print("\n" + "-" * 40)
        print("Evaluation Results:")
        print("-" * 40)
        print(f"  Accuracy:  {eval_metrics['accuracy']:.4f}")
        print(f"  Precision: {eval_metrics['precision']:.4f}")
        print(f"  Recall:    {eval_metrics['recall']:.4f}")
        print(f"  F1 Score:  {eval_metrics['f1_score']:.4f}")
        print("-" * 40)
        
        # Save evaluation results
        print("\nStep 5: Saving evaluation results...")
        results = {
            "job_name": "job2_evaluate",
            "model_name": Config.MODEL_NAME,
            "model_version": Config.MODEL_VERSION,
            "test_samples": len(X_test),
            "metrics": eval_metrics,
            "training_metrics_summary": {
                "train_accuracy": training_metrics.get("train_accuracy"),
                "training_samples": training_metrics.get("training_samples"),
                "completed_at": training_metrics.get("completed_at"),
            },
            "evaluation_completed_at": datetime.utcnow().isoformat(),
            "status": "SUCCESS",
        }
        save_results(results, Config.EVALUATION_RESULTS_FILE)
        
        # Determine if model meets quality threshold
        accuracy_threshold = 0.7
        model_approved = eval_metrics['accuracy'] >= accuracy_threshold
        
        print("\n" + "=" * 60)
        print("Job 2 completed successfully!")
        print(f"Test Accuracy: {eval_metrics['accuracy']:.4f}")
        print(f"Model Approved: {'YES' if model_approved else 'NO'} (threshold: {accuracy_threshold})")
        print("=" * 60)
        
        return 0
        
    except Exception as e:
        print(f"\nERROR: Job 2 failed with error: {e}")
        import traceback
        traceback.print_exc()
        
        # Save error state
        error_results = {
            "job_name": "job2_evaluate",
            "status": "FAILED",
            "error": str(e),
            "failed_at": datetime.utcnow().isoformat(),
        }
        try:
            save_results(error_results, Config.EVALUATION_RESULTS_FILE)
        except:
            pass
        
        return 1


if __name__ == "__main__":
    sys.exit(main())
