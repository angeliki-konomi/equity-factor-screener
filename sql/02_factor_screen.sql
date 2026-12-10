-- sql/02_factor_screen.sql
-- Computes momentum, trend, volatility, drawdown, and composite factor rankings
-- using SQL CTEs and window functions on SQLite.

WITH daily_metrics AS (
  SELECT
  p.symbol,
  s.security_name,
  s.region,
  s.exchange_mic,
  s.sector,
  s.asset_class,
  s.currency,
  p.price_date,
  p.adj_close,
  p.ret_adj,
  ROW_NUMBER() OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date DESC
  ) AS rn_desc,
  LAG(p.adj_close, 63) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
  ) AS close_3m_ago,
  LAG(p.adj_close, 126) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
  ) AS close_6m_ago,
  AVG(p.adj_close) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
    ROWS BETWEEN 49 PRECEDING AND CURRENT ROW
  ) AS sma_50,
  AVG(p.adj_close) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
    ROWS BETWEEN 199 PRECEDING AND CURRENT ROW
  ) AS sma_200,
  MAX(p.adj_close) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
    ROWS BETWEEN 251 PRECEDING AND CURRENT ROW
  ) AS high_1y,
  -- Sample variance over ~21 trading days (1 trading month) via E[X^2] - (E[X])^2
  AVG(p.ret_adj * p.ret_adj) OVER (
    PARTITION BY p.symbol
    ORDER BY p.price_date
    ROWS BETWEEN 20 PRECEDING AND CURRENT ROW
  ) - (
    AVG(p.ret_adj) OVER (
      PARTITION BY p.symbol
      ORDER BY p.price_date
      ROWS BETWEEN 20 PRECEDING AND CURRENT ROW
    ) * AVG(p.ret_adj) OVER (
      PARTITION BY p.symbol
      ORDER BY p.price_date
      ROWS BETWEEN 20 PRECEDING AND CURRENT ROW
    )
  ) AS var_21d
  FROM prices_daily p
  INNER JOIN securities s
  ON p.symbol = s.symbol
  WHERE s.active_flag = 1
  AND p.adj_close > 0
),
latest_snapshot AS (
  SELECT
  symbol,
  security_name,
  region,
  exchange_mic,
  sector,
  asset_class,
  currency,
  price_date AS as_of_date,
  adj_close AS latest_adj_close,
  CASE
  WHEN close_3m_ago > 0 THEN (adj_close / close_3m_ago) - 1.0
  END AS mom_3m,
  CASE
  WHEN close_6m_ago > 0 THEN (adj_close / close_6m_ago) - 1.0
  END AS mom_6m,
  CASE
  WHEN sma_200 > 0 THEN (adj_close / sma_200) - 1.0
  END AS dist_sma_200,
  CASE
  WHEN sma_50 IS NOT NULL AND sma_200 IS NOT NULL AND sma_50 > sma_200 THEN 1
  ELSE 0
  END AS golden_trend_flag,
  CASE
  WHEN var_21d IS NOT NULL AND var_21d > 0
  THEN SQRT(var_21d) * SQRT(252.0)
  ELSE 0.0
  END AS ann_vol_21d,
  CASE
  WHEN high_1y > 0 THEN (adj_close / high_1y) - 1.0
  END AS drawdown_1y
  FROM daily_metrics
  WHERE rn_desc = 1
),
scored AS (
  SELECT
  *,
  -- Higher momentum & trend = better; lower volatility & shallower drawdown = better
  0.35 * COALESCE(mom_6m, 0.0)
  + 0.25 * COALESCE(mom_3m, 0.0)
  + 0.20 * COALESCE(dist_sma_200, 0.0)
  - 0.10 * COALESCE(ann_vol_21d, 0.0)
  + 0.10 * COALESCE(drawdown_1y, 0.0) AS composite_score
  FROM latest_snapshot
)
SELECT
RANK() OVER (ORDER BY composite_score DESC) AS overall_rank,
RANK() OVER (PARTITION BY sector ORDER BY composite_score DESC) AS sector_rank,
symbol,
security_name,
region,
sector,
asset_class,
currency,
as_of_date,
ROUND(latest_adj_close, 2) AS latest_adj_close,
ROUND(mom_3m * 100, 2) AS mom_3m_pct,
ROUND(mom_6m * 100, 2) AS mom_6m_pct,
ROUND(dist_sma_200 * 100, 2) AS dist_sma_200_pct,
golden_trend_flag,
ROUND(ann_vol_21d * 100, 2) AS ann_vol_21d_pct,
ROUND(drawdown_1y * 100, 2) AS drawdown_1y_pct,
ROUND(composite_score, 4) AS composite_score
FROM scored
ORDER BY overall_rank ASC, symbol ASC;