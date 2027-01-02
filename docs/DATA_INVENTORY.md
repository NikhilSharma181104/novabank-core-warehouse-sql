# Data Inventory: NovaBank Core Warehouse

Profiled directly from `data/raw/*.csv` using `src/profile_berka_raw.py` (`sep=";"`, `dtype=str`, `keep_default_na=False`).

| Source | Format | Grain | Exact Rows | Cols | Primary Key | PII | Observed Raw Quirks | Why Stored Here? |
| :--- | :--- | :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `data/raw/district.csv` | CSV (`;`) | 1 Czech district | `77` | `16` | `A1` (`district_id`) | None | Cryptic `A1..A16` headers; `?` in `A12` (`1` row) and `A15` (`1` row) | Demographic and macro risk reference |
| `data/raw/account.csv` | CSV (`;`) | 1 bank account | `4,500` | `4` | `account_id` | None | `YYMMDD` int dates (`19xx`); Czech frequency strings (`POPLATEK MESICNE` 4,167, `TYDNE` 240, `PO OBRATU` 93) | Core account entity |
| `data/raw/client.csv` | CSV (`;`) | 1 customer | `5,369` | `3` | `client_id` | Birthdate (pseudo) | `birth_number` `MM` ranges `1..62` (`F=2,645` with `MM+50`, `M=2,724`) | Customer gender and age cohorts |
| `data/raw/disp.csv` | CSV (`;`) | 1 client-account role | `5,369` | `4` | `disp_id` | None | `4,500 OWNER` + `869 DISPONENT` (`869` joint accounts with 2 rows) | Bridge table causing loan fan-out if unfiltered |
| `data/raw/order.csv` | CSV (`;`) | 1 standing order | `6,471` | `6` | `order_id` | None | `1,379` blank/whitespace rows in `k_symbol` | Recurring debit obligations |
| `data/raw/loan.csv` | CSV (`;`) | 1 granted loan | `682` | `7` | `loan_id` | None | Status mix: `C=403`, `A=203`, `D=45`, `B=31`; `YYMMDD` grant dates | Credit performance and default outcomes |
| `data/raw/card.csv` | CSV (`;`) | 1 issued card | `892` | `4` | `card_id` | None | Types: `classic=659`, `junior=145`, `gold=88`; `issued` uses `YYMMDD 00:00:00` | Card tier adoption via `disp_id` |
| `data/raw/trans.csv` | CSV (`;`) | 1 posted transaction | `1,056,320` | `10` | `trans_id` | None | 3 types (`VYDAJ=634,571`, `PRIJEM=405,083`, `VYBER=16,666`); `operation` blank `183,114` (matches `UROK`); `k_symbol` has `481,881` `''` + `53,433` `' '` (`535,314` blanks); `bank` blank `782,812`; `account` blank `760,931` | 1M+ transaction ledger for tuning |
| `data/synthetic/client_scd2_updates.csv` | CSV (`,`) | 1 simulated client migration | `450` | `4` | `client_id` | None | Deterministic non-Prague moves to `district_id=1`, `'Premier'` on `1997-01-01` (`seed=42`) | Tests SCD Type 2 `MERGE` and H3 |
| `data/synthetic/dirty_batch_traps.csv` | CSV (`,`) | 1 simulated ETL trap row | `5` | `6` | `trans_id` | None | `3` duplicate `trans_id`s + `1` orphan `account_id=999999` + `1` negative `amount=-250` | Tests ACID `ROLLBACK` and idempotency |
