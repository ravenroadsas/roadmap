#' Acceleration view (Scenario sub-tab): what each quarter earlier costs
mod_accel_ui <- function(id) {
  ns <- NS(id)
  tags$div(class = "ac-root",
    tags$p(class = "lede", "What it costs to deliver every milestone of the scenario earlier, one quarter at a time, and what it does to the NPV."),
    shiny::uiOutput(ns("note")),
    tags$div(class = "ac-viz"),
    tags$div(class = "legend ac-legend"))
}

#' @param active reactive TRUE while the sub-tab is open (the curve is one solve per quarter)
mod_accel_server <- function(id, data, graph, scenario, active) {
  moduleServer(id, function(input, output, session) {
    curve <- reactive({
      sc <- scenario()
      acceleration_curve(sc$data %||% data, graph, sc$cfg, sc$base, sc$targets, NULL, r_max = sc$r_max %||% 5)
    })
    observe({
      shiny::req(active())
      session$sendCustomMessage("accel-data",
        as.character(jsonlite::toJSON(accel_payload(curve()), dataframe = "rows", auto_unbox = TRUE, digits = 4, null = "null")))
    })
    output$note <- shiny::renderUI({
      sc <- scenario()
      tags$p(class = "hint ac-note", "Maturity targets and levers from the Cashflow tab, all processes.",
        if (!is.na(sc$cap %||% NA)) sprintf(" The yearly budget cap ($%.1fM) is on: the curve starts from the levelled plan and its extra spend is not capped.", sc$cap))
    })
  })
}
