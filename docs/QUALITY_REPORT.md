# Data Quality & Reconciliation Report (Day 1 Baseline)

## 1. Raw-to-OLTP Load Verification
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

## 2. Automated `pytest` Data Contract (`tests/test_oltp_quality.py`)
Executed under least-privilege read-only role `novabank_ro` (`python -m pytest -v`):
- `test_oltp_exact_row_counts`: **PASSED** (verified exact counts across all 8 `oltp.*` tables).
- `test_single_owner_per_account_and_gender`: **PASSED** (`0` accounts missing or duplicating `'OWNER'`, `0` invalid genders or null `birth_date` values).
- `test_read_only_role_cannot_mutate`: **PASSED** (`DELETE FROM oltp.loan` raised `psycopg2.errors.InsufficientPrivilege`).
- **Suite Result:** `3 passed in 0.34s`.

## 3. Anomaly Proof (`H1 Supported`)
- `sql/01_oltp_normalization/01_anomaly_demo.sql` triggered all three wide-table anomalies live: failed branch #78 `INSERT` (null PK), `2` conflicting salaries on `district_id = 18` after partial `UPDATE`, and `0` remaining District 55 rows after `DELETE`. Separating district metadata into 3NF removed all three errors.
