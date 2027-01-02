# Engineering Decisions Log

## Decision 01: Stage Raw Berka CSVs as `TEXT` Before Loading 3NF `oltp.*` Tables
- **Date:** 2027-01-01 (Day 1)
- **Context:** Profiling `data/raw/*.csv` showed multiple dirty patterns that fail direct typed imports: `?` placeholders in `district.csv` (`A12`, `A15`), single-space `' '` strings in `order.csv` and `trans.k_symbol` (`53,433` rows), `YYMMDD 00:00:00` timestamps in `card.csv`, `+50` female birth-month offsets in `client.csv`, and an unexpected third `trans.type` (`'VYBER'`, `16,666` rows).
- **Options Considered:** (A) Pre-clean CSVs in pandas and export new cleaned CSVs; (B) Load raw files unchanged via `COPY` into `raw.*` all-`TEXT` staging tables, then clean and cast into constrained `oltp.*` tables inside PostgreSQL.
- **Decision:** Chose **Option B**.
- **Rationale:** Keeping `raw.*` as pure `TEXT` separates file I/O from validation rules, keeps `data/raw/*.csv` untouched, and lets PostgreSQL `CHECK` and `FOREIGN KEY` constraints enforce data quality deterministically inside SQL.

## Decision 02: Bulk Load 1.05M+ Rows with PostgreSQL `COPY FROM STDIN` in One Transaction
- **Date:** 2027-01-01 (Day 1)
- **Context:** `trans.csv` contains `1,056,320` rows (~65 MB). Row-by-row Python inserts or `executemany` take minutes and risk partial commits if a late row breaks a constraint.
- **Decision:** Used `psycopg2` `cur.copy_expert("COPY ... FROM STDIN WITH (FORMAT csv, DELIMITER ';', HEADER true)")` followed by set-based `INSERT INTO oltp.* SELECT ...` with `autocommit = False`.
- **Observed Outcome:** Loaded all 8 tables (`1,056,320` transactions) in `21.45s` with full rollback protection on any error.

## Decision 03: Enforce Read-Only Analytical Access via `novabank_ro`
- **Date:** 2027-01-01 (Day 1)
- **Context:** Running `pytest` data checks and ad-hoc analytics under superuser `postgres` risks accidental `DELETE` or `DROP` statements.
- **Decision:** Granted `USAGE` and `SELECT` only to dedicated role `novabank_ro` (`GRANT USAGE ON SCHEMA raw, oltp TO novabank_ro; GRANT SELECT ON ALL TABLES ...`).
- **Verification:** `test_read_only_role_cannot_mutate` in `tests/test_oltp_quality.py` confirmed `DELETE FROM oltp.loan` raises `InsufficientPrivilege`.

## Decision 04: Denormalize `region_name` Inside `dw.dim_district` (Star Over Snowflake)
- **Date:** 2027-01-02 (Day 2)
- **Context:** Keeping `region_name` in a separate `dw.dim_region` table (Snowflake) removes redundancy across `77` districts but forces an extra hash join on every regional scan of `1,056,320` fact rows.
- **Decision:** Keep `dw.dim_district` flattened with `region_name` for analytical queries while maintaining `dw.dim_district_sf` and `dw.dim_region` only for benchmark comparisons.
- **Observed Outcome:** On the 1997 full-year regional aggregation before adding indexes, Star execution ran in `153.686 ms` (`Planning: 0.339 ms`) compared to `188.214 ms` (`Planning: 3.794 ms`) for Snowflake and `266.432 ms` (`Planning: 18.972 ms`) for 3NF OLTP.

## Decision 05: Resolve `disp` Joint Accounts in `dw.dim_account` and Isolate Semi-Additive Balances
- **Date:** 2027-01-02 (Day 2)
- **Context:** Repeating `disp` filtering in every downstream query risks accidental loan double-counting on `869` joint accounts, while summing post-transaction balances across months inflates deposit pools.
- **Decision:** Collapse `oltp.disp` to one row per `account_id` in `dw.dim_account` (`owner_client_id` + `has_joint_disponent`), and move month-end closing balances into `dw.fct_account_month_snapshot` (`185,057` rows) via `ROW_NUMBER()`.

## Decision 06: Use Two-Step Atomic SCD Type 2 `MERGE` and `ON CONFLICT DO NOTHING` Idempotency
- **Date:** 2027-01-02 (Day 2)
- **Context:** PostgreSQL `MERGE` applies one action per matched row, so expiring an active row and inserting its replacement version cannot happen in a single `MERGE` clause. Nightly incremental batches also need protection against duplicate retries and orphan foreign keys.
- **Decision:** Wrap `MERGE` (expire `is_current = FALSE`) + `INSERT ... WHERE NOT EXISTS` (insert new active `client_sk`) + `fct_transactions` backfill inside `BEGIN ... COMMIT`, and guard `dw.fn_load_incremental_valid()` with `ON CONFLICT (trans_id) DO NOTHING` and watermark tracking.
- **Verification:** `450` clients updated cleanly (`49,797` post-1997 transactions re-linked), orphan FK batch rolled back (`1,056,320` unchanged), and consecutive incremental runs returned `0` inserts each.
