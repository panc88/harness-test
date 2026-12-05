"""Create a database filled with fake expenses. Never real data.

Usage: python -m app.fake_data /tmp/demo.db
"""

import random
import sqlite3
import sys
from datetime import date, timedelta
from pathlib import Path

SCHEMA = Path(__file__).with_name("schema.sql")

DESCRIPTIONS = [
    "Groceries",
    "Bakery",
    "Train ticket",
    "Pharmacy",
    "Coffee; with a semicolon",
    "Bookshop",
]


def create(db_path, rows=25, seed=42):
    rng = random.Random(seed)
    con = sqlite3.connect(db_path)
    con.executescript(SCHEMA.read_text())
    con.execute("DELETE FROM expenses")
    start = date(2026, 1, 1)
    for i in range(rows):
        con.execute(
            "INSERT INTO expenses (day, description, amount) VALUES (?, ?, ?)",
            (
                (start + timedelta(days=i)).isoformat(),
                rng.choice(DESCRIPTIONS),
                round(rng.uniform(1, 80), 2),
            ),
        )
    con.commit()
    con.close()


if __name__ == "__main__":
    create(sys.argv[1] if len(sys.argv) > 1 else "demo.db")
