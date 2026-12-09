test_that("enumeration matches the model for every combination of targets", {
  d <- tiny_data(); g <- build_graph(d)
  fr <- frontier_enumerate(d, g, tiny_cfg(discount_rate = 0.1), tiny_cfg())
  expect_equal(fr$n, 4 * 5)                                   # P1: M2..M5, P2: M1..M5
  for (i in seq_len(fr$n)) {
    p <- portfolio(run_model(d, g, tiny_cfg(discount_rate = 0.1), tiny_cfg(), targets = fr$targets[i, ]))
    expect_equal(fr$points$investment[i], p$total_cost)
    expect_equal(fr$points$npv[i], p$npv)
  }
  expect_equal(fr$targets[fr$base, ], c(P1 = 4L, P2 = 3L))
})

test_that("the frontier holds the best NPV for each investment", {
  d <- tiny_data(); g <- build_graph(d)
  fr <- frontier_enumerate(d, g, tiny_cfg(discount_rate = 0.1))
  f <- fr$points[fr$frontier, ]
  expect_true(all(diff(f$investment) >= 0) && all(diff(f$npv) > 0))
  dominated <- vapply(seq_len(nrow(f)), function(j)
    any(fr$points$investment <= f$investment[j] & fr$points$npv > f$npv[j] + 1e-9), TRUE)
  expect_false(any(dominated))
  expect_equal(f$investment[1], 0)                            # everyone at the current level
  expect_equal(frontier_rows(data.frame(investment = c(1, 1, 2, 3), npv = c(5, 6, 4, 7))), c(2L, 4L))
})

test_that("the ROI frontier: best ROI for at least each investment, without zero-investment rows", {
  d <- tiny_data(); g <- build_graph(d)
  fr <- frontier_enumerate(d, g, tiny_cfg(discount_rate = 0.1))
  f <- fr$points[fr$frontier_roi, ]
  expect_false(anyNA(f$roi))
  expect_true(all(diff(f$investment) > 0) && all(diff(f$roi) < 0))   # return dilutes as investment grows
  expect_false(any(vapply(seq_len(nrow(f)), function(j)
    any(fr$points$investment >= f$investment[j] & fr$points$roi > f$roi[j] + 1e-9, na.rm = TRUE), TRUE)))
  expect_equal(frontier_rows(data.frame(investment = c(1, 2, 3, 4), roi = c(5, 6, 2, 3)), "roi"), c(2L, 4L))
  expect_match(as.character(frontier_chart(fr, fr$base, y = "roi")), "ROI, %", fixed = TRUE)
})

test_that("the Latin hypercube sample is balanced on every process and level", {
  opts <- list(A = 2:5, B = 1:5, C = 3:5)
  g <- with_seed(7, frontier_lhs(opts, 1000))
  expect_equal(dim(g), c(1000L, 3L))
  for (j in names(opts)) {
    tb <- table(factor(g[, j], levels = opts[[j]]))
    expect_true(max(tb) - min(tb) <= 1)                        # equal counts, to within one
  }
  expect_identical(with_seed(7, frontier_lhs(opts, 50)), with_seed(7, frontier_lhs(opts, 50)))
})

test_that("sampling with frontier search finds the exact frontier", {
  d <- tiny_data(); g <- build_graph(d)
  ex <- frontier_enumerate(d, g, tiny_cfg(discount_rate = 0.1), tiny_cfg())
  sm <- frontier_enumerate(d, g, tiny_cfg(discount_rate = 0.1), tiny_cfg(), max_combos = 5, n_sample = 3)
  expect_true(sm$sampled)
  expect_equal(sm$n_total, 20)
  # same frontier (levels with no milestone can tie, so compare the outcomes)
  xy <- function(fr, rows, y) unname(as.matrix(fr$points[rows, c("investment", y)]))
  expect_equal(xy(sm, sm$frontier, "npv"), xy(ex, ex$frontier, "npv"))
  expect_equal(xy(sm, sm$frontier_roi, "roi"), xy(ex, ex$frontier_roi, "roi"))
  expect_equal(sm$targets[sm$base, ], c(P1 = 4L, P2 = 3L))
  expect_equal(sum(sm$points$cloud), sum(sm$points$src == "sample"))
  # each sampled point matches the model
  for (i in which(sm$points$src != "all")) {
    p <- portfolio(run_model(d, g, tiny_cfg(discount_rate = 0.1), tiny_cfg(), targets = sm$targets[i, ]))
    expect_equal(sm$points$npv[i], p$npv)
  }
})

test_that("frontier_add evaluates targets missing from a sample", {
  d <- tiny_data(); g <- build_graph(d)
  fr <- frontier_enumerate(d, g, tiny_cfg(), max_combos = 5, n_sample = 2, max_rounds = 0)
  all <- as.matrix(expand.grid(P1 = 2:5, P2 = 1:5))
  miss <- all[is.na(match(row_keys(all), row_keys(fr$targets))), ][1, ]
  fr2 <- frontier_add(fr, miss)
  expect_equal(fr2$n, fr$n + 1L)
  i <- match_targets(fr2$targets, miss)
  p <- portfolio(run_model(d, g, tiny_cfg(), tiny_cfg(), targets = miss))
  expect_equal(fr2$points$investment[i], p$total_cost)
  expect_equal(fr2$points$npv[i], p$npv)
  expect_identical(frontier_add(fr2, miss), fr2)
})

test_that("reference portfolios all at M3, M4 and M5 are always on the chart", {
  d <- tiny_data(); g <- build_graph(d)
  fr <- frontier_refs(frontier_enumerate(d, g, tiny_cfg(), max_combos = 5, n_sample = 2, max_rounds = 0), d$process)
  expect_named(fr$refs, c("All M3", "All M4", "All M5"))
  expect_equal(unname(fr$targets[fr$refs[["All M3"]], ]), c(3L, 3L))
  expect_equal(unname(fr$targets[fr$refs[["All M5"]], ]), c(5L, 5L))
  p <- portfolio(run_model(d, g, tiny_cfg(), targets = c(P1 = 4L, P2 = 4L)))
  expect_equal(fr$points$npv[fr$refs[["All M4"]]], p$npv)
  h <- as.character(frontier_chart(fr, fr$base))
  for (k in names(fr$refs)) expect_match(h, k, fixed = TRUE)
})

test_that("the chart draws the frontier search as its own layer, only when sampled", {
  d <- tiny_data(); g <- build_graph(d)
  ex <- frontier_enumerate(d, g, tiny_cfg())
  sm <- frontier_enumerate(d, g, tiny_cfg(), max_combos = 5, n_sample = 3)
  expect_false(grepl("fr-cell srch", as.character(frontier_chart(ex, ex$base)), fixed = TRUE))
  expect_true(grepl("fr-cell srch", as.character(frontier_chart(sm, sm$base)), fixed = TRUE))
})
