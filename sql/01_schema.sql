-- sql/01_schema.sql
-- Normalized schema for 5-year cross-market equity & ETF factor screening

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS securities (
  symbol        TEXT PRIMARY KEY,
  security_name TEXT NOT NULL,
  region        TEXT NOT NULL CHECK (region IN ('US', 'Europe')),
  exchange_mic  TEXT,
  sector        TEXT NOT NULL,
  asset_class   TEXT NOT NULL CHECK (asset_class IN ('Equity', 'ETF')),
  currency      TEXT NOT NULL,
  active_flag   INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS prices_daily (
  symbol         TEXT NOT NULL,
  price_date     TEXT NOT NULL,
  open_price     REAL,
  high_price     REAL,
  low_price      REAL,
  close_price    REAL,
  adj_close      REAL,
  volume         REAL,
  ret_adj        REAL,
  ingested_at    TEXT NOT NULL DEFAULT (datetime('now')),
  PRIMARY KEY (symbol, price_date),
  FOREIGN KEY (symbol) REFERENCES securities(symbol)
);

CREATE INDEX IF NOT EXISTS idx_prices_daily_date
ON prices_daily (price_date);

CREATE TABLE IF NOT EXISTS ingestion_log (
  run_id          INTEGER PRIMARY KEY AUTOINCREMENT,
  run_timestamp   TEXT NOT NULL DEFAULT (datetime('now')),
  start_date      TEXT NOT NULL,
  end_date        TEXT NOT NULL,
  tickers_total   INTEGER NOT NULL,
  tickers_loaded  INTEGER NOT NULL,
  rows_upserted   INTEGER NOT NULL,
  notes           TEXT
);