# TransfuseR dashboard: SEMSTAR core metrics for the records the signed-in user can see.
#
# The web application opens this page with a short-lived token. The token is exchanged in the database for the
# user's identity, and row-level security then limits every query to that user's records. The database role
# used here is read-only and cannot reach identifiers.
library(shiny)
library(bslib)
library(ggplot2)

for (f in list.files(file.path("..", "r", "R"), full.names = TRUE)) source(f)
web_url <- Sys.getenv("TRANSFUSER_WEB_URL", "")
report_rmd <- normalizePath(file.path("..", "reports", "semstar_core_report.Rmd"), mustWork = FALSE)

card_plot <- function(id, height = "340px") card(full_screen = TRUE, plotOutput(id, height = height))

ui <- page_fluid(
  theme = bs_theme(version = 5, primary = "#9b1c2e"),
  title = "TransfuseR dashboard",
  tags$head(tags$style(HTML(".tf-head{background:#9b1c2e;color:#fff;padding:10px 18px;margin:0 -12px 14px;display:flex;justify-content:space-between;align-items:center}
    .tf-head a{color:#fff} .tf-head h1{font-size:20px;margin:0} table{font-size:14px}"))),
  div(class = "tf-head", h1("TransfuseR dashboard: SEMSTAR core metrics"), uiOutput("who", inline = TRUE)),
  uiOutput("body")
)

server <- function(input, output, session) {
  con <- tf_connect()
  session$onSessionEnded(function() DBI::dbDisconnect(con))
  user <- reactiveVal(NULL)
  raw <- reactiveVal(NULL)
  checked <- reactiveVal(FALSE)

  observeEvent(session$clientData$url_search, {
    name <- tf_login(con, parseQueryString(session$clientData$url_search)$token)
    if (!is.null(name)) { user(name); raw(tf_load(con, name)) }
    checked(TRUE)
  }, once = TRUE)
  observeEvent(input$refresh, raw(tf_load(con, user())))

  output$who <- renderUI(if (!is.null(user())) span(user(), " · ", a(href = paste0(web_url, "/reports"), "Back to TransfuseR")))

  output$body <- renderUI({
    if (!checked()) return(p("Loading…"))
    if (is.null(user())) {
      return(card(card_body(h4("Open the dashboard from TransfuseR"),
        p("This page needs a link from the Reports page of TransfuseR. Links last 8 hours."),
        if (nzchar(web_url)) a(class = "btn btn-primary", href = paste0(web_url, "/reports"), "Go to TransfuseR"))))
    }
    d <- raw()
    dates <- if (nrow(d$responses)) range(as.Date(d$responses$unit_notified_at)) else c(Sys.Date() - 365, Sys.Date())
    layout_sidebar(
      sidebar = sidebar(width = 280,
        selectInput("agency", "EMS agency", c("All agencies you can see" = "all", stats::setNames(d$agencies$id, d$agencies$name))),
        dateRangeInput("dates", "Unit notified between", start = dates[1], end = dates[2]),
        actionButton("refresh", "Reload data"),
        downloadButton("report", "Download report"),
        p(class = "text-muted small mt-2", "You see the records your grants allow. Identifiers are never shown here.")),
      navset_tab(
        nav_panel("Summary", layout_columns(fill = FALSE, uiOutput("box_patients"), uiOutput("box_units"), uiOutput("box_time"), uiOutput("box_alive")),
                  card(card_header("SEMSTAR core metrics"), tableOutput("metrics"))),
        nav_panel("Timing", layout_columns(col_widths = c(6, 6), card_plot("p_time"), card_plot("p_scene")), card_plot("p_monthly")),
        nav_panel("Shock Index", card_plot("p_si", "420px")),
        nav_panel("Products and causes", layout_columns(col_widths = c(6, 6), card_plot("p_products"), card_plot("p_causes", "420px"))),
        nav_panel("Hospital outcomes", layout_columns(col_widths = c(6, 6), card_plot("p_survival"), card_plot("p_dispo")),
                  card(card_header("Transfusion reactions in the first 24 hours"), tableOutput("reactions"))),
        nav_panel("Registry", card(card_header("EMS responses (no identifiers)"), tableOutput("registry")))
      )
    )
  })

  dat <- reactive({
    req(raw(), input$agency, input$dates)
    filter_data(raw(), input$agency, input$dates[1], input$dates[2])
  })
  resp <- reactive(prepare_responses(dat()))
  metrics <- reactive(core_metrics(dat(), resp()))
  metric_value <- function(name) { v <- metrics()$Value[metrics()$Metric == name]; if (length(v)) sub(" \\(.*", "", v[1]) else "no data" }
  box <- function(title, value) value_box(title = title, value = value, theme = "light")

  output$box_patients <- renderUI(box("Patients transfused", metric_value("Patients transfused before hospital arrival")))
  output$box_units <- renderUI(box("Units given", metric_value("Blood product units transfused")))
  output$box_time <- renderUI(box("Notified to first blood (median)", metric_value("Unit notified to first blood product")))
  output$box_alive <- renderUI(box("Alive at 30 days", metric_value("Alive at 30 days")))
  output$metrics <- renderTable(metrics(), striped = TRUE, width = "100%")

  draw <- function(plot, empty = "No records to show for this selection.") {
    validate(need(!is.null(plot), empty))
    plot
  }
  output$p_time <- renderPlot(draw(plot_time_to_blood(resp())))
  output$p_scene <- renderPlot(draw(plot_scene_time(resp())))
  output$p_monthly <- renderPlot(draw(plot_monthly(resp())))
  output$p_si <- renderPlot(draw(plot_shock_index(resp()), "No vital signs to show for this selection."))
  output$p_products <- renderPlot(draw(plot_products(dat())))
  output$p_causes <- renderPlot(draw(plot_causes(resp())))
  output$p_survival <- renderPlot(draw(plot_survival(dat()), "No hospital follow-up records that you can see."))
  output$p_dispo <- renderPlot(draw(plot_ed_disposition(dat()), "No hospital follow-up records that you can see."))
  output$reactions <- renderTable({
    x <- dat()$reactions
    validate(need(nrow(x) > 0, "None recorded."))
    stats::setNames(as.data.frame(table(x$reaction), stringsAsFactors = FALSE), c("Reaction", "Patients"))
  })
  output$registry <- renderTable({
    validate(need(nrow(resp()) > 0, "No EMS responses that you can see."))
    registry_table(resp()[order(resp()$unit_notified_at, decreasing = TRUE), ])
  }, striped = TRUE, na = "")

  output$report <- downloadHandler(
    filename = function() paste0("semstar-core-report-", Sys.Date(), ".html"),
    content = function(file) {
      tmp <- file.path(tempdir(), "semstar_core_report.Rmd")
      file.copy(report_rmd, tmp, overwrite = TRUE)
      agency <- if (identical(input$agency, "all")) "All agencies you can see" else raw()$agencies$name[raw()$agencies$id == input$agency]
      rmarkdown::render(tmp, output_file = file, quiet = TRUE, envir = new.env(parent = globalenv()),
        params = list(data = dat(), user = user(), agency = agency, from = as.character(input$dates[1]), to = as.character(input$dates[2])))
    }
  )
}

shinyApp(ui, server)
