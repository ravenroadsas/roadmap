#' Roadmap view server
#' @param scenario reactive list(cfg, base, resources) from the scenario view.
mod_roadmap_server <- function(id, data, graph, scenario) {
  moduleServer(id, function(input, output, session) {
    pids <- data$process$id
    observeEvent(input$all, shiny::updateCheckboxGroupInput(session, "scope", selected = pids))
    observeEvent(input$none, shiny::updateCheckboxGroupInput(session, "scope", selected = character(0)))

    scope <- reactive(input$scope %||% character(0)) |> shiny::debounce(250)
    query <- reactive(input$query %||% "") |> shiny::debounce(300)

    dd <- reactive(scenario()$data %||% data)            # enabler dates levelled under a budget cap
    model <- reactive({
      sc <- scenario()
      run_model(dd(), graph, sc$cfg, sc$base, sc$resources, targets = sc$targets, scope = scope())
    })

    observe({
      p <- viz_payload(dd(), model(), query(), session$ns(""))
      session$sendCustomMessage("roadmap-data",
        as.character(jsonlite::toJSON(p, dataframe = "rows", auto_unbox = TRUE, digits = 4)))
    })

    # acceleration curve: computed only while its view is open (one solve per quarter)
    curve <- reactive({
      sc <- scenario()
      acceleration_curve(dd(), graph, sc$cfg, sc$base, sc$targets, scope(), r_max = sc$r_max %||% 5)
    })
    observe({
      shiny::req(identical(input$view, "accel"))
      session$sendCustomMessage("roadmap-accel",
        as.character(jsonlite::toJSON(accel_payload(curve()), dataframe = "rows", auto_unbox = TRUE, digits = 4, null = "null")))
    })

    output$headline <- shiny::renderUI({
      n <- length(scope())
      chg <- sum(scenario()$targets != data$process$target_level)
      headline(dd(), model(), note = paste0(if (!is.na(scenario()$cap %||% NA)) sprintf("Budget cap $%.1fM/yr \u00b7 ", scenario()$cap),
        if (n == length(pids)) "All processes" else if (n == 0) "No process in scope" else sprintf("%d of %d processes in scope", n, length(pids)),
        if (chg) sprintf(" \u00b7 %d maturity target%s from the Scenario view", chg, if (chg > 1) "s" else "") else " \u00b7 base maturity targets"))
    })
    selection <- reactive(parse_selection(input$selection))
    output$dtitle <- shiny::renderText({
      s <- selection()
      if (is.null(s)) "Metrics" else c(milestone = "Milestone", metric = "Metric", enabler = "Enabler", process = "Process")[[s$type]]
    })
    output$detail <- shiny::renderUI(detail_ui(dd(), model(), selection()))
  })
}
