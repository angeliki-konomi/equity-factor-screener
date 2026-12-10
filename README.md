# Cross-Market Equity & Sector ETF Factor Screener 

An end-to-end quantitative factor screening pipeline built with **R**, **SQLite**, and **Quarto**. The project ingests 5 years of daily adjusted price history across **US and European equities and sector ETFs**, stores normalized market data in a local SQLite database, computes multi-factor rankings using SQL window functions, validates data integrity automatically, and renders an interactive HTML analytics report.

---

## Architecture Overview

```text
config/universe.csv ──▶ R/01_ingest.R (yfR + DBI/RSQLite) ──▶ data/screener.sqlite
                                                                     │
                        ┌────────────────────────────────────────────┤
                        ▼                                            ▼
               R/02_validate.R                             sql/02_factor_screen.sql
           (8 automated QA checks)                       (CTEs & SQL window functions)
                                                                     │
                                                                     ▼
                                                       reports/screener_report.qmd
                                                      (Quarto + plotly + reactable)
```

---

## Project Structure

```text
equity-factor-screener/
├── config/
│   └── universe.csv             # Active US & Europe equity/ETF universe metadata
├── data/
│   └── screener.sqlite          # Normalized SQLite database (generated locally)
├── R/
│   ├── 01_ingest.R              # Fetches 5Y daily prices via yfR & populates SQLite
│   └── 02_validate.R            # Runs 8 schema, integrity, and factor logic checks
├── reports/
│   ├── screener_report.qmd      # Interactive Quarto analytical report source
│   └── screener_report.html     # Self-contained rendered HTML report
├── sql/
│   ├── 01_schema.sql            # Relational table definitions, constraints & indexes
│   └── 02_factor_screen.sql     # Multi-factor CTE & window-function screening query
└── README.md
```

---

## SQLite Database Schema

The database (`data/screener.sqlite`) enforces foreign-key constraints (`PRAGMA foreign_keys = ON`) across three tables:

| Table | Purpose | Key Columns & Constraints |
| :--- | :--- | :--- |
| **`securities`** | Reference metadata for active US & European tickers | `symbol` (`PRIMARY KEY`), `security_name`, `region` (`US` / `Europe`), `exchange_mic`, `sector`, `asset_class` (`Equity` / `ETF`), `currency`, `active_flag` |
| **`prices_daily`** | 5-year daily OHLCV and adjusted return history | `symbol`, `price_date` (`PRIMARY KEY (symbol, price_date)`), `open_price`, `high_price`, `low_price`, `close_price`, `adj_close`, `volume`, `ret_adj`, `ingested_at` (`FOREIGN KEY (symbol) REFERENCES securities(symbol)`) |
| **`ingestion_log`** | Audit log of ETL runs and row counts | `run_id` (`AUTOINCREMENT`), `run_timestamp`, `start_date`, `end_date`, `tickers_total`, `tickers_loaded`, `rows_upserted`, `notes` |

An index on `prices_daily(price_date)` supports fast date-range and rolling-window queries.

---

## Factor Methodology (`sql/02_factor_screen.sql`)

All core factor signals are computed directly inside SQLite using Common Table Expressions (CTEs) and window functions (`LAG`, `AVG() OVER`, `MAX() OVER`, `ROW_NUMBER`, `RANK`):

* **Momentum (`35%` 6M + `25%` 3M):** Trailing 126-trading-day (~6-month) and 63-trading-day (~3-month) percentage returns on `adj_close`.
* **Trend (`20%` Distance to 200-Day SMA):** Percentage distance above or below the 200-day simple moving average, paired with a binary golden-trend flag (`SMA 50 > SMA 200`).
* **Risk Adjustments (`-10%` 21-Day Annualized Volatility + `10%` 1-Year Drawdown):** Annualized 21-trading-day return volatility ($\sigma_{21d} \times \sqrt{252}$) and trailing 252-trading-day drawdown from peak.
* **Cross-Sectional Z-Score Attribution:** Standardizes each metric across the universe in standard deviations so factor contributions can be compared on a common scale.

---

## Automated Validation (`R/02_validate.R`)

Before rendering the report, `R/02_validate.R` executes 8 automated checks and halts if any check fails:

1. Active securities count meets minimum threshold (`>= 90`).
2. Zero orphan rows in `prices_daily` without a matching `securities` record.
3. Zero duplicate `(symbol, price_date)` primary keys.
4. Zero `NULL` or non-positive `adj_close` values.
5. Minimum trading history depth of at least 250 trading days per ticker.
6. Non-empty factor screen output bounded by active universe size.
7. Finite, non-missing composite factor scores across all ranked rows.
8. Non-positive 1-year drawdown values (`<= 0%`) across all securities.

---

## Interactive Quarto Report (`reports/screener_report.qmd`)

Rendering `screener_report.qmd` produces a self-contained HTML report featuring:

* **Risk vs. Return Factor Map:** Interactive `plotly` scatter plot mapping 21-day annualized volatility against 6-month momentum, sized by composite score and colored by region.
* **Searchable Factor Rankings Table:** Filterable `reactable` table displaying overall rank, sector rank, returns, moving-average trend flags, volatility, 1-year drawdown, and composite score.
* **Cross-Market & Sector Factor Rotation:** Regional/sector summary table and grouped `plotly` box plots comparing score dispersion across industries.
* **Rolling Risk-Adjusted Metrics & Underwater Drawdowns:** 5-year rolling 63-day annualized return-to-volatility and drawdown trajectories for the top 6 ranked leaders.
* **Z-Score Factor Attribution:** Stacked bar breakdown showing how momentum, trend, and lower risk contribute to the top 15 securities.

---

## How to Run

### 1. Prerequisites
* **R (>= 4.3)** and **Quarto CLI**
* Required R packages:
  ```r
  install.packages(c("DBI", "RSQLite", "dplyr", "readr", "yfR", "plotly", "reactable", "zoo", "quarto"))
  ```

### 2. Execute the Pipeline
From the project root (`equity-factor-screener/`):

```r
# Step 1: Ingest 5 years of market data into data/screener.sqlite
source("R/01_ingest.R")

# Step 2: Run automated data quality and factor logic checks
source("R/02_validate.R")

# Step 3: Render the self-contained HTML report
quarto::quarto_render("reports/screener_report.qmd")
```

---

## Disclaimer

This project is for educational and analytical portfolio purposes only and does not constitute financial or investment advice. Historical returns and factor rankings do not guarantee future performance, and metrics do not account for transaction costs, taxes, or currency conversion.
