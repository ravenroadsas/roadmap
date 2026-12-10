# Efficient frontier of digital maturity targets.
#
# Each process can target any level from its current level to M5. When the
# number of combinations is small enough every one is evaluated (exact).
# Otherwise (it grows as 4-5 to the power of the number of processes):
#   1. a Latin hypercube sample: each process's levels appear equally often,
#      independently shuffled per process, so the cloud is a balanced,
#      representative picture of the whole population;
#   2. anchors: everyone at the current level, everyone at M5, the base
#      targets, each process raised alone, and each process held back alone,
#      so both ends of the investment range are covered;
#   3. frontier search: the efficient portfolios are rare in any random
#      sample (they sit at the edge of the cloud), so every frontier point
#      is moved one process at a time to each other level, the new ones are
#      evaluated, and this repeats until the frontier stops changing.
# Only (1) and the exact grid feed the density cloud; all points can be on
# the frontier.
#
# Evaluation uses the same formulas as run_model(), on plan resources:
#   * cost: an enabler is needed when, for some process, the target reaches
#     the lowest level of that process's milestones that need it; its cost
#     is then counted in full (fixed) or scaled to the processes that need
#     it (per process). Costs are precomputed per enabler.
#   * value: a metric depends only on the targets of the processes whose
#     milestones move it, so its value is computed once per combination of
#     those few targets and looked up (memoised across calls).
# The frontier keeps the combinations with the highest NPV for their
# investment (no other combination costs less and earns more).

#' Evaluator of portfolios for one set of levers
#' @return function(grid) -> data frame investment, value, npv, roi (one row per grid row).
frontier_evaluator <- function(data, graph, cfg, base = cfg) {
  p <- data$process
  cfg$resource_multiplier <- 1
  my <- model_years(data, cfg)
  years <- my$years
  disc <- my$discount
  sched <- schedule(data$enabler, cfg, NULL, data$enabler_dependency)
  ready <- milestone_ready(graph, sched)
  parts <- cost_parts(data$enabler, cfg, years, sched)
  full <- parts$capex + parts$people + parts$opex
  e_tot <- rowSums(full)
  e_npv <- as.vector(full %*% disc)
  fut <- disc * (years >= my$valuation_year)                  # uncertain: from the valuation year on
  e_npvf <- as.vector(full %*% fut)

  # cost: lowest milestone level per (enabler, process) that needs the enabler
  ms <- data$milestone
  ids <- graph$ids
  minlev <- matrix(Inf, length(ids), nrow(p), dimnames = list(ids, p$id))
  for (m in ms$id) {
    ch <- graph$chains[[m]]
    pid <- ms$process_id[ms$id == m]
    l <- ms$level[ms$id == m]
    for (e in c(ch$direct, ch$foundation)) minlev[e, pid] <- min(minlev[e, pid], l)
  }
  en <- data$enabler[match(ids, data$enabler$id), ]
  tg0 <- effective_targets(data)
  ref0 <- vapply(seq_along(ids), function(j) sum(tg0[p$id] >= minlev[j, ]), 0)
  N0 <- rowSums(is.finite(minlev))
  ref0 <- ifelse(ref0 > 0, ref0, N0)

  # value: per metric, the processes that move it and a memo of computed rows
  mt <- data$metric
  procs <- lapply(mt$id, function(k) unique(ms$process_id[ms$id %in% graph$metric_ms[[k]]]))
  memo <- new.env(parent = emptyenv())
  for (i in seq_len(nrow(mt))) assign(mt$id[i], list(
    key = character(0), tab = matrix(numeric(0), 0, 3),
    direct = if (length(procs[[i]]) <= 8) matrix(NA_real_, 5^length(procs[[i]]), 3)), envir = memo)
  metric_rows <- function(i, sub) t(apply(sub, 1, function(row) {
    tg <- stats::setNames(p$target_level, p$id)
    tg[procs[[i]]] <- row
    ins <- milestones_in_scope(data, tg)
    st <- metric_steps(utils::modifyList(data, list(metric = mt[i, , drop = FALSE])), graph, ready, ins, my$since)
    v <- value_profile(mt[i, , drop = FALSE], st, cfg, base, years)
    c(sum(v), sum(v * disc), sum(v * fut))
  }))
  up <- uncertainty_params(mt, cfg)

  function(grid) {
    n <- nrow(grid)
    cost <- numeric(n); cost_npv <- numeric(n); cost_pvf <- numeric(n)
    shift <- numeric(n); S <- matrix(0, n, max(1, up$n_groups))
    for (j in seq_along(ids)) {
      served <- which(is.finite(minlev[j, ]))
      if (!length(served)) next
      k <- 0                                                    # processes needing it
      for (s in served) k <- k + (grid[, p$id[s]] >= minlev[j, s])
      f <- process_factor(k, N0[j], ref0[j], en[j, , drop = FALSE])
      cost <- cost + f * e_tot[[ids[j]]]
      cost_npv <- cost_npv + f * e_npv[j]
      cost_pvf <- cost_pvf + f * e_npvf[j]
    }
    value <- numeric(n); value_npv <- numeric(n)
    for (i in seq_len(nrow(mt))) {
      sub_all <- grid[, procs[[i]], drop = FALSE]
      key_all <- row_keys(sub_all)
      m <- get(mt$id[i], envir = memo)
      if (!is.null(m$direct)) {
        # few processes: the key indexes a table of every combination directly
        k <- key_all + 1
        miss <- is.na(m$direct[k, 1])
        if (any(miss)) {
          new <- which(miss)[!duplicated(k[miss])]
          m$direct[k[new], ] <- metric_rows(i, sub_all[new, , drop = FALSE])
          assign(mt$id[i], m, envir = memo)
        }
        value <- value + m$direct[k, 1]
        value_npv <- value_npv + m$direct[k, 2]
        shift <- shift + m$direct[k, 3] * up$shift[i]
        S[, up$group[i]] <- S[, up$group[i]] + m$direct[k, 3] * up$sd[i]
        next
      }
      new <- !duplicated(key_all) & !(key_all %in% m$key)
      if (any(new)) {
        m$tab <- rbind(m$tab, metric_rows(i, sub_all[new, , drop = FALSE]))
        m$key <- c(m$key, key_all[new])
        assign(mt$id[i], m, envir = memo)
      }
      k <- match(key_all, m$key)
      value <- value + m$tab[k, 1]
      value_npv <- value_npv + m$tab[k, 2]
      shift <- shift + m$tab[k, 3] * up$shift[i]
      S[, up$group[i]] <- S[, up$group[i]] + m$tab[k, 3] * up$sd[i]
    }
    npv <- value_npv - cost_npv
    cbind(data.frame(investment = cost, value = value, npv = npv,
                     roi = ifelse(cost > 0, (value - cost) / cost, NA_real_)),
          npv_range(npv, shift, S, cost_pvf, up))
  }
}

#' One key per row of a matrix of levels (1..5)
#'
#' A number (the levels as base-5 digits) when it is exact, i.e. up to 22
#' columns: fast to compute, compare and match. Otherwise a string. A matrix
#' with no columns gives one key for every row.
row_keys <- function(m) {
  k <- ncol(m)
  if (!k) return(rep(0, nrow(m)))
  if (k <= 22) return(as.vector((m - 1) %*% 5^(seq_len(k) - 1)))
  do.call(paste, c(as.data.frame(m), sep = "|"))
}

#' Latin hypercube sample of discrete levels
#'
#' Each process's levels appear equally often (to within one), in an
#' independent random order per process: the sample is balanced on every
#' process and level, with no structure imposed between processes.
#' @param opts list of allowed levels per process (named).
frontier_lhs <- function(opts, n) {
  g <- vapply(opts, function(o) o[sample.int(length(o))][sample(rep_len(seq_along(o), n))], integer(n))
  matrix(as.integer(g), n, length(opts), dimnames = list(NULL, names(opts)))
}

#' Anchor portfolios: both ends of the range, the base, one process changed at a time
frontier_anchors <- function(opts, base) {
  lo <- vapply(opts, min, integer(1)); hi <- vapply(opts, max, integer(1))
  one <- function(from, to) do.call(rbind, lapply(seq_along(opts), function(j) {
    lv <- setdiff(opts[[j]], from[j])
    if (!length(lv)) return(NULL)
    r <- matrix(from, length(lv), length(from), byrow = TRUE); r[, j] <- lv; r
  }))
  a <- rbind(lo, hi, as.integer(base[names(opts)]), one(lo), one(hi))
  storage.mode(a) <- "integer"
  dimnames(a) <- list(NULL, names(opts))
  a
}

#' Every portfolio that differs from one of `rows` in a single process
frontier_neighbours <- function(rows, opts) {
  out <- lapply(seq_along(opts), function(j) do.call(rbind, lapply(opts[[j]], function(l) {
    r <- rows[rows[, j] != l, , drop = FALSE]; r[, j] <- l; r
  })))
  do.call(rbind, out)
}

#' Run code with a fixed random seed, leaving the caller's stream untouched
with_seed <- function(seed, code) {
  had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (had) old <- get(".Random.seed", envir = globalenv())
  on.exit(if (had) assign(".Random.seed", old, envir = globalenv()) else
    if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) rm(".Random.seed", envir = globalenv()))
  set.seed(seed)
  code
}

#' Evaluate every combination of maturity targets, or a representative sample
#' @param cfg scenario values (levers); acceleration is not applied.
#' @param max_combos up to this many combinations, every one is evaluated.
#' @param n_sample above it, the size of the Latin hypercube sample.
#' @param max_rounds cap on the frontier search rounds.
#' @return list(points = data frame idx, investment, value, npv, roi, cloud (in the
#'   density cloud), src ("all", "sample", "anchor", "search", "scenario");
#'   targets = matrix combination x process; frontier, frontier_roi = row indices;
#'   n = rows evaluated; n_total = all combinations; sampled; base; eval; opts).
frontier_enumerate <- function(data, graph, cfg, base = cfg, max_combos = 5e5, n_sample = 1e5,
                               seed = 1L, max_rounds = 30) {
  p <- data$process
  opts <- lapply(seq_len(nrow(p)), function(i) as.integer(p$current_level[i]:5))
  names(opts) <- p$id
  n_total <- prod(as.numeric(lengths(opts)))
  ev <- frontier_evaluator(data, graph, cfg, base)
  sampled <- n_total > max_combos
  if (!sampled) {
    grid <- as.matrix(expand.grid(opts, KEEP.OUT.ATTRS = FALSE))
    storage.mode(grid) <- "integer"
    colnames(grid) <- p$id
    src <- rep("all", nrow(grid))
  } else {
    smp <- with_seed(seed, frontier_lhs(opts, n_sample))
    anc <- frontier_anchors(opts, stats::setNames(as.integer(p$target_level), p$id))
    grid <- rbind(smp, anc)
    src <- c(rep("sample", nrow(smp)), rep("anchor", nrow(anc)))
    keep <- !duplicated(row_keys(grid))
    grid <- grid[keep, , drop = FALSE]; src <- src[keep]
  }
  pts <- ev(grid)
  keys <- row_keys(grid)

  if (sampled) {
    # columns kept as plain vectors while searching: appending data frames is slow
    chunks <- list(pts)
    cur <- list(investment = pts$investment, npv = pts$npv, roi = pts$roi, risk = pts$risk, npv_mean = pts$npv_mean)
    done <- logical(nrow(grid))
    # adding points can only push others off the frontier, so each round looks
    # at the current frontier plus the new points, not at every point again
    sub_rows <- function(rows, y, x = "investment") rows[frontier_rows(lapply(cur, `[`, rows), y, x)]
    f_npv <- frontier_rows(cur); f_roi <- frontier_rows(cur, "roi"); f_risk <- frontier_rows(cur, "npv_mean", "risk")
    for (r in seq_len(max_rounds)) {
      seeds <- union(union(f_npv, f_roi), f_risk)
      seeds <- seeds[!done[seeds]]
      if (!length(seeds)) break
      done[seeds] <- TRUE
      nb <- frontier_neighbours(grid[seeds, , drop = FALSE], opts)
      nk <- row_keys(nb)
      new <- !duplicated(nk) & !(nk %in% keys)
      if (!any(new)) next
      nb <- nb[new, , drop = FALSE]
      grid <- rbind(grid, nb); keys <- c(keys, nk[new])
      src <- c(src, rep("search", nrow(nb)))
      e <- ev(nb)
      chunks[[length(chunks) + 1]] <- e
      added <- length(cur$npv) + seq_len(nrow(nb))
      for (k in names(cur)) cur[[k]] <- c(cur[[k]], e[[k]])
      done <- c(done, logical(nrow(nb)))
      f_npv <- sub_rows(c(f_npv, added), "npv"); f_roi <- sub_rows(c(f_roi, added), "roi")
      f_risk <- sub_rows(c(f_risk, added), "npv_mean", "risk")
    }
    pts <- do.call(rbind, chunks)
  }

  pts <- cbind(idx = seq_len(nrow(grid)), pts, cloud = src %in% c("all", "sample"), src = src)
  rownames(pts) <- NULL; rownames(grid) <- NULL
  list(points = pts, targets = grid, keys = keys, frontier = frontier_rows(pts), frontier_roi = frontier_rows(pts, "roi"),
       frontier_risk = frontier_rows(pts, "npv_mean", "risk"), uncertain = any(pts$risk > 1e-9),
       n = nrow(grid), n_total = n_total, sampled = sampled, eval = ev, opts = opts,
       base = match_targets(grid, stats::setNames(p$target_level, p$id), keys))
}

#' Make sure a set of targets is among the evaluated points (the scenario may
#' not be in a sample); the frontier is updated in case it belongs there.
frontier_add <- function(fr, targets) {
  if (is.null(fr$keys)) fr$keys <- row_keys(fr$targets)
  if (is.null(targets) || !is.na(match_targets(fr$targets, targets, fr$keys))) return(fr)
  row <- matrix(as.integer(targets[colnames(fr$targets)]), 1, dimnames = list(NULL, colnames(fr$targets)))
  fr$targets <- rbind(fr$targets, row)
  fr$keys <- c(fr$keys, row_keys(row))
  fr$n <- fr$n + 1L
  fr$points <- rbind(fr$points, cbind(idx = fr$n, fr$eval(row), cloud = FALSE, src = "scenario"))
  fr$frontier <- frontier_rows(fr$points)
  fr$frontier_roi <- frontier_rows(fr$points, "roi")
  fr$frontier_risk <- frontier_rows(fr$points, "npv_mean", "risk")
  fr
}

#' Reference portfolios: every process at M3, at M4 and at M5 (or its current
#' level, if higher). Added to the evaluated points when missing.
#' @return fr with refs = named row indices ("All M3", "All M4", "All M5").
frontier_refs <- function(fr, process, levels = 3:5) {
  refs <- integer(0)
  for (l in levels) {
    tg <- stats::setNames(pmax(as.integer(process$current_level), l), process$id)
    fr <- frontier_add(fr, tg)
    refs[[paste0("All M", l)]] <- match_targets(fr$targets, tg, fr$keys)
  }
  fr$refs <- refs[!duplicated(refs)]
  fr
}

#' Rows on the efficient frontier
#'
#' * NPV: the highest NPV for the investment. A combination is kept when no
#'   cheaper (or equally cheap) combination has a higher NPV.
#' * Expected NPV vs uncertainty (y = "npv_mean", x = "risk"): the highest
#'   expected NPV for its uncertainty, (P10 - P90) / 2 (no less uncertain combination earns more).
#' * ROI: the highest ROI for investing at least that much. The cheapest
#'   portfolios always have the best ratio, so the useful question is how
#'   much return is diluted as the programme grows: a combination is kept
#'   when no larger (or equal) investment has a higher ROI.
#' Combinations with no y (ROI with no investment) are left out.
#' @return row indices, by increasing investment.
frontier_rows <- function(pts, y = "npv", x = "investment") {
  v <- pts[[y]]
  if (is.null(v)) return(integer(0))
  up <- y != "roi"
  o <- if (up) order(pts[[x]], -v) else order(-pts[[x]], -v)
  o <- o[!is.na(v[o])]
  vo <- v[o]
  prev <- c(-Inf, utils::head(cummax(vo), -1))       # best y among the cheaper (or larger) ones
  keep <- o[vo > prev + 1e-9]
  if (up) keep else rev(keep)
}

#' Row of the grid holding a set of targets
#' @param keys row_keys(grid), when already known.
match_targets <- function(grid, targets, keys = row_keys(grid)) {
  match(row_keys(matrix(as.integer(targets[colnames(grid)]), 1)), keys)
}

#' One vertical range for the NPV chart (with its P90-P10 band) and the
#' expected NPV vs uncertainty chart, so the two read on the same scale
frontier_ylim <- function(fr) {
  pts <- fr$points
  v <- c(0, pts$npv, pts$npv_mean)
  if (isTRUE(fr$uncertain)) v <- c(v, pts$npv_p90[fr$frontier], pts$npv_p10[fr$frontier])
  lo <- min(v, na.rm = TRUE); hi <- max(v, na.rm = TRUE)
  pad <- max(hi - lo, 10) * 0.06
  c(lo - pad, hi + pad)
}

#' Investment vs NPV (or ROI): every combination or the sample (as density), the frontier, base and scenario
#' @param y "npv" or "roi". With ROI, portfolios under 5% of the largest
#'   investment can have huge ratios: the axis is scaled on the others and
#'   those sit on the top edge, labelled with their value.
#' @param x "investment" or "risk" (uncertainty of the NPV, (P10 - P90) / 2; then y is the
#'   expected NPV and the line is the risk frontier).
#' @param band draw the P90-P10 range of the frontier portfolios (NPV only).
#' @param ylim fixed vertical range (e.g. shared by two charts; frontier_ylim()).
frontier_chart <- function(fr, scen_row = NA, pick = NA, y = c("npv", "roi", "npv_mean"), W = 820, H = 420,
                           x = c("investment", "risk"), band = FALSE, ylim = NULL) {
  y <- match.arg(y); x <- match.arg(x)
  pts <- fr$points
  front <- if (x == "risk") fr$frontier_risk else if (y == "npv") fr$frontier else fr$frontier_roi
  xv <- pts[[x]]
  yv <- pts[[y]]
  band <- band && y == "npv" && isTRUE(fr$uncertain)
  if (y == "roi") yv <- yv * 100
  ok <- !is.na(yv)
  cloud <- ok & (if (is.null(pts$cloud)) TRUE else pts$cloud)
  L <- 64; R <- 24; T <- 22; B <- 40
  xlo <- 0; xhi <- max(xv, 1e-9) * 1.04
  ylo <- min(0, yv[ok]); yhi <- max(yv[ok], 0)
  if (band) { ylo <- min(ylo, pts$npv_p90[front]); yhi <- max(yhi, pts$npv_p10[front]) }
  # very small portfolios can have huge ratios; scale the axis on the rest and clip them at the top
  big <- ok & xv >= 0.05 * max(xv)
  cap <- if (any(big)) max(yv[big]) else yhi
  clipped <- y == "roi" && yhi > 1.3 * max(cap, 1)
  if (clipped) yhi <- 1.12 * max(cap, 1)
  pad <- (yhi - ylo) * 0.06; ylo <- ylo - pad; yhi <- yhi + if (clipped) 0 else pad
  if (yhi - ylo < 1e-9) yhi <- ylo + 10
  if (!is.null(ylim) && y != "roi") { ylo <- ylim[1]; yhi <- ylim[2]; clipped <- FALSE }
  sx <- function(v) L + (v - xlo) / (xhi - xlo) * (W - L - R)
  sy <- function(v) T + (yhi - pmin(v, yhi)) / (yhi - ylo) * (H - T - B)
  ylab <- function(t) if (y == "roi") paste0(formatC(t, format = "f", digits = 0), "%") else formatC(t, format = "f", digits = 0)
  o <- character(0)
  for (t in nice_ticks(ylo, yhi, 5)) o <- c(o, sprintf('<line class="ch-grid" x1="%d" x2="%d" y1="%.1f" y2="%.1f"/><text class="ch-ax" x="%d" y="%.1f" text-anchor="end">%s</text>',
    L, W - R, sy(t), sy(t), L - 8, sy(t) + 3.5, ylab(t)))
  for (t in nice_ticks(xlo, xhi, 6)) o <- c(o, sprintf('<text class="ch-ax" x="%.1f" y="%d" text-anchor="middle">%s</text>', sx(t), H - B + 18, formatC(t, format = "f", digits = 0)))
  o <- c(o, sprintf('<line class="ch-zero" x1="%d" x2="%d" y1="%.1f" y2="%.1f"/>', L, W - R, sy(0), sy(0)),
         sprintf('<text class="ch-ax ttl" x="%d" y="%d" text-anchor="end">%s</text>', W - R, H - 4,
                 if (x == "risk") "Uncertainty of the NPV: (P10 \u2212 P90) / 2, $M" else "Investment to horizon, $M"),
         sprintf('<text class="ch-ax ttl" x="%d" y="%d" text-anchor="start">%s</text>', L - 40, 10,
                 if (y == "roi") paste0("ROI, %", if (clipped) " (top clipped)" else "") else if (y == "npv_mean") "Expected NPV, $M" else "NPV, $M"))
  # density: one square per occupied cell. The representative sample (or every
  # combination) in blue; behind it, in grey, the combinations found by the
  # frontier search, which fill the space between the sample and the frontier.
  layer <- function(rows, cls, lo, hi) {
    if (!any(rows)) return(character(0))
    cx <- floor((sx(xv[rows]) - L) / 6); cy <- floor((sy(yv[rows]) - T) / 6)
    cell <- table(paste(cx, cy))
    xy <- do.call(rbind, strsplit(names(cell), " "))
    a <- pmin(1, lo + hi * log1p(as.vector(cell)) / log1p(max(cell)))
    sprintf('<rect class="%s" x="%d" y="%d" width="5" height="5" fill-opacity="%.2f"/>',
            cls, L + 6 * as.integer(xy[, 1]), T + 6 * as.integer(xy[, 2]), a)
  }
  # reference ratios of expected NPV to uncertainty: 1:0.5, 1:1, 1:2 (below 1:1 the P90 case tends to lose money)
  if (x == "risk") for (k in c(0.5, 1, 2)) {
    x1 <- min(xhi, yhi * k); y1 <- x1 / k
    lab <- sprintf("1:%s", format(k))
    o <- c(o, sprintf('<line class="fr-ratio%s" x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f"/><text class="fr-rlab" x="%.1f" y="%.1f" text-anchor="%s">%s</text>',
      if (k == 1) " one" else "", sx(0), sy(0), sx(x1), sy(y1),
      sx(x1) + if (x1 >= xhi - 1e-9) -4 else 4, sy(y1) + if (x1 >= xhi - 1e-9) -6 else 10,
      if (x1 >= xhi - 1e-9) "end" else "start", lab))
  }
  src <- if (is.null(pts$src)) rep("all", nrow(pts)) else pts$src
  o <- c(o, layer(ok & src %in% c("search", "anchor"), "fr-cell srch", 0.35, 0.45), layer(cloud, "fr-cell", 0.25, 0.75))
  if (band && length(front) > 1) {
    fb <- pts[front, ]; bx <- sx(xv[front])
    o <- c(o, sprintf('<path class="fr-band" d="M%s L%s Z"/>',
      paste(sprintf("%.1f,%.1f", bx, sy(fb$npv_p10)), collapse = " L"),
      paste(rev(sprintf("%.1f,%.1f", bx, sy(fb$npv_p90))), collapse = " L")),
      sprintf('<path class="fr-bline" d="M%s"/>', paste(sprintf("%.1f,%.1f", bx, sy(fb$npv_p10)), collapse = " L")),
      sprintf('<path class="fr-bline" d="M%s"/>', paste(sprintf("%.1f,%.1f", bx, sy(fb$npv_p90)), collapse = " L")),
      sprintf('<text class="fr-blab" x="%.1f" y="%.1f" text-anchor="end">P10</text><text class="fr-blab" x="%.1f" y="%.1f" text-anchor="end">P90</text>',
              utils::tail(bx, 1) - 4, sy(utils::tail(fb$npv_p10, 1)) - 5, utils::tail(bx, 1) - 4, sy(utils::tail(fb$npv_p90, 1)) + 13))
  }
  f <- pts[front, ]
  fy <- yv[front]
  fx <- xv[front]
  o <- c(o, sprintf('<path class="fr-line" d="%s"/>', paste0(ifelse(seq_len(nrow(f)) == 1, "M", "L"),
                                                           sprintf("%.1f,%.1f", sx(fx), sy(fy)), collapse = "")))
  lv <- function(i) paste(sprintf("%s %s", colnames(fr$targets), lvl(fr$targets[i, ])), collapse = " \u00b7 ")
  rng <- function(i) if (isTRUE(fr$uncertain)) sprintf("<br>NPV P90 %s \u00b7 P10 %s \u00b7 expected %s",
    fmt_musd(pts$npv_p90[i], 0), fmt_musd(pts$npv_p10[i], 0), fmt_musd(pts$npv_mean[i], 0)) else ""
  tip <- function(i, title) htmltools::htmlEscape(sprintf("<b>%s</b><br>Investment %s \u00b7 NPV %s \u00b7 ROI %s%s<br>%s", title,
    fmt_musd(pts$investment[i], 0), fmt_musd(pts$npv[i], 0), fmt_pct(pts$roi[i]), rng(i), lv(i)), attribute = TRUE)
  best <- f$idx[which.max(fy)]
  best_lbl <- if (y == "roi") "Highest ROI" else if (y == "npv_mean") "Highest expected NPV" else "Highest NPV"
  for (j in seq_len(nrow(f))) {
    i <- f$idx[j]
    top <- clipped && fy[j] > yhi
    o <- c(o, sprintf('<circle class="fr-pt%s%s%s" cx="%.1f" cy="%.1f" r="%s" data-pick="%d" data-tip="%s"/>',
      if (identical(i, pick)) " sel" else "", if (i == best) " best" else "", if (top) " clip" else "",
      sx(xv[i]), sy(fy[j]),
      if (i == best || identical(i, pick)) "6" else "4.5", i, tip(i, if (i == best) best_lbl else sprintf("Frontier portfolio %d", j))),
      if (top) sprintf('<text class="fr-clip" x="%.1f" y="%.1f">%s \u2191</text>', sx(xv[i]) + 9, sy(fy[j]) + 12, ylab(fy[j])))
  }
  # label placement: base/scenario labels go right and reference labels left, unless that runs into a neighbouring marker
  near <- function(i, js, dx) { js <- unlist(js); js <- js[!is.na(js) & !is.na(yv[js]) & js != i]
    any(abs(sy(yv[js]) - sy(yv[i])) < 16 & (sx(xv[js]) - sx(xv[i])) * sign(dx) > 0 &
        abs(sx(xv[js]) - sx(xv[i])) < abs(dx)) }
  marks <- c(fr$base, scen_row)
  mark <- function(i, cls, label) { if (is.na(i) || is.na(yv[i])) return("")
    left <- near(i, fr$refs, 90)
    sprintf('<g class="%s" data-pick="%d" data-tip="%s"><path d="M%.1f,%.1fl7,7l-7,7l-7,-7z"/><text x="%.1f" y="%.1f"%s>%s</text></g>',
      cls, i, tip(i, label), sx(xv[i]), sy(yv[i]) - 7, sx(xv[i]) + if (left) -10 else 10, sy(yv[i]) + 4,
      if (left) ' text-anchor="end"' else "", label) }
  # references (all at M3 / M4 / M5): hollow squares, labelled on the left
  ref <- function(i, label) { if (is.na(i) || is.na(yv[i])) return("")
    right <- near(i, marks, -60)
    sprintf('<g class="fr-mk ref" data-pick="%d" data-tip="%s"><rect x="%.1f" y="%.1f" width="10" height="10"/><text x="%.1f" y="%.1f" text-anchor="%s">%s</text></g>',
      i, tip(i, label), sx(xv[i]) - 5, sy(yv[i]) - 5, sx(xv[i]) + if (right) 9 else -9, sy(yv[i]) + 4,
      if (right) "start" else "end", label) }
  o <- c(o, vapply(names(fr$refs), function(k) ref(fr$refs[[k]], k), ""),
         mark(fr$base, "fr-mk base", "Base"), if (!identical(scen_row, fr$base)) mark(scen_row, "fr-mk scen", "Scenario"))
  htmltools::HTML(sprintf('<svg class="chart frontier%s" viewBox="0 0 %d %d" role="img" aria-label="%s">%s</svg>',
                          if (x == "risk") " risk" else "", W, H, if (x == "risk") "Expected NPV against uncertainty" else "Efficient frontier", paste(o, collapse = "")))
}
