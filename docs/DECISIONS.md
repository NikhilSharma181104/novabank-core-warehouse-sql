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
