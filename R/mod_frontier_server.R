#' Frontier view server
#' @param scenario reactive list(cfg, base, targets) from the scenario view.
#' @param apply reactiveVal set to list(targets, n) to load a portfolio into the scenario.
#' @param goto function(tab) to switch view.
mod_frontier_server <- function(id, data, graph, scenario, apply, goto) {
  moduleServer(id, function(input, output, session) {
    p <- data$process
    # computed once per set of levers, with the references (every process at
    # M3, M4, M5); a change of targets only adds the scenario's row
    fr_all <- reactive({
      sc <- scenario()
      frontier_refs(frontier_enumerate(data, graph, sc$cfg, sc$base), p)
    }) |> shiny::bindCache(scenario()$cfg)
    fr <- reactive(frontier_add(fr_all(), scenario()$targets))
    scen_row <- reactive(match_targets(fr()$targets, scenario()$targets, fr()$keys))
    axis <- reactive(if (identical(input$axis, "roi")) "roi" else "npv")
    front <- reactive(if (axis() == "roi") fr()$frontier_roi else fr()$frontier)
    best <- reactive({ f <- front(); f[which.max(fr()$points[[axis()]][f])] })
    pick <- reactive({
      i <- suppressWarnings(as.integer(input$pick))
      if (length(i) && !is.na(i) && i >= 1 && i <= fr()$n) i else best()
    })

    output$summary <- shiny::renderUI({
      f <- fr(); pts <- f$points; b <- best()
      fig <- function(label, value, sub) tags$div(class = "fig", tags$div(class = "fig-l", label),
                                                  tags$div(class = "fig-v", value), tags$div(class = "fig-s", sub))
      tags$div(class = "figs",
        if (f$sampled) fig("Combinations", formatC(f$n_total, format = "f", digits = 0, big.mark = ","),
          sprintf("too many to list: %s sampled (Latin hypercube) + %s found by frontier search",
                  formatC(sum(f$points$src == "sample"), format = "d", big.mark = ","),
                  formatC(sum(f$points$src != "sample"), format = "d", big.mark = ",")))
        else fig("Combinations", formatC(f$n, format = "d", big.mark = ","), "every level per process, all evaluated"),
        fig("On the frontier", length(front()), if (axis() == "roi") "best ROI for investing at least that much"
            else "no other costs less and has a higher NPV"),
        if (axis() == "roi") fig("Highest ROI", fmt_pct(pts$roi[b]), sprintf("for %s invested \u00b7 NPV %s", fmt_musd(pts$investment[b], 0), fmt_musd(pts$npv[b], 0)))
        else fig("Highest NPV", fmt_musd(pts$npv[b], 0), sprintf("for %s invested \u00b7 ROI %s", fmt_musd(pts$investment[b], 0), fmt_pct(pts$roi[b]))),
        fig("Base case", if (axis() == "roi") fmt_pct(pts$roi[f$base]) else fmt_musd(pts$npv[f$base], 0),
            sprintf("%s for %s \u00b7 %s", toupper(axis()), fmt_musd(pts$investment[f$base], 0),
                    if (f$base %in% front()) "on the frontier" else "below the frontier")),
        tags$div(class = "fig-note", "Levers from the Scenario view \u00b7 plan resources \u00b7 horizon ", scenario()$cfg$horizon_end,
          if (!is.na(scenario()$cap %||% NA)) " \u00b7 no budget cap (the Scenario view's cap applies to its own targets only)"))
    })
    output$chart <- shiny::renderUI(frontier_chart(fr(), scen_row(), pick(), axis(), W = 560, H = 440, band = TRUE,
                                                   ylim = frontier_ylim(fr())))
    output$risk <- shiny::renderUI({
      f <- fr()
      if (!isTRUE(f$uncertain)) return(tags$p(class = "hint fr-nounc",
        "No uncertainty in the input. Give metrics a range (value_low, value_high: P90 and P10 as a share of the estimate) and the config a cost range (cost_low, cost_high)."))
      frontier_chart(f, scen_row(), pick(), "npv_mean", W = 560, H = 440, x = "risk",
                     ylim = if (axis() == "npv") frontier_ylim(f))
    })

    output$pick_ui <- shiny::renderUI({
      f <- fr(); i <- pick(); pt <- f$points[i, ]
      tg <- f$targets[i, ]
      title <- if (i == best()) (if (axis() == "roi") "Highest ROI" else "Highest NPV") else if (i == f$base) "Base case" else if (i %in% f$refs)
        names(f$refs)[match(i, f$refs)] else if (i %in% front())
        sprintf("Frontier portfolio %d", match(i, front())) else "Selected combination"
      tagList(
        tags$div(class = "pane-h", tags$span(title)),
        facts(Investment = fmt_musd(pt$investment, 1), Value = paste(fmt_musd(pt$value, 1), "to horizon"),
              NPV = if (pt$npv >= 0) pos(fmt_musd(pt$npv, 1)) else neg(fmt_musd(pt$npv, 1)), ROI = fmt_pct(pt$roi),
              `NPV range` = if (isTRUE(f$uncertain)) sprintf("P90 %s \u00b7 P10 %s", fmt_musd(pt$npv_p90, 1), fmt_musd(pt$npv_p10, 1)),
              `Expected NPV` = if (isTRUE(f$uncertain)) sprintf("%s \u00b7 %.0f%% chance below zero", fmt_musd(pt$npv_mean, 1),
                                                                 100 * stats::pnorm(0, pt$npv_mean, max(pt$npv_sd, 1e-9))) ),
        tags$table(class = "tt fr-tg", tags$tbody(lapply(seq_len(nrow(p)), function(j) tags$tr(
          tags$td(p$name[j]),
          tags$td(class = "r", tags$span(class = paste0("lv-chip l", tg[[j]]), lvl(tg[[j]])),
                  if (tg[[j]] != p$target_level[j]) tags$span(class = "hint", paste0(" base ", lvl(p$target_level[j])))))))),
        shiny::actionButton(session$ns("apply"), "Apply to scenario", class = "btn-fr"),
        tags$p(class = "hint", "Sets these targets in the Scenario view, with its levers and acceleration."))
    })
    observeEvent(input$apply, {
      apply(list(targets = fr()$targets[pick(), ], n = as.numeric(Sys.time())))
      goto("scenario")
    })

    output$table <- shiny::renderUI({
      f <- fr(); x <- f$points[front(), ]; tg <- f$targets[front(), , drop = FALSE]; unc <- isTRUE(f$uncertain)
      tags$div(class = "fr-tbl",
        tags$div(class = "pane-h", tags$span("Frontier portfolios"), tags$span(class = "hint", paste(
          if (axis() == "roi") "best ROI for at least each investment" else "highest NPV for each investment",
          "\u00b7 columns are processes (hover for the name) \u00b7 click a row"))),
        tags$table(class = "tt",
          tags$thead(tags$tr(tags$th("#"), tags$th(class = "r", "Investment"), tags$th(class = "r", "NPV"),
                             if (unc) tags$th(class = "r", "P90\u2013P10"), tags$th(class = "r", "ROI"),
                             lapply(seq_len(nrow(p)), function(k) tags$th(class = "r", title = p$name[k], `data-tip` = htmltools::htmlEscape(p$name[k]), p$id[k])))),
          tags$tbody(lapply(seq_len(nrow(x)), function(j) tags$tr(
            class = paste("fr-row", if (x$idx[j] == pick()) "on"), `data-pick` = x$idx[j],
            tags$td(j), tags$td(class = "r", fmt_musd(x$investment[j], 1)), tags$td(class = "r", fmt_musd(x$npv[j], 1)),
            if (unc) tags$td(class = "r hint", sprintf("%s \u2013 %s", fmt_musd(x$npv_p90[j], 0), fmt_musd(x$npv_p10[j], 0))),
            tags$td(class = "r", fmt_pct(x$roi[j])),
            lapply(seq_len(nrow(p)), function(k) tags$td(class = "r",
              tags$span(class = paste0("lv-chip l", tg[j, k], if (tg[j, k] == p$current_level[k]) " cur"), lvl(tg[j, k])))))))))
    })
  })
}
