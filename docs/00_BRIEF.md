# Project Brief: NovaBank Core Warehouse

## 1. Stakeholder Request
> "Our banking exports sit across eight messy Czech-era CSV extracts, analyst queries return conflicting loan totals depending on who writes them, and dashboard queries time out on the 1M+ row transaction table. Build a relational-to-dimensional warehouse that answers 20 executive banking questions cleanly and quickly."

## 2. Questions Clarified Before Touching the Data
1. **Why do two analysts get different loan totals per district?** Joint accounts (`disp` with both `OWNER` and `DISPONENT`) double-count loans on naive joins unless filtered to `OWNER` or collapsed to one row per account.
2. **What is the base grain for balances and transactions?** `1 row = 1 posted transaction` (`1,056,320` rows), paired with monthly `account-month` balance snapshots and one row per granted loan (`682` rows).
3. **Should historical client district or tier moves overwrite old records?** No. Use SCD Type 2 effective dating (`effective_from`, `effective_to`, `is_current`) so past transactions stay tied to the segment active at that time.

## 3. Decision Question Tree
**Core Question:** *Which schema layout (3NF OLTP vs. Star vs. Snowflake), grain definitions, and indexing/partitioning setup let analysts answer 20 board-level banking queries without join fan-out, history drift, or slow full-table scans?*
- **Branch 1 (H1 - Normalization vs. Anomalies):** Does an unnormalized wide table break on inserts, updates, and deletes in ways a 3NF OLTP schema prevents?
- **Branch 2 (H2 - Star vs. Snowflake/3NF Speed):** How much faster (`EXPLAIN ANALYZE` ms) is a Star Schema with covering indexes and range partitioning compared to 3NF and snowflaked joins on `1,056,320` rows?
- **Branch 3 (H3 - History Tracking):** How much historical transaction volume shifts when client migrations are overwritten (SCD Type 1) instead of versioned (SCD Type 2 `MERGE`)?

## 4. Owners & Actions
- **Decision Owners:** Data Platform Lead and Retail Credit / Risk Leads.
- **Planned Actions:** Standardize ingestion through `raw` -> `oltp` (3NF) -> `dw` (Kimball Star) + `dbt` schema tests, port the transaction mart to BigQuery Sandbox for columnar pruning benchmarks, and restrict analytical queries to read-only role `novabank_ro`.

## 5. Metrics & Guardrails
- **Core KPIs:** Gross Transaction Volume (`CZK`), Net Cashflow (`CZK`), Loan Principal (`CZK`), Loan Default Rate % (`B` + `D`), Active Card Penetration %, Query Latency (`ms`), and BigQuery Bytes Scanned.
- **Guardrails:** `0` orphan foreign keys, `0` joint-account double-counts (`682` loans = `682`), and sub-50 ms indexed lookups on `1.05M+` rows.

## 6. Scope & Data Boundaries
- **Real Data (`data/raw/`):** Eight public-domain 1999 Berka / PKDD '99 CSVs (`1993-1998`, `1,056,320` transactions).
- **Controlled Synthetic Additions (`data/synthetic/`, planned for Day 2):** Deterministic client migration and dirty-batch trap CSVs added and labeled separately to test SCD Type 2 `MERGE`, `ROLLBACK`, and idempotency.
