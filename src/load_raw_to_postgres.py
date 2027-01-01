import os
import time
from pathlib import Path
import psycopg2
from dotenv import load_dotenv

load_dotenv()
ROOT = Path(__file__).resolve().parents[1]
RAW_DIR = ROOT / "data" / "raw"
DDL_SQL = ROOT / "sql" / "01_oltp_normalization" / "02_oltp_schema_and_load.sql"

TABLE_MAP = [
    ("district.csv", "raw.district"),
    ("account.csv", "raw.account"),
    ("client.csv", "raw.client"),
    ("disp.csv", "raw.disp"),
    ("order.csv", "raw.standing_order"),
    ("loan.csv", "raw.loan"),
    ("card.csv", "raw.card"),
    ("trans.csv", "raw.trans"),
]

TRANSFORM_SQL = """
INSERT INTO oltp.district
SELECT
    a1::INT, TRIM(a2), TRIM(a3), a4::INT, a5::INT, a6::INT, a7::INT, a8::INT,
    a9::INT, a10::NUMERIC(5,2), a11::INT,
    NULLIF(NULLIF(TRIM(a12), ''), '?')::NUMERIC(5,2),
    NULLIF(NULLIF(TRIM(a13), ''), '?')::NUMERIC(5,2),
    a14::INT,
    NULLIF(NULLIF(TRIM(a15), ''), '?')::INT,
    NULLIF(NULLIF(TRIM(a16), ''), '?')::INT
FROM raw.district;

INSERT INTO oltp.account
SELECT
    account_id::INT, district_id::INT, TRIM(frequency),
    CASE TRIM(frequency)
        WHEN 'POPLATEK MESICNE' THEN 'Monthly'
        WHEN 'POPLATEK TYDNE' THEN 'Weekly'
        WHEN 'POPLATEK PO OBRATU' THEN 'Per Transaction'
    END,
    TO_DATE('19' || LPAD(TRIM(date), 6, '0'), 'YYYYMMDD')
FROM raw.account;

INSERT INTO oltp.client
SELECT
    client_id::INT, LPAD(TRIM(birth_number), 6, '0'),
    MAKE_DATE(
        1900 + SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 1, 2)::INT,
        CASE WHEN SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 3, 2)::INT > 50
             THEN SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 3, 2)::INT - 50
             ELSE SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 3, 2)::INT END,
        SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 5, 2)::INT
    ),
    CASE WHEN SUBSTRING(LPAD(TRIM(birth_number), 6, '0'), 3, 2)::INT > 50 THEN 'F' ELSE 'M' END,
    district_id::INT
FROM raw.client;

INSERT INTO oltp.disp
SELECT disp_id::INT, client_id::INT, account_id::INT, TRIM(type) FROM raw.disp;

INSERT INTO oltp.standing_order
SELECT
    order_id::INT, account_id::INT, TRIM(bank_to), TRIM(account_to), amount::NUMERIC(12,2),
    NULLIF(TRIM(k_symbol), ''),
    CASE NULLIF(TRIM(k_symbol), '')
        WHEN 'POJISTNE' THEN 'Insurance Payment'
        WHEN 'SIPO'     THEN 'Household Bill'
        WHEN 'LEASING'  THEN 'Leasing'
        WHEN 'UVER'     THEN 'Loan Payment'
        ELSE 'Unspecified'
    END
FROM raw.standing_order;

INSERT INTO oltp.loan
SELECT
    loan_id::INT, account_id::INT,
    TO_DATE('19' || LPAD(TRIM(date), 6, '0'), 'YYYYMMDD'),
    amount::NUMERIC(12,2), duration::INT, payments::NUMERIC(12,2),
    TRIM(status), (TRIM(status) IN ('B', 'D'))
FROM raw.loan;

INSERT INTO oltp.card
SELECT
    card_id::INT, disp_id::INT, TRIM(type),
    TO_DATE('19' || LPAD(SPLIT_PART(TRIM(issued), ' ', 1), 6, '0'), 'YYYYMMDD')
FROM raw.card;

INSERT INTO oltp.trans
SELECT
    trans_id::BIGINT, account_id::INT,
    TO_DATE('19' || LPAD(TRIM(date), 6, '0'), 'YYYYMMDD'),
    TRIM(type),
    CASE TRIM(type) WHEN 'PRIJEM' THEN 'Credit' WHEN 'VYDAJ' THEN 'Withdrawal' WHEN 'VYBER' THEN 'Cash Withdrawal' END,
    NULLIF(TRIM(operation), ''),
    CASE NULLIF(TRIM(operation), '')
        WHEN 'VYBER KARTOU'   THEN 'Credit Card Withdrawal'
        WHEN 'VKLAD'          THEN 'Credit in Cash'
        WHEN 'PREVOD Z UCTU'  THEN 'Collection from Other Bank'
        WHEN 'VYBER'          THEN 'Withdrawal in Cash'
        WHEN 'PREVOD NA UCET' THEN 'Remittance to Other Bank'
        ELSE 'Unspecified'
    END,
    amount::NUMERIC(12,2), balance::NUMERIC(12,2),
    NULLIF(TRIM(k_symbol), ''),
    CASE NULLIF(TRIM(k_symbol), '')
        WHEN 'POJISTNE'    THEN 'Insurance Payment'
        WHEN 'SLUZBY'      THEN 'Statement Fee'
        WHEN 'UROK'        THEN 'Interest Credited'
        WHEN 'SANKC. UROK' THEN 'Overdraft Penalty'
        WHEN 'SIPO'        THEN 'Household Bill'
        WHEN 'DUCHOD'      THEN 'Old-Age Pension'
        WHEN 'UVER'        THEN 'Loan Payment'
        ELSE 'Unspecified'
    END,
    NULLIF(TRIM(bank), ''), NULLIF(TRIM(account), '')
FROM raw.trans;

GRANT USAGE ON SCHEMA raw, oltp TO novabank_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA raw, oltp TO novabank_ro;
"""


def main() -> None:
    t0 = time.perf_counter()
    conn = psycopg2.connect(
        host=os.getenv("PGHOST", "localhost"), port=os.getenv("PGPORT", "5432"),
        dbname=os.getenv("PGDATABASE", "t3_novabank"),
        user=os.getenv("PGUSER", "postgres"), password=os.getenv("PGPASSWORD"),
    )
    conn.autocommit = False
    try:
        with conn.cursor() as cur:
            cur.execute(DDL_SQL.read_text(encoding="utf-8"))
            for fname, target_tbl in TABLE_MAP:
                with open(RAW_DIR / fname, "r", encoding="utf-8") as f:
                    cur.copy_expert(f"COPY {target_tbl} FROM STDIN WITH (FORMAT csv, DELIMITER ';', HEADER true)", f)
                print(f"Loaded {target_tbl}")
            cur.execute(TRANSFORM_SQL)
        conn.commit()
        print(f"SUCCESS: 8 OLTP tables loaded in {time.perf_counter() - t0:.2f}s!")
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


if __name__ == "__main__":
    main()
