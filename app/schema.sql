CREATE TABLE IF NOT EXISTS expenses (
    id          INTEGER PRIMARY KEY,
    day         TEXT    NOT NULL,
    description TEXT    NOT NULL,
    amount      REAL    NOT NULL
);
