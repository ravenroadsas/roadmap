#' Scenario view server
#' @param apply reactiveVal of maturity targets to load (from the frontier).
#' @return reactive list(cfg, base, resources, targets) used by the roadmap view.
mod_scenario_server <- function(id, data, graph, cfg_table, apply = NULL) {
  moduleServer(id, function(input, output, session) {
    base <- config_values(cfg_table)
    p <- data$process
    # base / today / M5 apply to the processes shown (all, or the owner's)
    shown <- function() { o <- input$owner %||% ""; if (nzchar(o)) which(p$owner == o) else seq_len(nrow(p)) }
    set_targets <- function(v, rows = shown()) for (i in rows) shiny::updateRadioButtons(session, paste0("t_", i), selected = v[[i]])
    observeEvent(input$m_base, set_targets(p$target_level))
    observeEvent(input$m_cur, set_targets(p$current_level))
    observeEvent(input$m_max, set_targets(rep(5L, nrow(p))))
    if (!is.null(apply)) observeEvent(apply(), set_targets(apply()$targets[p$id], seq_len(nrow(p))), ignoreNULL = TRUE)
    targets <- reactive({
      stats::setNames(vapply(seq_len(nrow(p)), function(i) as.integer(input[[paste0("t_", i)]] %||% p$target_level[i]), 0L), p$id)
    }) |> shiny::debounce(150)
    levers <- cfg_table$key[lever_rows(cfg_table)]
    for (k in levers) local({
      kk <- k
      r <- cfg_table[cfg_table$key == kk, ]
      output[[paste0("v_", kk)]] <- shiny::renderText(fmt_cfg(r, input[[kk]] %||% r$value))
    })
    output$v_rm <- shiny::renderText(sprintf("\u00d7%.1f", input$rm %||% 2))
    observeEvent(input$reset, {
      for (k in levers) shiny::updateSliderInput(session, k, value = base[[k]])
      shiny::updateRadioButtons(session, "acc", selected = "plan")
      shiny::updateCheckboxInput(session, "cap_on", value = FALSE)
    })
    output$v_cap <- shiny::renderText(if (isTRUE(input$cap_on)) sprintf("$%.1fM / yr", input$cap %||% 0) else "off")
    capped <- reactive(isTRUE(input$cap_on) && is.numeric(input$cap) && input$cap > 0)

    cfg <- reactive({
      v <- base
      for (k in levers) v[[k]] <- input[[k]] %||% base[[k]]
      v$resource_multiplier <- if (identical(input$acc, "more") && !capped()) input$rm %||% 2 else 1
      v$since <- identical(input$basis, "since")
      v
    }) |> shiny::debounce(200)

    solved <- reactive({
      acc <- input$acc %||% "plan"
      if (!acc %in% c("date", "due") || capped()) return(NULL)
      solve_target(data, graph, cfg(), as.numeric(input$target %||% NA),
                   scope = if (acc == "due") "due" else "date",
                   r_max = max(cfg_table$max[cfg_table$key == "resource_multiplier"], 1),
                   targets = targets())
    })
    cap_val <- reactive(input$cap) |> shiny::debounce(300)
    levelled <- reactive({
      if (!capped()) return(NULL)
      budget_level(data, graph, cfg(), base, cap_val(), targets())
    })
    scenario <- reactive(list(cfg = cfg(), base = base, targets = targets(),
                              r_max = max(cfg_table$max[cfg_table$key == "resource_multiplier"], 1),
                              resources = if (is.null(solved())) NULL else solved()$resources,
                              data = if (is.null(levelled())) NULL else levelled()$data,
                              cap = if (is.null(levelled())) NA_real_ else levelled()$cap))
    model <- reactive(run_model(scenario()$data %||% data, graph, scenario()$cfg, base, scenario()$resources, targets()))
    base_model <- reactive(run_model(data, graph, utils::modifyList(base, list(since = cfg()$since)), base))

    output$headline <- shiny::renderUI({
      n <- sum(targets() != p$target_level)
      headline(scenario()$data %||% data, model(), compare = portfolio(base_model()),
               note = paste0("Change vs base", if (n) sprintf(" \u00b7 %d maturity target%s changed", n, if (n > 1) "s" else "")))
    })
    output$chart <- shiny::renderUI({
      m <- model()
      rng <- if (!identical(input$show_range, FALSE) && isTRUE(attr(model_uncertainty(scenario()$data %||% data, m), "any")))
        cum_uncertainty(scenario()$data %||% data, m)
      cash_chart(portfolio(m), portfolio(base_model()), range = rng)
    })
    output$export <- shiny::downloadHandler(
      filename = function() sprintf("roadmap_cashflow_%s.xlsx", format(Sys.time(), "%Y%m%d_%H%M")),
      content = function(file) {
        tg <- targets()
        acc <- input$acc %||% "plan"
        label <- paste0("Maturity targets: ", paste(sprintf("%s %s", names(tg), lvl(tg)), collapse = ", "),
                        " | acceleration: ", c(plan = "plan", more = "more resources", date = "target date", due = "due dates")[[acc]],
                        if (capped()) sprintf(" | yearly budget cap $%.1fM (acceleration off)", input$cap))
        cashflow_workbook(file, scenario()$data %||% data, model(), base, label)
      })
    output$maturity <- shiny::renderUI(maturity_ui(data, model(), base_model()))
    output$timing <- shiny::renderUI(tagList(
      if (!is.null(levelled())) budget_ui(data, levelled()),
      timing_ui(scenario()$data %||% data, model(), base_model(), solved())))
    scenario
  })
}

#' What the maturity targets change, by process, and which enablers come in or out
maturity_ui <- function(data, model, base_model) {
  s <- maturity_summary(data, model, base_model)
  x <- s$by_process
  ename <- function(id) data$enabler$name[match(id, data$enabler$id)]
  d <- function(v, good_up = TRUE) if (abs(v) < 0.05) "" else
    tags$span(class = if ((v > 0) == good_up) "pos" else "neg", paste0(if (v > 0) "+" else "\u2212", fmt_musd(abs(v))))
  tags$div(class = "matsum",
    tags$div(class = "pane-h", tags$span("By process"), tags$span(class = "hint", "value per year at full adoption \u00b7 cost to horizon \u00b7 change vs base")),
    tags$table(class = "tt",
      tags$thead(tags$tr(tags$th("Process"), tags$th("Maturity"), tags$th(class = "r", "Milestones"),
                         tags$th(class = "r", "Value / yr"), tags$th(class = "r", "Cost"), tags$th(class = "r", "NPV"))),
      tags$tbody(lapply(seq_len(nrow(x)), function(i) tags$tr(class = if (x$tgt[i] != x$base_tgt[i]) "chg",
        tags$td(x$name[i]),
        tags$td(lvl(x$cur[i]), " \u2192 ", tags$b(lvl(x$tgt[i])), if (x$tgt[i] != x$base_tgt[i]) tags$span(class = "hint", paste0(" (base ", lvl(x$base_tgt[i]), ")"))),
        tags$td(class = "r", x$ms[i], if (x$ms[i] != x$ms_base[i]) tags$span(class = "hint", sprintf(" (%+d)", x$ms[i] - x$ms_base[i]))),
        tags$td(class = "r", fmt_musd(x$run[i]), " ", d(x$run[i] - x$run_base[i])),
        tags$td(class = "r", fmt_musd(x$cost[i]), " ", d(x$cost[i] - x$cost_base[i], FALSE)),
        tags$td(class = "r", fmt_musd(x$npv[i]), " ", d(x$npv[i] - x$npv_base[i])))))),
    if (length(s$added) || length(s$dropped)) tags$p(class = "t-line",
      if (length(s$added)) tagList(tags$b(sprintf("%d enabler%s added: ", length(s$added), if (length(s$added) > 1) "s" else "")), paste(ename(s$added), collapse = ", "), ". "),
      if (length(s$dropped)) tagList(tags$b(sprintf("%d no longer needed: ", length(s$dropped))), paste(ename(s$dropped), collapse = ", "), ".")))
}

#' What the yearly budget cap does: spend per year and the enablers it delays
budget_ui <- function(data, lev) {
  mv <- budget_moves(data, lev)
  k <- lev$counted
  sp <- lev$spend[k]; pl <- lev$spend_plan[k]; yr <- lev$years[k]
  top <- max(c(sp, pl, lev$cap), 1e-9)
  bar <- function(v, cls) tags$span(class = paste("bc-bar", cls), style = sprintf("width:%.1f%%", 100 * v / top))
  tags$div(class = "budget",
    tags$div(class = "pane-h", tags$span(sprintf("Yearly budget cap: $%.1fM", lev$cap)),
             tags$span(class = "hint", "spend = capex + people + opex of the enablers in scope, $M \u00b7 acceleration off")),
    if (!lev$fits || length(lev$over)) tags$p(class = "t-bad", tags$b("The scope does not fit under the cap by the horizon"),
      sprintf(": over in %s. Lower the maturity targets or raise the cap.", paste(lev$over, collapse = ", ")))
    else tags$p(class = "t-ok", tags$b("Fits under the cap. "),
      if (nrow(mv)) sprintf("%d enabler%s start later; last milestone %s (plan %s).", nrow(mv), if (nrow(mv) > 1) "s" else "",
                            q_of(lev$last), q_of(lev$last_plan)) else "The plan already fits: no date moves."),
    tags$table(class = "tt bc",
      tags$thead(tags$tr(tags$th("Year"), tags$th(class = "bc-c", "Spend vs cap"), tags$th(class = "r", "Capped"), tags$th(class = "r", "Plan"))),
      tags$tbody(lapply(seq_along(yr), function(i) tags$tr(
        tags$td(yr[i]),
        tags$td(class = "bc-c", tags$div(class = "bc-track", bar(pl[i], "plan"), bar(sp[i], if (sp[i] > lev$cap + 1e-6) "over" else "cap"),
                tags$span(class = "bc-cap", style = sprintf("left:%.1f%%", 100 * lev$cap / top)))),
        tags$td(class = "r", fmt_musd(sp[i])), tags$td(class = "r", tags$span(class = "hint", fmt_musd(pl[i]))))))),
    if (nrow(mv)) tags$details(class = "bc-moves",
      tags$summary(sprintf("Enablers that start later (%d)", nrow(mv))),
      tags$table(class = "tt",
        tags$thead(tags$tr(tags$th("Enabler"), tags$th(class = "r", "Start"), tags$th(class = "r", "Go-live"), tags$th(class = "r", "Delay"))),
        tags$tbody(lapply(seq_len(nrow(mv)), function(i) tags$tr(
          tags$td(mv$name[i]), tags$td(class = "r", mv$start_plan[i], " \u2192 ", mv$start[i]),
          tags$td(class = "r", mv$end_plan[i], " \u2192 ", mv$end[i]),
          tags$td(class = "r", sprintf("%.2f yr", mv$delay_years[i]))))))))
}

#' What acceleration does: feasibility, late milestones, accelerated enablers
timing_ui <- function(data, model, base_model, solved = NULL) {
  s <- scenario_summary(data, model, base_model)
  ename <- function(id) data$enabler$name[match(id, data$enabler$id)]
  goal <- if (is.null(solved)) NULL else if (solved$scope == "due") "Every milestone by its due date" else
    sprintf("Every milestone by %s", q_of(solved$target))
  mname <- function(id) data$milestone$name[match(id, data$milestone$id)]
  head <- if (is.null(solved)) NULL else if (solved$feasible) {
    tags$p(class = "t-ok", tags$b(goal), sprintf(" is reachable: all %d milestones in scope.", solved$n_milestones))
  } else {
    mi <- solved$missed
    tags$div(class = "t-bad",
      tags$p(tags$b(goal), sprintf(": %d of %d milestones make it. These can't be brought forward enough:",
                                   solved$n_milestones - nrow(mi), solved$n_milestones)),
      tags$ul(lapply(seq_len(nrow(mi)), function(i) {
        b <- solved$blockers[solved$blockers$milestone_id == mi$milestone_id[i], ]
        tags$li(tags$b(mname(mi$milestone_id[i])), sprintf(" \u2014 ready %s at best (target %s). ", q_of(mi$ready[i]), q_of(mi$deadline[i])),
          tags$span(class = "hint", if (nrow(b) > 1) "Critical path: " else "Limited by: ",
            paste(sprintf("%s (%s)", ename(b$enabler_id), b$reason), collapse = " \u2192 ")))
      })))
  }
  a <- s$accelerated[order(-s$accelerated$extra_cost), ]
  tags$div(class = "timing",
    head,
    tags$p(class = "t-line", sprintf("Late milestones: %d", s$late),
           if (s$late != s$late_base) sprintf(" (base %d)", s$late_base),
           if (s$late_dep) tags$span(class = "neg", sprintf(" \u00b7 %d late dependenc%s", s$late_dep, if (s$late_dep > 1) "ies" else "y"))),
    if (nrow(a)) tags$table(class = "tt",
      tags$thead(tags$tr(tags$th("Enabler brought forward"), tags$th(class = "r", "Resources"), tags$th(class = "r", "Start"),
                         tags$th(class = "r", "Go-live"), tags$th(class = "r", "Extra cost"))),
      tags$tbody(lapply(seq_len(nrow(a)), function(i) tags$tr(
        tags$td(a$name[i]), tags$td(class = "r", if (a$resources[i] > 1 + 1e-9) sprintf("\u00d7%.2f", a$resources[i]) else "plan"),
        tags$td(class = "r", if (a$start_plan[i] - a$start[i] > 1e-6) paste(q_start(a$start_plan[i]), "\u2192", q_start(a$start[i])) else q_start(a$start[i])),
        tags$td(class = "r", q_of(a$end_plan[i]), " \u2192 ", q_of(a$end[i])),
        tags$td(class = "r", fmt_musd(a$extra_cost[i])))))))
}
