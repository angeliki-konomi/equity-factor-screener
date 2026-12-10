# R/02_validate.R
# Runs automated data-quality, schema-integrity, and factor-logic checks on screener.sqlite

suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(dplyr)
  library(readr)
})

db_path    <- file.path("data", "screener.sqlite")
screen_sql <- read_file(file.path("sql", "02_factor_screen.sql"))

con <- dbConnect(SQLite(), db_path, synchronous = NULL)
on.exit({
  if (exists("con") && inherits(con, "DBIConnection") && dbIsValid(con)) {
    dbDisconnect(con)
  }
}, add = TRUE)

checks <- list()

# 1. Active securities count
n_sec <- dbGetQuery(con, "SELECT COUNT(*) AS n FROM securities WHERE active_flag = 1;")$n[1]
checks[["Active securities loaded (>= 90)"]] <- n_sec >= 90

# 2. Orphan price rows check (foreign key integrity)
n_orphan <- dbGetQuery(con, "
  SELECT COUNT(*) AS n
  FROM prices_daily p
  LEFT JOIN securities s ON p.symbol = s.symbol
  WHERE s.symbol IS NULL;
")$n[1]
checks[["Zero orphan price rows"]] <- n_orphan == 0

# 3. Duplicate (symbol, price_date) keys check
n_dups <- dbGetQuery(con, "
  SELECT COUNT(*) AS n FROM (
    SELECT symbol, price_date, COUNT(*) AS cnt
    FROM prices_daily
    GROUP BY symbol, price_date
    HAVING cnt > 1
  );
")$n[1]
checks[["Zero duplicate (symbol, price_date) rows"]] <- n_dups == 0

# 4. Non-positive or missing adjusted close prices
n_bad_px <- dbGetQuery(con, "
  SELECT COUNT(*) AS n
  FROM prices_daily
  WHERE adj_close IS NULL OR adj_close <= 0;
")$n[1]
checks[["Zero NULL or non-positive adj_close rows"]] <- n_bad_px == 0

# 5. Minimum history depth per ticker (at least ~1 year / 250 trading days)
min_obs <- dbGetQuery(con, "
  SELECT MIN(cnt) AS min_days FROM (
    SELECT symbol, COUNT(*) AS cnt
    FROM prices_daily
    GROUP BY symbol
  );
")$min_days[1]
checks[["Minimum history depth >= 250 trading days"]] <- !is.na(min_obs) && min_obs >= 250

# 6. Factor screen output checks
screen_df <- dbGetQuery(con, screen_sql)
checks[["Factor screen returns rows for active securities"]] <- nrow(screen_df) > 0 && nrow(screen_df) <= n_sec
checks[["No NA or NaN composite scores"]] <- all(!is.na(screen_df$composite_score)) && all(is.finite(screen_df$composite_score))
checks[["Drawdown 1Y is <= 0 for all ranked rows"]] <- all(screen_df$drawdown_1y_pct <= 0.01, na.rm = TRUE)

results_tbl <- tibble(
  check_name = names(checks),
  passed     = as.logical(unlist(checks)),
  status     = ifelse(as.logical(unlist(checks)), "PASS", "FAIL")
)
 
print(results_tbl, n = Inf)

if (!all(results_tbl$passed)) {
  failed_names <- paste(results_tbl$check_name[!results_tbl$passed], collapse = "; ")
  stop("Validation failed: ", failed_names)
} else {
  message(sprintf(
    "ALL %d VALIDATION CHECKS PASSED (%d ranked securities; latest date: %s).",
    nrow(results_tbl),
    nrow(screen_df),
    max(screen_df$as_of_date, na.rm = TRUE)
  ))
}