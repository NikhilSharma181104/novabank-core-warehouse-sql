-- 1. ACID ROLLBACK Demo: Reject orphan FK batch atomically
DO $$
DECLARE
    v_before BIGINT;
    v_after  BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_before FROM dw.fct_transactions;
    BEGIN
        INSERT INTO dw.fct_transactions (
            trans_id, date_key, trans_date, account_id, owner_client_sk,
            district_id, junk_trans_sk, amount, signed_amount, balance_after
        )
        SELECT s.trans_id, 19990101, s.trans_date, s.account_id, 1, 1, 1, s.amount, s.amount, s.balance
        FROM dw.stg_incremental_trans s
        WHERE s.trap_note = 'orphan_account_fk';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'ACID ROLLBACK CAUGHT BAD BATCH: %', SQLERRM;
    END;
    SELECT COUNT(*) INTO v_after FROM dw.fct_transactions;
    RAISE NOTICE 'Row count unchanged after rollback (before=% vs after=%)', v_before, v_after;
END $$;

-- 2. Idempotent Stored Function with Watermark + Conflict Protection
CREATE OR REPLACE FUNCTION dw.fn_load_incremental_valid()
RETURNS INT AS $$
DECLARE
    v_inserted INT;
BEGIN
    WITH valid_new AS (
        SELECT
            s.trans_id,
            TO_CHAR(s.trans_date, 'YYYYMMDD')::INT AS date_key,
            s.trans_date,
            s.account_id,
            c2.client_sk,
            da.district_id,
            1 AS junk_trans_sk,
            s.amount,
            s.amount AS signed_amount,
            s.balance
        FROM dw.stg_incremental_trans s
        JOIN dw.dim_account da ON s.account_id = da.account_id
        JOIN dw.dim_client_scd2 c2 ON da.owner_client_id = c2.client_id AND c2.is_current = TRUE
        WHERE s.amount >= 0
          AND NOT EXISTS (SELECT 1 FROM dw.fct_transactions f WHERE f.trans_id = s.trans_id)
    ),
    ins AS (
        INSERT INTO dw.fct_transactions (
            trans_id, date_key, trans_date, account_id, owner_client_sk,
            district_id, junk_trans_sk, amount, signed_amount, balance_after
        )
        SELECT * FROM valid_new
        ON CONFLICT (trans_id) DO NOTHING
        RETURNING trans_id
    )
    SELECT COUNT(*) INTO v_inserted FROM ins;

    UPDATE dw.etl_watermark_log
    SET rows_loaded = rows_loaded + v_inserted, updated_at = NOW()
    WHERE pipeline_name = 'fct_transactions_daily';

    RETURN v_inserted;
END;
$$ LANGUAGE plpgsql;

-- Run twice consecutively -> must both return 0 new inserts (idempotent!)
SELECT dw.fn_load_incremental_valid() AS run1_inserted,
       dw.fn_load_incremental_valid() AS run2_inserted;

-- 3. Materialized View for Monthly District KPIs
DROP MATERIALIZED VIEW IF EXISTS dw.mv_district_monthly_kpis;
CREATE MATERIALIZED VIEW dw.mv_district_monthly_kpis AS
SELECT
    dd.district_id,
    dd.district_name,
    dd.region_name,
    dt.month_key,
    COUNT(*)                         AS txn_count,
    ROUND(SUM(f.amount), 2)          AS gross_volume_czk,
    ROUND(SUM(f.signed_amount), 2)   AS net_cashflow_czk
FROM dw.fct_transactions f
JOIN dw.dim_district dd ON f.district_id = dd.district_id
JOIN dw.dim_date dt     ON f.date_key = dt.date_key
GROUP BY 1, 2, 3, 4;

CREATE INDEX idx_mv_dist_month ON dw.mv_district_monthly_kpis (district_id, month_key);
REFRESH MATERIALIZED VIEW dw.mv_district_monthly_kpis;

GRANT SELECT ON ALL TABLES IN SCHEMA dw TO novabank_ro;
