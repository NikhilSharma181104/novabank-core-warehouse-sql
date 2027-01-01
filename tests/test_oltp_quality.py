# tests/test_oltp_quality.py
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


def test_oltp_exact_row_counts(ro_conn):
    expected = {
        "oltp.district": 77, "oltp.account": 4500, "oltp.client": 5369, "oltp.disp": 5369,
        "oltp.standing_order": 6471, "oltp.loan": 682, "oltp.card": 892, "oltp.trans": 1056320,
    }
    with ro_conn.cursor() as cur:
        for tbl, cnt in expected.items():
            cur.execute(f"SELECT COUNT(*) FROM {tbl};")
            assert cur.fetchone()[0] == cnt


def test_single_owner_per_account_and_gender(ro_conn):
    with ro_conn.cursor() as cur:
        cur.execute("SELECT COUNT(*) FROM (SELECT account_id FROM oltp.disp WHERE disp_type='OWNER' GROUP BY account_id HAVING COUNT(*)<>1) t;")
        assert cur.fetchone()[0] == 0
        cur.execute("SELECT COUNT(*) FROM oltp.client WHERE gender NOT IN ('M','F') OR birth_date IS NULL;")
        assert cur.fetchone()[0] == 0


def test_read_only_role_cannot_mutate(ro_conn):
    with ro_conn.cursor() as cur:
        with pytest.raises(psycopg2.errors.InsufficientPrivilege):
            cur.execute("DELETE FROM oltp.loan WHERE loan_id = 5314;")
    ro_conn.rollback()
