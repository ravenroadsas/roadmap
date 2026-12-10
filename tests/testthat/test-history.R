# History (e.g. 2022-2026) and the two bases: point forward and since the start.
# tiny data + P1 was M1 at the start; S1 (P1, M2, done 2024Q4) needed E0, built
# 2024 for $2M with $0.5M/yr opex; K1 is also moved by S1. Valuation date 2026.
history_tables <- function(value_past = NA) {
  t <- tiny_tables()
  t$process$start_level <- c(1, NA)
  t$milestone <- rbind(t$milestone, data.frame(id = "S1", process_id = "P1", name = "s1", due = "2024-12", level = 2))
  t$enabler <- rbind(t$enabler, data.frame(id = "E0", concept_id = "C4", name = "e0", level = 2, start_q = "2024Q1",
                                           end_q = "2024Q4", capex_musd = 2, opex_musd_yr = 0.5, cost_basis = "fixed", scalability = 1,
                                           process_exponent = NA_real_))
  t$concept <- rbind(t$concept, data.frame(id = "C4", name = "c4", enabler_group = "digital", subgroup = "s", fte_internal = 0, fte_partner = 0))
  t$milestone_enabler <- rbind(t$milestone_enabler, data.frame(milestone_id = "S1", enabler_id = "E0", weight = 1))
  t$metric_milestone <- rbind(t$metric_milestone, data.frame(metric_id = "K1", milestone_id = "S1"))
  t$metric$value_past_musd <- c(value_past, NA)
  t
}
hcfg <- function(...) tiny_cfg(valuation_year = 2026, discount_rate = 0.1, ...)

test_that("without a valuation year nothing changes", {
  a <- tiny_model(discount_rate = 0.1)
  b <- tiny_model(discount_rate = 0.1, valuation_year = 2026)               # first enabler starts in 2026
  expect_equal(portfolio(a)$npv, portfolio(b)$npv)
  expect_equal(a$years, b$years)
})

test_that("point forward: earlier costs are sunk, opex of past systems counts, past value is the baseline", {
  d <- prepare_data(history_tables()); g <- build_graph(d)
  m <- run_model(d, g, hcfg(), hcfg())
  ref <- tiny_model(valuation_year = 2026, discount_rate = 0.1)
  expect_equal(m$years[1], 2026)
  expect_equal(m$discount[1], 1)
  expect_equal(unname(m$cost["E0", ]), rep(0.5, length(m$years)))         # opex only, from 2026
  expect_false(any(m$steps$K1$past))
  expect_equal(sum(m$value), sum(ref$value))
  expect_equal(portfolio(m)$total_cost, portfolio(ref)$total_cost + 0.5 * length(m$years))
})

test_that("since the start: history cost and value count, NPV in money of the valuation date", {
  d <- prepare_data(history_tables()); g <- build_graph(d)
  fw <- run_model(d, g, hcfg(), hcfg())
  m <- run_model(d, g, hcfg(since = TRUE), hcfg())
  expect_equal(m$years[1], 2024)
  expect_equal(unname(m$discount[1:3]), 1.1^c(2, 1, 0))                  # 2024, 2025 compounded
  expect_equal(sum(m$cost["E0", ]), 2 + 0.5 * (2030 - 2024))              # capex in 2024, opex from go-live
  cv <- g$curves["linear", ]
  st <- m$steps$K1
  expect_true(st$past[st$level == 2])
  expect_equal(st$amount[st$level == 2], unname(10 * (cv[2] - cv[1]) / (cv[5] - cv[2])))  # same $ per curve point
  expect_equal(m$impact[["K1"]], fw$impact[["K1"]])                       # forward impact unchanged
  expect_gt(sum(m$value), sum(fw$value))
  p <- portfolio(m)
  expect_equal(p$npv, sum((colSums(m$value) - colSums(m$cost)) * m$discount))
})

test_that("value_past_musd sets the value of the steps already taken", {
  d <- prepare_data(history_tables(value_past = 3)); g <- build_graph(d)
  m <- run_model(d, g, hcfg(since = TRUE), hcfg())
  expect_equal(sum(m$steps$K1$amount[m$steps$K1$past]), 3)
  expect_equal(m$run_rate[["K1"]] - run_model(d, g, hcfg(), hcfg())$run_rate[["K1"]], 3)
})

test_that("history is never accelerated", {
  d <- prepare_data(history_tables()); g <- build_graph(d)
  s <- schedule(d$enabler, hcfg(resource_multiplier = 2))
  expect_equal(s$end[s$id == "E0"], s$end_plan[s$id == "E0"])
  expect_lt(s$end[s$id == "E2"], s$end_plan[s$id == "E2"])
})

test_that("the frontier uses the same basis as the model", {
  d <- prepare_data(history_tables()); g <- build_graph(d)
  for (since in c(FALSE, TRUE)) {
    fr <- frontier_enumerate(d, g, hcfg(since = since), hcfg())
    for (i in seq_len(fr$n)) {
      p <- portfolio(run_model(d, g, hcfg(since = since), hcfg(), targets = fr$targets[i, ]))
      expect_equal(fr$points$investment[i], p$total_cost)
      expect_equal(fr$points$npv[i], p$npv)
    }
  }
})

test_that("a start level above the current level is flagged", {
  t <- history_tables(); t$process$start_level <- c(3, NA)
  expect_true(any(grepl("start level M3 is above its current level M2", validate_tables(t))))
})

test_that("history_path dates the levels between the start level and today; the payload carries it", {
  d <- prepare_data(history_tables()); g <- build_graph(d)
  m <- run_model(d, g, hcfg(), hcfg())
  h <- history_path(d, m$ready)
  expect_equal(h$process_id, "P1")
  expect_equal(h$level, 2L)
  expect_equal(h$t, unname(m$ready["S1"]))
  pl <- viz_payload(d, m)
  expect_equal(pl$processes$start, c(1L, 1L))
  expect_length(pl$processes$hist[[1]], 1)
  expect_length(pl$processes$hist[[2]], 0)
})
