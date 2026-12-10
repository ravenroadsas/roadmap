test_that("budget_level keeps yearly spend under the cap and delays dependents with their prerequisites", {
  d <- tiny_data(); g <- build_graph(d)
  cfg <- tiny_cfg(valuation_year = 2026, horizon_end = 2032)
  m0 <- run_model(d, g, cfg, cfg)
  peak <- max(colSums(m0$cost))
  free <- budget_level(d, g, cfg, cfg, cap = peak + 1)
  expect_true(free$fits)
  expect_true(all(free$delay == 0))
  cap <- 4
  l <- budget_level(d, g, cfg, cfg, cap = cap)
  expect_true(l$fits)
  expect_true(all(l$spend[l$counted] <= cap + 1e-6))
  expect_true(any(l$delay > 0))
  # E2 needs E1: E2 is delayed at least as much as E1
  expect_gte(l$delay[["E2"]], l$delay[["E1"]])
  m <- run_model(l$data, g, cfg, cfg)
  expect_equal(nrow(m$issues), 0)
  expect_equal(sum(m$cost), sum(m0$cost) - sum(m0$cost_parts$opex * m0$scope_factor[rownames(m0$cost_parts$opex)]) +
                 sum(m$cost_parts$opex * m$scope_factor[rownames(m$cost_parts$opex)]), tolerance = 1e-9)  # only opex timing changes
  expect_gte(portfolio(m)$last_ready, portfolio(m0)$last_ready)
  # a cap too low to fit by the horizon is reported
  low <- budget_level(d, g, cfg, cfg, cap = 0.5)
  expect_false(low$fits)
  expect_true(length(low$over) > 0)
})
