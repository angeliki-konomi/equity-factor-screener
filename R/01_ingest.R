
library(DBI)
library(RSQLite)
library(dplyr)
library(readr)
library(yfR)

con <- dbConnect(SQLite(), "data/screener.sqlite", synchronous = NULL)
dbExecute(con, "PRAGMA foreign_keys = ON;")

dbExecute(con, "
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
")

dbExecute(con, "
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
")

dbExecute(con, "CREATE INDEX IF NOT EXISTS idx_prices_daily_date ON prices_daily (price_date);")

dbExecute(con, "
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
")

# --- Refresh securities table cleanly ---
universe <- read_csv("config/universe.csv", show_col_types = FALSE) |>
  filter(active_flag == 1)

dbExecute(con, "DELETE FROM prices_daily;")
dbExecute(con, "DELETE FROM securities;")
dbWriteTable(con, "securities", universe, append = TRUE, row.names = FALSE)
print(dbGetQuery(con, "SELECT COUNT(*) AS n_securities FROM securities;"))

# --- Fetch 5 years of daily prices via yfR ---
end_date   <- Sys.Date()
start_date <- seq(end_date, length = 2, by = "-5 years")[2]

raw_prices <- yf_get(
  tickers         = universe$symbol,
  first_date      = start_date,
  last_date       = end_date,
  bench_ticker    = "^GSPC",
  thresh_bad_data = 0.50,
  do_cache        = TRUE,
  be_quiet        = FALSE
)

clean_prices <- raw_prices |>
  transmute(
    symbol      = as.character(ticker),
    price_date  = format(as.Date(ref_date), "%Y-%m-%d"),
    open_price  = as.numeric(price_open),
    high_price  = as.numeric(price_high),
    low_price   = as.numeric(price_low),
    close_price = as.numeric(price_close),
    adj_close   = as.numeric(price_adjusted),
    volume      = as.numeric(volume),
    ret_adj     = as.numeric(ret_adjusted_prices)
  ) |>
  filter(!is.na(symbol), !is.na(price_date), !is.na(adj_close)) |>
  distinct(symbol, price_date, .keep_all = TRUE)

dbWriteTable(con, "prices_daily", clean_prices, append = TRUE, row.names = FALSE)

tickers_loaded <- n_distinct(clean_prices$symbol)
failed_tickers <- setdiff(universe$symbol, unique(clean_prices$symbol))
note_txt <- if (length(failed_tickers) > 0) {
  paste("Omitted/failed tickers:", paste(failed_tickers, collapse = ", "))
} else {
  "All active tickers ingested cleanly."
}

dbExecute(con, "
  INSERT INTO ingestion_log (
    start_date, end_date, tickers_total, tickers_loaded, rows_upserted, notes
  ) VALUES (?, ?, ?, ?, ?, ?);
", params = list(
  as.character(start_date),
  as.character(end_date),
  nrow(universe),
  tickers_loaded,
  nrow(clean_prices),
  note_txt
))

print(dbGetQuery(con, "
  SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT symbol) AS n_tickers,
    MIN(price_date) AS min_date,
    MAX(price_date) AS max_date
  FROM prices_daily;
"))

message(note_txt)
dbDisconnect(con)
