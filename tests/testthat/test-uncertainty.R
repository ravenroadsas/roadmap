unc_tables <- function() {
  t <- tiny_tables()
  t$metric$value_low <- c(0.5, 0.8); t$metric$value_high <- c(1.4, 1.1)
  t
}
ucfg <- function(...) tiny_cfg(valuation_year = 2026, discount_rate = 0.1, cost_low = 0.9, cost_high = 1.4, value_correlation = 0.3, ...)

test_that("split normal: median 1, given P90 and P10, mean moves with the skew", {
  set.seed(1)
  u <- split_normal(0.5, 1.4)
  sl <- 0.5 / Z90; sh <- 0.4 / Z90
  z <- rnorm(4e5); x <- ifelse(z < 0, 1 + z * sl, 1 + z * sh)
  expect_equal(unname(quantile(x, c(0.1, 0.5, 0.9))), c(0.5, 1, 1.4), tolerance = 0.01)
  expect_equal(mean(x) - 1, u$shift, tolerance = 0.01)
  expect_equal(sd(x), u$sd, tolerance = 0.01)
  expect_equal(split_normal(NA, NA)$sd, 0)
})

test_that("NPV range: no ranges, no spread; model and frontier agree; simulation agrees", {
  d <- prepare_data(tiny_tables()); g <- build_graph(d)
  m <- run_model(d, g, tiny_cfg(), tiny_cfg())
  r0 <- model_uncertainty(d, m)
  expect_equal(r0$npv_sd, 0); expect_equal(r0$npv_mean, portfolio(m)$npv)

  d <- prepare_data(unc_tables()); g <- build_graph(d); cfg <- ucfg()
  m <- run_model(d, g, cfg, cfg)
  r <- model_uncertainty(d, m)
  expect_gt(r$npv_sd, 0)
  expect_lt(r$npv_p90, portfolio(m)$npv); expect_gt(r$npv_p10, portfolio(m)$npv)
  ev <- frontier_evaluator(d, g, cfg, cfg)
  e <- ev(matrix(c(4L, 3L), 1, dimnames = list(NULL, c("P1", "P2"))))
  expect_equal(e$npv_mean, r$npv_mean, tolerance = 1e-9)
  expect_equal(e$npv_sd, r$npv_sd, tolerance = 1e-9)

  # Monte Carlo with the same dependence: one common factor for rho, comonotone within a group
  set.seed(2); N <- 2e5
  up <- uncertainty_params(d$metric, cfg)
  fut <- m$discount * (m$years >= 2026)
  pv <- as.vector(m$value[d$metric$id, ] %*% fut); cpv <- sum(colSums(m$cost) * fut)
  sn <- function(z, low, high) ifelse(z < 0, 1 + z * (1 - low) / Z90, 1 + z * (high - 1) / Z90)
  zc <- rnorm(N)
  z <- sapply(seq_len(up$n_groups), function(k) sqrt(up$rho) * zc + sqrt(1 - up$rho) * rnorm(N))
  npv <- portfolio(m)$npv - sum(pv) + cpv
  for (i in seq_along(pv)) npv <- npv + pv[i] * sn(z[, up$group[i]], d$metric$value_low[i], d$metric$value_high[i])
  npv <- npv - cpv * sn(rnorm(N), 0.9, 1.4)
  expect_equal(mean(npv), r$npv_mean, tolerance = 0.01)
  expect_equal(sd(npv), r$npv_sd, tolerance = 0.03)
  # the normal approximation of P90/P10: within 10% of the spread on two metrics (closer with many)
  expect_lt(abs(quantile(npv, 0.1) - r$npv_p90) / (2 * r$risk), 0.1)
  expect_lt(abs(quantile(npv, 0.9) - r$npv_p10) / (2 * r$risk), 0.1)
})

test_that("the frontier carries the range and a risk frontier", {
  d <- prepare_data(unc_tables()); g <- build_graph(d)
  fr <- frontier_enumerate(d, g, ucfg())
  expect_true(fr$uncertain)
  expect_true(all(c("npv_mean", "npv_p90", "npv_p10", "risk") %in% names(fr$points)))
  pts <- fr$points[fr$frontier_risk, ]
  expect_true(all(diff(pts$risk) >= 0) && all(diff(pts$npv_mean) > 0))
})

test_that("payback_years interpolates the zero crossing", {
  expect_equal(payback_years(c(-10, -5, 5, 10)), 2.5)
  expect_equal(payback_years(c(1, 2)), 0)
  expect_true(is.na(payback_years(c(-3, -1))))
})
