"""
Day 5: Reproducible Synthetic Data Generator & Bulk Loader for NexStock (~1M stock_movements).

Design rule: Generate business events FIRST (categories, products, warehouses, suppliers,
POs, GRNs/batches, customers, orders/items, transfers, returns, wastage, adjustments),
derive the stock_movements ledger from those events, and compute stock_levels directly
from the ledger so inventory reconciles 100% with zero negative balances.
"""

from __future__ import annotations

import argparse
import csv
import io
import os
import random
from collections import defaultdict
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
import time

import numpy as np

try:
    import psycopg
    USE_PSYCOPG3 = True
except ImportError:
    import psycopg2  # type: ignore
    USE_PSYCOPG3 = False

try:
    from faker import Faker as _Faker
except ImportError:
    _Faker = None


class _LocalFaker:
    """Zero-dependency fallback when Faker is not installed."""

    _FIRST = [
        "Aarav", "Vivaan", "Aditya", "Vihaan", "Arjun", "Reyansh", "Sai", "Krishna",
        "Ishaan", "Rohan", "Ananya", "Diya", "Aadhya", "Saanvi", "Pari", "Myra",
        "Navya", "Meera", "Kavya", "Riya", "Siddharth", "Karan", "Neha", "Pooja",
        "Rahul", "Sneha", "Vikram", "Priya", "Nikhil", "Tanvi", "Yash", "Shreya",
    ]
    _LAST = [
        "Sharma", "Verma", "Patel", "Mehta", "Nair", "Iyer", "Kulkarni", "Joshi",
        "Deshmukh", "Reddy", "Gupta", "Singh", "Agarwal", "Banerjee", "Chatterjee",
        "Menon", "Rao", "Sawant", "Jadhav", "Bhat", "Kapoor", "Malhotra", "Das",
    ]
    _COMP_PREFIX = [
        "Sahyadri", "Deccan", "Western", "Metro", "Bharat", "Konkan", "Narmada",
        "Ganga", "Kaveri", "Apex", "Prime", "National", "Vindhya", "Indus",
    ]
    _COMP_TYPE = ["Agro", "Foods", "FMCG", "Fresh", "Trading", "Supply", "Mercantile", "Logistics"]

    def __init__(self, seed: int = 42):
        self._rng = random.Random(seed)

    @classmethod
    def seed(cls, _seed: int) -> None:
        pass

    def first_name(self) -> str:
        return self._rng.choice(self._FIRST)

    def last_name(self) -> str:
        return self._rng.choice(self._LAST)

    def name(self) -> str:
        return f"{self.first_name()} {self.last_name()}"

    def company(self) -> str:
        return f"{self._rng.choice(self._COMP_PREFIX)} {self._rng.choice(self._COMP_TYPE)}"


class _Psycopg2CopyHelper:
    def __init__(self, cur, copy_sql: str):
        self._cur = cur
        self._sql = f"{copy_sql} WITH (FORMAT csv, NULL '\\N')"
        self._buf = io.StringIO()
        self._writer = csv.writer(self._buf, lineterminator="\n")
        self._count = 0

    def __enter__(self):
        return self

    def write_row(self, row) -> None:
        self._writer.writerow([r"\N" if v is None else v for v in row])
        self._count += 1
        if self._count >= 100_000:
            self._flush()

    def _flush(self) -> None:
        if self._count > 0:
            self._buf.seek(0)
            self._cur.copy_expert(self._sql, self._buf)
            self._buf = io.StringIO()
            self._writer = csv.writer(self._buf, lineterminator="\n")
            self._count = 0

    def __exit__(self, exc_type, exc, tb) -> None:
        if exc_type is None:
            self._flush()


class _CursorWrapper:
    def __init__(self, cur):
        self._cur = cur

    def execute(self, *args, **kwargs):
        return self._cur.execute(*args, **kwargs)

    def fetchone(self):
        return self._cur.fetchone()

    def fetchall(self):
        return self._cur.fetchall()

    def copy(self, copy_sql: str):
        return _Psycopg2CopyHelper(self._cur, copy_sql)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        self._cur.close()


class _ConnWrapper:
    def __init__(self, conn):
        self._conn = conn

    def cursor(self):
        return _CursorWrapper(self._conn.cursor())

    def commit(self):
        self._conn.commit()

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        if exc_type is not None:
            self._conn.rollback()
        self._conn.close()


def open_db(dsn: str):
    if USE_PSYCOPG3:
        return psycopg.connect(dsn)
    return _ConnWrapper(psycopg2.connect(dsn))

SEED = 42
DSN = os.getenv(
    "NEXSTOCK_DSN",
    os.getenv("DATABASE_URL", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock"),
)

UTC = timezone.utc
START_DT = datetime(2026, 1, 1, 0, 0, 0, tzinfo=UTC)
END_DT = datetime(2026, 12, 31, 23, 59, 59, tzinfo=UTC)

# Reference Indian FMCG brands and category tree definitions
BRANDS = [
    "Amul", "Mother Dairy", "Britannia", "Parle", "Tata Sampann", "Aashirvaad",
    "Haldiram's", "Nestle", "Dabur", "Marico", "Surf Excel", "Colgate",
    "Cadbury", "Tropicana", "Epigamia", "ID Fresh", "Country Delight", "Lay's",
    "Bikaji", "MTR", "Kissan", "Maggi", "Sunfeast", "Nandini", "Gowardhan",
    "Fortune", "Saffola", "Daawat", "India Gate", "24 Mantra", "Organic India",
    "Paper Boat", "Real", "Red Bull", "Coca-Cola", "Pepsi", "Bisleri",
    "Nescafe", "Bru", "Tata Tea", "Red Label", "Bournvita", "Horlicks",
    "Kellogg's", "Quaker", "Yogabar", "Wingreens", "Veeba", "Hellmann's",
    "Dettol", "Lifebuoy", "Dove", "Nivea", "Himalaya", "Mamaearth", "Pears",
    "Ariel", "Tide", "Vim", "Harpic", "Lizol", "Colin", "Pampers", "Huggies",
    "MamyPoko", "Pedigree", "Whiskas", "Drools", "Bisk Farm", "Balaji",
    "Kurkure", "Bingo", "Act II", "Pringles", "McCain",
]

# Root -> Mid -> [(Leaf Name, shelf_life_days, is_returnable, return_days, uom_options, price_range)]
CATEGORY_SPEC = [
    ("Dairy & Bakery", False, 0, [
        ("Fresh Dairy", [
            ("Milk", 5, False, 0, ["500ml", "1L"], (26, 78)),
            ("Curd & Yogurt", 7, False, 0, ["200g", "400g", "1kg"], (25, 120)),
            ("Paneer & Tofu", 10, False, 0, ["200g", "500g"], (85, 220)),
            ("Butter & Cream", 60, False, 0, ["100g", "200g", "500g"], (55, 290)),
            ("Cheese", 90, False, 0, ["200g", "400g"], (110, 340)),
        ]),
        ("Bakery & Breads", [
            ("Daily Breads", 5, False, 0, ["400g", "450g"], (40, 75)),
            ("Buns & Pav", 5, False, 0, ["200g", "300g"], (30, 60)),
            ("Cakes & Muffins", 30, True, 2, ["150g", "250g"], (60, 180)),
            ("Rusk & Khari", 90, True, 3, ["200g", "400g"], (50, 130)),
        ]),
        ("Eggs & Batter", [
            ("Eggs", 14, False, 0, ["6pcs", "12pcs"], (54, 150)),
            ("Dosa & Idli Batter", 7, False, 0, ["500g", "1kg"], (65, 115)),
        ]),
    ]),
    ("Fruits & Vegetables", False, 0, [
        ("Fresh Vegetables", [
            ("Daily Essentials Veg", 5, False, 0, ["500g", "1kg"], (25, 95)),
            ("Leafy Greens", 3, False, 0, ["100g", "250g"], (20, 65)),
            ("Exotic Vegetables", 6, False, 0, ["200g", "250g"], (55, 190)),
        ]),
        ("Fresh Fruits", [
            ("Seasonal Fruits", 6, False, 0, ["500g", "1kg"], (50, 220)),
            ("Citrus & Berries", 7, False, 0, ["250g", "500g"], (70, 280)),
            ("Bananas & Apples", 6, False, 0, ["500g", "1kg"], (45, 240)),
        ]),
        ("Herbs & Sprouts", [
            ("Fresh Herbs", 4, False, 0, ["50g", "100g"], (15, 45)),
            ("Sprouts & Cut Veg", 3, False, 0, ["200g", "250g"], (35, 85)),
        ]),
    ]),
    ("Staples & Grains", True, 7, [
        ("Atta, Rice & Grains", [
            ("Wheat Atta", 180, True, 7, ["1kg", "5kg", "10kg"], (65, 460)),
            ("Basmati Rice", 365, True, 7, ["1kg", "5kg"], (110, 680)),
            ("Regional Rice", 365, True, 7, ["1kg", "5kg"], (75, 420)),
            ("Millets & Flours", 180, True, 7, ["500g", "1kg"], (55, 180)),
        ]),
        ("Dals & Pulses", [
            ("Toor & Moong Dal", 270, True, 7, ["500g", "1kg"], (85, 210)),
            ("Chana & Rajma", 270, True, 7, ["500g", "1kg"], (75, 195)),
        ]),
        ("Oils, Ghee & Masala", [
            ("Cooking Oils", 270, True, 7, ["500ml", "1L", "5L"], (115, 890)),
            ("Desi Ghee", 270, True, 7, ["200ml", "500ml", "1L"], (160, 760)),
            ("Whole Spices", 365, True, 7, ["100g", "200g"], (45, 190)),
            ("Blended Masalas", 300, True, 7, ["50g", "100g"], (35, 120)),
        ]),
        ("Salt, Sugar & Dry Fruits", [
            ("Salt & Sugar", 365, True, 7, ["1kg", "2kg"], (28, 120)),
            ("Almonds & Cashews", 240, True, 7, ["100g", "250g", "500g"], (140, 650)),
        ]),
    ]),
    ("Snacks & Munchies", True, 5, [
        ("Chips & Namkeen", [
            ("Potato Chips", 180, True, 5, ["50g", "90g", "150g"], (20, 80)),
            ("Bhujia & Mixtures", 180, True, 5, ["200g", "400g"], (55, 160)),
            ("Nachos & Popcorn", 180, True, 5, ["60g", "150g"], (35, 120)),
        ]),
        ("Biscuits & Cookies", [
            ("Glucose & Marie", 210, True, 5, ["150g", "300g"], (20, 75)),
            ("Cream Biscuits", 210, True, 5, ["100g", "200g"], (25, 85)),
            ("Digestive & Oats Cookies", 210, True, 5, ["200g", "400g"], (60, 175)),
        ]),
        ("Chocolates & Sweets", [
            ("Chocolate Bars", 270, True, 3, ["45g", "120g"], (20, 195)),
            ("Indian Mithai Packs", 45, False, 0, ["200g", "500g"], (110, 380)),
        ]),
    ]),
    ("Beverages", True, 5, [
        ("Cold Drinks & Sodas", [
            ("Aerated Drinks", 180, True, 5, ["250ml", "750ml", "2L"], (25, 110)),
            ("Energy Drinks", 270, True, 5, ["250ml", "350ml"], (95, 145)),
            ("Sparkling & Mineral Water", 365, True, 5, ["500ml", "1L", "2L"], (20, 60)),
        ]),
        ("Juices & Health Drinks", [
            ("Fruit Juices", 180, True, 5, ["200ml", "1L"], (25, 140)),
            ("Coconut & Traditional Drinks", 150, True, 5, ["200ml", "500ml"], (35, 95)),
        ]),
        ("Tea & Coffee", [
            ("Leaf & Dust Tea", 365, True, 7, ["250g", "500g", "1kg"], (110, 520)),
            ("Instant & Roast Coffee", 365, True, 7, ["50g", "100g", "200g"], (145, 580)),
            ("Malt & Nutrition", 365, True, 7, ["400g", "500g"], (210, 390)),
        ]),
    ]),
    ("Instant & Packaged Food", True, 5, [
        ("Noodles & Pasta", [
            ("Instant Noodles", 240, True, 5, ["70g", "280g", "560g"], (15, 130)),
            ("Pasta & Vermicelli", 300, True, 5, ["200g", "500g"], (45, 165)),
        ]),
        ("Breakfast Cereals", [
            ("Cornflakes & Muesli", 270, True, 7, ["250g", "500g"], (120, 390)),
            ("Oats & Porridge", 270, True, 7, ["400g", "1kg"], (85, 240)),
        ]),
        ("Spreads & Sauces", [
            ("Ketchup & Mayonnaise", 240, True, 5, ["250g", "500g", "900g"], (65, 220)),
            ("Jams & Peanut Butter", 270, True, 5, ["200g", "500g"], (95, 320)),
        ]),
        ("Frozen Foods", [
            ("Frozen Snacks", 180, False, 0, ["300g", "500g"], (110, 260)),
            ("Ice Creams & Tubs", 180, False, 0, ["100ml", "700ml"], (45, 340)),
        ]),
    ]),
    ("Personal Care", True, 7, [
        ("Bath & Body", [
            ("Soaps & Bodywash", 540, True, 7, ["100g", "250ml", "4x100g"], (45, 320)),
            ("Shampoo & Conditioner", 540, True, 7, ["180ml", "340ml", "650ml"], (140, 560)),
        ]),
        ("Oral & Skin Care", [
            ("Toothpaste & Brushes", 540, True, 7, ["100g", "200g"], (55, 210)),
            ("Face Wash & Moisturizers", 540, True, 7, ["50ml", "100ml", "200ml"], (95, 420)),
            ("Deodorants & Talc", 720, True, 7, ["150ml", "200g"], (130, 290)),
        ]),
    ]),
    ("Home & Cleaning", True, 7, [
        ("Laundry & Dishwash", [
            ("Detergent Powder & Liquid", 540, True, 7, ["500g", "1kg", "2L"], (85, 490)),
            ("Dishwash Gels & Bars", 540, True, 7, ["250ml", "500ml", "750ml"], (45, 210)),
        ]),
        ("Surface & Toilet Cleaners", [
            ("Floor & Glass Cleaners", 540, True, 7, ["500ml", "1L", "2L"], (95, 360)),
            ("Bathroom Cleaners", 540, True, 7, ["500ml", "1L"], (85, 220)),
        ]),
        ("Paper & Disposables", [
            ("Tissues & Kitchen Towels", 720, True, 7, ["2rolls", "100pulls"], (75, 240)),
            ("Garbage Bags & Foils", 720, True, 7, ["30pcs", "9m"], (65, 190)),
        ]),
    ]),
    ("Baby & Pet Care", True, 7, [
        ("Baby Essentials", [
            ("Diapers & Pants", 720, True, 7, ["20pcs", "46pcs"], (240, 799)),
            ("Baby Wipes & Lotions", 540, True, 7, ["72pcs", "200ml"], (110, 320)),
        ]),
        ("Pet Nutrition", [
            ("Dog Food", 365, True, 7, ["400g", "1.2kg", "3kg"], (140, 780)),
            ("Cat Food", 365, True, 7, ["85g", "400g", "1.2kg"], (50, 480)),
        ]),
    ]),
]

# Expand leaf variants to hit ~150 total category nodes (10 roots + ~30 mid + ~110 leaves)
EXTRA_ROOT_SPEC = ("Health & Wellness", True, 7, [
    ("OTC & First Aid", [
        ("Bandages & Antiseptics", 720, True, 7, ["100ml", "20pcs"], (45, 195)),
        ("Digestives & Relief", 540, True, 7, ["60g", "120g"], (40, 160)),
    ]),
    ("Supplements & Protein", [
        ("Protein Bars", 270, True, 5, ["50g", "6x50g"], (60, 390)),
        ("Electrolytes & Hydration", 365, True, 7, ["200ml", "100g"], (35, 180)),
    ]),
])

WAREHOUSES = [
    ("CW-MUM-01", "Bhiwandi Central Fulfillment Hub", "CENTRAL", "Mumbai", "Bhiwandi", 50.0),
    ("DS-MUM-01", "Bandra West Dark Store", "DARK_STORE", "Mumbai", "Bandra West", 2.5),
    ("DS-MUM-02", "Andheri Lokhandwala Store", "DARK_STORE", "Mumbai", "Andheri West", 2.8),
    ("DS-MUM-03", "Powai Hiranandani Store", "DARK_STORE", "Mumbai", "Powai", 3.0),
    ("DS-MUM-04", "Lower Parel Store", "DARK_STORE", "Mumbai", "Lower Parel", 2.5),
    ("DS-MUM-05", "Thane Ghodbunder Store", "DARK_STORE", "Mumbai", "Thane West", 3.0),
    ("DS-DEL-01", "Hauz Khas Dark Store", "DARK_STORE", "Delhi", "Hauz Khas", 2.5),
    ("DS-DEL-02", "Dwarka Sector 12 Store", "DARK_STORE", "Delhi", "Dwarka", 3.0),
    ("DS-DEL-03", "Saket Select Store", "DARK_STORE", "Delhi", "Saket", 2.5),
    ("DS-DEL-04", "Rohini Sector 7 Store", "DARK_STORE", "Delhi", "Rohini", 3.0),
    ("DS-DEL-05", "Gurugram DLF Phase 4 Store", "DARK_STORE", "Delhi", "Gurugram", 3.0),
    ("DS-BLR-01", "Indiranagar 100ft Store", "DARK_STORE", "Bengaluru", "Indiranagar", 2.5),
    ("DS-BLR-02", "Koramangala 4th Block Store", "DARK_STORE", "Bengaluru", "Koramangala", 2.5),
    ("DS-BLR-03", "Whitefield ITPL Store", "DARK_STORE", "Bengaluru", "Whitefield", 3.2),
    ("DS-BLR-04", "HSR Layout Store", "DARK_STORE", "Bengaluru", "HSR Layout", 2.8),
    ("DS-BLR-05", "Jayanagar 4th Block Store", "DARK_STORE", "Bengaluru", "Jayanagar", 2.5),
    ("DS-PUN-01", "Kothrud Paud Road Store", "DARK_STORE", "Pune", "Kothrud", 3.0),
    ("DS-PUN-02", "Baner Balewadi Store", "DARK_STORE", "Pune", "Baner", 3.0),
    ("DS-HYD-01", "Madhapur Hitech Store", "DARK_STORE", "Hyderabad", "Madhapur", 3.0),
    ("DS-HYD-02", "Jubilee Hills Store", "DARK_STORE", "Hyderabad", "Jubilee Hills", 2.8),
    ("DS-HYD-03", "Gachibowli Store", "DARK_STORE", "Hyderabad", "Gachibowli", 3.0),
]

CITY_PINCODES = {
    "Mumbai": ["400050", "400053", "400076", "400013", "400607"],
    "Delhi": ["110016", "110075", "110017", "110085", "122009"],
    "Bengaluru": ["560038", "560034", "560066", "560102", "560011"],
    "Pune": ["411038", "411045"],
    "Hyderabad": ["500081", "500033", "500032"],
}

PRODUCT_VARIANTS = [
    "Classic", "Gold", "Lite", "Fresh", "Homestyle", "Rich", "Active", "Plus",
    "Select", "Family Pack", "Value Pack", "Masala", "Original", "Zero Sugar",
    "Organic", "Protein", "Roasted", "Wholegrain", "Premium", "Everyday",
    "Strong", "Mild", "Natural", "Pure", "Special", "Chef's", "Mini", "Mega",
    "Ultra", "Super",
]


def truncate_all(cur: psycopg.Cursor) -> None:
    """Reset all core tables cleanly so seed_data.py is idempotent."""
    cur.execute(
        """
        TRUNCATE TABLE
          core.return_items,
          core.returns,
          core.payments,
          core.order_items,
          core.orders,
          core.addresses,
          core.customers,
          core.reorder_alerts,
          core.wastage_records,
          core.stock_transfer_items,
          core.stock_transfers,
          core.stock_movements,
          core.stock_levels,
          core.grn_items,
          core.grns,
          core.purchase_order_items,
          core.purchase_orders,
          core.batches,
          core.supplier_products,
          core.suppliers,
          core.delivery_riders,
          core.employees,
          core.warehouses,
          core.product_prices,
          core.products,
          core.brands,
          core.categories
        RESTART IDENTITY CASCADE;
        """
    )


def build_categories(cur: psycopg.Cursor) -> list[dict]:
    """Create 3-level category tree (~150 nodes) and return leaf category metadata."""
    specs = CATEGORY_SPEC + [EXTRA_ROOT_SPEC]
    leaves: list[dict] = []
    node_count = 0

    for root_name, root_ret, root_days, mids in specs:
        cur.execute(
            """
            INSERT INTO core.categories (parent_category_id, name, is_leaf, is_returnable, return_window_days)
            VALUES (NULL, %s, FALSE, %s, %s)
            RETURNING category_id
            """,
            (root_name, root_ret, root_days),
        )
        root_id = cur.fetchone()[0]
        node_count += 1

        for mid_name, leaf_defs in mids:
            cur.execute(
                """
                INSERT INTO core.categories (parent_category_id, name, is_leaf, is_returnable, return_window_days)
                VALUES (%s, %s, FALSE, %s, %s)
                RETURNING category_id
                """,
                (root_id, mid_name, root_ret, root_days),
            )
            mid_id = cur.fetchone()[0]
            node_count += 1

            for leaf_name, shelf_days, is_ret, ret_days, uoms, price_rng in leaf_defs:
                # Split each leaf into 2 sub-leaves so total nodes ~= 150
                for suffix in ("Regular", "Specialty"):
                    full_leaf = f"{leaf_name} - {suffix}"
                    cur.execute(
                        """
                        INSERT INTO core.categories (parent_category_id, name, is_leaf, is_returnable, return_window_days)
                        VALUES (%s, %s, TRUE, %s, %s)
                        RETURNING category_id
                        """,
                        (mid_id, full_leaf, is_ret, ret_days),
                    )
                    leaf_id = cur.fetchone()[0]
                    node_count += 1
                    leaves.append(
                        {
                            "category_id": leaf_id,
                            "name": leaf_name,
                            "shelf_days": shelf_days,
                            "is_returnable": is_ret,
                            "return_window_days": ret_days,
                            "uoms": uoms,
                            "price_rng": price_rng,
                        }
                    )

    print(f"Loaded {node_count} categories ({len(leaves)} leaf categories).")
    return leaves


def sample_order_timestamps(rng: np.random.Generator, count: int) -> list[datetime]:
    """Generate realistic 2026 order timestamps with evening, weekend, and Oct/Nov festival peaks."""
    # Month weights (higher in Oct-Nov festive season)
    month_weights = np.array([0.90, 0.88, 0.95, 0.98, 1.00, 1.02, 1.04, 1.08, 1.10, 1.32, 1.35, 1.18])
    month_probs = month_weights / month_weights.sum()

    # Hour weights (morning mini-peak 7-10, strong evening peak 18-22)
    hour_weights = np.array([
        0.15, 0.08, 0.05, 0.04, 0.05, 0.15,
        0.55, 1.10, 1.25, 1.05, 0.90, 0.85,
        0.95, 0.85, 0.75, 0.80, 1.05, 1.55,
        2.35, 2.75, 2.80, 2.20, 1.35, 0.55,
    ])
    hour_probs = hour_weights / hour_weights.sum()

    days_in_month = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    months = rng.choice(np.arange(1, 13), size=count, p=month_probs)
    hours = rng.choice(np.arange(24), size=count, p=hour_probs)
    minutes = rng.integers(0, 60, size=count)
    seconds = rng.integers(0, 60, size=count)

    timestamps: list[datetime] = []
    for i in range(count):
        m = int(months[i])
        max_d = days_in_month[m - 1]
        # Nudge towards Fri-Sun weekends via rejection/resample once
        d = int(rng.integers(1, max_d + 1))
        dt_candidate = datetime(2026, m, d, int(hours[i]), int(minutes[i]), int(seconds[i]), tzinfo=UTC)
        if dt_candidate.weekday() < 4 and rng.random() < 0.30:
            d = int(rng.integers(1, max_d + 1))
            dt_candidate = datetime(2026, m, d, int(hours[i]), int(minutes[i]), int(seconds[i]), tzinfo=UTC)
        timestamps.append(dt_candidate)

    timestamps.sort()
    return timestamps


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Seed NexStock PostgreSQL database.")
    parser.add_argument("--scale", type=float, default=1.0, help="Scale multiplier for row targets (1.0 ~= 1M movements).")
    parser.add_argument("--seed", type=int, default=SEED, help="Random seed for reproducibility (default: 42).")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> None:
    args = parse_args(argv)
    scale = max(0.01, float(args.scale))
    seed = int(args.seed)

    t0 = time.perf_counter()
    random.seed(seed)
    rng = np.random.default_rng(seed)
    fake = _Faker("en_IN") if _Faker is not None else _LocalFaker(seed)
    if _Faker is not None:
        _Faker.seed(seed)

    with open_db(DSN) as conn:
        with conn.cursor() as cur:
            print("Truncating existing core tables...")
            truncate_all(cur)

            # 1. Categories & Brands
            leaves = build_categories(cur)

            with cur.copy("COPY core.brands (name) FROM STDIN") as cp:
                for b in BRANDS:
                    cp.write_row((b,))
            cur.execute("SELECT brand_id, name FROM core.brands ORDER BY brand_id")
            brands = cur.fetchall()

            # 2. 3,000 Products + SCD Type 2 Product Prices
            num_products = 3000
            product_meta: list[dict] = []
            price_history_rows: list[tuple] = []

            with cur.copy(
                "COPY core.products (sku, name, category_id, brand_id, unit_of_measure, reorder_level, is_active) FROM STDIN"
            ) as cp:
                for idx in range(1, num_products + 1):
                    leaf = leaves[(idx - 1) % len(leaves)]
                    if idx in (1, 149):
                        brand_id, brand_name = brands[0]  # Amul Milk
                    else:
                        brand_id, brand_name = brands[(idx * 7 + rng.integers(0, 5)) % len(brands)]
                    variant = PRODUCT_VARIANTS[(idx + idx // len(leaves)) % len(PRODUCT_VARIANTS)]
                    uom = leaf["uoms"][idx % len(leaf["uoms"])]
                    lo, hi = leaf["price_rng"]
                    mrp = Decimal(str(round(float(rng.uniform(lo, hi)), 0)))
                    discount_pct = float(rng.choice([0.0, 0.03, 0.05, 0.08, 0.12]))
                    selling = max(Decimal("5.00"), (mrp * Decimal(str(1.0 - discount_pct))).quantize(Decimal("0.01")))
                    if selling > mrp:
                        selling = mrp
                    reorder_lvl = int(rng.integers(15, 65))
                    sku = f"NX-{idx:05d}"
                    if idx == 1:
                        pname = "Amul Taaza Fresh Milk 500ml"
                    elif idx == 149:
                        pname = "Amul Gold Milk 1L"
                    else:
                        pname = f"{brand_name} {variant} {leaf['name']} {uom}"

                    cp.write_row((sku, pname, leaf["category_id"], brand_id, uom, reorder_lvl, True))

                    # SCD Type 2: ~50% of products had a historical price in H1 2026
                    if idx % 2 == 0:
                        old_price = max(Decimal("5.00"), (selling * Decimal("0.94")).quantize(Decimal("0.01")))
                        split_dt = datetime(2026, int(rng.integers(4, 9)), 1, 0, 0, tzinfo=UTC)
                        price_history_rows.append((idx, old_price, mrp, START_DT, split_dt, False))
                        price_history_rows.append((idx, selling, mrp, split_dt, None, True))
                    else:
                        old_price = selling
                        split_dt = None
                        price_history_rows.append((idx, selling, mrp, START_DT, None, True))

                    product_meta.append(
                        {
                            "product_id": idx,
                            "shelf_days": leaf["shelf_days"],
                            "is_returnable": leaf["is_returnable"],
                            "mrp": mrp,
                            "selling_price": selling,
                            "old_price": old_price,
                            "split_dt": split_dt,
                            "reorder_level": reorder_lvl,
                            "unit_cost": (selling * Decimal(str(round(float(rng.uniform(0.62, 0.80)), 2)))).quantize(Decimal("0.01")),
                        }
                    )

            with cur.copy(
                "COPY core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current) FROM STDIN"
            ) as cp:
                for r in price_history_rows:
                    cp.write_row(r)
            print(f"Loaded {num_products} products and {len(price_history_rows)} price history rows.")

            # 3. Warehouses (1 central + 20 dark stores), Employees, Delivery Riders
            with cur.copy(
                "COPY core.warehouses (warehouse_code, name, warehouse_type, city, locality, service_radius_km) FROM STDIN"
            ) as cp:
                for wh in WAREHOUSES:
                    cp.write_row(wh)

            dark_store_ids = list(range(2, 22))
            central_wh_id = 1

            employees_rows: list[tuple] = []
            wh_receiver_map: dict[int, int] = {}
            wh_picker_map: dict[int, list[int]] = defaultdict(list)
            emp_id = 0
            for wh_idx, (wcode, _, wtype, _, _, _) in enumerate(WAREHOUSES, start=1):
                # Manager
                emp_id += 1
                employees_rows.append((wh_idx, fake.name(), "STORE_MANAGER", f"mgr_{wcode.lower().replace('-', '_')}"))
                # Receiver
                emp_id += 1
                employees_rows.append((wh_idx, fake.name(), "RECEIVER", None))
                wh_receiver_map[wh_idx] = emp_id
                # Pickers
                picker_cnt = 6 if wtype == "CENTRAL" else 4
                for _ in range(picker_cnt):
                    emp_id += 1
                    employees_rows.append((wh_idx, fake.name(), "PICKER", None))
                    wh_picker_map[wh_idx].append(emp_id)

            with cur.copy("COPY core.employees (warehouse_id, full_name, role, db_username) FROM STDIN") as cp:
                for row in employees_rows:
                    cp.write_row(row)

            rider_rows: list[tuple] = []
            wh_rider_map: dict[int, list[int]] = defaultdict(list)
            rider_id = 0
            for ds_id in dark_store_ids:
                for _ in range(10):
                    rider_id += 1
                    phone = f"+9197{rider_id:08d}"
                    vtype = ["EV_SCOOTER", "BICYCLE", "MOTORCYCLE"][rider_id % 3]
                    rider_rows.append((ds_id, fake.name(), phone, vtype))
                    wh_rider_map[ds_id].append(rider_id)

            with cur.copy("COPY core.delivery_riders (warehouse_id, full_name, phone, vehicle_type) FROM STDIN") as cp:
                for row in rider_rows:
                    cp.write_row(row)
            print(f"Loaded {len(WAREHOUSES)} warehouses, {len(employees_rows)} employees, {len(rider_rows)} riders.")

            # 4. Suppliers (60) & Supplier-Product contracts
            num_suppliers = 60
            sup_cities = ["Mumbai", "Delhi", "Bengaluru", "Pune", "Hyderabad"]
            supplier_rows: list[tuple] = []
            for s in range(1, num_suppliers + 1):
                sc = f"SUP-{s:03d}"
                sname = f"{fake.company()} Distributors"
                gstin = f"27{chr(65 + (s % 26))}{chr(65 + ((s * 3) % 26))}BCU{1000 + s}R1Z{s % 9}"
                lead = int(rng.integers(1, 7))
                scity = sup_cities[s % len(sup_cities)]
                terms = int(rng.choice([7, 15, 30, 45]))
                supplier_rows.append((sc, sname, gstin, lead, scity, terms))

            with cur.copy("COPY core.suppliers (supplier_code, name, gstin, lead_time_days, city, payment_terms_days) FROM STDIN") as cp:
                for row in supplier_rows:
                    cp.write_row(row)

            sp_rows: list[tuple] = []
            product_suppliers: dict[int, list[tuple[int, Decimal]]] = defaultdict(list)
            for p in product_meta:
                pid = p["product_id"]
                chosen_sups = rng.choice(np.arange(1, num_suppliers + 1), size=2, replace=False)
                for rank, sid in enumerate(chosen_sups):
                    sid_int = int(sid)
                    cost = (p["unit_cost"] * Decimal("1.00" if rank == 0 else "1.04")).quantize(Decimal("0.01"))
                    product_suppliers[pid].append((sid_int, cost))
                    if pid % 4 == 0 and rank == 0:
                        old_cost = (cost * Decimal("0.93")).quantize(Decimal("0.01"))
                        sp_rows.append((sid_int, pid, old_cost, 10, date(2026, 1, 1), date(2026, 7, 1), False))
                        sp_rows.append((sid_int, pid, cost, 10, date(2026, 7, 1), None, True))
                    else:
                        sp_rows.append((sid_int, pid, cost, 10, date(2026, 1, 1), None, True))

            with cur.copy(
                "COPY core.supplier_products (supplier_id, product_id, contract_cost, min_order_qty, valid_from, valid_to, is_current) FROM STDIN"
            ) as cp:
                for row in sp_rows:
                    cp.write_row(row)
            print(f"Loaded {num_suppliers} suppliers and {len(sp_rows)} supplier_product rows.")

            # 5. Customers (50,000 * scale) & Addresses
            num_customers = max(200, round(50000 * scale))
            first_names = [fake.first_name() for _ in range(400)]
            last_names = [fake.last_name() for _ in range(400)]

            with cur.copy("COPY core.customers (full_name, phone, email, city, created_at) FROM STDIN") as cp:
                for cid in range(1, num_customers + 1):
                    fname = f"{first_names[cid % 400]} {last_names[(cid * 7) % 400]}"
                    phone = f"+9198{cid:08d}"
                    email = f"cust{cid}@nexstock.in"
                    ds_city = WAREHOUSES[dark_store_ids[cid % len(dark_store_ids)] - 1][3]
                    c_at = START_DT + timedelta(days=int(cid % 180))
                    cp.write_row((fname, phone, email, ds_city, c_at))

            cust_primary_addr: list[tuple[int, int]] = []  # (address_id, nearest_warehouse_id)
            addr_id = 0
            with cur.copy(
                "COPY core.addresses (customer_id, nearest_warehouse_id, label, street_line, locality, pincode, latitude, longitude, is_default) FROM STDIN"
            ) as cp:
                for cid in range(1, num_customers + 1):
                    ds_id = dark_store_ids[(cid + int(rng.integers(0, 3))) % len(dark_store_ids)]
                    wh_city = WAREHOUSES[ds_id - 1][3]
                    wh_loc = WAREHOUSES[ds_id - 1][4]
                    pcode = CITY_PINCODES[wh_city][cid % len(CITY_PINCODES[wh_city])]
                    addr_id += 1
                    cp.write_row((
                        cid, ds_id, "HOME",
                        f"Flat {(cid % 900) + 101}, Wing {chr(65 + (cid % 6))}, {wh_loc}",
                        wh_loc, pcode,
                        round(19.0 + (cid % 100) * 0.001, 6),
                        round(72.8 + (cid % 100) * 0.001, 6),
                        True,
                    ))
                    cust_primary_addr.append((addr_id, ds_id))
                    if cid % 5 == 0:
                        addr_id += 1
                        ds_alt = dark_store_ids[(cid + 5) % len(dark_store_ids)]
                        alt_city = WAREHOUSES[ds_alt - 1][3]
                        alt_loc = WAREHOUSES[ds_alt - 1][4]
                        alt_pin = CITY_PINCODES[alt_city][cid % len(CITY_PINCODES[alt_city])]
                        cp.write_row((
                            cid, ds_alt, "WORK",
                            f"Tower {(cid % 12) + 1}, Tech Park, {alt_loc}",
                            alt_loc, alt_pin, None, None, False,
                        ))
            print(f"Loaded {num_customers} customers and {addr_id} addresses.")

            # 6. Pre-generate 150,000 * scale Order Blueprints (Zipf product skew + dead stock in last 30 days)
            num_orders = max(300, round(150000 * scale))
            order_timestamps = sample_order_timestamps(rng, num_orders)

            # Zipf popularity weights across 3,000 products; reserve last 150 products as dead stock in Dec 2026
            raw_zipf = rng.zipf(1.3, size=num_products).astype(np.float64)
            raw_zipf = np.clip(raw_zipf, 1.0, 2500.0)
            active_probs = raw_zipf / raw_zipf.sum()

            dec_weights = raw_zipf.copy()
            dec_weights[-150:] = 0.0  # 150 dead-stock SKUs with zero sales in last 30 days
            dec_probs = dec_weights / dec_weights.sum()

            # Ensure ~15% customers place strictly 1 order (Q9), rest repeat buyers
            one_time_cutoff = min(num_customers // 2, max(30, round(7500 * scale)))
            cust_pool_repeat = np.arange(one_time_cutoff + 1, num_customers + 1)

            orders_data: list[dict] = []
            demand_by_wh_prod_month: dict[tuple[int, int, int], int] = defaultdict(int)
            dec_start = datetime(2026, 12, 1, 0, 0, tzinfo=UTC)

            for oid in range(1, num_orders + 1):
                placed_at = order_timestamps[oid - 1]
                if oid <= one_time_cutoff:
                    cid = oid
                else:
                    cid = int(cust_pool_repeat[rng.integers(0, len(cust_pool_repeat))])
                addr, ds_id = cust_primary_addr[cid - 1]

                # ~5% cancelled (1.5% out_of_stock, 3.5% customer_cancelled)
                r_stat = float(rng.random())
                if r_stat < 0.015:
                    status = "CANCELLED"
                    cancel_reason = "OUT_OF_STOCK"
                    delivered_at = None
                elif r_stat < 0.050:
                    status = "CANCELLED"
                    cancel_reason = "CUSTOMER_CANCELLED"
                    delivered_at = None
                elif placed_at >= datetime(2026, 12, 31, 23, 0, tzinfo=UTC):
                    status = "PLACED"
                    cancel_reason = None
                    delivered_at = None
                else:
                    status = "DELIVERED"
                    cancel_reason = None
                    delivered_at = placed_at + timedelta(minutes=int(rng.integers(8, 19)))

                item_cnt = 0 if status == "CANCELLED" else int(rng.choice([2, 3, 4], p=[0.28, 0.44, 0.28]))
                items_spec: list[tuple[int, int]] = []
                if item_cnt > 0:
                    probs = dec_probs if placed_at >= dec_start else active_probs
                    chosen_pids = rng.choice(np.arange(1, num_products + 1), size=item_cnt, replace=False, p=probs)
                    for pid in chosen_pids:
                        pid_int = int(pid)
                        qty = int(rng.choice([1, 2, 3], p=[0.74, 0.20, 0.06]))
                        items_spec.append((pid_int, qty))
                        demand_by_wh_prod_month[(ds_id, pid_int, placed_at.month)] += qty

                orders_data.append(
                    {
                        "order_id": oid,
                        "order_number": f"ORD-2026-{oid:06d}",
                        "customer_id": cid,
                        "address_id": addr,
                        "warehouse_id": ds_id,
                        "picker_id": wh_picker_map[ds_id][oid % len(wh_picker_map[ds_id])],
                        "rider_id": wh_rider_map[ds_id][oid % len(wh_rider_map[ds_id])] if status == "DELIVERED" else None,
                        "status": status,
                        "cancellation_reason": cancel_reason,
                        "placed_at": placed_at,
                        "delivered_at": delivered_at,
                        "items": items_spec,
                    }
                )

            # 7. Generate POs (~1,800), PO Items (~18,200), GRNs, Batches, Transfers, Movements, and Stock Levels
            # Build dark store transfer demand plan FIRST so Central Warehouse receipts always cover transfers + safety buffer
            demand_by_ds_month: dict[tuple[int, int], list[tuple[int, int]]] = defaultdict(list)
            for (ds_id, pid, mo), dqty in demand_by_wh_prod_month.items():
                demand_by_ds_month[(ds_id, mo)].append((pid, int(dqty * 1.18) + 4))

            # Also ensure slow movers get small stock in a few stores so ~3,000 SKUs exist across stores
            for pid in range(1, num_products + 1):
                ds_id = dark_store_ids[pid % len(dark_store_ids)]
                if (ds_id, pid, 1) not in demand_by_wh_prod_month:
                    demand_by_ds_month[(ds_id, 1)].append((pid, 8))

            transfer_needed_by_prod_q: dict[tuple[int, int], int] = defaultdict(int)
            for (ds_id, mo), items_list in demand_by_ds_month.items():
                qtr = (mo - 1) // 3 + 1
                for pid, tqty in items_list:
                    transfer_needed_by_prod_q[(pid, qtr)] += tqty

            # Ensure every product has at least 2 batches across 2026 even if zero orders
            po_rows: list[tuple] = []
            po_item_rows: list[tuple] = []
            grn_rows: list[tuple] = []
            grn_item_rows: list[tuple] = []
            batch_rows: list[tuple] = []
            movements_rows: list[tuple] = []

            # Track batch availability per warehouse: (wh_id, pid) -> list of [batch_id, expiry_date, remaining_qty]
            wh_batches: dict[tuple[int, int], list[list]] = defaultdict(list)

            po_id = 0
            po_item_id = 0
            grn_id = 0
            batch_id = 0

            # Group products into ~1,800 POs (~10 items per PO -> ~18,000 PO items -> ~20,000 PO+items)
            all_pids = list(range(1, num_products + 1))
            for qtr in range(1, 5):
                q_start_month = (qtr - 1) * 3 + 1
                q_start_dt = datetime(2026, q_start_month, 1, 8, 0, tzinfo=UTC)
                # Partition 3000 products into 450 POs of ~6-7 items each (4 * 450 = 1800 POs)
                random.shuffle(all_pids)
                chunk_size = 7
                for chunk_start in range(0, len(all_pids), chunk_size):
                    chunk_pids = all_pids[chunk_start: chunk_start + chunk_size]
                    po_id += 1
                    first_pid = chunk_pids[0]
                    sup_id, _ = product_suppliers[first_pid][0]
                    ordered_at = q_start_dt - timedelta(days=int(rng.integers(3, 10)))
                    expected_dt = (ordered_at + timedelta(days=2)).date()
                    # Late deliveries for ~25% of suppliers (especially sup_id % 4 == 0) for Q12
                    delay_days = int(rng.integers(1, 5)) if (sup_id % 4 == 0 or rng.random() < 0.18) else 0
                    recv_at = ordered_at + timedelta(days=2 + delay_days, hours=int(rng.integers(1, 8)))
                    if recv_at < START_DT:
                        recv_at = START_DT + timedelta(hours=int(rng.integers(1, 12)))

                    po_rows.append((
                        f"PO-2026-{po_id:05d}",
                        sup_id,
                        central_wh_id,
                        wh_receiver_map[central_wh_id],
                        "RECEIVED",
                        expected_dt,
                        ordered_at,
                    ))

                    grn_id += 1
                    grn_rows.append((
                        f"GRN-2026-{grn_id:05d}",
                        po_id,
                        central_wh_id,
                        wh_receiver_map[central_wh_id],
                        f"INV-{sup_id:03d}-{grn_id:05d}",
                        recv_at,
                    ))

                    for pid in chunk_pids:
                        po_item_id += 1
                        pinfo = product_meta[pid - 1]
                        qtr_transfer_need = transfer_needed_by_prod_q.get((pid, qtr), 0)
                        # Provision enough units for all dark-store transfers + central safety stock
                        target_qty = max(60, qtr_transfer_need + 20)
                        # ~10% short-fill so fill rate < 100% (Q13) and ~6% rejected at dock (Q30-32)
                        ordered_qty = int(target_qty * (1.08 if sup_id % 5 == 0 else 1.0))
                        received_total = min(target_qty, ordered_qty)
                        if received_total < qtr_transfer_need:
                            received_total = qtr_transfer_need
                            ordered_qty = max(ordered_qty, received_total)
                        unit_cost = pinfo["unit_cost"]

                        po_item_rows.append((po_id, pid, ordered_qty, received_total, unit_cost))

                        # Split into 2 or 3 batches per PO item to generate ~45,000+ PURCHASE_RECEIPT movements
                        splits = 3 if received_total >= 150 else 2
                        split_qtys = [received_total // splits] * splits
                        split_qtys[0] += received_total - sum(split_qtys)

                        shelf_days = pinfo["shelf_days"]
                        for sp_idx, sqty in enumerate(split_qtys):
                            if sqty <= 0:
                                continue
                            batch_id += 1
                            # Ensure expiry comfortably covers the quarter for non-perishables, or spans fresh batches for perishables
                            mfg_d = (recv_at - timedelta(days=int(rng.integers(1, 4)))).date()
                            effective_shelf = max(shelf_days, 110) if shelf_days >= 30 else max(shelf_days, 25)
                            # Keep genuine short shelf life on ~20% of dairy/produce batches for wastage & 7-day expiry queries
                            if shelf_days <= 14 and sp_idx == 0 and qtr == 4:
                                exp_d = date(2027, 1, 4) if pid % 2 == 0 else date(2026, 12, 28)
                            else:
                                exp_d = mfg_d + timedelta(days=effective_shelf + sp_idx * 15)

                            bcode = f"B{qtr}-{pid:04d}-{batch_id:06d}"
                            batch_rows.append((pid, bcode, mfg_d, exp_d, unit_cost))
                            rej_qty = int(sqty * 0.07) if (sup_id % 6 == 0 and sp_idx == 0) else 0
                            grn_item_rows.append((grn_id, po_item_id, batch_id, sqty, rej_qty, unit_cost))

                            # Emit PURCHASE_RECEIPT movement at Central Warehouse
                            wh_batches[(central_wh_id, pid)].append([batch_id, exp_d, sqty])
                            movements_rows.append((
                                central_wh_id, pid, batch_id, "PURCHASE_RECEIPT", sqty,
                                "GRN", grn_id, wh_receiver_map[central_wh_id], None, recv_at,
                            ))

            # Sort CW batches by expiry_date for FEFO transfer allocation
            for key in wh_batches:
                wh_batches[key].sort(key=lambda x: x[1])

            with cur.copy(
                "COPY core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date, ordered_at) FROM STDIN"
            ) as cp:
                for r in po_rows:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.purchase_order_items (po_id, product_id, ordered_qty, received_qty, unit_cost) FROM STDIN"
            ) as cp:
                for r in po_item_rows:
                    cp.write_row(r)

            with cur.copy("COPY core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost) FROM STDIN") as cp:
                for r in batch_rows:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.grns (grn_number, po_id, warehouse_id, received_by, supplier_invoice_no, received_at) FROM STDIN"
            ) as cp:
                for r in grn_rows:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.grn_items (grn_id, po_item_id, batch_id, received_qty, rejected_qty, unit_cost) FROM STDIN"
            ) as cp:
                for r in grn_item_rows:
                    cp.write_row(r)

            print(
                f"Loaded {len(po_rows)} POs, {len(po_item_rows)} PO items, "
                f"{len(grn_rows)} GRNs, {len(batch_rows)} batches."
            )

            # 8. Transfers: Central Warehouse -> 20 Dark Stores (covering dark store demand + wastage buffer)
            transfer_rows: list[tuple] = []
            transfer_item_rows: list[tuple] = []
            transfer_id = 0

            for (ds_id, mo), prod_demands in sorted(demand_by_ds_month.items()):
                # Chunk into transfers of up to 15 items each
                for c_idx in range(0, len(prod_demands), 15):
                    chunk = prod_demands[c_idx: c_idx + 15]
                    transfer_id += 1
                    ship_dt = datetime(2026, mo, 1, 4, 0, tzinfo=UTC) + timedelta(hours=(transfer_id % 18))
                    recv_dt = ship_dt + timedelta(hours=3)
                    transfer_rows.append((
                        f"TRF-2026-{transfer_id:06d}",
                        central_wh_id,
                        ds_id,
                        wh_receiver_map[central_wh_id],
                        "RECEIVED",
                        ship_dt,
                        recv_dt,
                    ))

                    for pid, target_transfer in chunk:
                        cw_pool = wh_batches[(central_wh_id, pid)]
                        rem = target_transfer
                        for b_entry in cw_pool:
                            if rem <= 0:
                                break
                            if b_entry[2] <= 0:
                                continue
                            take = min(rem, b_entry[2])
                            b_entry[2] -= take
                            rem -= take
                            b_id, b_exp, _ = b_entry

                            transfer_item_rows.append((transfer_id, pid, b_id, take))
                            wh_batches[(ds_id, pid)].append([b_id, b_exp, take])
                            movements_rows.append((
                                central_wh_id, pid, b_id, "TRANSFER_OUT", -take,
                                "TRANSFER", transfer_id, wh_receiver_map[central_wh_id], None, ship_dt,
                            ))
                            movements_rows.append((
                                ds_id, pid, b_id, "TRANSFER_IN", take,
                                "TRANSFER", transfer_id, wh_receiver_map[ds_id], None, recv_dt,
                            ))

            for key in wh_batches:
                wh_batches[key].sort(key=lambda x: x[1])

            with cur.copy(
                "COPY core.stock_transfers (transfer_number, from_warehouse_id, to_warehouse_id, initiated_by, status, shipped_at, received_at) FROM STDIN"
            ) as cp:
                for r in transfer_rows:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.stock_transfer_items (transfer_id, product_id, batch_id, quantity) FROM STDIN"
            ) as cp:
                for r in transfer_item_rows:
                    cp.write_row(r)
            print(f"Loaded {len(transfer_rows)} transfers and {len(transfer_item_rows)} transfer items.")

            # 9. Allocate Orders & Order Items by FEFO + Emit SALE movements + Payments + Returns
            order_rows_out: list[tuple] = []
            order_item_rows_out: list[tuple] = []
            payment_rows_out: list[tuple] = []
            return_rows_out: list[tuple] = []
            return_item_rows_out: list[tuple] = []

            oi_id = 0
            ret_id = 0
            pay_methods = ["UPI", "CARD", "COD", "WALLET"]
            pay_probs = [0.68, 0.16, 0.10, 0.06]
            chosen_pay_methods = rng.choice(pay_methods, size=num_orders, p=pay_probs)

            for idx, o in enumerate(orders_data):
                oid = o["order_id"]
                ds_id = o["warehouse_id"]
                placed_at = o["placed_at"]
                total_amt = Decimal("0.00")
                created_oi_for_order: list[tuple[int, int, int, int, Decimal]] = []

                for pid, req_qty in o["items"]:
                    pinfo = product_meta[pid - 1]
                    if pinfo["split_dt"] is not None and placed_at < pinfo["split_dt"]:
                        uprice = pinfo["old_price"]
                    else:
                        uprice = pinfo["selling_price"]
                    umrp = pinfo["mrp"]
                    ds_pool = wh_batches[(ds_id, pid)]
                    rem = req_qty
                    for b_entry in ds_pool:
                        if rem <= 0:
                            break
                        if b_entry[2] <= 0:
                            continue
                        take = min(rem, b_entry[2])
                        b_entry[2] -= take
                        rem -= take
                        b_id = b_entry[0]

                        oi_id += 1
                        order_item_rows_out.append((oid, pid, b_id, take, uprice, umrp))
                        total_amt += uprice * take
                        created_oi_for_order.append((oi_id, pid, b_id, take, uprice))
                        movements_rows.append((
                            ds_id, pid, b_id, "SALE", -take,
                            "ORDER", oid, o["picker_id"], None, placed_at,
                        ))
                    if rem > 0:
                        raise RuntimeError(f"Insufficient stock for ds={ds_id}, pid={pid}, short by {rem}")

                order_rows_out.append((
                    o["order_number"],
                    o["customer_id"],
                    o["address_id"],
                    ds_id,
                    o["picker_id"],
                    o["rider_id"],
                    o["status"],
                    o["cancellation_reason"],
                    total_amt,
                    placed_at,
                    o["delivered_at"],
                ))

                if total_amt > 0:
                    pm = str(chosen_pay_methods[idx])
                    pstatus = "CAPTURED" if o["status"] == "DELIVERED" else "PENDING"
                    gtxn = f"PAY-{oid:07d}" if pm != "COD" else None
                    payment_rows_out.append((oid, pm, pstatus, total_amt, gtxn, placed_at))

                # ~4% of delivered orders have a return on a returnable item
                if o["status"] == "DELIVERED" and created_oi_for_order and (oid % 25 == 0):
                    ret_candidates = [x for x in created_oi_for_order if product_meta[x[1] - 1]["is_returnable"]]
                    if ret_candidates:
                        ret_id += 1
                        req_dt = o["delivered_at"] + timedelta(hours=int(rng.integers(2, 48)))
                        if req_dt > END_DT:
                            req_dt = END_DT
                        proc_dt = req_dt + timedelta(hours=4)
                        if proc_dt > END_DT:
                            proc_dt = END_DT
                        return_rows_out.append((f"RET-2026-{ret_id:05d}", oid, "REFUNDED", req_dt, proc_dt))
                        r_oi_id, r_pid, r_bid, r_qty, r_price = ret_candidates[0]
                        return_item_rows_out.append((ret_id, r_oi_id, r_qty, "Damaged packaging", r_price * r_qty))
                        wh_batches[(ds_id, r_pid)].append([r_bid, date(2027, 6, 1), r_qty])
                        movements_rows.append((
                            ds_id, r_pid, r_bid, "RETURN", r_qty,
                            "RETURN", ret_id, wh_receiver_map[ds_id], None, proc_dt,
                        ))

            with cur.copy(
                """
                COPY core.orders (
                  order_number, customer_id, address_id, warehouse_id, picker_id, rider_id,
                  status, cancellation_reason, total_amount, placed_at, delivered_at
                ) FROM STDIN
                """
            ) as cp:
                for r in order_rows_out:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.order_items (order_id, product_id, batch_id, quantity, unit_price, unit_mrp) FROM STDIN"
            ) as cp:
                for r in order_item_rows_out:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.payments (order_id, payment_method, payment_status, amount, gateway_txn_id, paid_at) FROM STDIN"
            ) as cp:
                for r in payment_rows_out:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.returns (return_number, order_id, status, requested_at, processed_at) FROM STDIN"
            ) as cp:
                for r in return_rows_out:
                    cp.write_row(r)

            with cur.copy(
                "COPY core.return_items (return_id, order_item_id, quantity, reason, refund_amount) FROM STDIN"
            ) as cp:
                for r in return_item_rows_out:
                    cp.write_row(r)

            print(
                f"Loaded {len(order_rows_out)} orders, {len(order_item_rows_out)} order items, "
                f"{len(payment_rows_out)} payments, {len(return_rows_out)} returns."
            )

            # 10. Wastage & Adjustments up to ~1,000,000 * scale total stock_movements
            target_total_movements = max(2000, round(1000000 * scale))
            adj_reserve = max(500, round(50000 * scale))
            wastage_rows: list[tuple] = []
            wastage_id = 0
            reasons = ["EXPIRED", "NEAR_EXPIRY", "DAMAGED", "THEFT"]

            # Generate wastage from remaining positive balances
            for (wh_id, pid), pool in wh_batches.items():
                if len(movements_rows) >= target_total_movements - adj_reserve:
                    break
                pinfo = product_meta[pid - 1]
                for b_entry in pool:
                    if b_entry[2] >= 4:
                        wqty = max(1, min(3, b_entry[2] // 4))
                        b_entry[2] -= wqty
                        wastage_id += 1
                        w_dt = datetime(2026, int((wastage_id % 12) + 1), int((wastage_id % 27) + 1), 22, 0, tzinfo=UTC)
                        rsn = reasons[wastage_id % (2 if pinfo["shelf_days"] <= 14 else 4)]
                        wastage_rows.append((wh_id, pid, b_entry[0], wqty, rsn, pinfo["unit_cost"], wh_receiver_map[wh_id], w_dt))
                        movements_rows.append((
                            wh_id, pid, b_entry[0], "WASTAGE", -wqty,
                            "WASTAGE", wastage_id, wh_receiver_map[wh_id], rsn, w_dt,
                        ))
                        if len(movements_rows) >= target_total_movements - adj_reserve:
                            break

            with cur.copy(
                "COPY core.wastage_records (warehouse_id, product_id, batch_id, quantity, reason, unit_cost_loss, recorded_by, recorded_at) FROM STDIN"
            ) as cp:
                for r in wastage_rows:
                    cp.write_row(r)

            # Fill remaining movements to reach ~1,000,000 using valid stock-take ADJUSTMENT events
            adj_id = 0
            pool_keys = list(wh_batches.keys())
            k_len = len(pool_keys)
            k_idx = 0
            while len(movements_rows) < target_total_movements and k_len > 0:
                wh_id, pid = pool_keys[k_idx % k_len]
                k_idx += 1
                pool = wh_batches[(wh_id, pid)]
                if not pool:
                    continue
                b_entry = pool[0]
                adj_id += 1
                adj_dt = datetime(2026, int((adj_id % 12) + 1), int((adj_id % 28) + 1), 23, 15, tzinfo=UTC)
                if b_entry[2] >= 3 and adj_id % 2 == 0:
                    delta = -1
                    b_entry[2] -= 1
                else:
                    delta = 1
                    b_entry[2] += 1
                movements_rows.append((
                    wh_id, pid, b_entry[0], "ADJUSTMENT", delta,
                    "ADJUSTMENT", adj_id, wh_receiver_map[wh_id], "Cycle count adjustment", adj_dt,
                ))

            # Bulk COPY ~1,000,000 stock_movements
            print(f"Bulk loading {len(movements_rows):,} stock_movements via COPY...")
            with cur.copy(
                """
                COPY core.stock_movements (
                  warehouse_id, product_id, batch_id, movement_type, quantity,
                  reference_type, reference_id, performed_by, notes, moved_at
                ) FROM STDIN
                """
            ) as cp:
                for r in movements_rows:
                    cp.write_row(r)

            # 11. Compute stock_levels directly from the movements ledger (never random!)
            print("Computing core.stock_levels directly from stock_movements ledger...")
            cur.execute(
                """
                INSERT INTO core.stock_levels (warehouse_id, product_id, batch_id, quantity, reserved_quantity, updated_at)
                SELECT
                  warehouse_id,
                  product_id,
                  batch_id,
                  SUM(quantity)::INT AS quantity,
                  0 AS reserved_quantity,
                  MAX(moved_at) AS updated_at
                FROM core.stock_movements
                GROUP BY warehouse_id, product_id, batch_id
                HAVING SUM(quantity) >= 0;
                """
            )

            # 12. Generate reorder_alerts for dark stores below reorder_level
            cur.execute(
                """
                INSERT INTO core.reorder_alerts (warehouse_id, product_id, available_qty, reorder_level, status)
                SELECT
                  w.warehouse_id,
                  p.product_id,
                  COALESCE(SUM(sl.quantity), 0)::INT AS available_qty,
                  p.reorder_level,
                  'OPEN'
                FROM core.warehouses w
                CROSS JOIN core.products p
                LEFT JOIN core.stock_levels sl
                  ON sl.warehouse_id = w.warehouse_id AND sl.product_id = p.product_id
                WHERE w.warehouse_type = 'DARK_STORE'
                GROUP BY w.warehouse_id, p.product_id, p.reorder_level
                HAVING COALESCE(SUM(sl.quantity), 0) > 0
                   AND COALESCE(SUM(sl.quantity), 0) < p.reorder_level;
                """
            )

            # 13. Populate Phase 3 product bundles and search/JSONB metadata if schema columns exist
            cur.execute("SELECT to_regclass('core.product_bundles') IS NOT NULL;")
            if cur.fetchone()[0]:
                cur.execute(
                    """
                    INSERT INTO core.product_bundles (bundle_id, component_id, quantity)
                    VALUES
                      (2901, 1, 2), (2901, 2, 1), (2901, 3, 1),
                      (2902, 4, 1), (2902, 5, 2), (2902, 6, 1),
                      (2903, 2901, 1), (2903, 7, 1), (2903, 8, 2),
                      (2904, 2903, 1), (2904, 2902, 1), (2904, 9, 2),
                      (2905, 10, 1), (2905, 11, 2), (2905, 12, 1),
                      (2906, 13, 2), (2906, 14, 1), (2906, 15, 1),
                      (2907, 16, 2), (2907, 17, 2), (2907, 18, 1),
                      (2908, 19, 2), (2908, 20, 1),
                      (2909, 21, 1), (2909, 22, 2),
                      (2910, 23, 1), (2910, 24, 1), (2910, 25, 2)
                    ON CONFLICT (bundle_id, component_id) DO NOTHING;
                    """
                )

            cur.execute(
                """
                SELECT EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'core' AND table_name = 'products' AND column_name = 'attributes'
                );
                """
            )
            if cur.fetchone()[0]:
                cur.execute(
                    """
                    UPDATE core.products p
                    SET
                      description = format(
                        '%s by %s (%s). %s',
                        c.name,
                        b.name,
                        p.unit_of_measure,
                        CASE
                          WHEN p.name ILIKE '%Organic%' THEN 'Certified organic daily essential.'
                          WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Dairy%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Butter%'
                            THEN CASE WHEN p.product_id % 2 = 0 THEN 'Farm fresh unsalted dairy essential.' ELSE 'Rich salted classic dairy pack.' END
                          ELSE 'Quick-commerce 10-minute delivery essential.'
                        END
                      ),
                      attributes = jsonb_build_object(
                        'pack_size', p.unit_of_measure,
                        'veg', NOT (c.name ILIKE '%Eggs%' OR c.name ILIKE '%Dog Food%' OR c.name ILIKE '%Cat Food%'),
                        'organic', (p.name ILIKE '%Organic%'),
                        'allergens', CASE
                          WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Curd%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Cheese%' OR c.name ILIKE '%Butter%'
                            THEN '["milk"]'::jsonb
                          WHEN c.name ILIKE '%Bread%' OR c.name ILIKE '%Biscuits%' OR c.name ILIKE '%Atta%' OR c.name ILIKE '%Noodles%'
                            THEN '["gluten"]'::jsonb
                          WHEN c.name ILIKE '%Almonds%' OR c.name ILIKE '%Peanut%'
                            THEN '["nuts"]'::jsonb
                          ELSE '[]'::jsonb
                        END
                      ),
                      tags = ARRAY_REMOVE(ARRAY[
                        lower(split_part(c.name, ' - ', 1)),
                        CASE WHEN c.is_returnable THEN 'returnable' ELSE 'perishable' END,
                        CASE WHEN p.name ILIKE '%Organic%' THEN 'organic' ELSE NULL END,
                        CASE WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Bread%' OR c.name ILIKE '%Eggs%' THEN 'breakfast' ELSE NULL END,
                        CASE WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Curd%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Butter%' THEN 'dairy' ELSE NULL END
                      ], NULL)
                    FROM core.categories c, core.brands b
                    WHERE p.category_id = c.category_id
                      AND p.brand_id    = b.brand_id;
                    """
                )

            # Update planner statistics
            print("Running ANALYZE...")
            cur.execute("ANALYZE;")

        conn.commit()

    elapsed = time.perf_counter() - t0
    print(f"Seed complete in {elapsed:.1f}s.")


if __name__ == "__main__":
    main()
