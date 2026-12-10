# Yearly budget cap: stretch the plan so that spend stays under a cap.

#' Level the plan under a yearly budget cap
#'
#' Spend is what the scenario pays each year (capex, people and opex of the
#' enablers it needs), from the valuation year on. Enablers are placed one at
#' a time, prerequisites first and earliest plan start first: each needed
#' enabler starts at the first quarter (never before its plan start, and
#' delayed at least as much as its prerequisites) where its build and the
#' opex that follows fit under the cap in every year. Durations, team sizes
#' and costs per enabler are unchanged; only dates move. Enablers already
#' started at the valuation date stay where they are. An enabler that fits
#' nowhere before the end of the horizon goes where it overshoots the cap
#' least, and the result says so.
#'
#' The plan is at plan resources: acceleration does not combine with a cap.
#' @param cap yearly spend cap, $M.
#' @return list(data = data with shifted enabler dates, delay = quarters by
#'   enabler, fits, over = years over the cap, spend = yearly spend after
#'   levelling, spend_plan = before, years, cap).
budget_level <- function(data, graph, cfg, base = cfg, cap, targets = NULL, scope = NULL) {
  cfg$resource_multiplier <- 1
  e <- data$enabler
  n_e <- nrow(e)
  qi <- function(q) as.integer(substr(q, 1, 4)) * 4L + as.integer(substr(q, 6, 6)) - 1L
  qs <- function(i) sprintf("%dQ%d", i %/% 4L, i %% 4L + 1L)
  m0 <- run_model(data, graph, cfg, base, NULL, targets, scope)
  vy <- m0$valuation_year
  yrs <- m0$years
  Q0 <- as.integer(vy) * 4L
  QH <- as.integer(cfg$horizon_end) * 4L + 3L
  s_plan <- qi(e$start_q); e_plan <- qi(e$end_q); nq <- e_plan - s_plan + 1L
  fixed <- s_plan < Q0
  pre <- lapply(split(match(data$enabler_dependency$requires_id, e$id),
                      factor(data$enabler_dependency$enabler_id, levels = e$id)), function(x) x[!is.na(x)])
  ord <- local({
    left <- rep(TRUE, n_e); out <- integer(0)
    while (any(left)) {
      rdy <- which(left & vapply(pre, function(p) !any(left[p]), TRUE))
      if (!length(rdy)) rdy <- which(left)
      i <- rdy[which.min(s_plan[rdy])]; out <- c(out, i); left[i] <- FALSE
    }
    out
  })
  ny <- length(yrs)
  yq <- function(q) q %/% 4L - yrs[1] + 1L
  counted <- yrs >= vy
  sf <- m0$scope_factor[e$id]
  need <- sf > 0
  build <- rowSums(m0$cost_parts$capex + m0$cost_parts$people)[e$id] * sf
  opq <- ifelse(need,  # opex per quarter from go-live
                e$opex_musd_yr * (cfg$cost_multiplier %||% 1) * sf / 4, 0)
  load <- numeric(ny)
  if (any(need & fixed)) load <- colSums(m0$cost[e$id[need & fixed], , drop = FALSE])
  add_of <- function(i, q) {
    yb <- yq(q:(q + nq[i] - 1L))
    a <- tabulate(yb[yb >= 1L & yb <= ny], ny) * build[i] / nq[i]
    if (q + nq[i] <= QH) a <- a + tabulate(yq((q + nq[i]):QH), ny) * opq[i]
    a
  }
  over_by <- function(a) max(c(0, (load + a - cap)[counted]))
  delay <- integer(n_e)
  fits <- TRUE
  for (i in ord) {
    if (fixed[i]) next
    q0 <- s_plan[i] + max(0L, delay[pre[[i]]])
    if (!need[i]) { delay[i] <- q0 - s_plan[i]; next }   # costs nothing here: follows its prerequisites
    last <- max(q0, QH - nq[i] + 1L)
    q <- q0; best <- NULL
    repeat {
      a <- add_of(i, q)
      ov <- over_by(a)
      if (ov <= 1e-9) { best <- list(q = q, a = a); break }
      if (is.null(best) || ov < best$ov - 1e-9) best <- list(q = q, a = a, ov = ov)
      if (q >= last) { fits <- FALSE; break }
      q <- q + 1L
    }
    delay[i] <- best$q - s_plan[i]
    load <- load + best$a
  }
  d2 <- data
  mv <- delay > 0
  d2$enabler$start_q[mv] <- qs(s_plan[mv] + delay[mv])
  d2$enabler$end_q[mv] <- qs(e_plan[mv] + delay[mv])
  m1 <- run_model(d2, graph, cfg, base, NULL, targets, scope)
  spend <- colSums(m1$cost)
  list(data = d2, delay = stats::setNames(delay, e$id), fits = fits, cap = cap, years = yrs,
       spend = unname(spend), spend_plan = unname(colSums(m0$cost)), counted = counted,
       over = yrs[counted & spend > cap + 1e-6],
       last_plan = portfolio(m0)$last_ready, last = portfolio(m1)$last_ready)
}

#' Delayed enablers of a levelled plan, largest delay first
budget_moves <- function(data, lev) {
  e <- data$enabler
  k <- which(lev$delay > 0 & e$id %in% names(lev$delay))
  out <- data.frame(id = e$id[k], name = e$name[k], start_plan = e$start_q[k],
                    start = lev$data$enabler$start_q[k], end_plan = e$end_q[k], end = lev$data$enabler$end_q[k],
                    delay_years = lev$delay[k] / 4, stringsAsFactors = FALSE)
  out[order(-out$delay_years, out$start), , drop = FALSE]
}
