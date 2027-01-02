"""
Generates deterministic synthetic test inputs (seed=42) for Day 2:
1. client_scd2_updates.csv (450 non-Prague client migrations effective 1997-01-01) -> proves H3
2. dirty_batch_traps.csv (3 duplicate trans_ids + 1 orphan FK + 1 negative amount) -> proves ACID & idempotency
"""
from pathlib import Path
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW_CLIENT = ROOT / "data" / "raw" / "client.csv"
RAW_TRANS = ROOT / "data" / "raw" / "trans.csv"
SYNTH_DIR = ROOT / "data" / "synthetic"


def main() -> None:
    SYNTH_DIR.mkdir(parents=True, exist_ok=True)
    # Fixed seed makes the sampled 450 client migrations reproducible across runs
    rng = np.random.default_rng(42)

    clients = pd.read_csv(RAW_CLIENT, sep=";", dtype=int)
    # Exclude Prague (district_id=1) so every move changes district_id; sort for deterministic sampling
    non_prague = clients[clients["district_id"] != 1].sort_values("client_id")
    # replace=False guarantees 450 distinct client_ids with no duplicate SCD2 updates
    migrated_ids = rng.choice(non_prague["client_id"].to_numpy(), size=450, replace=False)

    scd2_updates = pd.DataFrame({
        "client_id": np.sort(migrated_ids),
        "new_district_id": 1,
        "new_tier": "Premier",
        "effective_date": "1997-01-01",
    })
    scd2_updates.to_csv(SYNTH_DIR / "client_scd2_updates.csv", index=False)

    # nrows=50 avoids reading all 1.05M rows just to borrow 3 existing trans_ids; .copy() avoids SettingWithCopyWarning
    trans = pd.read_csv(RAW_TRANS, sep=";", nrows=50)
    sample_valid = trans.head(3)[["trans_id", "account_id", "amount", "balance"]].copy()
    sample_valid["trans_date"] = "1993-01-01"
    sample_valid["trap_note"] = "duplicate_real_trans_id"

    # Inject controlled constraint violations: non-existent account_id (FK) and negative amount (CHECK)
    dirty_rows = pd.DataFrame([
        {
            "trans_id": 99999901, "account_id": 999999, "amount": 500.00,
            "balance": 500.00, "trans_date": "1999-01-01", "trap_note": "orphan_account_fk",
        },
        {
            "trans_id": 99999902, "account_id": 1, "amount": -250.00,
            "balance": 100.00, "trans_date": "1999-01-01", "trap_note": "negative_amount_check",
        },
    ])
    traps = pd.concat([sample_valid, dirty_rows], ignore_index=True)
    traps.to_csv(SYNTH_DIR / "dirty_batch_traps.csv", index=False)

    print(f"Generated {len(scd2_updates)} SCD2 updates and {len(traps)} dirty-batch traps in {SYNTH_DIR}")


if __name__ == "__main__":
    main()
