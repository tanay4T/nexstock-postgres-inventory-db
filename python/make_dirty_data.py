"""
Day 21 Dirty-Data Generator & Test Oracle.

Generates:
  - data/raw/products_dirty.csv (295 total data rows + header, with controlled messy formats & defects)
  - data/raw/products_dirty.manifest.json (expected outcomes & reject counts per defect type)
  - data/raw/products_dirty_sample.csv (small 20-row committed sample)

Defect counts (310 total rows):
  - valid_messy (cleaned & loaded):                100
  - duplicate_sku_superseded (earlier row rejected): 60
  - blank_name:                                     40
  - non_numeric_mrp:                                20
  - selling_above_mrp:                              30
  - unknown_or_non_leaf_category:                   25
  - ragged_columns (Python-side reject):            15
Total = 290 rows (100 valid loaded + 190 rejected).
"""

from __future__ import annotations

import csv
import json
import pathlib

OUT_DIR = pathlib.Path("data/raw")
OUT_CSV = OUT_DIR / "products_dirty.csv"
OUT_SAMPLE = OUT_DIR / "products_dirty_sample.csv"
OUT_MANIFEST = OUT_DIR / "products_dirty.manifest.json"

HEADER = ["sku", "name", "brand", "category_path", "mrp", "selling_price", "reorder_level"]

VALID_CATEGORIES = [
    "Dairy & Bakery > Fresh Dairy > Milk - Regular",
    "Snacks & Munchies > Chips & Namkeen > Potato Chips - Regular",
    "Beverages > Tea & Coffee > Leaf & Dust Tea - Regular",
    "Staples & Grains > Atta, Rice & Grains > Basmati Rice - Regular",
    "Personal Care > Bath & Body > Soaps & Bodywash - Regular",
]
VALID_BRANDS = ["Amul", "Parle", "Tata Tea", "Daawat", "Dove"]


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    rows: list[list[str]] = []

    # 1. 100 valid rows with messy formatting (extra spaces, mixed case, ₹ / Rs. / commas, lowercase SKU)
    for i in range(1, 101):
        sku = f"  nx-etl-{i:04d} "
        brand = VALID_BRANDS[i % len(VALID_BRANDS)]
        cat = VALID_CATEGORIES[i % len(VALID_CATEGORIES)]
        mrp_val = 100 + (i * 13) % 1200
        sell_val = max(20, mrp_val - 10)
        mrp_str = f"₹{mrp_val:,}.00" if i % 2 == 0 else f"Rs. {mrp_val}.00"
        sell_str = f"INR {sell_val}.00" if i % 3 == 0 else f" {sell_val}.00 "
        name = f"  {brand.lower()}   ETL   product  {i:03d}  "
        rows.append([sku, name, f" {brand.lower()} ", f"  {cat.lower()} ", mrp_str, sell_str, str(15 + (i % 35))])

    # 2. 60 duplicate SKUs (re-using first 60 valid SKUs BEFORE the valid rows or AFTER;
    #    here we place 60 earlier duplicates right before the 100 valid rows? No—if we put 60 duplicates
    #    with identical SKUs nx-etl-0001..0060 AFTER or BEFORE, wait: in process_products, the LATER row_num wins,
    #    so if we insert 60 earlier rows for NX-ETL-0001..0060 BEFORE the 100 valid rows, then the 60 earlier rows
    #    are superseded by the later valid rows, leaving 100 valid loaded and 60 rejected as duplicate!)
    dup_rows: list[list[str]] = []
    for i in range(1, 61):
        brand = VALID_BRANDS[i % len(VALID_BRANDS)]
        cat = VALID_CATEGORIES[i % len(VALID_CATEGORIES)]
        dup_rows.append([
            f"NX-ETL-{i:04d}",
            f"{brand} Older Duplicate {i:03d}",
            brand,
            cat,
            "150.00",
            "140.00",
            "20",
        ])

    all_rows = dup_rows + rows

    # 3. 40 blank names
    for i in range(1, 41):
        all_rows.append([
            f"NX-BAD-NAME-{i:03d}",
            "   " if i % 2 == 0 else "",
            "Amul",
            VALID_CATEGORIES[0],
            "100.00",
            "90.00",
            "20",
        ])

    # 4. 20 non-numeric MRP ('N/A', 'TBD')
    for i in range(1, 21):
        all_rows.append([
            f"NX-BAD-MRP-{i:03d}",
            f"Broken MRP Item {i}",
            "Parle",
            VALID_CATEGORIES[1],
            "N/A" if i % 2 == 0 else "TBD",
            "50.00",
            "20",
        ])

    # 5. 30 selling price above MRP
    for i in range(1, 31):
        all_rows.append([
            f"NX-BAD-PRICE-{i:03d}",
            f"Overpriced Item {i}",
            "Tata Tea",
            VALID_CATEGORIES[2],
            "100.00",
            "125.00",
            "20",
        ])

    # 6. 25 unknown or non-leaf categories
    for i in range(1, 26):
        bad_cat = "Beverages" if i % 2 == 0 else "Electronics > Phones > Smartphones"
        all_rows.append([
            f"NX-BAD-CAT-{i:03d}",
            f"Wrong Category Item {i}",
            "Dove",
            bad_cat,
            "200.00",
            "180.00",
            "20",
        ])

    # 7. 15 ragged rows (wrong column count)
    for i in range(1, 16):
        if i % 2 == 0:
            all_rows.append([f"NX-RAGGED-{i:03d}", "Too Few Columns", "Amul"])
        else:
            all_rows.append([f"NX-RAGGED-{i:03d}", "Too Many Columns", "Amul", VALID_CATEGORIES[0], "100", "90", "20", "EXTRA_COL"])

    with OUT_CSV.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(HEADER)
        w.writerows(all_rows)

    # Small 20-row committed sample
    with OUT_SAMPLE.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(HEADER)
        w.writerows(all_rows[:5] + all_rows[60:65] + all_rows[160:163] + all_rows[200:203] + all_rows[220:222] + all_rows[-2:])

    manifest = {
        "source_file": str(OUT_CSV).replace("\\", "/"),
        "total_rows": len(all_rows),
        "expected_valid_loaded": 100,
        "expected_rejected_total": 190,
        "expected_rejects_by_reason": {
            "duplicate sku in file (superseded by a later row)": 60,
            "missing name": 40,
            "invalid mrp": 20,
            "selling price above mrp": 30,
            "unknown or non-leaf category": 25,
            "wrong column count": 15,
        },
    }
    OUT_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {OUT_CSV} ({len(all_rows)} rows) and {OUT_MANIFEST}.")


if __name__ == "__main__":
    main()
