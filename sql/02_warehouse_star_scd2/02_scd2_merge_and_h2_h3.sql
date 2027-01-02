CREATE TABLE IF NOT EXISTS dw.stg_client_updates (
    client_id        INT PRIMARY KEY,
    new_district_id  INT NOT NULL,
    new_tier         VARCHAR(20) NOT NULL,
    effective_date   DATE NOT NULL
);
TRUNCATE TABLE dw.stg_client_updates;
