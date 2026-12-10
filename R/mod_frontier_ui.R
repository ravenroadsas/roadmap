#' Frontier view: which combination of maturity targets is worth pursuing
mod_frontier_ui <- function(id) {
  ns <- NS(id)
  tags$div(class = "fr-root", `data-input` = ns("pick"),
    tags$p(class = "lede", "Every combination of maturity targets (or a representative sample when there are too many), by investment and return. The frontier holds the combinations with the highest return for their investment."),
    shiny::uiOutput(ns("summary")),
    tags$div(class = "fr-layout",
      tags$section(class = "fr-chart",
        tags$div(class = "fr-pair",
          tags$div(
            tags$div(class = "pane-h", tags$span("Investment vs"),
                     tags$div(class = "fr-axis", shiny::radioButtons(ns("axis"), NULL, inline = TRUE,
                       choices = c("NPV" = "npv", "ROI" = "roi"), selected = "npv")),
                     tags$span(class = "hint", "line = efficient frontier \u00b7 band = its P10\u2013P90")),
            shiny::uiOutput(ns("chart"))),
          tags$div(class = "fr-risk",
            tags$div(class = "pane-h", tags$span("Expected NPV vs uncertainty"),
                     tags$span(class = "hint", "line = highest expected NPV for its uncertainty")),
            shiny::uiOutput(ns("risk")))),
        tags$p(class = "hint fr-key", paste(
          "Squares: combinations evaluated (darker = more; grey = found by the frontier search). Click a point in either chart.",
          "Uncertainty = the P10\u2013P90 spread of the NPV, from the ranges of each metric's value and of the cost;",
          "expected NPV = its mean (below the point NPV when the ranges are skewed down)."))),
      tags$aside(class = "fr-side", shiny::uiOutput(ns("pick_ui")))),
    shiny::uiOutput(ns("table")))
}
