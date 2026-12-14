import pandas as pd
import numpy as np
import logging
from pathlib import Path

logging.basicConfig(level=logging.INFO, format="%(asctime)s - %(levelname)s - %(message)s")

RAW_DIR = Path("data/raw")
CLEAN_DIR = Path("data/clean")
CLEAN_DIR.mkdir(parents=True, exist_ok=True)


def clean_customers(df: pd.DataFrame) -> pd.DataFrame:
    initial_rows = len(df)
    df = df.drop_duplicates(subset=["customer_id"], keep="first").copy()
    logging.info(f"Customers: removed {initial_rows - len(df)} duplicate rows.")

    df["country"] = df["country"].astype(str).str.strip().str.upper()
    df["acquisition_channel"] = df["acquisition_channel"].fillna("Unknown / Direct")
    df["signup_date"] = pd.to_datetime(df["signup_date"])
    return df


def clean_subscriptions(df: pd.DataFrame, valid_customers: set) -> pd.DataFrame:
    df = df[df["customer_id"].isin(valid_customers)].copy()
    df["start_date"] = pd.to_datetime(df["start_date"])
    df["churn_date"] = pd.to_datetime(df["churn_date"])
    df["tenure_days"] = (df["churn_date"].fillna(pd.Timestamp("2026-12-14")) - df["start_date"]).dt.days
    return df


def clean_invoices(df: pd.DataFrame) -> pd.DataFrame:
    df = df.copy()
    # Flag erroneous negative amounts on non-void records and normalize FX to USD
    df["is_anomaly"] = (df["amount_local"] < 0) & (df["status"] != "void")
    df["amount_local_clean"] = df["amount_local"].abs()
    df["amount_usd"] = np.where(
        df["status"] == "void",
        0.0,
        (df["amount_local_clean"] * df["fx_rate_to_usd"]).round(2)
    )
    df["invoice_date"] = pd.to_datetime(df["invoice_date"])
    df["due_date"] = pd.to_datetime(df["due_date"])
    df["paid_date"] = pd.to_datetime(df["paid_date"])
    df["days_to_pay"] = (df["paid_date"] - df["invoice_date"]).dt.days
    df["ar_aging_bucket"] = np.select(
        [
            df["status"] == "paid",
            df["status"] == "void",
            (pd.Timestamp("2026-12-14") - df["due_date"]).dt.days <= 0,
            (pd.Timestamp("2026-12-14") - df["due_date"]).dt.days <= 30,
            (pd.Timestamp("2026-12-14") - df["due_date"]).dt.days <= 60,
        ],
        ["Paid", "Void", "Current (Not Due)", "1-30 Days Overdue", "31-60 Days Overdue"],
        default="60+ Days Overdue"
    )
    return df


def run_pipeline():
    logging.info("Starting LedgerFlow ETL Pipeline...")
    cust_raw = pd.read_csv(RAW_DIR / "raw_customers.csv")
    subs_raw = pd.read_csv(RAW_DIR / "raw_subscriptions.csv")
    inv_raw = pd.read_csv(RAW_DIR / "raw_invoices.csv")
    usage_raw = pd.read_csv(RAW_DIR / "raw_product_usage.csv")

    cust_clean = clean_customers(cust_raw)
    subs_clean = clean_subscriptions(subs_raw, set(cust_clean["customer_id"]))
    inv_clean = clean_invoices(inv_raw)
    usage_clean = usage_raw.drop_duplicates(subset=["customer_id", "activity_month"]).copy()

    # Build Tableau-ready analytical mart (Customer 360 summary)
    rev_agg = inv_clean[inv_clean["status"] == "paid"].groupby("customer_id").agg(
        total_realized_revenue_usd=("amount_usd", "sum"),
        paid_invoices_count=("invoice_id", "count"),
        avg_days_to_pay=("days_to_pay", "mean")
    ).reset_index()

    ar_overdue = inv_clean[inv_clean["status"] == "overdue"].groupby("customer_id").agg(
        overdue_ar_usd=("amount_usd", "sum")
    ).reset_index()

    usage_agg = usage_clean.groupby("customer_id").agg(
        avg_monthly_api_calls=("api_calls", "mean"),
        avg_automated_workflows=("automated_workflows_run", "mean"),
        active_months=("activity_month", "count")
    ).reset_index()

    customer_360 = (
        cust_clean
        .merge(subs_clean, on="customer_id", how="left")
        .merge(rev_agg, on="customer_id", how="left")
        .merge(ar_overdue, on="customer_id", how="left")
        .merge(usage_agg, on="customer_id", how="left")
    )
    customer_360["converted_to_paid"] = customer_360["subscription_id"].notna()
    customer_360["total_realized_revenue_usd"] = customer_360["total_realized_revenue_usd"].fillna(0.0)
    customer_360["overdue_ar_usd"] = customer_360["overdue_ar_usd"].fillna(0.0)

    cust_clean.to_csv(CLEAN_DIR / "dim_customers.csv", index=False)
    subs_clean.to_csv(CLEAN_DIR / "dim_subscriptions.csv", index=False)
    inv_clean.to_csv(CLEAN_DIR / "fact_invoices.csv", index=False)
    usage_clean.to_csv(CLEAN_DIR / "fact_product_usage.csv", index=False)
    customer_360.to_csv(CLEAN_DIR / "mart_customer_360.csv", index=False)

    logging.info("ETL Pipeline completed successfully. Clean marts exported to data/clean/.")


if __name__ == "__main__":
    run_pipeline()
