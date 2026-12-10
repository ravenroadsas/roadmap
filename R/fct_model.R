# Cost and value model v3. Pure functions: data + graph + config values +
# maturity targets in, yearly profiles out. All money in $M.
#
# Logic: each process has a target digital maturity (M1 manual .. M5
# adaptive). Milestones up to that level are in scope; the enablers they
# require (and their foundations) are the investment. As milestones become
# ready, the metrics they move climb their impact curve, and that impact is
# the value.

overlap <- function(a, b, y) pmax(0, pmin(b, y + 1) - pmax(a, y))

#' Join concepts onto enablers and derive their FTE
#'
#' Enablers are classified group > subgroup > concept > enabler. FTEs are
#' entered on the concept as an average over its build window (first start
#' to last go-live of its enablers) and spread over its enablers in
#' proportion to their build duration, so total effort is kept:
#' enabler FTE = concept FTE x window / sum of enabler durations.
#' Also marks metrics that carry a measure and types the maturity levels.
#' @param tables named list of tables (from the workbook or the database).
prepare_data <- function(tables) {
  e <- tables$enabler
  cpt <- tables$concept
  i <- match(e$concept_id, cpt$id)
  e$enabler_group <- cpt$enabler_group[i]
  e$subgroup <- ifelse(is.na(cpt$subgroup[i]), "", cpt$subgroup[i])
  e$concept <- cpt$name[i]
  s <- q_to_time(e$start_q)
  d <- pmax(q_to_time(e$end_q, end = TRUE) - s, 0.25)
  window <- tapply(s + d, e$concept_id, max) - tapply(s, e$concept_id, min)
  dsum <- tapply(d, e$concept_id, sum)
  k <- as.vector((window / dsum)[e$concept_id])
  z <- function(x) ifelse(is.na(x), 0, x)
  e$fte_internal <- unname(z(cpt$fte_internal[i]) * k)
  e$fte_sme <- unname(z(if (is.null(cpt$fte_sme)) rep(0, nrow(cpt)) else cpt$fte_sme)[i] * k)
  e$fte_partner <- unname(z(cpt$fte_partner[i]) * k)
  grp_order <- c("people", "digital", "data", "infra")
  e <- e[order(match(e$enabler_group, grp_order), e$concept, e$start_q, e$id), ]
  rownames(e) <- NULL
  tables$enabler <- e
  if (is.null(tables$curve) || !nrow(tables$curve)) tables$curve <- DEFAULT_CURVES
  mt <- tables$metric
  mt$measured <- !is.na(mt$baseline) & !is.na(mt$target)
  tables$metric <- mt
  for (k in c("current_level", "target_level")) tables$process[[k]] <- as.integer(tables$process[[k]])
  sl <- if (is.null(tables$process$start_level)) NA_integer_ else suppressWarnings(as.integer(tables$process$start_level))
  tables$process$start_level <- ifelse(is.na(sl), tables$process$current_level, sl)
  if (is.null(tables$metric$value_past_musd)) tables$metric$value_past_musd <- NA_real_
  tables$metric$value_past_musd <- suppressWarnings(as.numeric(tables$metric$value_past_musd))
  tables$milestone$level <- as.integer(tables$milestone$level)
  tables$enabler$level <- as.integer(tables$enabler$level)
  tables
}

#' Scenario schedule for each enabler
#'
#' The scenario lever `resource_multiplier` (r, 1 = plan) adds resources
#' to every enabler. Each enabler's `scalability` (s) sets its time-cost law:
#' shortening it to a share c of its duration multiplies the cost of the
#' shortened part by c^(-1/s), which takes r = c^(-(1+s)/s) times the people:
#'
#'   duration = plan duration x r^(-s/(1+s)),  cost = plan cost x c^(-1/s)
#'
#' * s = 1: linear. Half the time costs double.
#' * s > 1: better than linear: half the time costs less than double.
#' * 0 < s < 1: more than linear: half the time costs x4 at s = 0.5 and
#'   x5.7 at s = 0.4.
#' * s = 0: rigid. Extra resources would not shorten it, so none are
#'   added and the enabler keeps its plan dates and cost.
#'
#' Total build effort (people and capex) scales by r x duration / plan duration
#' = r^(1 - s). The same spend is squeezed into fewer quarters, so yearly
#' expenditure rises (see cost_profile()). Durations never go below one
#' quarter, and an enabler that ends before it starts counts as one quarter long.
#'
#' Start dates follow the prerequisites (schedule_starts()): when one goes
#' live earlier, the enablers that need it start earlier too, so the
#' milestones they serve move with them. Enablers that go live before the
#' valuation date are history and never change.
#' @param dep enabler_dependency table (NULL: starts as planned).
#' @param resources optional named vector of per-enabler resource
#'   multipliers (from solve_target()); overrides `resource_multiplier`.
schedule <- function(enabler, cfg, resources = NULL, dep = NULL, light = FALSE) {
  s_plan <- q_to_time(enabler$start_q)
  f_plan <- q_to_time(enabler$end_q, end = TRUE)
  d_plan <- pmax(f_plan - s_plan, 0.25)
  sc <- enabler$scalability
  if (is.null(sc)) sc <- rep(0, nrow(enabler))
  sc <- pmin(pmax(ifelse(is.na(sc), 0, sc), 0), 2)
  if (is.null(resources)) {
    r <- rep(max(1, cfg$resource_multiplier %||% 1), nrow(enabler))
  } else {
    r <- pmax(1, ifelse(is.na(resources[enabler$id]), 1, resources[enabler$id]))
  }
  r_e <- ifelse(sc > 0, r, 1)                         # no resources wasted on rigid enablers
  vy <- cfg$valuation_year
  has_vy <- !is.null(vy) && !is.na(vy)
  frozen <- if (has_vy) f_plan <= vy + 1e-9 else rep(FALSE, nrow(enabler))  # history: never changes
  r_e[frozen] <- 1
  now <- if (has_vy) vy else min(s_plan)
  # under way at the valuation date: the part already done keeps the plan;
  # resources only shorten what is left
  done <- ifelse(!frozen & s_plan < now & f_plan > now, now - s_plan, 0)
  rest <- d_plan - done
  # extra resources only arrive after the mobilisation lag; until then the
  # enabler runs at plan pace. No enabler gets more than max_compression
  # shorter than its plan (the 'impossible zone' of schedule compression).
  mob <- now + (cfg$mobilisation_years %||% 0.25)
  cmax <- min(max(cfg$max_compression %||% 0.25, 0), 0.9)
  # time-cost law: shortening to a share c of the duration multiplies the cost
  # of that part by c^(-1/s) (half the time: x4 at s = 0.5, x2 only when
  # linear, s = 1). It takes r = c^(-(1+s)/s) times the people, so r people
  # give a duration share r^(-s/(1+s)).
  ex <- sc / (1 + sc)
  kf <- pmax(r_e^(-ex), 1 - cmax)                   # compression of the accelerated part
  acc <- r_e > 1 + 1e-9
  # duration once extra people are there from the start (no wait for mobilisation)
  d_fast <- done + ifelse(acc, pmax(rest * kf, pmin(rest, 0.25)), rest)
  lag <- list(acc = acc, mob = mob, done = done, rest = rest, k = kf)
  s <- schedule_starts(enabler$id, s_plan, f_plan, d_fast, dep, attr(resources, "asap"),
                       now = now, frozen = frozen, lag = lag)
  pre <- ifelse(acc, pmin(rest, pmax(0, mob - (s + done))), rest)
  rem <- rest - pre
  d2 <- ifelse(acc, pmax(rem * kf, pmin(rem, 0.25)), 0)
  d <- done + pre + d2
  # the rate actually used: compression floored by max_compression needs fewer people
  r_eff <- ifelse(sc > 0 & d2 > 1e-9 & rest - pre > 1e-9, pmin(r_e, (d2 / (rest - pre))^(-1 / pmax(ex, 1e-9))), 1)
  r_e <- ifelse(r_e > 1 + 1e-9, pmax(1, r_eff), r_e)
  if (light) return(list(id = enabler$id, start = s, end = s + d))   # solver: dates only
  data.frame(id = enabler$id, start = s, start_plan = s_plan, shift = s_plan - s,
             split = s + done + pre,                # plan intensity before, x resources after
             end_plan = f_plan, end = s + d,
             duration_plan = d_plan, duration = d, scalability = sc,
             resources = r_e, compression = 1 - d / d_plan,
             people_factor = r_e, cost_factor = (done + pre + r_e * d2) / d_plan,
             stringsAsFactors = FALSE)
}

#' Start dates once prerequisites move
#'
#' An enabler that has not started yet (plan start at or after `now`) starts
#' earlier when its prerequisites go live earlier, by the same amount: the
#' gap (or overlap) of the plan is kept. Enablers listed in `asap` start as
#' soon as their prerequisites are live (or at `now` if they have none). No
#' enabler starts later than planned, or before `now`.
schedule_starts <- function(ids, s_plan, f_plan, d, dep, asap = NULL, now, frozen, lag = NULL) {
  s <- s_plan
  # duration of enabler i starting at st: accelerated enablers run at plan
  # pace until the extra people arrive (lag$mob)
  dur <- if (is.null(lag)) function(i, st) d[i] else function(i, st) {
    if (!lag$acc[i] || st + lag$done[i] >= lag$mob) return(d[i])
    pre <- min(lag$rest[i], lag$mob - st - lag$done[i]); rem <- lag$rest[i] - pre
    lag$done[i] + pre + max(rem * lag$k[i], min(rem, 0.25))
  }
  asap <- ids %in% asap
  dep <- if (is.null(dep)) NULL else dep[dep$enabler_id %in% ids & dep$requires_id %in% ids, ]
  if ((is.null(dep) || !nrow(dep)) && !any(asap)) return(s)   # starts as planned
  n <- length(ids)
  pre <- if (is.null(dep) || !nrow(dep)) rep(list(integer(0)), n) else
    unname(split(match(dep$requires_id, ids), factor(dep$enabler_id, levels = ids)))
  ord <- topo_order(pre)
  # live: when an enabler and everything it needs are done (an enabler that
  # finishes before its prerequisites does not let its dependents start)
  live_plan <- f_plan
  for (i in ord) if (length(pre[[i]])) live_plan[i] <- max(f_plan[i], live_plan[pre[[i]]])
  movable <- !frozen & s_plan >= now - 1e-9
  live <- numeric(n)
  for (i in ord) {                                    # prerequisites first: one pass
    p <- pre[[i]]
    if (movable[i]) {
      cand <- s_plan[i]
      if (length(p)) {
        pe <- max(live[p])
        cand <- s_plan[i] - max(0, max(live_plan[p]) - pe)   # keep the plan gap
      }
      if (asap[i]) cand <- min(cand, if (length(p)) pe else now)
      s[i] <- max(cand, now)
    }
    e_i <- s[i] + dur(i, s[i])
    live[i] <- if (length(p)) max(e_i, live[p]) else e_i
  }
  s
}

#' Order nodes so that each comes after all its prerequisites (Kahn)
#' @param pre list: for each node, the indices of its prerequisites.
topo_order <- function(pre) {
  n <- length(pre)
  indeg <- lengths(pre)
  nxt <- vector("list", n)
  for (i in seq_len(n)) for (p in pre[[i]]) nxt[[p]] <- c(nxt[[p]], i)
  out <- integer(0); q <- which(indeg == 0)
  while (length(q)) {
    i <- q[1]; q <- q[-1]; out <- c(out, i)
    for (j in nxt[[i]]) { indeg[j] <- indeg[j] - 1; if (indeg[j] == 0) q <- c(q, j) }
  }
  if (length(out) < n) out <- c(out, setdiff(seq_len(n), out))   # cycles: keep the rest in input order
  out
}

#' Yearly cost of each enabler, split by type (before scope)
#'
#' * capex: capex x effort factor, spread evenly over the scenario build
#' * people: concept FTE spread on the enabler x resource multiplier, during
#'   the build, in three parts: the internal dedicated team at the loaded FTE
#'   cost; part-time subject-matter experts (SMEs) at the loaded FTE cost x
#'   `sme_cost_factor` (1 = fully charged, 0 = absorbed by the business);
#'   partners at the FTE cost plus the partner premium. Extra people that
#'   accelerate an enabler (resources above 1) are partners: they cost the
#'   FTE cost plus the partner premium
#' * opex: from the scenario go-live to the horizon
#' Everything is multiplied by the cost multiplier lever.
#' @return list of matrices (enabler x year): capex, people (= people_internal
#'   + people_sme + people_partner), opex, and the three people parts.
cost_parts <- function(enabler, cfg, years, sched = schedule(enabler, cfg)) {
  s <- sched$start
  f <- sched$end
  m <- cfg$cost_multiplier %||% 1
  horizon <- max(years) + 1
  rate <- function(fte, k) fte * cfg$fte_cost * k / 1000 * m
  sme <- if (is.null(enabler$fte_sme)) rep(0, nrow(enabler)) else enabler$fte_sme
  p_int <- rate(enabler$fte_internal, 1)
  p_sme <- rate(sme, cfg$sme_cost_factor %||% 1)
  p_par <- rate(enabler$fte_partner, 1 + cfg$partner_premium)
  capex <- enabler$capex_musd * m / sched$duration_plan      # per year at plan intensity
  a <- if (is.null(sched$split)) s else sched$split
  r <- sched$people_factor
  # the team works at plan intensity for the whole build; the extra people
  # that accelerate it (r - 1 times the team, after the split) are partners,
  # hired at the partner premium. Capex follows the effort.
  build <- function(y) overlap(s, a, y) + r * overlap(a, f, y)
  base <- function(y) overlap(s, f, y)
  extra <- function(y) (r - 1) * overlap(a, f, y)
  p_extra <- rate(enabler$fte_internal + sme + enabler$fte_partner, 1 + cfg$partner_premium)
  mk <- function(f_year) {
    matrix(vapply(years, f_year, numeric(nrow(enabler))), nrow = nrow(enabler),
           dimnames = list(enabler$id, years))
  }
  out <- list(
    capex = mk(function(y) capex * build(y)),
    people_internal = mk(function(y) p_int * base(y)),
    people_sme = mk(function(y) p_sme * base(y)),
    people_partner = mk(function(y) p_par * base(y) + p_extra * extra(y)),
    opex = mk(function(y) enabler$opex_musd_yr * m * overlap(f, horizon, y))
  )
  out$people <- out$people_internal + out$people_sme + out$people_partner
  out[c("capex", "people", "opex", "people_internal", "people_sme", "people_partner")]
}

#' FTE working on enabler builds per year, by kind (enabler x year matrices)
#'
#' Average FTE over each year: concept FTE spread on the enabler x the
#' scenario resource multiplier, during the scenario build.
#' @param factor optional per-enabler scope factor (0 = not needed).
fte_parts <- function(enabler, years, sched, factor = NULL) {
  a <- if (is.null(sched$split)) sched$start else sched$split
  mk <- function(f_year) matrix(vapply(years, f_year, numeric(nrow(enabler))), nrow = nrow(enabler),
                                dimnames = list(enabler$id, years))
  b <- mk(function(y) overlap(sched$start, sched$end, y))
  x <- mk(function(y) (sched$people_factor - 1) * overlap(a, sched$end, y))   # extra people: partners
  f <- if (is.null(factor)) 1 else factor[enabler$id]
  sme <- if (is.null(enabler$fte_sme)) rep(0, nrow(enabler)) else enabler$fte_sme
  list(internal = b * enabler$fte_internal * f, sme = b * sme * f,
       partner = (b * enabler$fte_partner + x * (enabler$fte_internal + sme + enabler$fte_partner)) * f)
}

#' Milestone ready date: latest go-live across its required enablers and their prerequisites
milestone_ready <- function(graph, sched) {
  end_t <- stats::setNames(sched$end, sched$id)
  vapply(graph$chains, function(ch) max(end_t[c(ch$direct, ch$foundation)]), numeric(1))
}

#' Factor applied to a metric's value from its driver parameter
driver_factor <- function(driver, cfg, base) {
  vapply(driver, function(d) {
    if (is.na(d) || d == "none" || is.null(cfg[[d]])) 1 else cfg[[d]] / base[[d]]
  }, numeric(1), USE.NAMES = FALSE)
}

#' Effective maturity targets
#'
#' Starts from the base targets in the process sheet, applies the scenario
#' targets, and keeps each between the current level and M5. Processes left
#' out of the scope stay at their current level (not transformed).
#' @param targets optional named vector of levels (1..5) by process id.
#' @param scope optional process ids in scope.
effective_targets <- function(data, targets = NULL, scope = NULL) {
  p <- data$process
  t <- stats::setNames(p$target_level, p$id)
  if (!is.null(targets)) {
    k <- intersect(names(targets), p$id)
    t[k] <- as.integer(targets[k])
  }
  cur <- stats::setNames(p$current_level, p$id)
  t <- pmin(pmax(t, cur), 5L)
  if (!is.null(scope)) t[!names(t) %in% scope] <- cur[!names(t) %in% scope]
  t
}

#' Milestones in scope: level at or below their process's target
milestones_in_scope <- function(data, targets) {
  ms <- data$milestone
  stats::setNames(ms$level <= targets[ms$process_id], ms$id)
}

#' When each process reaches each level of its path
#'
#' A process reaches level L when all its milestones above its current
#' level and up to L are ready. A level with no milestone of its own is
#' reached with the next level up that has one (or the one below, at the top).
#' @return data frame process_id, level, t (NA = reached from the start).
process_path <- function(data, ready, targets) {
  p <- data$process
  ms <- data$milestone
  do.call(rbind, lapply(seq_len(nrow(p)), function(i) {
    cur <- p$current_level[i]
    tgt <- targets[[p$id[i]]]
    if (tgt <= cur) return(NULL)
    lv <- (cur + 1):tgt
    own <- vapply(lv, function(l) any(ms$process_id == p$id[i] & ms$level == l), TRUE)
    raw <- vapply(lv, function(l) {
      k <- ms$id[ms$process_id == p$id[i] & ms$level > cur & ms$level <= l]
      if (length(k)) max(ready[k]) else NA_real_
    }, numeric(1))
    # a level with no milestone of its own is reached with the next level that has one
    t <- vapply(seq_along(lv), function(j) {
      nxt <- which(own & seq_along(lv) >= j)
      if (length(nxt)) raw[nxt[1]] else raw[j]
    }, numeric(1))
    data.frame(process_id = p$id[i], level = lv, t = t, stringsAsFactors = FALSE)
  }))
}

#' When each process reached each level of its history (start level to current)
#'
#' Same rule as process_path(): a level is reached when all the process's
#' milestones above the start level and up to it are ready; a level with no
#' milestone of its own is reached with the next one that has one.
#' @return data frame process_id, level, t (NA = no milestone records it).
history_path <- function(data, ready) {
  p <- data$process
  ms <- data$milestone
  s0 <- if (is.null(p$start_level)) p$current_level else p$start_level
  do.call(rbind, lapply(seq_len(nrow(p)), function(i) {
    if (s0[i] >= p$current_level[i]) return(NULL)
    lv <- (s0[i] + 1):p$current_level[i]
    own <- vapply(lv, function(l) any(ms$process_id == p$id[i] & ms$level == l), TRUE)
    raw <- vapply(lv, function(l) {
      k <- ms$id[ms$process_id == p$id[i] & ms$level > s0[i] & ms$level <= l]
      if (length(k)) max(ready[k]) else NA_real_
    }, numeric(1))
    t <- vapply(seq_along(lv), function(j) {
      nxt <- which(own & seq_along(lv) >= j)
      if (length(nxt)) raw[nxt[1]] else raw[j]
    }, numeric(1))
    data.frame(process_id = p$id[i], level = lv, t = t, stringsAsFactors = FALSE)
  }))
}

#' Steps of each metric up its impact curve
#'
#' A metric climbs through the levels of the milestones linked to it (in
#' scope, i.e. within their own process's target). It reaches level L when
#' every linked milestone up to L is ready. Each step adds
#' (curve(L) - curve(previous)) / (curve(M5) - curve(current)) of the
#' metric's value, so a process at M5 gets 100% and staying at the current
#' level gets 0%.
#'
#' With `since` (figures since the start of the history), the steps from the
#' process's start level up to its current level are added too (past = TRUE).
#' They are valued at the same $ per point of the curve, or share
#' value_past_musd in proportion to the curve when it is given.
#' @return list by metric of data frames (level, t, delta, amount, past):
#'   delta = share of value_musd (the forward impact); amount = $M / yr at
#'   full adoption, before realisation and driver.
metric_steps <- function(data, graph, ready, in_scope, since = FALSE) {
  mt <- data$metric
  ms <- data$milestone
  p <- data$process
  cur_of <- stats::setNames(p$current_level, p$id)
  start_of <- stats::setNames(if (is.null(p$start_level)) p$current_level else p$start_level, p$id)
  vpast <- if (is.null(mt$value_past_musd)) rep(NA_real_, nrow(mt)) else mt$value_past_musd
  none <- data.frame(level = integer(0), t = numeric(0), delta = numeric(0), amount = numeric(0), past = logical(0))
  out <- lapply(seq_len(nrow(mt)), function(i) {
    cur <- cur_of[[mt$process_id[i]]]
    s0 <- if (since) min(start_of[[mt$process_id[i]]], cur) else cur
    vm <- ifelse(is.na(mt$value_musd[i]), 0, mt$value_musd[i])
    cv <- graph$curves[mt$curve_id[i], ]
    span <- cv[5] - cv[cur]
    k <- graph$metric_ms[[mt$id[i]]]
    k <- k[in_scope[k]]
    lv <- ms$level[match(k, ms$id)]
    steps <- sort(unique(lv[lv > s0]))
    if (!length(steps)) return(none)
    t <- vapply(steps, function(l) max(ready[k[lv <= l]]), numeric(1))
    prev <- c(s0, utils::head(steps, -1))
    past <- steps <= cur
    rise <- unname(cv[steps] - cv[prev])
    delta <- if (span > 1e-9) rise / span else rep(0, length(steps))
    amount <- vm * delta
    if (any(past) && !is.na(vpast[i])) {
      pr <- rise[past]
      amount[past] <- vpast[i] * (if (sum(pr) > 1e-9) pr / sum(pr) else rep(1 / length(pr), length(pr)))
    }
    if (span <= 1e-9 && !any(past)) return(none)
    delta[past] <- if (vm > 0) amount[past] / vm else 0
    data.frame(level = steps, t = t, delta = delta, amount = amount, past = past)
  })
  stats::setNames(out, mt$id)
}

#' Yearly value of each metric
#'
#' Full value = value_musd x realisation x driver factor (from current
#' level to M5); each step carries its share of it (and history steps, with
#' `since`, their own amount). Each step up the curve ramps linearly to its share of the
#' full value over the adoption time, from the date the step is reached.
#' Evaluated quarterly, averaged per year.
#' @return matrix metric x year, with attributes run_rate and impact.
value_profile <- function(metric, steps, cfg, base, years) {
  fac <- cfg$realization * driver_factor(metric$value_driver, cfg, base)
  a <- max(cfg$adoption_years, 1e-6)
  q <- as.vector(outer((0:3 + 0.5) / 4, years, "+"))
  out <- t(vapply(seq_len(nrow(metric)), function(i) {
    st <- steps[[metric$id[i]]]
    if (!nrow(st)) return(numeric(length(years)))
    am <- if (is.null(st$amount)) st$delta * ifelse(is.na(metric$value_musd[i]), 0, metric$value_musd[i]) else st$amount
    ramp <- Reduce(`+`, lapply(seq_len(nrow(st)), function(j) am[j] * pmin(1, pmax(0, (q - st$t[j]) / a))))
    fac[i] * colMeans(matrix(ramp, nrow = 4))
  }, numeric(length(years))))
  out <- matrix(out, nrow = nrow(metric), dimnames = list(metric$id, years))
  impact <- vapply(metric$id, function(k) { st <- steps[[k]]; sum(st$delta[!(if (is.null(st$past)) FALSE else st$past)]) }, 0)
  run <- vapply(seq_len(nrow(metric)), function(i) {
    st <- steps[[metric$id[i]]]
    if (!nrow(st)) return(0)
    fac[i] * sum(if (is.null(st$amount)) st$delta * ifelse(is.na(metric$value_musd[i]), 0, metric$value_musd[i]) else st$amount)
  }, 0)
  attr(out, "run_rate") <- stats::setNames(run, metric$id)
  attr(out, "impact") <- impact
  out
}

#' Which enablers the in-scope milestones need, at what cost factor
#'
#' An enabler is needed if an in-scope milestone requires it (directly or
#' as a prerequisite). n counts the processes it serves that need it.
#' * process_exponent p given: the input cost is the cost for the processes
#'   that need it at the base targets (ref); the scenario pays (n / ref)^p.
#'   p = 0 fixed, 1 proportional, > 1 each extra process costs more, < 1
#'   upfront investment. When no process needs it at the base targets, ref
#'   is every process it serves (N).
#' * otherwise, cost_basis "fixed": full cost; "per_process":
#'   (n / N)^scalability, where N counts every process with a milestone that
#'   needs it (at any level).
#' @return list(factor, n, N, ref) named by enabler.
scope_factors <- function(data, graph, in_scope) {
  ids <- graph$ids
  ms <- data$milestone
  base_in <- milestones_in_scope(data, effective_targets(data))
  chain_of <- lapply(graph$chains, function(ch) c(ch$direct, ch$foundation))
  serves <- lapply(stats::setNames(ids, ids), function(e) {
    k <- names(Filter(function(ch) e %in% ch, chain_of))
    list(all = unique(ms$process_id[ms$id %in% k]), on = unique(ms$process_id[ms$id %in% k & in_scope[ms$id]]),
         base = unique(ms$process_id[ms$id %in% k & base_in[ms$id]]))
  })
  N <- vapply(serves, function(x) length(x$all), 1L)
  n <- vapply(serves, function(x) length(x$on), 1L)
  ref <- vapply(serves, function(x) length(x$base), 1L)
  ref <- ifelse(ref > 0, ref, N)
  e <- data$enabler[match(ids, data$enabler$id), ]
  f <- process_factor(n, N, ref, e)
  list(factor = stats::setNames(f, ids), n = stats::setNames(n, ids), N = stats::setNames(N, ids),
       ref = stats::setNames(ref, ids))
}

#' Cost factor of enablers given the processes that need them (vectorised)
#' @param n processes needing it; N processes served; ref processes needing it
#'   at the base targets; e enabler rows (or one row, recycled).
process_factor <- function(n, N, ref, e) {
  p <- suppressWarnings(as.numeric(e$process_exponent %||% NA_real_))
  p <- pmax(p, 0)
  sc <- pmin(pmax(ifelse(is.na(e$scalability), 0, e$scalability), 0), 2)
  per <- e$cost_basis == "per_process"
  if (length(p) == 1 && length(n) > 1) { p <- rep(p, length(n)); sc <- rep(sc, length(n)); per <- rep(per, length(n)) }
  old <- ifelse(per & N > 0, (n / pmax(N, 1))^sc, 1)
  new <- (n / pmax(ref, 1))^ifelse(is.na(p), 0, p)
  ifelse(n == 0, 0, ifelse(is.na(p), old, new))
}

#' Years, valuation date and discount factors
#'
#' Two bases (cfg$since):
#' * point forward (default): only cash flows from the valuation date
#'   (cfg$valuation_year, 1 January) count. Costs already incurred are sunk;
#'   running costs (opex) of systems built before keep counting, so the
#'   yearly cost matches the budget. Value already reached is the baseline.
#' * since the start of the history: every cash flow from the first enabler's
#'   start, and the value of the steps already taken (start level to today).
#' In both, NPV is in money of the valuation date: later years are
#' discounted, earlier ones compounded at the same rate.
#' Without valuation_year it is the first enabler's start year.
model_years <- function(data, cfg) {
  first <- floor(min(q_to_time(data$enabler$start_q)))
  vy <- cfg$valuation_year
  vy <- if (is.null(vy) || is.na(vy)) first else as.integer(vy)
  since <- isTRUE(as.logical(cfg$since %||% FALSE))
  start <- if (since) min(first, vy) else vy
  years <- seq(start, cfg$horizon_end)
  list(years = years, start = start, valuation_year = vy, first = first, since = since,
       discount = 1 / (1 + cfg$discount_rate)^(years - vy))
}

#' Run the full model for one scenario
#' @param cfg named list of parameter values (scenario).
#' @param base named list of base-case values (for driver factors).
#' @param resources optional per-enabler resource multipliers (solve_target()).
#' @param targets optional maturity targets by process (base targets otherwise).
#' @param scope optional process ids in scope; the others stay at their current level.
run_model <- function(data, graph, cfg, base = cfg, resources = NULL, targets = NULL, scope = NULL) {
  my <- model_years(data, cfg)
  start <- my$start
  years <- my$years
  tg <- effective_targets(data, targets, scope)
  sched <- schedule(data$enabler, cfg, resources, data$enabler_dependency)
  ready <- milestone_ready(graph, sched)
  ins <- milestones_in_scope(data, tg)
  parts <- cost_parts(data$enabler, cfg, years, sched)
  full_cost <- parts$capex + parts$people + parts$opex
  sf <- scope_factors(data, graph, ins)
  steps <- metric_steps(data, graph, ready, ins, my$since)
  value <- value_profile(data$metric, steps, cfg, base, years)
  end <- stats::setNames(sched$end, sched$id)
  # cost shared among the in-scope milestones only
  fl <- graph$flow[, ins, drop = FALSE]
  alloc <- fl / ifelse(rowSums(fl) > 0, rowSums(fl), 1)
  list(
    cfg = cfg, years = years, start = start, valuation_year = my$valuation_year, since = my$since,
    history_start = my$first, resources = resources, scope = scope,
    targets = tg, in_scope = ins, schedule = sched, ready = ready,
    path = process_path(data, ready, tg), steps = steps,
    issues = date_issues(data, end),
    late = milestone_issues(data, graph, ready, end, names(ins)[ins]),
    cost_parts = parts, full_cost = full_cost,
    cost = full_cost * sf$factor[rownames(full_cost)],
    fte = fte_parts(data$enabler, years, sched, sf$factor),
    scope_factor = sf$factor, scope_n = sf$n, scope_N = sf$N, scope_ref = sf$ref, alloc = alloc,
    value = value, run_rate = attr(value, "run_rate"), impact = attr(value, "impact"),
    metric_level = vapply(data$metric$id, function(k) {
      st <- steps[[k]]
      if (nrow(st)) max(st$level) else data$process$current_level[match(data$metric$process_id[data$metric$id == k], data$process$id)]
    }, 0L),
    discount = my$discount,
    graph = graph
  )
}

#' Headline figures
#'
#' Value: every metric at the impact its milestones reach. Cost: the
#' enablers the in-scope milestones need.
portfolio <- function(model) {
  value <- colSums(model$value)
  cost <- colSums(model$cost)
  net <- value - cost
  cum <- cumsum(net)
  pay <- which(cum >= 0)
  ids <- names(model$in_scope)[model$in_scope]
  list(
    years = model$years, value = unname(value), cost = unname(cost),
    net = unname(net), cum_net = unname(cum),
    cum_disc = unname(cumsum(net * model$discount)),     # ends at the NPV
    npv = sum(net * model$discount),
    total_value = sum(value), total_cost = sum(cost),
    roi = if (sum(cost) > 0) (sum(value) - sum(cost)) / sum(cost) else NA_real_,
    payback = if (length(pay)) model$years[pay[1]] else NA_integer_,
    run_rate = sum(model$run_rate),
    milestones = ids, enablers = names(which(model$scope_factor > 0)),
    last_ready = if (length(ids)) max(model$ready[ids]) else NA_real_
  )
}

#' Cost attributed to milestones (in scope)
#'
#' Each needed enabler's cost is split across the in-scope milestones that
#' require it by weight; foundations pass theirs on through their dependents.
attributed_cost <- function(model, milestone_ids) {
  ids <- intersect(milestone_ids, colnames(model$alloc))
  tot <- rowSums(model$cost)
  share <- rowSums(model$alloc[, ids, drop = FALSE])
  by <- tot * share
  list(cost = sum(by), by_enabler = by,
       yearly = colSums(model$cost * share))
}

#' Value, cost and NPV of a process: its metrics and its in-scope milestones
process_figures <- function(data, model, pid) {
  k <- metrics_of_process(data, pid)
  m <- milestones_of_process(data, pid)
  a <- attributed_cost(model, m)
  v <- colSums(model$value[k, , drop = FALSE])
  list(value = sum(v), run_rate = sum(model$run_rate[k]), cost = a$cost,
       npv = sum((v - a$yearly) * model$discount))
}

#' Bring milestones forward to meet dates
#'
#' Deadlines per scope:
#' * "due": every milestone in scope by its own due date (end of its due month).
#' * "date": every milestone in scope by a common `target` date.
#' Milestones in scope follow the maturity `targets` (base targets when NULL).
#'
#' For each milestone that would be late, earliest deadline first:
#' 1. only with `free_moves` (config, default off): its enablers that have
#'    not started yet start as soon as their prerequisites are live (not
#'    before the valuation date), at no extra cost. Off, the plan's start
#'    dates are taken to reflect capacity: enablers only start earlier when
#'    their prerequisites finish earlier (schedule_starts());
#' 2. if that is not enough, its enablers are shortened with more resources,
#'    all by the same share of their plan duration (duration = plan x r^(-s/(1+s)), see schedule()),
#'    the least that meets the deadline. Each enabler can be shortened down
#'    to r_max resources or one quarter; rigid ones (scalability 0) not at all.
#' Dependents follow their prerequisites (schedule_starts()), so shortening
#' or moving an enabler moves everything after it. Choices only ever bring
#' dates forward, so a later milestone never undoes an earlier one.
#'
#' Milestones that still miss the date are listed with their critical path:
#' the chain of enablers that sets the date, each with why it cannot go faster.
#' @return list(resources (with attribute "asap": enablers started as soon as
#'   possible), blockers (milestone_id, enabler_id, reason), missed
#'   (milestone_id, ready, deadline), feasible, target, scope).
#' @param processes optional processes in scope (others stay at today's level).
solve_target <- function(data, graph, cfg, target = NA_real_,
                         scope = c("due", "date"), r_max = 5, targets = NULL, processes = NULL) {
  scope <- match.arg(scope)
  e <- data$enabler
  dep <- data$enabler_dependency
  ids <- e$id
  n <- length(ids)
  cfg1 <- utils::modifyList(cfg, list(resource_multiplier = 1))
  plan <- schedule(e, cfg1, NULL, dep)
  sc <- plan$scalability
  vy <- cfg$valuation_year
  now <- if (!is.null(vy) && !is.na(vy)) vy else min(plan$start_plan)
  frozen <- plan$end_plan <= now + 1e-9 & !is.null(vy)
  movable <- !frozen & plan$start_plan >= now - 1e-9
  rest <- plan$end_plan - pmax(plan$start_plan, now)                 # what is left to build
  floor_k <- ifelse(rest > 0, pmin(rest, 0.25) / pmax(rest, 1e-9), 1)
  cmax <- min(max(cfg$max_compression %||% 0.25, 0), 0.9)
  ex <- sc / (1 + sc)                                                # time-cost law, see schedule()
  free_moves <- isTRUE(as.logical(cfg$free_moves %||% FALSE))       # close plan gaps at no cost?
  k_min <- ifelse(sc > 0 & !frozen, pmax(r_max^(-ex), 1 - cmax, floor_k), 1)   # the shortest each can be
  k_req <- rep(1, n); asap <- rep(FALSE, n)
  res_of <- function(k) {
    r <- stats::setNames(ifelse(k < 1 - 1e-9 & sc > 0, k^(-1 / pmax(ex, 1e-9)), 1), ids)
    r
  }
  sched_of <- function(k, a) { r <- res_of(k); attr(r, "asap") <- ids[a]; schedule(e, cfg1, r, dep, light = TRUE) }
  ins <- milestones_in_scope(data, effective_targets(data, targets, processes))
  r <- data$milestone[ins[data$milestone$id], ]
  deadline <- if (scope == "due") due_to_time(r$due) else rep(target, nrow(r))
  # an enabler is only really live once its prerequisites are: count them in,
  # so the solver never shortens an enabler to finish before what it needs
  chain <- lapply(r$id, function(m) {
    en <- unique(c(graph$chains[[m]]$direct, graph$chains[[m]]$foundation))
    match(unique(c(en, ancestors(en, graph$prereq))), ids)
  })
  ready_of <- function(sch, j) max(sch$end[chain[[j]]])
  blockers <- list(); missed <- list()
  # the least each enabler of chain `ch` needs: give back resources one
  # enabler at a time, as long as milestone j stays ready by `goal`
  relax <- function(k, a, ch, j, goal, k0) {
    for (i in ch[order(-sc[ch])]) {
      if (k[i] >= k0[i] - 1e-9) next
      ok <- function(v) { kk <- k; kk[i] <- v; ready_of(sched_of(kk, a), j) <= goal + 1e-9 }
      if (ok(k0[i])) { k[i] <- k0[i]; next }
      lo <- k[i]; hi <- k0[i]
      for (it in 1:14) { mid <- (lo + hi) / 2; if (ok(mid)) lo <- mid else hi <- mid }
      k[i] <- lo
    }
    k
  }
  for (j in order(deadline)) {
    D <- deadline[j]; ch <- chain[[j]]
    if (!length(ch) || ready_of(sched_of(k_req, asap), j) <= D + 1e-9) next
    a <- asap; if (free_moves) a[ch] <- a[ch] | movable[ch]       # 1. start as soon as possible (if allowed)
    kk <- function(x) { k <- k_req; k[ch] <- pmin(k[ch], pmax(k_min[ch], x)); k }
    best <- ready_of(sched_of(kk(0), a), j)
    goal <- if (best <= D + 1e-9) D else best                    # the date, or the best it can do
    if (ready_of(sched_of(k_req, a), j) <= goal + 1e-9) { asap <- a; if (goal <= D + 1e-9) next }
    else {                                                       # 2. the least extra resources
      lo <- 0; hi <- 1
      for (it in 1:22) { mid <- (lo + hi) / 2; if (ready_of(sched_of(kk(mid), a), j) <= goal + 1e-9) lo <- mid else hi <- mid }
      k_req <- relax(kk(lo), a, ch, j, goal, k_req); asap <- a
      if (goal <= D + 1e-9) next
    }
    sch <- sched_of(k_req, asap)
    missed[[length(missed) + 1]] <- data.frame(milestone_id = r$id[j], ready = ready_of(sch, j), deadline = D)
    # critical path: from the enabler that goes live last, back through the
    # prerequisite each one waits for
    c <- ch[which.max(sch$end[ch])]; path <- c
    repeat {
      p <- match(dep$requires_id[dep$enabler_id == ids[c]], ids)
      p <- p[!is.na(p)]
      if (!length(p) || sch$start[c] > max(sch$end[p]) + 1e-6) break
      c <- p[which.max(sch$end[p])]; path <- c(c, path)
    }
    why <- vapply(path, function(i) {
      if (frozen[i]) "history (already live)"
      else if (!movable[i] && sch$start[i] <= plan$start_plan[i] + 1e-9 && i == path[1]) sprintf("already under way (started before %s)", q_start(now))
      else if (sc[i] == 0) "rigid (scalability 0): more resources would not shorten it"
      else if (floor_k[i] >= k_min[i] - 1e-9 && floor_k[i] > r_max^(-ex[i])) "already as short as it can be (one quarter)"
      else if (1 - cmax > r_max^(-ex[i]) + 1e-9) sprintf("at the compression limit (%.0f%% shorter than plan)", 100 * cmax)
      else sprintf("at the resource limit (x%.0f)", r_max)
    }, "")
    first <- path[1]
    if (!frozen[first] && sch$start[first] <= max(now, plan$start_plan[first] * !movable[first]) + 1e-6)
      why[1] <- paste0(why[1], if (movable[first]) sprintf("; already starts at the earliest, %s", q_start(now)) else "")
    blockers[[length(blockers) + 1]] <- data.frame(milestone_id = r$id[j], enabler_id = ids[path], reason = why,
                                                   stringsAsFactors = FALSE)
  }
  res <- res_of(k_req)
  attr(res, "asap") <- ids[asap]
  bl <- if (length(blockers)) do.call(rbind, blockers) else
    data.frame(milestone_id = character(0), enabler_id = character(0), reason = character(0))
  mi <- if (length(missed)) do.call(rbind, missed) else data.frame(milestone_id = character(0), ready = numeric(0), deadline = numeric(0))
  list(resources = res, blockers = bl, missed = mi, feasible = !nrow(mi), target = target, scope = scope,
       n_milestones = nrow(r))
}
