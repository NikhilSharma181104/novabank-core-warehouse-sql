"""
Read-only forensic profiler for all 8 raw Berka PKDD '99 CSV files.
"""
from pathlib import Path
import pandas as pd

# Resolve repo root from src/ -> project_root/data/raw regardless of CWD
RAW_DIR = Path(__file__).resolve().parents[1] / "data" / "raw"
FILES = ["district.csv", "account.csv", "client.csv", "disp.csv", "order.csv", "loan.csv", "card.csv", "trans.csv"]


def main() -> None:
    print(f"Profiling raw files in: {RAW_DIR}\n" + "=" * 72)
    dfs = {}
    for fname in FILES:
        # dtype=str preserves leading zeros (YYMMDD); keep_default_na=False exposes raw ''/' '/'?' instead of silent NaNs
        df = pd.read_csv(RAW_DIR / fname, sep=";", dtype=str, keep_default_na=False)
        dfs[fname] = df
        blanks = {
            # strip() catches whitespace-only placeholders like ' ' in order/trans k_symbol
            c: int(((df[c].str.strip() == "") | (df[c].str.strip() == "?")).sum())
            for c in df.columns
        }
        non_zero = {k: v for k, v in blanks.items() if v > 0}
        print(f"{fname:<14} | rows={len(df):>9,} | cols={len(df.columns):>2} | blanks/?={non_zero}")

    disp = dfs["disp.csv"]
    print("\ndisp.type:", disp["type"].value_counts().to_dict())
    # Accounts with 2+ disp rows have both OWNER & DISPONENT -> cause loan/balance fan-out if unfiltered
    print("Joint accounts (2+ disp rows):", int((disp.groupby("account_id").size() > 1).sum()))

    # Berka YYMMDD encodes female birth month as MM + 50 (e.g., 62 -> Dec, Female)
    mm = dfs["client.csv"]["birth_number"].str.slice(2, 4).astype(int)
    print(f"birth_number MM min={mm.min()}, max={mm.max()} (F={int((mm > 50).sum())}, M={int((mm <= 50).sum())})")
    print("trans.type:", dfs["trans.csv"]["type"].value_counts().to_dict())
    print("trans.operation:", dfs["trans.csv"]["operation"].value_counts().to_dict())
    print("trans.k_symbol:", dfs["trans.csv"]["k_symbol"].value_counts().to_dict())
    print("loan.status:", dfs["loan.csv"]["status"].value_counts().to_dict())
    print("card.type:", dfs["card.csv"]["type"].value_counts().to_dict())
    print("account.frequency:", dfs["account.csv"]["frequency"].value_counts().to_dict())


if __name__ == "__main__":
    main()
