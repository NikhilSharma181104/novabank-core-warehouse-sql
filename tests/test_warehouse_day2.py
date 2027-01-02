# tests/test_warehouse_day2.py
import os
import psycopg2
import pytest
from dotenv import load_dotenv

load_dotenv()


@pytest.fixture(scope="module")
def ro_conn():
    conn = psycopg2.connect(
        host=os.getenv("PGHOST", "localhost"), port=os.getenv("PGPORT", "5432"),
        dbname=os.getenv("PGDATABASE", "t3_novabank"),
        user=os.getenv("PG_RO_USER", "novabank_ro"), password=os.getenv("PG_RO_PASSWORD", "novabank_ro_dev"),
    )
    yield conn
    conn.close()


def test_scd2_single_current_row_per_client(ro_conn):
    with ro_conn.cursor() as cur:
        cur.execute("""
            SELECT COUNT(*) FROM (
                SELECT client_id FROM dw.dim_client_scd2
                WHERE is_current = TRUE
                GROUP BY client_id HAVING COUNT(*) <> 1
            ) t;
        """)
        assert cur.fetchone()[0] == 0
        cur.execute("SELECT COUNT(*) FROM dw.dim_client_scd2;")
        assert cur.fetchone()[0] == 5369 + 450


def test_fact_transactions_reconciles_to_oltp(ro_conn):
    with ro_conn.cursor() as cur:
        cur.execute("SELECT COUNT(*), SUM(amount) FROM oltp.trans;")
        oltp_cnt, oltp_sum = cur.fetchone()
        cur.execute("SELECT COUNT(*), SUM(amount) FROM dw.fct_transactions;")
        dw_cnt, dw_sum = cur.fetchone()
        assert dw_cnt == oltp_cnt == 1056320
        assert dw_sum == oltp_sum
