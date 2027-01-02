-- sql/02_warehouse_star_scd2/01_star_and_snowflake_ddl.sql
DROP SCHEMA IF EXISTS dw CASCADE;
CREATE SCHEMA dw;

-- 1. Conformed Date Dimension (1993-01-01 to 1999-12-31)
CREATE TABLE dw.dim_date (
    date_key      INT PRIMARY KEY,
    full_date     DATE NOT NULL UNIQUE,
    year_num      INT NOT NULL,
    quarter_num   INT NOT NULL,
    month_num     INT NOT NULL,
    month_key     INT NOT NULL,
    month_name    VARCHAR(12) NOT NULL,
    day_of_week   INT NOT NULL,
    is_weekend    BOOLEAN NOT NULL,
    is_month_end  BOOLEAN NOT NULL
);

INSERT INTO dw.dim_date
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INT                                        AS date_key,
    d::DATE                                                            AS full_date,
    EXTRACT(YEAR FROM d)::INT                                          AS year_num,
    EXTRACT(QUARTER FROM d)::INT                                       AS quarter_num,
    EXTRACT(MONTH FROM d)::INT                                         AS month_num,
    TO_CHAR(d, 'YYYYMM')::INT                                          AS month_key,
    TO_CHAR(d, 'Mon')                                                  AS month_name,
    EXTRACT(ISODOW FROM d)::INT                                        AS day_of_week,
    (EXTRACT(ISODOW FROM d) IN (6, 7))                                 AS is_weekend,
    (d = (DATE_TRUNC('MONTH', d) + INTERVAL '1 MONTH - 1 DAY')::DATE)   AS is_month_end
FROM GENERATE_SERIES('1993-01-01'::DATE, '1999-12-31'::DATE, '1 day'::INTERVAL) AS d;

-- 2a. Star Schema District Dimension (denormalized region_name -> 1 join)
CREATE TABLE dw.dim_district (
    district_id    INT PRIMARY KEY,
    district_name  VARCHAR(60) NOT NULL,
    region_name    VARCHAR(40) NOT NULL,
    inhabitants    INT NOT NULL,
    avg_salary     INT NOT NULL,
    unemp_rate_96  NUMERIC(5,2),
    crimes_96      INT
);

INSERT INTO dw.dim_district
SELECT district_id, district_name, region_name, inhabitants, avg_salary, unemp_rate_96, crimes_96
FROM oltp.district;

-- 2b. Snowflaked District + Region Dimensions (for H2 benchmark comparison)
CREATE TABLE dw.dim_region (
    region_id    SERIAL PRIMARY KEY,
    region_name  VARCHAR(40) NOT NULL UNIQUE
);

INSERT INTO dw.dim_region (region_name)
SELECT DISTINCT region_name FROM oltp.district ORDER BY 1;

CREATE TABLE dw.dim_district_sf (
    district_id    INT PRIMARY KEY,
    district_name  VARCHAR(60) NOT NULL,
    region_id      INT NOT NULL REFERENCES dw.dim_region(region_id),
    inhabitants    INT NOT NULL,
    avg_salary     INT NOT NULL
);

INSERT INTO dw.dim_district_sf
SELECT d.district_id, d.district_name, r.region_id, d.inhabitants, d.avg_salary
FROM oltp.district d
JOIN dw.dim_region r ON d.region_name = r.region_name;

-- 3. Junk Dimension for Transaction Text Flags
CREATE TABLE dw.dim_junk_trans_flags (
    junk_trans_sk  SERIAL PRIMARY KEY,
    trans_type_en  VARCHAR(20) NOT NULL,
    operation_en   VARCHAR(35) NOT NULL,
    k_symbol_en    VARCHAR(35) NOT NULL,
    CONSTRAINT uq_junk_combo UNIQUE (trans_type_en, operation_en, k_symbol_en)
);

INSERT INTO dw.dim_junk_trans_flags (trans_type_en, operation_en, k_symbol_en)
SELECT DISTINCT trans_type_en, operation_en, k_symbol_en
FROM oltp.trans
ORDER BY 1, 2, 3;

-- 4. Account Dimension (resolves 869 joint accounts at account grain)
CREATE TABLE dw.dim_account (
    account_id           INT PRIMARY KEY,
    district_id          INT NOT NULL REFERENCES dw.dim_district(district_id),
    frequency_en         VARCHAR(30) NOT NULL,
    created_date         DATE NOT NULL,
    owner_client_id      INT NOT NULL,
    has_joint_disponent  BOOLEAN NOT NULL,
    highest_card_tier    VARCHAR(15) NOT NULL
);

INSERT INTO dw.dim_account
WITH disp_summary AS (
    SELECT
        d.account_id,
        MAX(CASE WHEN d.disp_type = 'OWNER' THEN d.client_id END) AS owner_client_id,
        BOOL_OR(d.disp_type = 'DISPONENT')                        AS has_joint_disponent,
        COALESCE(MAX(c.card_type), 'None')                        AS highest_card_tier
    FROM oltp.disp d
    LEFT JOIN oltp.card c ON d.disp_id = c.disp_id
    GROUP BY d.account_id
)
SELECT
    a.account_id, a.district_id, a.frequency_en, a.created_date,
    ds.owner_client_id, ds.has_joint_disponent, ds.highest_card_tier
FROM oltp.account a
JOIN disp_summary ds ON a.account_id = ds.account_id;

-- 5a. Client Dimension SCD Type 1 (overwrite model for H3 comparison)
CREATE TABLE dw.dim_client_scd1 (
    client_id    INT PRIMARY KEY,
    birth_date   DATE NOT NULL,
    gender       CHAR(1) NOT NULL,
    district_id  INT NOT NULL REFERENCES dw.dim_district(district_id),
    client_tier  VARCHAR(20) NOT NULL
);

INSERT INTO dw.dim_client_scd1
SELECT
    c.client_id, c.birth_date, c.gender, c.district_id,
    CASE WHEN d.avg_salary >= 10000 THEN 'Affluent' ELSE 'Standard' END AS client_tier
FROM oltp.client c
JOIN oltp.district d ON c.district_id = d.district_id;

-- 5b. Client Dimension SCD Type 2 (point-in-time history)
CREATE TABLE dw.dim_client_scd2 (
    client_sk       BIGSERIAL PRIMARY KEY,
    client_id       INT NOT NULL,
    birth_date      DATE NOT NULL,
    gender          CHAR(1) NOT NULL,
    district_id     INT NOT NULL REFERENCES dw.dim_district(district_id),
    client_tier     VARCHAR(20) NOT NULL,
    effective_from  DATE NOT NULL,
    effective_to    DATE NOT NULL,
    is_current      BOOLEAN NOT NULL
);

INSERT INTO dw.dim_client_scd2 (
    client_id, birth_date, gender, district_id, client_tier, effective_from, effective_to, is_current
)
SELECT
    client_id, birth_date, gender, district_id, client_tier,
    '1990-01-01'::DATE, '9999-12-31'::DATE, TRUE
FROM dw.dim_client_scd1;

-- 6. Fact 1: Transaction Fact (1,056,320 rows, Additive)
CREATE TABLE dw.fct_transactions (
    trans_id         BIGINT PRIMARY KEY,
    date_key         INT NOT NULL REFERENCES dw.dim_date(date_key),
    trans_date       DATE NOT NULL,
    account_id       INT NOT NULL REFERENCES dw.dim_account(account_id),
    owner_client_sk  BIGINT NOT NULL REFERENCES dw.dim_client_scd2(client_sk),
    district_id      INT NOT NULL REFERENCES dw.dim_district(district_id),
    junk_trans_sk    INT NOT NULL REFERENCES dw.dim_junk_trans_flags(junk_trans_sk),
    amount           NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    signed_amount    NUMERIC(12,2) NOT NULL,
    balance_after    NUMERIC(12,2) NOT NULL,
    loaded_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO dw.fct_transactions (
    trans_id, date_key, trans_date, account_id, owner_client_sk,
    district_id, junk_trans_sk, amount, signed_amount, balance_after
)
SELECT
    t.trans_id,
    TO_CHAR(t.trans_date, 'YYYYMMDD')::INT,
    t.trans_date,
    t.account_id,
    c2.client_sk,
    da.district_id,
    jk.junk_trans_sk,
    t.amount,
    CASE WHEN t.trans_type_raw = 'PRIJEM' THEN t.amount ELSE -t.amount END,
    t.balance_after
FROM oltp.trans t
JOIN dw.dim_account da ON t.account_id = da.account_id
JOIN dw.dim_client_scd2 c2 ON da.owner_client_id = c2.client_id AND c2.is_current = TRUE
JOIN dw.dim_junk_trans_flags jk
  ON t.trans_type_en = jk.trans_type_en
 AND t.operation_en  = jk.operation_en
 AND t.k_symbol_en   = jk.k_symbol_en;

-- 7. Fact 2: Periodic Monthly Account Snapshot (Semi-Additive Closing Balance)
CREATE TABLE dw.fct_account_month_snapshot (
    account_id       INT NOT NULL REFERENCES dw.dim_account(account_id),
    month_key        INT NOT NULL,
    district_id      INT NOT NULL REFERENCES dw.dim_district(district_id),
    txn_count        INT NOT NULL,
    monthly_credits  NUMERIC(14,2) NOT NULL,
    monthly_debits   NUMERIC(14,2) NOT NULL,
    closing_balance  NUMERIC(12,2) NOT NULL,
    PRIMARY KEY (account_id, month_key)
);

INSERT INTO dw.fct_account_month_snapshot
WITH ranked AS (
    SELECT
        t.account_id,
        TO_CHAR(t.trans_date, 'YYYYMM')::INT AS month_key,
        da.district_id,
        t.trans_type_raw,
        t.amount,
        t.balance_after,
        ROW_NUMBER() OVER (
            PARTITION BY t.account_id, TO_CHAR(t.trans_date, 'YYYYMM')
            ORDER BY t.trans_date DESC, t.trans_id DESC
        ) AS rn_last
    FROM oltp.trans t
    JOIN dw.dim_account da ON t.account_id = da.account_id
)
SELECT
    account_id,
    month_key,
    MAX(district_id),
    COUNT(*),
    COALESCE(SUM(CASE WHEN trans_type_raw = 'PRIJEM' THEN amount END), 0),
    COALESCE(SUM(CASE WHEN trans_type_raw <> 'PRIJEM' THEN amount END), 0),
    MAX(CASE WHEN rn_last = 1 THEN balance_after END)
FROM ranked
GROUP BY account_id, month_key;

-- 8. Fact 3: Accumulating Loan Snapshot (682 rows)
CREATE TABLE dw.fct_loan_accumulating (
    loan_id              INT PRIMARY KEY,
    account_id           INT NOT NULL REFERENCES dw.dim_account(account_id),
    owner_client_sk      BIGINT NOT NULL REFERENCES dw.dim_client_scd2(client_sk),
    district_id          INT NOT NULL REFERENCES dw.dim_district(district_id),
    account_opened_date  DATE NOT NULL,
    loan_granted_date    DATE NOT NULL,
    days_to_loan         INT NOT NULL,
    principal_amount     NUMERIC(12,2) NOT NULL,
    duration_months      INT NOT NULL,
    monthly_payment      NUMERIC(12,2) NOT NULL,
    status               CHAR(1) NOT NULL,
    is_defaulted         BOOLEAN NOT NULL
);

INSERT INTO dw.fct_loan_accumulating
SELECT
    l.loan_id, l.account_id, c2.client_sk, da.district_id,
    da.created_date, l.granted_date,
    (l.granted_date - da.created_date) AS days_to_loan,
    l.amount, l.duration_months, l.monthly_payment, l.status, l.is_defaulted
FROM oltp.loan l
JOIN dw.dim_account da ON l.account_id = da.account_id
JOIN dw.dim_client_scd2 c2 ON da.owner_client_id = c2.client_id AND c2.is_current = TRUE;

GRANT USAGE ON SCHEMA dw TO novabank_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA dw TO novabank_ro;
