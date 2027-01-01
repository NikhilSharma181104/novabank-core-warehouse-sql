DROP SCHEMA IF EXISTS demo_norm CASCADE;
CREATE SCHEMA demo_norm;

CREATE TABLE demo_norm.wide_ledger_bad (
    trans_id       INT PRIMARY KEY,
    account_id     INT NOT NULL,
    client_id      INT NOT NULL,
    district_id    INT NOT NULL,
    district_name  TEXT NOT NULL,
    region_name    TEXT NOT NULL,
    avg_salary     INT NOT NULL,
    loan_ids_csv   TEXT -- violates 1NF (comma-separated list!)
);

INSERT INTO demo_norm.wide_ledger_bad VALUES
(101, 1, 1, 18, 'Pisek', 'south Bohemia', 8968, '5001, 5002'),
(102, 1, 1, 18, 'Pisek', 'south Bohemia', 8968, '5001, 5002'),
(103, 9, 11, 55, 'Brno - venkov', 'south Moravia', 8994, NULL);

-- 1. INSERT ANOMALY: Cannot insert branch #78 without a transaction (trans_id is PK)
DO $$
BEGIN
    INSERT INTO demo_norm.wide_ledger_bad (trans_id, account_id, client_id, district_id, district_name, region_name, avg_salary)
    VALUES (NULL, NULL, NULL, 78, 'New Hub', 'Prague', 14000);
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'H1 INSERT ANOMALY PROVEN: %', SQLERRM;
END $$;

-- 2. UPDATE ANOMALY: Partial update leaves District 18 with conflicting salary values
UPDATE demo_norm.wide_ledger_bad SET avg_salary = 9500 WHERE trans_id = 101;
SELECT district_id, COUNT(DISTINCT avg_salary) AS conflicting_salaries
FROM demo_norm.wide_ledger_bad WHERE district_id = 18 GROUP BY district_id;

-- 3. DELETE ANOMALY: Removing the last customer erases District 55 metadata completely
DELETE FROM demo_norm.wide_ledger_bad WHERE trans_id = 103;
SELECT COUNT(*) AS district_55_rows_remaining FROM demo_norm.wide_ledger_bad WHERE district_id = 55;

-- 3NF FIX: Isolate district attributes in their own entity table
CREATE TABLE demo_norm.dim_district_3nf (
    district_id   INT PRIMARY KEY,
    district_name TEXT NOT NULL,
    region_name   TEXT NOT NULL,
    avg_salary    INT NOT NULL
);
INSERT INTO demo_norm.dim_district_3nf VALUES (18, 'Pisek', 'south Bohemia', 8968), (55, 'Brno - venkov', 'south Moravia', 8994);
INSERT INTO demo_norm.dim_district_3nf VALUES (78, 'New Hub', 'Prague', 14000); -- Clean!
