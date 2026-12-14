# LedgerFlow — End-to-End B2B SaaS Revenue, Retention & AR Analytics

**Author:** Sylwia Szafran | **Stack:** Python (Pandas, NumPy), SQL (Google BigQuery), Tableau Public  
**Domain:** B2B SaaS Financial & Product Analytics  
**Live Dashboard (Tableau Public):** [View Interactive Dashboard](https://public.tableau.com/app/profile/sylwia.szafran/viz/LedgerFlowB2BSaaSRevenueRetentionARAnalytics/Dashboard1?publish=yes)

---

## 1. Business Problem & Executive Context
**LedgerFlow** is a multi-currency B2B SaaS workflow automation platform serving SMB, Mid-Market, and Enterprise accounts across North America and Europe. As transaction volume scaled across 6 currencies (`USD`, `EUR`, `GBP`, `PLN`, `CAD`), leadership lacked a single source of truth connecting **subscription revenue movements (MRR/ARR)**, **accounts receivable (AR) aging**, and **product usage churn signals**.

### Key Questions Answered:
1. **Revenue Quality:** How much of our monthly growth comes from New Business vs. Expansion MRR, and where are we losing revenue to Contraction?
2. **Retention Dynamics:** How do quarterly logo and revenue retention curves differ across SMB, Mid-Market, and Enterprise segments?
3. **Churn Early Warning:** Can drops in automated workflow runs and API calls predict active accounts at risk of churning before renewal?
4. **Cash Collection Efficiency:** Which billing currencies and customer segments drive overdue Accounts Receivable (AR) exposure?

---

## 2. Architecture & Data Pipeline

```text
Raw Multi-Currency Sources (CSV)
 ├── raw_customers.csv       (CRM accounts with duplicates & formatting noise)
 ├── raw_subscriptions.csv   (Plans, discounts, billing cycles, churn dates)
 ├── raw_invoices.csv        (Multi-currency billing, FX rates, overdue/void records)
 └── raw_product_usage.csv   (Monthly active seats, API calls, automated workflows)
          │
          ▼  [src/etl_pipeline.py — Python Data Quality & FX Normalization]
Clean Analytical Marts (Star Schema)
 ├── dim_customers.csv
 ├── dim_subscriptions.csv
 ├── fact_invoices.csv       (USD normalized + AR Aging buckets)
 ├── fact_product_usage.csv
 └── mart_customer_360.csv   (Executive 360° account summary for Tableau)
          │
          ▼  [sql/bigquery_analytics.sql — Window Functions & Cohort Modeling]
Tableau Public Interactive Dashboard (3 Views)
```

---

## 3. Repository Structure

```text
ledgerflow-saas-analytics/
├── data/
│   ├── raw/                  # Raw operational extracts (with realistic data anomalies)
│   └── clean/                # Cleaned dimensional & fact tables + Customer 360 mart
├── src/
│   └── etl_pipeline.py       # Automated Python ETL, deduplication, FX conversion & AR bucketing
├── sql/
│   └── bigquery_analytics.sql # BigQuery SQL: MRR/ARR bridge, Cohorts, Churn Risk & AR Aging
└── README.md                 # Project documentation, KPI definitions & Tableau blueprint
```

---

## 4. Key Analytical Findings (Dataset Highlights)
* **Enterprise Expansion Drives Stability:** While SMB accounts represent ~60% of customer volume, Mid-Market and Enterprise cohorts generate over 75% of recurring USD revenue with significantly lower monthly logo churn (~1.2%–2.5% vs. ~4.8% in SMB).
* **Product Usage as a Leading Indicator:** Churned accounts exhibited a **~70–75% drop in monthly API calls and automated workflow runs** in their final active month—enabling proactive Customer Success intervention on currently active accounts showing >50% usage decline.
* **Multi-Currency AR Exposure:** Normalizing local invoice amounts (`EUR`, `GBP`, `PLN`, `CAD`) into USD exposes exact overdue AR concentration and Days Sales Outstanding (DSO) bottlenecks by billing currency.

---

## 5. Tableau Public Dashboard Blueprint (3-Page Layout)
Import `data/clean/mart_customer_360.csv` and `data/clean/fact_invoices.csv` into Tableau Public using the following structure:

1. **View 1 — Executive Revenue & ARR Overview:**
   * **KPI Cards:** Total ARR (`USD`), Active Customers, Paid Conversion Rate (`%`), Overdue AR (`USD`).
   * **Charts:** Stacked Bar Chart of Monthly MRR Movement (`New`, `Expansion`, `Contraction`), Revenue Breakdown by Segment (`SMB`, `Mid-Market`, `Enterprise`).
2. **View 2 — Cohort Retention & Product Engagement:**
   * **Charts:** Cohort Retention Heatmap (`Signup Quarter` × `Quarters Since Start`), Scatter Plot of `Avg Automated Workflows` vs. `Current MRR (USD)` colored by `Subscription Status`.
3. **View 3 — Accounts Receivable (AR) & Collections Control:**
   * **Charts:** Horizontal Bar Chart of Overdue AR (`USD`) by `AR Aging Bucket` (`1–30`, `31–60`, `60+ Days`) and `Billing Currency`, plus an Actionable High-Risk Accounts table.

### Useful Tableau Calculated Fields:
```tableau
// Implied ARR (USD)
SUM([current_mrr_usd]) * 12

// Overdue AR Ratio (%)
SUM(IF [status] = "overdue" THEN [amount_usd] ELSE 0 END) / SUM([amount_usd])

// Churn Risk Flag
IF [latest_month_api_calls] < 0.5 * [avg_monthly_api_calls] THEN "High Risk" ELSE "Healthy" END
```
