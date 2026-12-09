# Scenario comparison: what the levers and acceleration change against the
# base case (same scope, base assumptions, plan resources).

#' Figures that move between base and scenario
#' @param model scenario run_model(); base_model the base case.
scenario_summary <- function(data, model, base_model) {
  p <- portfolio(model)
  b <- portfolio(base_model)
  sch <- model$schedule
  extra <- rowSums(model$cost) - rowSums(base_model$cost)
  acc <- sch[sch$resources > 1 + 1e-9 | sch$shift > 1e-6, ]
  list(
    p = p, b = b,
    late = nrow(model$late), late_base = nrow(base_model$late),
    late_dep = sum(model$issues$type == "prereq_ends_later"),
    accelerated = data.frame(
      id = acc$id, name = data$enabler$name[match(acc$id, data$enabler$id)],
      scalability = acc$scalability, resources = acc$resources,
      start_plan = acc$start_plan, start = acc$start,
      end_plan = acc$end_plan, end = acc$end, extra_cost = unname(extra[acc$id]),
      stringsAsFactors = FALSE)
  )
}

#' Maturity targets: figures by process, scenario vs base, and enablers in / out
maturity_summary <- function(data, model, base_model) {
  p <- data$process
  fig <- function(m) lapply(p$id, function(i) process_figures(data, m, i))
  a <- fig(model); b <- fig(base_model)
  g <- function(x, k) vapply(x, `[[`, 0, k)
  msn <- function(m) vapply(p$id, function(i) sum(m$in_scope[milestones_of_process(data, i)]), 0L)
  need <- function(m) names(m$scope_factor)[m$scope_factor > 0]
  list(
    by_process = data.frame(id = p$id, name = p$name, cur = p$current_level,
                            tgt = unname(model$targets[p$id]), base_tgt = unname(base_model$targets[p$id]),
                            ms = msn(model), ms_base = msn(base_model),
                            run = g(a, "run_rate"), run_base = g(b, "run_rate"),
                            cost = g(a, "cost"), cost_base = g(b, "cost"),
                            npv = g(a, "npv"), npv_base = g(b, "npv"), stringsAsFactors = FALSE),
    added = setdiff(need(model), need(base_model)),
    dropped = setdiff(need(base_model), need(model)))
}

#' What each quarter of acceleration costs
#'
#' Delivery date: when the last milestone in scope is ready in the plan
#' (scenario levers and maturity targets, plan resources). For 1, 2, ...
#' quarters earlier, solve_target() finds the cheapest way to have every
#' milestone in scope ready by then: start earlier first (free), then the
#' least extra resources. Stops at the first date out of reach.
#'
#' Additional investment = build cost (capex + people) against the plan;
#' earlier opex and the NPV change are reported alongside.
#' @return list(plan (delivery time), steps (data frame k, target, ready,
#'   extra, marginal, opex, npv, moved, sped), limit (first unreachable step:
#'   k, target, best, blockers), r_max).
acceleration_curve <- function(data, graph, cfg, base = cfg, targets = NULL, processes = NULL,
                               r_max = 5, max_q = 12) {
  cfg <- utils::modifyList(cfg, list(resource_multiplier = 1))
  run <- function(res) run_model(data, graph, cfg, base, res, targets, processes)
  build <- function(m) sum((m$cost_parts$capex + m$cost_parts$people) * m$scope_factor[rownames(m$cost_parts$capex)])
  opex <- function(m) sum(m$cost_parts$opex * m$scope_factor[rownames(m$cost_parts$opex)])
  m0 <- run(NULL); p0 <- portfolio(m0)
  ids <- p0$milestones
  empty <- list(plan = NA_real_, steps = data.frame(), limit = NULL, r_max = r_max, n_milestones = length(ids))
  if (!length(ids)) return(empty)
  d0 <- max(m0$ready[ids])
  q0 <- ceiling(d0 * 4 - 1e-9) / 4                              # end of the delivery quarter
  b0 <- build(m0); o0 <- opex(m0)
  steps <- list(data.frame(k = 0, target = q0, ready = d0, extra = 0, marginal = 0, opex = 0, npv = 0,
                           moved = 0L, sped = 0L))
  limit <- NULL
  for (k in seq_len(max_q)) {
    tg <- q0 - 0.25 * k
    sol <- solve_target(data, graph, cfg, tg, "date", r_max = r_max, targets = targets, processes = processes)
    if (!sol$feasible) {
      best <- max(sol$missed$ready)
      limit <- list(k = k, target = tg, best = best,
                    blockers = unique(data$enabler$name[match(sol$blockers$enabler_id, data$enabler$id)]))
      break
    }
    m <- run(sol$resources); p <- portfolio(m); s <- m$schedule
    x <- build(m) - b0
    steps[[length(steps) + 1]] <- data.frame(
      k = k, target = tg, ready = max(m$ready[ids]), extra = x, marginal = x - steps[[length(steps)]]$extra,
      opex = opex(m) - o0, npv = p$npv - p0$npv,
      moved = sum(s$shift > 1e-6 & m$scope_factor[s$id] > 0), sped = sum(s$resources > 1 + 1e-9 & m$scope_factor[s$id] > 0))
  }
  list(plan = d0, steps = do.call(rbind, steps), limit = limit, r_max = r_max, n_milestones = length(ids),
       max_compression = cfg$max_compression %||% 0.25, mobilisation_years = cfg$mobilisation_years %||% 0.25,
       free_moves = isTRUE(as.logical(cfg$free_moves %||% FALSE)))
}
