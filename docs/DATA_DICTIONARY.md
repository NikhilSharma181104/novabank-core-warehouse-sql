# Data Dictionary: Berka PKDD '99 Banking Core

## 1. Core OLTP Tables (`oltp.*`)
| Table | Column | Meaning | Raw -> Clean Type | Scale | Cleaning / Transformation Rule |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `client` | `birth_number` -> `birth_date`, `gender` | Coded DOB and gender (`YYMMDD`, `MM+50` if female) | `TEXT` -> `DATE`, `CHAR(1)` | Interval / Nominal | Left-pad to 6 chars; if `mm > 50`, `gender='F'` and `month = mm - 50`, else `'M'` |
| `account` | `frequency` -> `frequency_en` | Statement cycle | `TEXT` -> `VARCHAR(30)` | Nominal | `POPLATEK MESICNE` -> `Monthly`, `POPLATEK TYDNE` -> `Weekly`, `POPLATEK PO OBRATU` -> `Per Transaction` |
| `disp` | `type` -> `disp_type` | Account authority role | `TEXT` -> `VARCHAR(12)` | Nominal | `OWNER` or `DISPONENT` (filter `OWNER` for non-duplicated account/loan totals) |
| `loan` | `status`, `is_defaulted` | Loan outcome code (`A/B/C/D`) | `TEXT` -> `CHAR(1)`, `BOOLEAN` | Nominal | `A`=Paid OK, `B`=Paid Defaulted, `C`=Running OK, `D`=Running in Debt (`B`/`D` -> `TRUE`) |
| `trans` | `type` -> `trans_type_en` | Entry direction | `TEXT` -> `VARCHAR(20)` | Nominal | `PRIJEM` -> `Credit`, `VYDAJ` -> `Withdrawal`, `VYBER` -> `Cash Withdrawal` |
| `trans` | `operation` -> `operation_en` | Channel / payment method | `TEXT` -> `VARCHAR(35)` | Nominal | Blank `''` (183,114 interest rows) -> `Unspecified`; others mapped to English labels |
| `trans` | `k_symbol` -> `k_symbol_en` | Transaction category code | `TEXT` -> `VARCHAR(35)` | Nominal | `NULLIF(TRIM(k_symbol), '')` converts both `''` and `' '` (`53,433` rows) -> `Unspecified` |
| `trans` | `amount`, `balance` | Amount and post-txn balance (`CZK`) | `TEXT` -> `NUMERIC(12,2)` | Ratio | `amount >= 0`; `balance_after` is semi-additive across dates |
| `card` | `issued` -> `issued_date` | Card issue timestamp (`YYMMDD 00:00:00`) | `TEXT` -> `DATE` | Interval | `SPLIT_PART(TRIM(issued), ' ', 1)` then `TO_DATE('19' \|\| LPAD(..., 6, '0'), 'YYYYMMDD')` |

## 2. District Header Mapping (`district.csv` `A1-A16` -> `oltp.district`)
| Raw | Clean Column | Meaning | Clean Type | Null / `?` Rule |
| :--- | :--- | :--- | :--- | :--- |
| `A1`, `A2`, `A3` | `district_id`, `district_name`, `region_name` | District PK, district name, macro region | `INT`, `VARCHAR` | `TRIM()` |
| `A4-A10` | `inhabitants`, `muni_*`, `num_cities`, `urban_ratio` | Population, municipality counts, urban share % | `INT`, `NUMERIC(5,2)` | Cast (`CHECK` >= 0 / 0-100) |
| `A11` | `avg_salary` | Average monthly salary (`CZK`) | `INT` | `CHECK (avg_salary > 0)` |
| `A12`, `A13` | `unemp_rate_95`, `unemp_rate_96` | Unemployment % (`1995`, `1996`) | `NUMERIC(5,2)` | `NULLIF(NULLIF(TRIM(col), ''), '?')` (`A12` has `1` `?`) |
| `A14`, `A15`, `A16` | `entrepreneurs_per_1000`, `crimes_95`, `crimes_96` | Business density and crime counts | `INT` | `NULLIF(NULLIF(TRIM(col), ''), '?')` (`A15` has `1` `?`) |
