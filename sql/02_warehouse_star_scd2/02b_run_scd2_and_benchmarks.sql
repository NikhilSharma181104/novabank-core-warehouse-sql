BEGIN;

-- 1. SCD Type 1 (Overwrites history blindly -> distorts historical reporting!)
MERGE INTO dw.dim_client_scd1 AS t
USING dw.stg_client_updates AS s
ON t.client_id = s.client_id
WHEN MATCHED THEN
    UPDATE SET district_id = s.new_district_id, client_tier = s.new_tier;

-- 2a. SCD Type 2 Step A: Expire currently active row where district or tier changed
MERGE INTO dw.dim_client_scd2 AS t
USING dw.stg_client_updates AS s
ON t.client_id = s.client_id AND t.is_current = TRUE
WHEN MATCHED AND (t.district_id <> s.new_district_id OR t.client_tier <> s.new_tier) THEN
    UPDATE SET
        effective_to = (s.effective_date - INTERVAL '1 day')::DATE,
        is_current   = FALSE;

-- 2b. SCD Type 2 Step B: Insert new active version starting effective_date
INSERT INTO dw.dim_client_scd2 (
    client_id, birth_date, gender, district_id, client_tier, effective_from, effective_to, is_current
)
SELECT
    s.client_id, c.birth_date, c.gender, s.new_district_id, s.new_tier,
    s.effective_date, '9999-12-31'::DATE, TRUE
FROM dw.stg_client_updates s
JOIN oltp.client c ON s.client_id = c.client_id
WHERE NOT EXISTS (
    SELECT 1 FROM dw.dim_client_scd2 d2
    WHERE d2.client_id = s.client_id AND d2.is_current = TRUE
);

-- 3. Re-align 1997+ transactions to the new surrogate client_sk (point-in-time attribution)
UPDATE dw.fct_transactions f
SET owner_client_sk = c2.client_sk
FROM dw.dim_account da
JOIN dw.dim_client_scd2 c2 ON da.owner_client_id = c2.client_id
WHERE f.account_id = da.account_id
  AND f.trans_date BETWEEN c2.effective_from AND c2.effective_to
  AND f.owner_client_sk <> c2.client_sk;

COMMIT;

-- PROVE H3: Pre-1997 Volume Misattributed to 'Premier' (SCD1 vs SCD2)
SELECT
    'SCD Type 1 (Overwritten History)' AS model_type,
    COUNT(*)                           AS pre1997_premier_txns,
    ROUND(SUM(f.amount), 2)            AS pre1997_premier_czk
FROM dw.fct_transactions f
JOIN dw.dim_account da ON f.account_id = da.account_id
JOIN dw.dim_client_scd1 c1 ON da.owner_client_id = c1.client_id
WHERE f.trans_date < '1997-01-01' AND c1.client_tier = 'Premier'
UNION ALL
SELECT
    'SCD Type 2 (Point-in-Time History)',
    COUNT(*),
    COALESCE(ROUND(SUM(f.amount), 2), 0.00)
FROM dw.fct_transactions f
JOIN dw.dim_client_scd2 c2 ON f.owner_client_sk = c2.client_sk
WHERE f.trans_date < '1997-01-01' AND c2.client_tier = 'Premier';

-- H2 BASELINE (Before Indexing & Partitioning): 3NF vs Snowflake vs Star
EXPLAIN (ANALYZE, BUFFERS)
SELECT d.region_name, COUNT(*), SUM(t.amount)
FROM oltp.trans t
JOIN oltp.account a ON t.account_id = a.account_id
JOIN oltp.district d ON a.district_id = d.district_id
WHERE t.trans_date BETWEEN '1997-01-01' AND '1997-12-31'
GROUP BY d.region_name;

EXPLAIN (ANALYZE, BUFFERS)
SELECT r.region_name, COUNT(*), SUM(f.amount)
FROM dw.fct_transactions f
JOIN dw.dim_district_sf dsf ON f.district_id = dsf.district_id
JOIN dw.dim_region r ON dsf.region_id = r.region_id
WHERE f.trans_date BETWEEN '1997-01-01' AND '1997-12-31'
GROUP BY r.region_name;

EXPLAIN (ANALYZE, BUFFERS)
SELECT d.region_name, COUNT(*), SUM(f.amount)
FROM dw.fct_transactions f
JOIN dw.dim_district d ON f.district_id = d.district_id
WHERE f.trans_date BETWEEN '1997-01-01' AND '1997-12-31'
GROUP BY d.region_name;
