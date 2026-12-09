#' Frontier view: which combination of maturity targets is worth pursuing
mod_frontier_ui <- function(id) {
  ns <- NS(id)
  tags$div(class = "fr-root", `data-input` = ns("pick"),
    tags$p(class = "lede", "Every combination of maturity targets (or a representative sample when there are too many), by investment and return. The frontier holds the combinations with the highest return for their investment."),
    shiny::uiOutput(ns("summary")),
    tags$div(class = "fr-layout",
      tags$section(class = "fr-chart",
        tags$div(class = "pane-h", tags$span("Investment vs"),
                 tags$div(class = "fr-axis", shiny::radioButtons(ns("axis"), NULL, inline = TRUE,
                   choices = c("NPV" = "npv", "ROI" = "roi"), selected = "npv")),
                 tags$span(class = "hint", "squares = combinations evaluated (darker = more; grey = found by the frontier search) \u00b7 line = efficient frontier \u00b7 click a point")),
        shiny::uiOutput(ns("chart"))),
      tags$aside(class = "fr-side", shiny::uiOutput(ns("pick_ui")))),
    shiny::uiOutput(ns("table")))
}
