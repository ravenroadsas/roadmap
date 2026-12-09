# S3 (due 2027-12) ready 2027.5; set it due 2027-03 to make it late (E2 goes live 2027Q2).

late_tables <- function() { t <- tiny_tables(); t$milestone$due[1] <- "2027-03"; t }

test_that("a milestone in scope is late when its chain goes live after the due month", {
  expect_equal(nrow(tiny_model()$late), 0)
  m <- tiny_model(t = late_tables())
  expect_equal(m$late$milestone_id, "S3")
  expect_equal(m$late$enabler_id, "E2")
  expect_match(m$late$message, "can only be achieved in 2027Q2", fixed = TRUE)
  expect_equal(nrow(tiny_model(t = late_tables(), targets = c(P1 = 2))$late), 0)   # out of scope: not late
})

test_that("late dependencies are counted on the scenario schedule", {
  m <- tiny_model(resources = c(E2 = 16))                    # E2 ends before its prerequisite E1
  late <- m$issues[m$issues$type == "prereq_ends_later", ]
  expect_equal(c(late$enabler_id, late$related_id), c("E2", "E1"))
})

test_that("solve_target: due dates and a common date, with blockers, on the milestones in scope", {
  d <- prepare_data(late_tables()); g <- build_graph(d)
  sol <- solve_target(d, g, tiny_cfg(), scope = "due")
  expect_true(sol$feasible)
  expect_equal(sol$resources[["E2"]], 1 / 0.75^2)          # 25% shorter at s = 1: (0.75)^-2 people
  expect_equal(nrow(run_model(d, g, tiny_cfg(), resources = sol$resources)$late), 0)
  expect_equal(sol$resources[["E4"]], 1)
  sol0 <- solve_target(d, g, tiny_cfg(), scope = "due", targets = c(P1 = 2, P2 = 1))
  expect_true(all(sol0$resources == 1))                      # nothing in scope, nothing to accelerate
  sol <- solve_target(d, g, tiny_cfg(), target = 2026.75, scope = "date")
  expect_false(sol$feasible)
  expect_match(sol$blockers$reason[sol$blockers$enabler_id == "E1"], "rigid")
})

test_that("scenario summary prices the acceleration; maturity summary compares by process", {
  d <- prepare_data(late_tables()); g <- build_graph(d)
  sol <- solve_target(d, g, tiny_cfg(), scope = "due")
  m <- run_model(d, g, tiny_cfg(), resources = sol$resources)
  b <- run_model(d, g, tiny_cfg())
  s <- scenario_summary(d, m, b)
  expect_equal(c(s$late_base, s$late), c(1, 0))
  expect_equal(sum(s$accelerated$extra_cost), s$p$total_cost - s$b$total_cost)
  ms <- maturity_summary(d, run_model(d, g, tiny_cfg(), targets = c(P1 = 2)), b)
  expect_equal(ms$by_process$tgt, c(2, 3))
  expect_equal(ms$by_process$ms, c(0, 2))
  expect_equal(ms$dropped, "E4")
  expect_length(ms$added, 0)
})

test_that("accelerating a prerequisite brings its dependents and their milestones forward", {
  t <- tiny_tables(); t$enabler$scalability[t$enabler$id == "E1"] <- 1
  d <- prepare_data(t); g <- build_graph(d)
  plan <- run_model(d, g, tiny_cfg())
  m <- run_model(d, g, tiny_cfg(), resources = c(E1 = 4))     # E1: 2026.0 -> 2026.5 instead of 2027.0
  s <- m$schedule
  expect_equal(s$end[s$id == "E1"], 2026.5)
  expect_equal(s$shift[s$id == "E2"], 0.5)                     # E2 (needs E1) starts half a year earlier
  expect_equal(s$start[s$id == "E2"], 2026.0)
  expect_equal(unname(m$ready["S3"]), unname(plan$ready["S3"]) - 0.5)
  expect_equal(s$shift[s$id == "E3"], 0)                       # unrelated enablers keep their dates
  expect_equal(nrow(m$issues[m$issues$type == "prereq_ends_later", ]), 0)
})

test_that("nothing starts before the valuation date, and starts never move later", {
  t <- tiny_tables(); t$enabler$scalability[t$enabler$id == "E1"] <- 1
  d <- prepare_data(t); g <- build_graph(d)
  s <- schedule(d$enabler, tiny_cfg(valuation_year = 2026.25), c(E1 = 4), d$enabler_dependency)
  expect_true(all(s$start >= pmin(s$start_plan, 2026.25) - 1e-9))
  expect_true(all(s$shift >= -1e-9))
})

test_that("target date: an enabler that has not started yet is started earlier before adding resources", {
  d <- tiny_data(); g <- build_graph(d)
  sol <- solve_target(d, g, tiny_cfg(free_moves = TRUE), target = 2027.75, scope = "date")   # S4 needs E4 (2027Q1-Q4)
  expect_true(sol$feasible)
  expect_true("E4" %in% attr(sol$resources, "asap"))
  expect_equal(sol$resources[["E4"]], 1)                      # moving it is enough: no extra resources
  m <- run_model(d, g, tiny_cfg(), resources = sol$resources)
  expect_true(all(m$ready[names(m$in_scope)[m$in_scope]] <= 2027.75 + 1e-9))
  expect_equal(portfolio(m)$total_cost, portfolio(run_model(d, g, tiny_cfg()))$total_cost)
  # by default the plan's start dates reflect capacity: E4 is shortened, at a cost, instead of moved
  sol <- solve_target(d, g, tiny_cfg(), target = 2027.75, scope = "date")
  expect_false("E4" %in% attr(sol$resources, "asap"))
  expect_gt(sol$resources[["E4"]], 1)
  m <- run_model(d, g, tiny_cfg(), resources = sol$resources)
  expect_gt(portfolio(m)$total_cost, portfolio(run_model(d, g, tiny_cfg()))$total_cost)
})

test_that("target date out of reach: the missed milestones and their critical path", {
  d <- tiny_data(); g <- build_graph(d)
  sol <- solve_target(d, g, tiny_cfg(), target = 2026.75, scope = "date")
  expect_false(sol$feasible)
  expect_true(all(c("S3", "T3") %in% sol$missed$milestone_id))
  p <- sol$blockers[sol$blockers$milestone_id == "S3", ]
  expect_equal(p$enabler_id[1], "E1")                          # E1 is rigid and sets the date
  expect_match(p$reason[1], "rigid")
  m <- run_model(d, g, tiny_cfg(), resources = sol$resources)
  expect_equal(unname(m$ready[sol$missed$milestone_id]), sol$missed$ready, tolerance = 1e-6)
  s <- m$schedule
  e1 <- s$end[s$id == "E1"]; e2 <- s$end[s$id == "E2"]
  expect_lt(abs(e2 - e1), 0.01)                                # E2 is shortened only to go live with E1, not before
  expect_equal(nrow(m$issues[m$issues$type == "prereq_ends_later", ]), 0)
})

test_that("under way at the valuation date: only the remaining work is shortened, and paid for at the new rate", {
  d <- tiny_data()                                             # E2: 2026Q3-2027Q2, scalability 1, capex 2
  cfg <- tiny_cfg(valuation_year = 2027)
  s <- schedule(d$enabler, cfg, c(E2 = 4), d$enabler_dependency)
  e2 <- s[s$id == "E2", ]
  expect_equal(e2$start, 2026.5)                               # the half already done keeps the plan
  expect_equal(e2$end, 2027.25)                                # the other half in half the time
  expect_equal(e2$cost_factor, 1.5)                            # scalability 1: the remaining half costs double
  cp <- cost_parts(d$enabler, cfg, 2026:2027, s)
  expect_equal(unname(cp$capex["E2", ]), c(1, 2))              # 2026 spend unchanged
})

test_that("an enabler that ends before its prerequisites does not let its dependents start", {
  t <- tiny_tables()
  t$enabler <- rbind(t$enabler, transform(t$enabler[t$enabler$id == "E2", ], id = "E5", name = "e5",
                                          start_q = "2027Q3", end_q = "2027Q4"))
  t$enabler_dependency <- rbind(t$enabler_dependency, data.frame(enabler_id = "E5", requires_id = "E2"))
  d <- prepare_data(t)
  r <- c(E2 = 16); attr(r, "asap") <- "E5"
  s <- schedule(d$enabler, tiny_cfg(), r, d$enabler_dependency)
  expect_equal(s$end[s$id == "E2"], 2026.75)                   # E2 is done, but E1 only goes live in 2027.0
  expect_equal(s$start[s$id == "E5"], 2027)
})

test_that("acceleration curve: cost per quarter earlier, up to the first date out of reach", {
  d <- tiny_data(); g <- build_graph(d)
  cv <- acceleration_curve(d, g, tiny_cfg(), r_max = 5)
  st <- cv$steps
  expect_equal(st$k, seq(0, nrow(st) - 1))
  expect_equal(st$extra[1], 0)
  expect_equal(cumsum(st$marginal), st$extra, tolerance = 1e-9)
  expect_true(all(st$ready[-1] <= st$target[-1] + 1e-9))       # every step meets its date
  expect_false(is.null(cv$limit))                              # E1 is rigid: there is a limit
  expect_gt(cv$limit$best, cv$limit$target)
  one <- acceleration_curve(d, g, tiny_cfg(), processes = "P1", r_max = 5)
  expect_lte(one$n_milestones, cv$n_milestones)                # follows the scope
  p <- accel_payload(cv)
  expect_equal(p$n, cv$n_milestones)
})

test_that("compression limit, mobilisation lag and partner rates for the extra people", {
  d <- tiny_data(); e <- d$enabler; dep <- d$enabler_dependency
  sch <- function(...) { s <- schedule(e, tiny_cfg(...), c(E1 = 1, E2 = 4, E3 = 1, E4 = 1), dep); s[s$id == "E2", ] }
  expect_equal(sch()$duration, 0.5)                                    # 4x people at s = 1: half the time
  s <- sch(max_compression = 0.25)
  expect_equal(s$duration, 0.75)                                       # no more than 25% shorter
  expect_equal(s$resources, 1 / 0.75^2)                                # only the people that help are paid
  s <- sch(max_compression = 0.25, mobilisation_years = 0.75)          # extra people from 2026.75; E2 starts 2026.5
  expect_equal(s$duration, 0.25 + 0.75 * 0.75)
  expect_equal(s$split, 2026.75)
  # extra people are partners at the premium; the team itself costs the same per year
  cfg <- tiny_cfg(partner_premium = 0.5, fte_cost = 1000)
  r <- c(E1 = 1, E2 = 2, E3 = 1, E4 = 1)
  s2 <- schedule(e, cfg, r, dep); s1 <- schedule(e, cfg, NULL, dep)
  c2 <- cost_parts(e, cfg, 2026:2028, s2); c1 <- cost_parts(e, cfg, 2026:2028, s1)
  i <- e$id == "E2"; dur <- s2$duration[i]
  expect_equal(sum(c2$people_internal["E2", ]), e$fte_internal[i] * dur)
  team <- e$fte_internal[i] + e$fte_partner[i]
  expect_equal(sum(c2$people_partner["E2", ]), e$fte_partner[i] * 1.5 * dur + team * 1.5 * dur)
  expect_gt(sum(c2$people["E2", ]), sum(c1$people["E2", ]))
})
