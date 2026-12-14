-- ============================================================================
-- LEDGERFLOW B2B SAAS ANALYTICS — BIGQUERY SQL QUERIES
-- Author: Sylwia Szafran
-- Description: Production-grade analytical queries for MRR/ARR movements,
--              Net Dollar Retention (NDR), Logo Churn, Cohort Retention & AR Aging.
-- ============================================================================

-- 1. MONTHLY RECURRING REVENUE (MRR) MOVEMENT & NET DOLLAR RETENTION (NDR)
WITH monthly_revenue AS (
    SELECT
        customer_id,
        DATE_TRUNC(DATE(invoice_date), MONTH) AS revenue_month,
        SUM(amount_usd) AS mrr_usd
    FROM `ledgerflow_analytics.fact_invoices`
    WHERE status IN ('paid', 'overdue')
    GROUP BY 1, 2
),
mrr_with_lags AS (
    SELECT
        customer_id,
        revenue_month,
        mrr_usd,
        LAG(mrr_usd) OVER (PARTITION BY customer_id ORDER BY revenue_month) AS prev_mrr_usd,
        LAG(revenue_month) OVER (PARTITION BY customer_id ORDER BY revenue_month) AS prev_month
    FROM monthly_revenue
),
mrr_classified AS (
    SELECT
        revenue_month,
        customer_id,
        mrr_usd,
        COALESCE(prev_mrr_usd, 0) AS prev_mrr_usd,
        CASE
            WHEN prev_mrr_usd IS NULL THEN 'New Business'
            WHEN DATE_DIFF(revenue_month, prev_month, MONTH) > 1 THEN 'Reactivation'
            WHEN mrr_usd > prev_mrr_usd THEN 'Expansion'
            WHEN mrr_usd < prev_mrr_usd THEN 'Contraction'
            ELSE 'Retained'
        END AS mrr_movement_type
    FROM mrr_with_lags
)
SELECT
    revenue_month,
    SUM(CASE WHEN mrr_movement_type = 'New Business' THEN mrr_usd ELSE 0 END) AS new_mrr_usd,
    SUM(CASE WHEN mrr_movement_type = 'Expansion' THEN (mrr_usd - prev_mrr_usd) ELSE 0 END) AS expansion_mrr_usd,
    SUM(CASE WHEN mrr_movement_type = 'Contraction' THEN (mrr_usd - prev_mrr_usd) ELSE 0 END) AS contraction_mrr_usd,
    SUM(mrr_usd) AS total_mrr_usd,
    ROUND(SUM(mrr_usd) * 12, 2) AS implied_arr_usd
FROM mrr_classified
GROUP BY 1
ORDER BY 1;


-- 2. COHORT RETENTION ANALYSIS BY SIGNUP QUARTER & SEGMENT
WITH cohorts AS (
    SELECT
        c.customer_id,
        c.segment,
        DATE_TRUNC(DATE(s.start_date), QUARTER) AS cohort_quarter
    FROM `ledgerflow_analytics.dim_customers` c
    JOIN `ledgerflow_analytics.dim_subscriptions` s
        ON c.customer_id = s.customer_id
),
activity AS (
    SELECT
        co.cohort_quarter,
        co.segment,
        DATE_DIFF(DATE_TRUNC(DATE(i.invoice_date), QUARTER), co.cohort_quarter, QUARTER) AS quarters_since_start,
        COUNT(DISTINCT i.customer_id) AS active_customers,
        SUM(i.amount_usd) AS cohort_revenue_usd
    FROM cohorts co
    JOIN `ledgerflow_analytics.fact_invoices` i
        ON co.customer_id = i.customer_id
    WHERE i.status IN ('paid', 'overdue')
    GROUP BY 1, 2, 3
),
cohort_sizes AS (
    SELECT
        cohort_quarter,
        segment,
        COUNT(DISTINCT customer_id) AS initial_customers
    FROM cohorts
    GROUP BY 1, 2
)
SELECT
    a.cohort_quarter,
    a.segment,
    a.quarters_since_start,
    cs.initial_customers,
    a.active_customers,
    ROUND(SAFE_DIVIDE(a.active_customers, cs.initial_customers) * 100, 1) AS logo_retention_pct,
    ROUND(a.cohort_revenue_usd, 2) AS cohort_revenue_usd
FROM activity a
JOIN cohort_sizes cs
    ON a.cohort_quarter = cs.cohort_quarter
    AND a.segment = cs.segment
ORDER BY 1, 2, 3;


-- 3. PRODUCT ADOPTION VS CHURN RISK SCORING (EARLY WARNING)
WITH usage_trends AS (
    SELECT
        u.customer_id,
        c.segment,
        s.status AS subscription_status,
        s.current_mrr_usd,
        AVG(u.api_calls) AS avg_api_calls,
        AVG(u.automated_workflows_run) AS avg_workflows_run,
        LAST_VALUE(u.api_calls) OVER (
            PARTITION BY u.customer_id ORDER BY u.activity_month
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
        ) AS latest_month_api_calls
    FROM `ledgerflow_analytics.fact_product_usage` u
    JOIN `ledgerflow_analytics.dim_customers` c ON u.customer_id = c.customer_id
    JOIN `ledgerflow_analytics.dim_subscriptions` s ON u.customer_id = s.customer_id
    GROUP BY 1, 2, 3, 4, u.api_calls, u.activity_month
)
SELECT DISTINCT
    customer_id,
    segment,
    subscription_status,
    current_mrr_usd,
    ROUND(avg_api_calls, 0) AS avg_api_calls,
    latest_month_api_calls,
    ROUND(SAFE_DIVIDE(latest_month_api_calls - avg_api_calls, avg_api_calls) * 100, 1) AS usage_change_pct,
    CASE
        WHEN SAFE_DIVIDE(latest_month_api_calls, avg_api_calls) < 0.50 THEN 'High Churn Risk (>50% drop)'
        WHEN SAFE_DIVIDE(latest_month_api_calls, avg_api_calls) < 0.80 THEN 'Moderate Risk (20-50% drop)'
        ELSE 'Healthy Engagement'
    END AS churn_risk_tier
FROM usage_trends
WHERE subscription_status = 'active'
ORDER BY current_mrr_usd DESC;


-- 4. ACCOUNTS RECEIVABLE (AR) AGING & DSO BY BILLING CURRENCY
SELECT
    currency,
    ar_aging_bucket,
    COUNT(invoice_id) AS invoice_count,
    ROUND(SUM(amount_local_clean), 2) AS total_amount_local,
    ROUND(SUM(amount_usd), 2) AS total_amount_usd,
    ROUND(AVG(days_to_pay), 1) AS avg_days_to_pay
FROM `ledgerflow_analytics.fact_invoices`
GROUP BY 1, 2
ORDER BY 1, 5 DESC;
