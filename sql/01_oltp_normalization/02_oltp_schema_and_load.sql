CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS oltp;

DROP TABLE IF EXISTS oltp.card, oltp.loan, oltp.trans, oltp.standing_order, oltp.disp, oltp.client, oltp.account, oltp.district CASCADE;
DROP TABLE IF EXISTS raw.card, raw.loan, raw.trans, raw.standing_order, raw.disp, raw.client, raw.account, raw.district CASCADE;

CREATE TABLE raw.district (a1 TEXT, a2 TEXT, a3 TEXT, a4 TEXT, a5 TEXT, a6 TEXT, a7 TEXT, a8 TEXT, a9 TEXT, a10 TEXT, a11 TEXT, a12 TEXT, a13 TEXT, a14 TEXT, a15 TEXT, a16 TEXT);
CREATE TABLE raw.account (account_id TEXT, district_id TEXT, frequency TEXT, date TEXT);
CREATE TABLE raw.client (client_id TEXT, birth_number TEXT, district_id TEXT);
CREATE TABLE raw.disp (disp_id TEXT, client_id TEXT, account_id TEXT, type TEXT);
CREATE TABLE raw.standing_order (order_id TEXT, account_id TEXT, bank_to TEXT, account_to TEXT, amount TEXT, k_symbol TEXT);
CREATE TABLE raw.loan (loan_id TEXT, account_id TEXT, date TEXT, amount TEXT, duration TEXT, payments TEXT, status TEXT);
CREATE TABLE raw.card (card_id TEXT, disp_id TEXT, type TEXT, issued TEXT);
CREATE TABLE raw.trans (trans_id TEXT, account_id TEXT, date TEXT, type TEXT, operation TEXT, amount TEXT, balance TEXT, k_symbol TEXT, bank TEXT, account TEXT);

CREATE TABLE oltp.district (
    district_id INT PRIMARY KEY,
    district_name VARCHAR(60) NOT NULL UNIQUE,
    region_name VARCHAR(40) NOT NULL,
    inhabitants INT NOT NULL CHECK (inhabitants > 0),
    muni_lt_499 INT NOT NULL CHECK (muni_lt_499 >= 0),
    muni_500_1999 INT NOT NULL CHECK (muni_500_1999 >= 0),
    muni_2000_9999 INT NOT NULL CHECK (muni_2000_9999 >= 0),
    muni_gt_10000 INT NOT NULL CHECK (muni_gt_10000 >= 0),
    num_cities INT NOT NULL CHECK (num_cities >= 0),
    urban_ratio NUMERIC(5,2) NOT NULL CHECK (urban_ratio BETWEEN 0 AND 100),
    avg_salary INT NOT NULL CHECK (avg_salary > 0),
    unemp_rate_95 NUMERIC(5,2),
    unemp_rate_96 NUMERIC(5,2),
    entrepreneurs_per_1000 INT NOT NULL CHECK (entrepreneurs_per_1000 >= 0),
    crimes_95 INT,
    crimes_96 INT
);

CREATE TABLE oltp.account (
    account_id INT PRIMARY KEY,
    district_id INT NOT NULL REFERENCES oltp.district(district_id),
    frequency_raw VARCHAR(30) NOT NULL,
    frequency_en VARCHAR(30) NOT NULL CHECK (frequency_en IN ('Monthly', 'Weekly', 'Per Transaction')),
    created_date DATE NOT NULL
);

CREATE TABLE oltp.client (
    client_id INT PRIMARY KEY,
    birth_number CHAR(6) NOT NULL,
    birth_date DATE NOT NULL,
    gender CHAR(1) NOT NULL CHECK (gender IN ('M', 'F')),
    district_id INT NOT NULL REFERENCES oltp.district(district_id)
);

CREATE TABLE oltp.disp (
    disp_id INT PRIMARY KEY,
    client_id INT NOT NULL REFERENCES oltp.client(client_id),
    account_id INT NOT NULL REFERENCES oltp.account(account_id),
    disp_type VARCHAR(12) NOT NULL CHECK (disp_type IN ('OWNER', 'DISPONENT')),
    CONSTRAINT uq_disp_client_account UNIQUE (client_id, account_id)
);

CREATE TABLE oltp.standing_order (
    order_id INT PRIMARY KEY,
    account_id INT NOT NULL REFERENCES oltp.account(account_id),
    bank_to VARCHAR(10) NOT NULL,
    account_to VARCHAR(20) NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    k_symbol_raw VARCHAR(20),
    k_symbol_en VARCHAR(30) NOT NULL
);

CREATE TABLE oltp.loan (
    loan_id INT PRIMARY KEY,
    account_id INT NOT NULL REFERENCES oltp.account(account_id),
    granted_date DATE NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    duration_months INT NOT NULL CHECK (duration_months IN (12, 24, 36, 48, 60)),
    monthly_payment NUMERIC(12,2) NOT NULL CHECK (monthly_payment > 0),
    status CHAR(1) NOT NULL CHECK (status IN ('A', 'B', 'C', 'D')),
    is_defaulted BOOLEAN NOT NULL
);

CREATE TABLE oltp.card (
    card_id INT PRIMARY KEY,
    disp_id INT NOT NULL REFERENCES oltp.disp(disp_id),
    card_type VARCHAR(15) NOT NULL CHECK (card_type IN ('classic', 'junior', 'gold')),
    issued_date DATE NOT NULL
);

CREATE TABLE oltp.trans (
    trans_id BIGINT PRIMARY KEY,
    account_id INT NOT NULL REFERENCES oltp.account(account_id),
    trans_date DATE NOT NULL,
    trans_type_raw VARCHAR(15) NOT NULL CHECK (trans_type_raw IN ('PRIJEM', 'VYDAJ', 'VYBER')),
    trans_type_en VARCHAR(20) NOT NULL,
    operation_raw VARCHAR(30),
    operation_en VARCHAR(35) NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    balance_after NUMERIC(12,2) NOT NULL,
    k_symbol_raw VARCHAR(20),
    k_symbol_en VARCHAR(35) NOT NULL,
    counterparty_bank VARCHAR(10),
    counterparty_account VARCHAR(20)
);
