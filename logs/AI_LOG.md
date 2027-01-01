# AI Assistance & Local Verification Log

> Policy: AI tools are used for boilerplate drafting, code comments, and documentation structure review. Every SQL statement, schema constraint, load script, and test assertion is executed and verified locally against PostgreSQL 17.12.

| Date | Task / File | How AI Assisted | Local Verification Performed | Result |
| :--- | :--- | :--- | :--- | :--- |
| 2027-01-01 | `src/profile_berka_raw.py` | Reviewed profiling script and added concise inline comments explaining non-obvious pandas flags (`dtype=str`, `keep_default_na=False`, `MM+50`). | Ran `python src/profile_berka_raw.py` against all 8 CSVs in `data/raw/`. | Verified exact row counts (`77` to `1,056,320`), `869` joint accounts, `'VYBER'` type, and `' '` space counts. |
| 2027-01-01 | `sql/01_oltp_normalization/01_anomaly_demo.sql` | Drafted 1NF-to-3NF wide-table anomaly demo structure and refined SQL comments. | Executed via `psql -U postgres -d t3_novabank -f ...`. | Reproduced all 3 anomalies (`H1 INSERT ANOMALY PROVEN`, `conflicting_salaries = 2`, `district_55_rows_remaining = 0`) and clean 3NF insert (`78`). |
| 2027-01-01 | `sql/01_oltp_normalization/02_oltp_schema_and_load.sql` & `src/load_raw_to_postgres.py` | Assisted with `COPY FROM STDIN` loader and Berka `CASE`/`MAKE_DATE`/`NULLIF` SQL mapping. | Executed DDL + `python .\src\load_raw_to_postgres.py`. | Loaded all 8 `oltp.*` tables (`1,056,320` transactions) in `21.45s` with `0` errors. |
| 2027-01-01 | `tests/test_oltp_quality.py` | Helped structure `pytest` fixture (`yield conn`) and privilege test; diagnosed why `python file.py` printed nothing. | Ran `python -m pytest -v` under `novabank_ro`. | `3 passed in 0.34s`. |
| 2027-01-01 | Day 1 Docs (`docs/*`, `logs/*`) | Summarized verified outputs into `QUALITY_REPORT.md`, `HYPOTHESES.md`, `DECISIONS.md`, `MISTAKES.md`, and `AI_LOG.md`; reviewed prose clarity. | Cross-checked every row count, runtime (`21.45s`, `0.34s`), and constraint against terminal outputs. | All Day 1 metrics reconciled. |
