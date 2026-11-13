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

build <- Sys.getenv("TRANSFUSER_BUILD", "development")

# Same look as the web application: Solarized colours, frosted-glass cards, teal accent. Dark unless ?theme=light.
theme_for <- function(dark) {
  if (dark) bs_theme(version = 5, bg = "#073642", fg = "#eee8d5", primary = "#2aa198", secondary = "#586e75", "border-radius" = "12px")
  else bs_theme(version = 5, bg = "#fdf6e3", fg = "#073642", primary = "#1f8a82", secondary = "#93a1a1", "border-radius" = "12px")
}
css_for <- function(dark) {
  page <- if (dark) "linear-gradient(160deg,#002b36 0%,#073642 55%,#001f28 130%)" else "linear-gradient(160deg,#fdf6e3 0%,#f3ecd8 55%,#eee8d5 130%)"
  glass <- if (dark) "rgba(7,54,66,.62)" else "rgba(255,255,255,.72)"
  line <- if (dark) "rgba(255,255,255,.09)" else "rgba(0,43,54,.12)"
  top <- if (dark) "rgba(0,43,54,.74)" else "rgba(253,246,227,.8)"
  sprintf("body{background:%s fixed}
    .tf-head{background:%s;backdrop-filter:blur(22px) saturate(160%%);border-bottom:1px solid %s;padding:10px 18px;margin:0 -12px 14px;display:flex;justify-content:space-between;align-items:center;position:sticky;top:0;z-index:20}
    .tf-head h1{font-size:19px;font-weight:700;margin:0} .tf-head .small{opacity:.75}
    .card,.bslib-sidebar-layout,.bslib-value-box{background:%s !important;backdrop-filter:blur(22px) saturate(160%%);border:1px solid %s !important;border-radius:20px !important;box-shadow:0 8px 28px rgba(0,0,0,.18)}
    .bslib-sidebar-layout>.sidebar{background:transparent !important} .card-header{background:transparent;border-bottom:1px solid %s;font-weight:600}
    table{font-size:14px} .nav-tabs{border-bottom-color:%s} .shiny-plot-output img{background:transparent}
    .btn-default{color:inherit !important;border-color:%s !important;background:rgba(42,161,152,.18) !important}
    .btn-default:hover{background:rgba(42,161,152,.32) !important}",
    page, top, line, glass, line, line, line, if (dark) "rgba(42,161,152,.5)" else "rgba(31,138,130,.55)")
}

ui <- function(request) {
  dark <- !identical(parseQueryString(request$QUERY_STRING)$theme, "light")
  page_fluid(
    theme = theme_for(dark),
    title = "TransfuseR dashboard",
    tags$head(tags$style(HTML(css_for(dark)))),
    div(class = "tf-head", h1("TransfuseR dashboard: SEMSTAR core metrics"), uiOutput("who", inline = TRUE)),
    uiOutput("body"),
    p(class = "text-center small text-muted mt-3", paste("TransfuseR version", build))
  )
}

server <- function(input, output, session) {
  con <- tf_connect()
  session$onSessionEnded(function() DBI::dbDisconnect(con))
  user <- reactiveVal(NULL)
  raw <- reactiveVal(NULL)
  checked <- reactiveVal(FALSE)

  dark <- reactiveVal(TRUE)
  observeEvent(session$clientData$url_search, {
    query <- parseQueryString(session$clientData$url_search)
    dark(!identical(query$theme, "light"))
    name <- tf_login(con, query$token)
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
        p(class = "text-muted small mt-2", "You see the records your grants allow. Linked PCRs count as one patient. Identifiers are never shown here.")),
      navset_tab(
        nav_panel("Summary", layout_columns(fill = FALSE, uiOutput("box_patients"), uiOutput("box_units"), uiOutput("box_time"), uiOutput("box_alive")),
                  card(card_header("SEMSTAR core metrics"), tableOutput("metrics"))),
        nav_panel("Timing", layout_columns(col_widths = c(6, 6), card_plot("p_time"), card_plot("p_scene")), card_plot("p_monthly")),
        nav_panel("Shock Index", card_plot("p_si", "420px")),
        nav_panel("Products and causes", layout_columns(col_widths = c(6, 6), card_plot("p_products"), card_plot("p_causes", "420px"))),
        nav_panel("Hospital outcomes", layout_columns(col_widths = c(6, 6), card_plot("p_survival"), card_plot("p_dispo")),
                  card(card_header("Transfusion reactions in the first 24 hours"), tableOutput("reactions"))),
        nav_panel("Registry", card(card_header("Patients (linked PCRs combined; no identifiers)"), tableOutput("registry")))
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
  box <- function(title, value) value_box(title = title, value = value)

  output$box_patients <- renderUI(box("Patients transfused", metric_value("Patients transfused before hospital arrival")))
  output$box_units <- renderUI(box("Units given", metric_value("Blood product units transfused")))
  output$box_time <- renderUI(box("Notified to first blood (median)", metric_value("Unit notified to first blood product")))
  output$box_alive <- renderUI(box("Alive at 30 days", metric_value("Alive at 30 days")))
  output$metrics <- renderTable(metrics(), striped = TRUE, width = "100%")

  # Build each chart with the page's theme, on a transparent background.
  chart <- function(id, make, empty = "No records to show for this selection.") {
    output[[id]] <- renderPlot({
      old <- options(transfuser.dark = dark())
      on.exit(options(old))
      plot <- make()
      validate(need(!is.null(plot), empty))
      plot
    }, bg = "transparent")
  }
  chart("p_time", function() plot_time_to_blood(resp()))
  chart("p_scene", function() plot_scene_time(resp()))
  chart("p_monthly", function() plot_monthly(resp()))
  chart("p_si", function() plot_shock_index(resp()), "No vital signs to show for this selection.")
  chart("p_products", function() plot_products(dat()))
  chart("p_causes", function() plot_causes(resp()))
  chart("p_survival", function() plot_survival(dat()), "No hospital follow-up records that you can see.")
  chart("p_dispo", function() plot_ed_disposition(dat()), "No hospital follow-up records that you can see.")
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
