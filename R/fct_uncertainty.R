# Uncertainty of the NPV.
#
# Industry (exceedance) convention: P90 is the low case (90% chance of doing
# better), P10 the high case. value_low is the metric's P90, value_high its P10.
# The uncertainty of a portfolio is half its range, (P10 - P90) / 2.
#
# Where the range lives: on each metric, not on each process. A process mixes
# kinds of value that are uncertain for different reasons (barrels recovered
# depend on the reservoir and operations; hours freed depend on whether the
# time is redeployed), so one range per process would give production and
# people the same spread. The metric is the unit that is estimated, so it
# carries the range: value_low and value_high, the P90 and P10 of its value as
# a share of the estimate (value_musd is taken as the P50).
#
# Dependence: metrics of the same kind (metric_group, else name) are estimated
# the same way, so they move together (fully correlated). Different kinds are
# correlated by config value_correlation (rho, default 0.3: a shared optimism
# of the business case). Costs have one range for the programme (config
# cost_low, cost_high), independent of value.
#
# Each range is a two-piece normal matched to its quantiles: X = 1 + z sl for
# z < 0 and 1 + z sh for z > 0 (z standard normal), so the median is the
# estimate and P90 / P10 are exactly the given ones; a skewed range moves the
# mean. The NPV's mean and
# standard deviation follow analytically; its P90 / P10 are mean -/+ 1.28 sd
# (normal approximation, checked against a simulation in the tests). Only cash
# flows from the valuation year on are uncertain (history is known).

Z90 <- stats::qnorm(0.9)

#' Spread of a two-piece normal multiplier with median 1 and given P90 / P10
#' @return list(shift = mean - 1, sd)
split_normal <- function(low, high) {
  low <- ifelse(is.na(low), 1, pmin(low, 1)); high <- ifelse(is.na(high), 1, pmax(high, 1))
  sl <- (1 - low) / Z90; sh <- (high - 1) / Z90
  shift <- (sh - sl) / sqrt(2 * pi)
  list(shift = shift, sd = sqrt((sl^2 + sh^2) / 2 - shift^2))
}

#' Uncertainty inputs for a set of metrics and levers
#' @return list(shift, sd (per metric), group (integer per metric), n_groups,
#'   cost_shift, cost_sd, rho, any (is there any range at all))
uncertainty_params <- function(metric, cfg) {
  v <- split_normal(metric$value_low %||% rep(NA_real_, nrow(metric)), metric$value_high %||% rep(NA_real_, nrow(metric)))
  g <- metric_groups(metric)
  c <- split_normal(cfg$cost_low %||% NA_real_, cfg$cost_high %||% NA_real_)
  rho <- min(max(as.numeric(cfg$value_correlation %||% 0.3), 0), 1)
  list(shift = v$shift, sd = v$sd, group = match(g, unique(g)), n_groups = length(unique(g)),
       cost_shift = c$shift, cost_sd = c$sd, rho = rho, any = any(v$sd > 0) || c$sd > 0)
}

#' Combine into the NPV's mean, sd, P90 and P10 (vectorised over portfolios)
#' @param npv point NPV; shift sum of pv x value shift; S portfolios x groups
#'   matrix of sum of pv x value sd; cost_pv future discounted cost.
npv_range <- function(npv, shift, S, cost_pv, up) {
  S <- matrix(S, ncol = max(1, up$n_groups))
  var_v <- (1 - up$rho) * rowSums(S^2) + up$rho * rowSums(S)^2
  sd <- sqrt(var_v + (cost_pv * up$cost_sd)^2)
  mean <- npv + shift - cost_pv * up$cost_shift
  data.frame(npv_mean = mean, npv_sd = sd, npv_p90 = mean - Z90 * sd, npv_p10 = mean + Z90 * sd, risk = Z90 * sd)
}

#' NPV range of a run_model() result
#' @return one-row data frame npv_mean, npv_sd, npv_p90, npv_p10, risk; with
#'   attribute "by_metric" (future pv, P90 and P10 of each metric's value).
model_uncertainty <- function(data, model) {
  up <- uncertainty_params(data$metric, model$cfg)
  fut <- model$discount * (model$years >= (model$valuation_year %||% model$start))
  ids <- data$metric$id
  pv <- as.vector(model$value[ids, , drop = FALSE] %*% fut)
  S <- matrix(0, 1, max(1, up$n_groups))
  for (i in seq_along(ids)) S[1, up$group[i]] <- S[1, up$group[i]] + pv[i] * up$sd[i]
  cost_pv <- sum(colSums(model$cost) * fut)
  out <- npv_range(portfolio(model)$npv, sum(pv * up$shift), S, cost_pv, up)
  attr(out, "any") <- up$any
  out
}

#' Cumulative discounted net cash flow per year with its P90 / P10
#'
#' For each year t the cumulative NPV to the end of t has the same structure
#' as the total (npv_range() on the cash flows up to t), so the P90 and P10
#' lines end at the NPV's P90 and P10.
#' @return data frame year, cum (point), mean, p90, p10.
cum_uncertainty <- function(data, model) {
  up <- uncertainty_params(data$metric, model$cfg)
  p <- portfolio(model)
  yrs <- model$years
  fut <- model$discount * (yrs >= (model$valuation_year %||% model$start))
  ids <- data$metric$id
  V <- model$value[ids, , drop = FALSE] * rep(fut, each = length(ids))     # metric x year, discounted future value
  C <- colSums(model$cost) * fut
  cumV <- t(apply(V, 1, cumsum)); if (length(yrs) == 1) cumV <- t(cumV)
  G <- max(1, up$n_groups)
  S <- matrix(0, length(yrs), G)
  for (i in seq_along(ids)) S[, up$group[i]] <- S[, up$group[i]] + cumV[i, ] * up$sd[i]
  r <- npv_range(p$cum_disc, as.vector(colSums(cumV * up$shift)), S, cumsum(C), up)
  data.frame(year = yrs, cum = p$cum_disc, mean = r$npv_mean, p90 = r$npv_p90, p10 = r$npv_p10)
}

#' Discounted payback: years from the start of the cash flows until the
#' cumulative discounted net turns positive for good (linear within the year,
#' year-end convention). NA when it does not within the horizon.
payback_years <- function(cum, start = 0) {
  n <- length(cum)
  if (!n || cum[n] <= 0) return(NA_real_)
  neg <- which(cum <= 0)
  if (!length(neg)) return(start + 0)
  k <- max(neg)                                    # last year still under water
  start + k + (-cum[k]) / (cum[k + 1] - cum[k])
}
