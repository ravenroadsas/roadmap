# Building blocks shared by the views: headline figures, the scenario
# chart and the concept diagram (plain SVG, no chart library).

#' Headline figures for a model's scope
#' @param compare optional base portfolio() to show the change against.
headline <- function(data, model, compare = NULL, note = NULL) {
  p <- portfolio(model)
  h <- model$cfg$horizon_end
  delta <- function(a, b, fmt = fmt_musd, good_up = TRUE) {
    if (is.null(compare) || is.na(a) || is.na(b) || abs(a - b) < 0.05) return(NULL)
    d <- a - b
    tags$span(class = paste("fig-d", if ((d > 0) == good_up) "pos" else "neg"),
              paste0(if (d > 0) "+" else "\u2212", sub("^\u2212", "", fmt(abs(d)))))
  }
  fig <- function(label, value, sub, d = NULL) tags$div(class = "fig",
    tags$div(class = "fig-l", label), tags$div(class = "fig-v", value, d), tags$div(class = "fig-s", sub))
  n_late <- nrow(model$late)
  u <- model_uncertainty(data, model)
  span <- if (identical(model$start, model$valuation_year) || is.null(model$valuation_year)) paste("to", h) else paste0(model$start, "\u2013", h)
  tags$div(class = "figs",
    fig("Investment", fmt_musd(p$total_cost, 0), span, delta(p$total_cost, compare$total_cost, good_up = FALSE)),
    fig("Value", fmt_musd(p$total_value, 0), paste("realised", span), delta(p$total_value, compare$total_value)),
    fig("Net present value", fmt_musd(p$npv, 0), tagList(paste0(fmt_pct(model$cfg$discount_rate), " \u00b7 ", basis_label(model)),
        if (isTRUE(attr(u, "any"))) tags$span(class = "fig-r", sprintf("P90 %s \u00b7 P10 %s \u00b7 expected %s",
          fmt_musd(u$npv_p90, 0), fmt_musd(u$npv_p10, 0), fmt_musd(u$npv_mean, 0)))), delta(p$npv, compare$npv)),
    fig("NPV / investment", if (p$total_cost > 0) sprintf("%.1f\u00d7", p$npv / p$total_cost) else "\u2013",
        if (p$total_cost > 0 && isTRUE(attr(u, "any"))) tags$span(class = "fig-r", sprintf("P90 %.1f\u00d7 \u00b7 P10 %.1f\u00d7 \u00b7 expected %.1f\u00d7",
          u$npv_p90 / p$total_cost, u$npv_p10 / p$total_cost, u$npv_mean / p$total_cost)) else "NPV per $ invested (nominal)",
        if (!is.null(compare) && p$total_cost > 0 && compare$total_cost > 0) delta(p$npv / p$total_cost, compare$npv / compare$total_cost,
          fmt = function(v) sprintf("%.1f\u00d7", v))),
    local({
      pb <- function(cum) payback_years(cum, 0)
      yrs <- function(v) if (is.na(v)) "beyond horizon" else sprintf("%.1f yr", v)
      b <- pb(p$cum_disc)
      fig("Payback", if (is.na(b)) "\u2013" else sprintf("%.1f yr", b),
        tagList(if (is.na(b)) "not within the horizon" else paste("discounted \u00b7", q_of(model$start + b)),
          if (isTRUE(attr(u, "any"))) { cu <- cum_uncertainty(data, model)
            tags$span(class = "fig-r", sprintf("P90 %s \u00b7 P10 %s", yrs(pb(cu$p90)), yrs(pb(cu$p10)))) }),
        if (!is.null(compare) && !is.na(b) && !is.na(pb(compare$cum_disc))) {
          d <- b - pb(compare$cum_disc)
          if (abs(d) >= 0.05) tags$span(class = paste("fig-d", if (d < 0) "pos" else "neg"), sprintf("%+.1f yr", d)) })
    }),
    fig("All milestones ready", q_of(p$last_ready),
        if (n_late) tags$span(class = "neg", sprintf("%d late", n_late)) else if (is.na(p$last_ready)) "no milestone in scope" else "all on time",
        if (!is.null(compare) && !is.na(p$last_ready) && !is.na(compare$last_ready) && abs(p$last_ready - compare$last_ready) > 0.01)
          tags$span(class = paste("fig-d", if (p$last_ready < compare$last_ready) "pos" else "neg"),
                    sprintf("%+.0f mo", (p$last_ready - compare$last_ready) * 12))),
    if (!is.null(note)) tags$div(class = "fig-note", note))
}

#' Which cash flows the figures count, in a few words
basis_label <- function(model) {
  vy <- model$valuation_year
  if (is.null(vy)) return("")
  if (isTRUE(model$since) && model$start < vy) sprintf("since %d, in %d money", model$start, vy)
  else sprintf("from Jan %d", vy)
}

nice_ticks <- function(a, b, n = 4) {
  sp <- b - a
  if (sp <= 0) return(a)
  s0 <- sp / n
  mg <- 10^floor(log10(s0))
  st <- c(1, 2, 2.5, 5, 10)[which(c(1, 2, 2.5, 5, 10) * mg >= s0)[1]] * mg
  seq(ceiling(a / st) * st, floor(b / st) * st, by = st)
}

#' Cumulative discounted net value (ends at the NPV), scenario vs base, with
#' annual value and cost (nominal, as in the budget) and, dotted, the
#' scenario's cumulative nominal net value for reference
cash_chart <- function(p, b, W = 760, H = 260, range = NULL) {
  yrs <- p$years
  L <- 52; R <- if (is.null(range)) 70 else 96; T <- 18; B <- 28
  cd <- if (is.null(p$cum_disc)) p$cum_net else p$cum_disc
  bd <- if (is.null(b$cum_disc)) b$cum_net else b$cum_disc
  lo <- min(0, -p$cost, p$cum_net, cd, bd, range$p90); hi <- max(0, p$value, p$cum_net, cd, bd, range$p10)
  if (hi - lo < 1e-9) hi <- lo + 10                         # nothing in scope: a flat zero line
  pad <- (hi - lo) * 0.06; lo <- lo - pad; hi <- hi + pad
  sx <- function(i) L + (i - 0.5) / length(yrs) * (W - L - R)
  sy <- function(v) T + (hi - v) / (hi - lo) * (H - T - B)
  bw <- (W - L - R) / length(yrs) * 0.22
  o <- character(0)
  for (t in nice_ticks(lo, hi, 5)) o <- c(o, sprintf(
    '<line class="ch-grid" x1="%d" x2="%d" y1="%.1f" y2="%.1f"/><text class="ch-ax" x="%d" y="%.1f" text-anchor="end">%s</text>',
    L, W - R, sy(t), sy(t), L - 8, sy(t) + 3.5, formatC(t, format = "f", digits = 0)))
  o <- c(o, sprintf('<line class="ch-zero" x1="%d" x2="%d" y1="%.1f" y2="%.1f"/>', L, W - R, sy(0), sy(0)))
  for (i in seq_along(yrs)) o <- c(o, sprintf(
    '<rect class="ch-val" x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="1.5"><title>%s value %s</title></rect><rect class="ch-cost" x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="1.5"><title>%s cost %s</title></rect><text class="ch-ax" x="%.1f" y="%d" text-anchor="middle">%s</text>',
    sx(i) - bw - 1, sy(p$value[i]), bw, sy(0) - sy(p$value[i]), yrs[i], fmt_musd(p$value[i]),
    sx(i) + 1, sy(0), bw, sy(-p$cost[i]) - sy(0), yrs[i], fmt_musd(p$cost[i]),
    sx(i), H - 8, yrs[i]))
  line <- function(v, cls) sprintf('<path class="%s" d="%s"/>', cls,
    paste0(ifelse(seq_along(v) == 1, "M", "L"), sprintf("%.1f,%.1f", sx(seq_along(v)), sy(v)), collapse = ""))
  n <- length(yrs)
  near <- function(a, c) abs(a - c) < (hi - lo) * 0.05
  if (!is.null(range)) o <- c(o, line(range$p90, "ch-rng"), line(range$p10, "ch-rng"),
    sprintf('<text class="ch-lab rng" x="%.1f" y="%.1f">P10 %s</text><text class="ch-lab rng" x="%.1f" y="%.1f">P90 %s</text>',
            sx(n) + 8, sy(range$p10[n]) + 4, fmt_musd(range$p10[n], 0), sx(n) + 8, sy(range$p90[n]) + 4, fmt_musd(range$p90[n], 0)))
  o <- c(o, line(p$cum_net, "ch-nom"), line(bd, "ch-base"), line(cd, "ch-line"),
         sprintf('<circle class="ch-end" cx="%.1f" cy="%.1f" r="3.5"/><text class="ch-lab" x="%.1f" y="%.1f">%s</text>',
                 sx(n), sy(cd[n]), sx(n) + 8, sy(cd[n]) + 4, fmt_musd(cd[n], 0)),
         sprintf('<text class="ch-lab base" x="%.1f" y="%.1f">%s</text>', sx(n) + 8, sy(bd[n]) + 4,
                 if (!near(bd[n], cd[n])) fmt_musd(bd[n], 0) else ""),
         sprintf('<text class="ch-lab nom" x="%.1f" y="%.1f">%s</text>', sx(n) + 8, sy(p$cum_net[n]) + 4,
                 if (!near(p$cum_net[n], cd[n]) && !near(p$cum_net[n], bd[n])) paste(fmt_musd(p$cum_net[n], 0), "nominal") else ""))
  htmltools::HTML(sprintf('<svg class="chart" viewBox="0 0 %d %d" role="img" aria-label="Cumulative discounted net value">%s</svg>',
                          W, H, paste(o, collapse = "")))
}

#' The logic: investment -> enablers (concepts) + processes (target M) -> milestones -> metrics (curve) -> value
concept_diagram <- function() {
  box <- function(x, y, w, h, t, s = NULL, cls = "") sprintf(
    '<g class="cd %s"><rect x="%d" y="%d" width="%d" height="%d" rx="14"/><text class="cd-t" x="%d" y="%d" text-anchor="middle">%s</text>%s</g>',
    cls, x, y, w, h, x + w / 2, y + h / 2 + (if (is.null(s)) 5 else -2), t,
    if (is.null(s)) "" else sprintf('<text class="cd-s" x="%d" y="%d" text-anchor="middle">%s</text>', x + w / 2, y + h / 2 + 15, s))
  m <- function(x, y, t, anchor = "middle") sprintf('<text class="cd-m" x="%d" y="%d" text-anchor="%s">%s</text>', x, y, anchor, t)
  arrow <- function(d, x2, y2, dir = "r") sprintf('<path class="cd-a" d="%s"/><path class="cd-h" d="M%d,%d%s"/>', d, x2, y2,
    switch(dir, r = "l-8,-4.5v9z", d = "l-4.5,-8h9z"))
  cpt <- paste(vapply(0:2, function(i) sprintf('<g class="cd c"><rect x="322" y="%d" width="96" height="22" rx="6"/><text class="cd-c" x="370" y="%d" text-anchor="middle">concept</text></g>',
    196 + i * 27, 211 + i * 27), ""), collapse = "")
  htmltools::HTML(paste0('<svg class="diagram" viewBox="0 0 980 314" role="img" aria-label="How maturity, investment and value connect">',
    m(210, 24, "Digital maturity target per process (M1 \u2192 M5)"),
    box(150, 36, 150, 64, "Processes", "current \u2192 target", "p"),
    arrow("M300,68H474", 482, 68),
    box(0, 196, 130, 64, "Investment", "capex, people, opex", "i"),
    arrow("M130,228H164", 170, 228),
    '<g class="cd e"><rect x="170" y="186" width="254" height="104" rx="14"/><text class="cd-t" x="244" y="236" text-anchor="middle">Enablers</text><text class="cd-s" x="244" y="253" text-anchor="middle">dates, cost, FTE</text></g>', cpt,
    m(297, 306, "level (M) it enables"),
    '<path class="cd-a" d="M424,238H452V68"/><circle class="cd-j" cx="452" cy="68" r="3"/>',
    box(482, 36, 150, 64, "Milestones", "due date", "ms"),
    m(557, 120, "level (M)"),
    arrow("M632,68H660", 666, 68),
    box(666, 36, 150, 64, "Metrics", "baseline \u2192 target", "k"),
    m(741, 120, "impact curve: % vs M"),
    arrow("M816,68H844", 850, 68),
    box(850, 36, 128, 64, "Value", "$M per year", "v"),
    '</svg>'))
}

#' Maturity levels: name, key trait, description
levels_table <- function() {
  tags$table(class = "tt lv-tt",
    tags$thead(tags$tr(tags$th("Level"), tags$th("Key trait"), tags$th("What it looks like"))),
    tags$tbody(lapply(seq_len(nrow(LEVELS)), function(i) tags$tr(
      tags$td(tags$span(class = paste0("lv-chip l", i), LEVELS$code[i]), " ", tags$b(LEVELS$name[i])),
      tags$td(LEVELS$key[i]), tags$td(class = "hint", LEVELS$description[i])))))
}

#' How levels differ, by dimension
dimensions_table <- function() {
  d <- LEVEL_DIMENSIONS
  tags$table(class = "tt dim-tt",
    tags$thead(tags$tr(tags$th(""), lapply(LEVELS$code, function(x) tags$th(x)))),
    tags$tbody(lapply(seq_len(nrow(d)), function(i) tags$tr(
      tags$td(tags$b(d$dimension[i])), lapply(LEVELS$code, function(x) tags$td(d[[x]][i]))))))
}

#' Impact curves: % of a metric's impact reached at each level
curves_chart <- function(curves, W = 520, H = 230) {
  L <- 44; R <- 150; T <- 14; B <- 26
  x <- function(l) L + (l - 1) / 4 * (W - L - R)
  y <- function(v) T + (1 - v / 100) * (H - T - B)
  o <- character(0)
  for (v in c(0, 25, 50, 75, 100)) o <- c(o, sprintf('<line class="ch-grid" x1="%d" x2="%.1f" y1="%.1f" y2="%.1f"/><text class="ch-ax" x="%d" y="%.1f" text-anchor="end">%d%%</text>',
    L, x(5), y(v), y(v), L - 8, y(v) + 3.5, v))
  for (l in 1:5) o <- c(o, sprintf('<text class="ch-ax" x="%.1f" y="%d" text-anchor="middle">M%d</text>', x(l), H - 8, l))
  ly <- numeric(0)
  for (i in seq_len(nrow(curves))) {
    v <- unlist(curves[i, paste0("m", 1:5)])
    o <- c(o, sprintf('<polyline class="cv-line c%d" points="%s"/>', (i - 1) %% 6 + 1,
                      paste(sprintf("%.1f,%.1f", x(1:5), y(v)), collapse = " ")),
           paste(sprintf('<circle class="cv-dot c%d" cx="%.1f" cy="%.1f" r="2.5"/>', (i - 1) %% 6 + 1, x(1:5), y(v)), collapse = ""))
  }
  # labels on the right, spread so they do not overlap
  yy <- vapply(seq_len(nrow(curves)), function(i) y(curves$m4[i]), 0)
  ord <- order(yy)
  pos <- yy[ord]
  for (j in seq_along(pos)[-1]) pos[j] <- max(pos[j], pos[j - 1] + 14)
  for (j in seq_along(ord)) {
    i <- ord[j]
    o <- c(o, sprintf('<text class="cv-lab c%d" x="%.1f" y="%.1f">%s</text>', (i - 1) %% 6 + 1, x(5) + 12, pos[j] + 4,
                      htmltools::htmlEscape(curves$name[i])))
  }
  htmltools::HTML(sprintf('<svg class="chart curves" viewBox="0 0 %d %d" role="img" aria-label="Impact curves">%s</svg>',
                          W, H, paste(o, collapse = "")))
}
