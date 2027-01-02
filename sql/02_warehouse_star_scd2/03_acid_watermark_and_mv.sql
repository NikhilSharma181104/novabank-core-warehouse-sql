CREATE TABLE IF NOT EXISTS dw.etl_watermark_log (
    pipeline_name   VARCHAR(60) PRIMARY KEY,
    last_trans_id   BIGINT NOT NULL,
    last_trans_date DATE NOT NULL,
    rows_loaded     INT NOT NULL,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO dw.etl_watermark_log (pipeline_name, last_trans_id, last_trans_date, rows_loaded)
SELECT 'fct_transactions_daily', COALESCE(MAX(trans_id), 0), COALESCE(MAX(trans_date), '1993-01-01'), COUNT(*)
FROM dw.fct_transactions
ON CONFLICT (pipeline_name) DO NOTHING;

CREATE TABLE IF NOT EXISTS dw.stg_incremental_trans (
    trans_id    BIGINT,
    account_id  INT,
    amount      NUMERIC(12,2),
    balance     NUMERIC(12,2),
    trans_date  DATE,
    trap_note   TEXT
);
TRUNCATE TABLE dw.stg_incremental_trans;
