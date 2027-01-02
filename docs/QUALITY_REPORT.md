# Data Quality & Reconciliation Report (Days 1-2)

## 1. Raw-to-OLTP Load Verification (Day 1)
- **Loader:** `src/load_raw_to_postgres.py` using PostgreSQL `COPY FROM STDIN` (`FORMAT csv, DELIMITER ';', HEADER true`) inside one atomic transaction.
- **Total Load Time:** `21.45s` for all 8 tables (`1,078,780` total rows across `raw.*` -> `oltp.*`, `0` constraint failures, `0` dropped valid rows).

| Table (`oltp.*`) | Raw CSV Rows | Loaded OLTP Rows | Key Constraints Verified |
| :--- | :---: | :---: | :--- |
| `oltp.district` | `77` | `77` | `PK`, `UNIQUE(district_name)`, `?` in `A12`/`A15` -> `NULL` |
| `oltp.account` | `4,500` | `4,500` | `PK`, `FK(district_id)`, `CHECK(frequency_en)` |
| `oltp.client` | `5,369` | `5,369` | `PK`, `FK(district_id)`, `CHECK(gender IN ('M','F'))`, `MM+50` decoded (`2,645 F`, `2,724 M`) |
| `oltp.disp` | `5,369` | `5,369` | `PK`, `FK(client_id, account_id)`, `UNIQUE(client_id, account_id)` (`4,500 OWNER`, `869 DISPONENT`) |
| `oltp.standing_order` | `6,471` | `6,471` | `PK`, `FK(account_id)`, `CHECK(amount > 0)`, `k_symbol` blanks trimmed |
| `oltp.loan` | `682` | `682` | `PK`, `FK(account_id)`, `CHECK(duration_months)`, `CHECK(status IN ('A','B','C','D'))` |
| `oltp.card` | `892` | `892` | `PK`, `FK(disp_id)`, `CHECK(card_type)`, timestamp stripped to `DATE` |
| `oltp.trans` | `1,056,320` | `1,056,320` | `BIGINT PK`, `FK(account_id)`, `CHECK(amount >= 0)`, 3 types (`PRIJEM`, `VYDAJ`, `VYBER`) |

## 2. Dimensional Warehouse Verification (Day 2: `dw.*`)
| Object (`dw.*`) | Exact Rows | Purpose & Reconciliation Check |
| :--- | :---: | :--- |
| `dw.dim_date` | `2,556` | Full calendar `1993-01-01` to `1999-12-31` |
| `dw.dim_district` / `dw.dim_district_sf` / `dw.dim_region` | `77` / `77` / `8` | Star vs. Snowflake benchmark dimensions |
| `dw.dim_junk_trans_flags` | `15` | Unique `(trans_type_en, operation_en, k_symbol_en)` combinations |
| `dw.dim_account` | `4,500` | Account grain with `'OWNER'` resolution and `has_joint_disponent` flag |
| `dw.dim_client_scd2` | `5,819` | `5,369` initial + `450` migrated `'Premier'` rows (`1` current row per client) |
| `dw.fct_transactions` | `1,056,320` | Exact count & `SUM(amount)` reconciliation against `oltp.trans`; `49,797` post-1997 rows re-linked after SCD2 |
| `dw.fct_account_month_snapshot` | `185,057` | Monthly account closing balances (semi-additive grain) |
| `dw.fct_loan_accumulating` | `682` | Matches `oltp.loan` (`0` joint-account double-counting) |
| `dw.mv_district_monthly_kpis` | `5,498` | Pre-aggregated monthly district KPIs with `(district_id, month_key)` index |

## 3. Automated `pytest` Data Contract (`tests/`)
Executed under least-privilege read-only role `novabank_ro` (`.\.venv\Scripts\pytest -v`):
- `tests/test_oltp_quality.py`: all `3` checks **PASSED** (8-table counts, single `'OWNER'` & valid gender/DOB, `InsufficientPrivilege` on `DELETE`).
- `tests/test_warehouse_day2.py`: all `2` checks **PASSED** (`1` active SCD2 row per `client_id` across `5,819` rows, full count and `SUM(amount)` parity with `oltp.trans`).
- **Suite Result:** `5 passed in 0.90s`.

## 4. Hypotheses & Reliability Proofs (Days 1-2)
- **H1 (`Supported`):** Wide-table insert (`trans_id` NOT NULL), update (`conflicting_salaries = 2` on `district_id = 18`), and delete (`0` rows remaining for `district_id = 55`) anomalies reproduced live and resolved in 3NF.
- **H3 (`Supported`):** Pre-1997 `'Premier'` attribution shifted from `36,269` txns (`191,670,135.10 CZK`) under SCD1 overwrite to `0` txns (`0.00 CZK`) under SCD2 `MERGE`.
- **H2 Baseline (Pre-Index / Pre-Partition):** 1997 regional scan ran in `266.432 ms` (3NF OLTP), `188.214 ms` (Snowflake), and `153.686 ms` (Unindexed Star).
- **ACID `ROLLBACK` & Idempotency:** Orphan `account_id = 999999` rolled back (`before=1056320 vs after=1056320`), and consecutive runs of `dw.fn_load_incremental_valid()` inserted `0` and `0` rows.
