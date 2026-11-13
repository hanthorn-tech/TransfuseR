# TransfuseR dashboard: prehospital blood program performance (SEMSTAR).
#
# The web application opens this page with a short-lived token. The token is exchanged in the database for the
# user's identity, and row-level security then limits every query to that user's records. The database role
# used here is read-only and cannot reach identifiers. Linked PCRs are combined, so each row is one patient.
library(shiny)
library(bslib)
library(ggplot2)
library(plotly)
library(DT)

for (f in list.files(file.path("..", "r", "R"), full.names = TRUE)) source(f)
web_url <- Sys.getenv("TRANSFUSER_WEB_URL", "")
build <- Sys.getenv("TRANSFUSER_BUILD", "development")
report_rmd <- normalizePath(file.path("..", "reports", "semstar_core_report.Rmd"), mustWork = FALSE)
stakeholder_rmd <- normalizePath(file.path("..", "reports", "stakeholder_report.Rmd"), mustWork = FALSE)
# Every SEMSTAR core and expanded metric with its data elements and where it is stored (generated from the model).
semstar_map <- utils::read.csv(file.path("..", "r", "data", "semstar_mapping.csv"), check.names = FALSE, stringsAsFactors = FALSE)

AGENCY_COLOURS <- c("#2aa198", "#268bd2", "#b58900", "#6c71c4", "#cb4b16", "#859900", "#d33682", "#93a1a1")
COHORT_COLOURS <- stats::setNames(c("#d9534f", "#f0ad4e", "#22b14c", "#8a8f93"), unname(COHORTS))
RED <- "#d9534f"; TEAL <- "#2aa198"; BLUE <- "#268bd2"; GREEN <- "#22b14c"; ORANGE <- "#f0ad4e"

# ----------------------------------------------------------------- theme
# Same look as the web application: Solarized colours, frosted-glass cards, teal accent. Dark unless ?theme=light.
theme_for <- function(dark) {
  if (dark) bs_theme(version = 5, bg = "#073642", fg = "#eee8d5", primary = "#2aa198", secondary = "#586e75", "border-radius" = "12px")
  else bs_theme(version = 5, bg = "#fdf6e3", fg = "#073642", primary = "#1f8a82", secondary = "#93a1a1", "border-radius" = "12px")
}
css_for <- function(dark, alt = FALSE) {
  v <- if (alt) ALT_PALETTE else if (dark) list(page = "linear-gradient(160deg,#002b36 0%,#073642 55%,#001f28 130%)", glass = "rgba(7,54,66,.62)", solid = "#06303b",
                      line = "rgba(255,255,255,.1)", top = "rgba(0,43,54,.78)", ink = "#eee8d5", muted = "#93a1a1", accent = "#2aa198", soft = "rgba(42,161,152,.18)")
       else list(page = "linear-gradient(160deg,#fdf6e3 0%,#f3ecd8 55%,#eee8d5 130%)", glass = "rgba(255,255,255,.74)", solid = "#fdf6e3",
                 line = "rgba(0,43,54,.13)", top = "rgba(253,246,227,.85)", ink = "#073642", muted = "#586e75", accent = "#1f8a82", soft = "rgba(42,161,152,.14)")
  css <- "
    :root{--tf-page:%s;--tf-glass:%s;--tf-solid:%s;--tf-line:%s;--tf-top:%s;--tf-ink:%s;--tf-muted:%s;--tf-accent:%s;--tf-soft:%s}
    body{background:var(--tf-page) fixed}
    .navbar{background:var(--tf-top) !important;backdrop-filter:blur(22px) saturate(160%%);border-bottom:1px solid var(--tf-line)}
    .navbar-brand{font-weight:700;font-size:1.05rem;color:var(--tf-ink) !important}
    .navbar .nav-link{font-size:.9rem;padding:.35rem .6rem !important}
    .bslib-value-box .value-box-showcase{font-size:1.6rem !important;opacity:.85}
    .navbar .nav-link{color:var(--tf-muted) !important;font-weight:500}
    .navbar .nav-link.active{color:var(--tf-ink) !important;font-weight:700;border-bottom:3px solid var(--tf-accent)}
    .bslib-sidebar-layout>.sidebar,.bslib-sidebar-layout>.main{background:transparent !important}
    .bslib-sidebar-layout>.sidebar{border-right:1px solid var(--tf-line) !important}
    .card,.bslib-value-box{background:var(--tf-glass) !important;backdrop-filter:blur(22px) saturate(160%%);border:1px solid var(--tf-line) !important;border-radius:20px !important;box-shadow:0 8px 28px rgba(0,0,0,.18)}
    .bslib-value-box .value-box-title{color:var(--tf-muted)} .bslib-value-box .value-box-showcase{color:var(--tf-accent)}
    .card-header{background:transparent;border-bottom:1px solid var(--tf-line);font-weight:600}
    .card-footer{background:transparent;border-top:1px solid var(--tf-line)}
    .btn-default,.btn-outline-secondary{color:var(--tf-ink) !important;border-color:var(--tf-accent) !important;background:var(--tf-soft) !important}
    .tf-note{font-size:.85em;color:var(--tf-muted);background:var(--tf-soft);padding:10px;border-radius:12px;border-left:3px solid var(--tf-accent)}
    .tab-content,.tab-pane.active{overflow-y:auto !important;height:auto !important}
    bslib-layout-columns,.bslib-grid{flex:0 0 auto !important;height:auto !important;grid-auto-rows:auto !important;display:grid !important;margin-bottom:20px !important}
    .bslib-grid-item{height:auto !important;min-height:200px !important}
    table.dataTable,table.dataTable th,table.dataTable td{color:var(--tf-ink) !important;border-color:var(--tf-line) !important;background:transparent !important}
    .dataTables_wrapper,.dataTables_wrapper label,.dataTables_info,.page-link{color:var(--tf-muted) !important}
    .dataTables_wrapper input,.dataTables_wrapper select,.page-link{background:var(--tf-soft) !important;border-color:var(--tf-line) !important;color:var(--tf-ink) !important}

    /* A stakeholder report shown on the page */
    .report-screen{border-top:1px solid var(--tf-line);margin-top:1rem;padding-top:1rem;max-width:980px}
    .report-screen h1{font-size:1.25rem;margin:1.6rem 0 .6rem;color:var(--tf-accent)}
    .report-screen .report-title h1{font-size:1.6rem;margin:0 0 .2rem;color:var(--tf-ink)}
    .report-screen .report-title p{color:var(--tf-muted)}
    .report-screen table{width:auto;min-width:50%%;margin-bottom:1rem;color:var(--tf-ink)}
    .report-screen table th,.report-screen table td{padding:.3rem .8rem;border-bottom:1px solid var(--tf-line);color:var(--tf-ink);background:transparent}
    .report-screen img{max-width:100%%;height:auto}
    .report-screen .report-note{font-size:.85em;color:var(--tf-muted)}

    /* Launcher cards: a tile on the page; click it to open the report full screen. */
    .launcher-card[data-full-screen='false']{position:relative !important;height:auto !important;min-height:200px !important;display:flex !important;flex-direction:column !important;cursor:pointer !important;overflow:hidden !important;transition:transform .2s ease,box-shadow .2s ease,border-color .2s ease !important}
    .launcher-card[data-full-screen='false']:hover{transform:translateY(-4px) !important;box-shadow:0 12px 28px rgba(42,161,152,.22) !important;border-color:var(--tf-accent) !important}
    .launcher-card[data-full-screen='false']>.card-header,.launcher-card[data-full-screen='false']>.card-footer{display:none !important}
    .launcher-card[data-full-screen='false']>.card-body{margin:0 !important;padding:0 !important;height:100%% !important;display:flex !important;flex-direction:column !important;flex:1 1 auto !important}
    .launcher-card[data-full-screen='false'] .launcher-body{display:flex !important;flex-direction:column !important;align-items:center !important;justify-content:center !important;text-align:center !important;padding:22px 20px !important;flex:1 1 auto !important;height:100%% !important}
    .launcher-icon{font-size:1.6rem;color:var(--tf-accent);margin-bottom:10px;background:var(--tf-soft);width:52px;height:52px;border-radius:50%%;display:flex;align-items:center;justify-content:center;transition:all .25s ease}
    .launcher-card[data-full-screen='false']:hover .launcher-icon{background:var(--tf-accent);color:var(--tf-solid);transform:scale(1.08)}
    .launcher-title{font-size:1.05rem;font-weight:700;color:var(--tf-ink);margin-bottom:4px;line-height:1.3}
    .launcher-desc{font-size:.85rem;color:var(--tf-muted);line-height:1.35;margin-bottom:14px;max-width:440px}
    .btn-launch-report{display:inline-flex;align-items:center;gap:8px;border-radius:20px;padding:5px 18px;font-weight:600;font-size:.82rem;color:var(--tf-accent);border:1.5px solid var(--tf-accent);transition:all .2s ease;pointer-events:none}
    .launcher-card[data-full-screen='false']:hover .btn-launch-report{background:var(--tf-accent);color:var(--tf-solid)}
    .launcher-card[data-full-screen='false'] .report-content{position:absolute !important;left:-9999px !important;top:-9999px !important;width:1000px !important;height:600px !important;visibility:hidden !important;opacity:0 !important;pointer-events:none !important;z-index:-10 !important}
    /* Lazy content (the map) is not drawn until its card is opened. */
    .launcher-card[data-full-screen='false'] .report-content.lazy{display:none !important}
    #bslib-full-screen-overlay{z-index:99990 !important}
    .launcher-card[data-full-screen='true']{position:fixed !important;top:3.5rem !important;left:1.5rem !important;right:1.5rem !important;bottom:1.5rem !important;z-index:99999 !important;width:auto !important;height:auto !important;max-height:none !important;display:flex !important;flex-direction:column !important;box-shadow:0 20px 60px rgba(0,0,0,.45) !important;background:var(--tf-solid) !important;backdrop-filter:none !important;cursor:default !important;transform:none !important}
    .launcher-card[data-full-screen='true'] .launcher-body{display:none !important}
    .launcher-card[data-full-screen='true']>.card-header{display:flex !important;padding:14px 24px !important;font-size:1.15rem !important;flex-shrink:0 !important}
    .launcher-card[data-full-screen='true']>.card-footer{display:block !important;padding:12px 24px !important;flex-shrink:0 !important;color:var(--tf-muted);font-size:.85em}
    .launcher-card[data-full-screen='true']>.card-body{margin:0 !important;padding:0 !important;display:flex !important;flex-direction:column !important;flex:1 1 auto !important;height:100%% !important;min-height:0 !important;overflow:auto !important}
    .launcher-card[data-full-screen='true'] .report-content{position:relative !important;left:0 !important;top:0 !important;width:100%% !important;height:100%% !important;min-height:0 !important;display:flex !important;flex-direction:column !important;flex:1 1 auto !important;padding:16px 20px !important;box-sizing:border-box !important;visibility:visible !important;opacity:1 !important;pointer-events:auto !important;z-index:1 !important}
    .launcher-card[data-full-screen='true'] .report-content .plotly{width:100%% !important;height:100%% !important;min-height:520px !important;flex:1 1 auto !important}
    .launcher-card[data-full-screen='true'] .report-content .datatables{width:100%% !important}"
  paste0(sprintf(css, v$page, v$glass, v$solid, v$line, v$top, v$ink, v$muted, v$accent, v$soft), if (alt) ALT_CSS else "")
}
# Alternate display, chosen in the web application.
ALT_PALETTE <- list(page = "#000", glass = "#000", solid = "#000", line = "rgba(186,164,229,.4)", top = "#000", ink = "#fcc19f", muted = "#d29b7f",
                    accent = "#eb943a", soft = "rgba(136,153,255,.22)")
ALT_CSS <- "
    body,.navbar,.card,.btn,h1,h2,h3,h4,h5{font-family:'Antonio','Tungsten','Oswald','Roboto Condensed','Arial Narrow',Arial,sans-serif !important;letter-spacing:.03em}
    .navbar{border-bottom:14px solid #8899ff !important;border-radius:0 0 0 46px;backdrop-filter:none !important}
    .navbar-brand,.navbar .nav-link,.card-header,.btn,.launcher-title,.bslib-value-box .value-box-title{text-transform:uppercase}
    .navbar-brand{color:#eb943a !important}
    .navbar .nav-link.active{border-bottom:none !important;background:#baa4e5;color:#000 !important;border-radius:999px;padding:.2rem .9rem !important}
    .card,.bslib-value-box{border:none !important;border-left:12px solid #baa4e5 !important;border-radius:22px 0 0 22px !important;background:#000 !important;box-shadow:none !important;backdrop-filter:none !important}
    .bslib-value-box:nth-child(3n+2),.card:nth-of-type(3n+2){border-left-color:#8899ff !important}
    .bslib-value-box:nth-child(3n+3),.card:nth-of-type(3n+3){border-left-color:#ea9c72 !important}
    .card-header{color:#eb943a !important;background:#000 !important;border:none !important}
    .btn,.btn-launch-report{border:none !important;border-radius:999px !important;background:#baa4e5 !important;color:#000 !important}
    .bslib-sidebar-layout>.sidebar{border-right:12px solid #d29b7f !important}
    .value-box-value{color:#eb943a !important}"

launcher_js <- "
  $(document).on('click', '.launcher-card', function(e) {
    if ($(this).attr('data-full-screen') !== 'true' && !$(e.target).closest('.bslib-full-screen-enter, .btn-exit-card').length) {
      $(this).find('.bslib-full-screen-enter').click();
    }
  });
  // bslib announces full screen changes with a native event named 'bslib.card' (jQuery would read the dot as a namespace).
  document.addEventListener('bslib.card', function(e) {
    var card = e.target, detail = e.detail || {};
    if (!detail.fullScreen) { $(card).trigger('hidden'); return; }
    $(card).trigger('shown');                       // lets Shiny draw content that waited for the card to open
    [80, 250, 600].forEach(function(ms) { setTimeout(function() {
      window.dispatchEvent(new Event('resize'));
      $(card).find('.js-plotly-plot').each(function() { if (window.Plotly && window.Plotly.Plots) window.Plotly.Plots.resize(this); });
      $(card).find('.dataTable').each(function() { if ($.fn.DataTable && $.fn.DataTable.isDataTable(this)) $(this).DataTable().columns.adjust(); });
    }, ms); });
  }, true);"

# A tile that opens its report full screen.
launcher <- function(title, desc, icon_name, content, footer = NULL, lazy = FALSE) {
  card(class = "launcher-card", full_screen = TRUE,
    card_header(div(class = "d-flex justify-content-between align-items-center w-100", span(strong(title)),
      tags$button(type = "button", class = "btn btn-sm btn-outline-secondary btn-exit-card", title = "Exit full screen view",
        onclick = "event.stopPropagation(); var c = $(this).closest('.launcher-card')[0]; if (window.bslib && bslib.Card) { var i = bslib.Card.getInstance(c); if (i) i.exitFullScreen(); } else { $('#bslib-full-screen-overlay .bslib-full-screen-exit').click(); }",
        icon("compress"), " Return to Dashboard"))),
    div(class = "launcher-body", div(class = "launcher-icon", icon(icon_name)), div(class = "launcher-title", title),
        div(class = "launcher-desc", desc), div(class = "btn-launch-report", icon("expand"), "Launch Full-Screen Report")),
    div(class = if (lazy) "report-content lazy" else "report-content", content),
    if (!is.null(footer)) card_footer(footer))
}
chart <- function(id, height = "550px") plotlyOutput(id, height = height)
kpi <- function(title, id, icon_name, note) value_box(title = title, value = textOutput(id), showcase = icon(icon_name), showcase_layout = "top right", p(class = "small", note))

# -------------------------------------------------------------------- UI
ui <- function(request) {
  alt <- identical(parseQueryString(request$QUERY_STRING)$ui, "lcars")
  dark <- alt || !identical(parseQueryString(request$QUERY_STRING)$theme, "light")
  page_navbar(
    title = "Prehospital Blood Program Performance (SEMSTAR)",
    id = "tabs",
    window_title = "TransfuseR dashboard",
    theme = theme_for(dark),
    header = tagList(tags$head(tags$style(HTML(css_for(dark, alt))), tags$script(HTML(launcher_js))), uiOutput("gate")),
    footer = p(class = "text-center small text-muted my-2", paste("TransfuseR version", build)),
    sidebar = sidebar(title = "Dashboard Filters", width = 300, uiOutput("filters")),

    nav_panel("Executive Summary",
      layout_column_wrap(width = "190px", fill = FALSE,
        value_box(title = "Total Patients", value = textOutput("kpi_total_patients"), showcase = icon("truck-medical"), showcase_layout = "top right",
                  p(class = "small", textOutput("kpi_agency_split"))),
        kpi("Scene to Transfusion", "kpi_median_time", "stopwatch", "Scene to first blood"),
        kpi("PSAP to Transfusion", "kpi_median_psap_time", "headset", "911 call to first blood"),
        kpi("HCC (Cohort 1)", "kpi_hcc_rate", "triangle-exclamation", "Circulatory collapse"),
        kpi("Shock Index Delta", "kpi_delta_si", "heart-pulse", "Pre- vs. post-transfusion")),
      layout_columns(col_widths = c(6, 6), fill = FALSE,
        launcher("Transfusion Timelines", "PSAP call vs. scene arrival intervals.", "clock", chart("plot_timeline_distribution"),
                 "Interval from 911 call and scene arrival to first blood."),
        launcher("Agency Timelines", "Operational intervals by EMS agency.", "chart-bar", chart("plot_agency_timelines"),
                 "Median operational intervals stratified by agency.")),
      layout_columns(col_widths = c(6, 6), fill = FALSE,
        launcher("Product Volumes", "Blood products transfused by agency.", "droplet", chart("plot_product_types")),
        launcher("Resuscitation Intensity (WBEU)", "Whole Blood Equivalent Units by agency.", "flask", chart("plot_wbeu_agency"),
                 "1 WBEU = 1 Unit Whole Blood or (1 PRBC + 1 Plasma). Components = 0.5 WBEU.")),
      layout_columns(col_widths = c(6, 6), fill = FALSE,
        launcher("Resuscitation Co-Therapies", "TXA and Calcium adherence rates.", "notes-medical", chart("plot_co_therapies")),
        launcher("Patient Acuity (AVPU)", "Baseline responsiveness before blood.", "brain", chart("plot_avpu")))),

    nav_panel("Clinical & Shock Analysis",
      layout_columns(col_widths = c(6, 6),
        launcher("Heart Rate vs. SBP Physiological Mapping",
          "Interactive 2D hemodynamic space mapping patients into SEMSTAR clinical zones (Cohort 1 HCC, Cohort 2 At Risk, Cohort 3 Low Risk).",
          "heart-pulse", chart("plot_physiological_space", "600px"),
          tagList(strong("Clinical Zones:"), span(style = paste0("color:", RED, ";font-weight:bold"), " Red Zone:"),
            " Cohort 1 (Hemorrhagic Circulatory Collapse - SBP < 70, or SBP < 90 & HR > 108). ",
            span(style = paste0("color:", ORANGE, ";font-weight:bold"), " Orange Zone:"), " Cohort 2 (At Risk - Shock Index >= 1.0). ",
            span(style = paste0("color:", GREEN, ";font-weight:bold"), " Green Zone:"), " Cohort 3 (Low Risk - Shock Index < 1.0).")),
        launcher("Patient Severity Stratification & Shock Index",
          "Stratification of patients across standardized SEMSTAR risk cohorts and prehospital Shock Index threshold evaluation.", "shield-halved",
          tagList(chart("plot_cohort_distribution", "350px"), hr(), strong("Shock Severity Index Overview"),
            p("The prehospital Shock Index (SI = Heart Rate / Systolic Blood Pressure) is a validated indicator of occult hemorrhage and systemic hypoperfusion. An SI >= 1.0 signifies severe circulatory failure requiring immediate blood administration."),
            p("SEMSTAR standardizes the identification of the highest-risk subgroup as ", strong("Hemorrhagic Circulatory Collapse (HCC)"), " to enable benchmarking of ultra-early resuscitation protocols.")))),
      layout_columns(col_widths = c(6, 6),
        launcher("Physiological Resuscitation Response (Pre- vs. Post-Transfusion)",
          "Multi-vital comparison of Systolic Blood Pressure, Heart Rate and Mean Arterial Pressure before and after blood product administration.",
          "chart-line", chart("plot_vitals_whisker", "500px"),
          "Box-and-whisker plot comparing Systolic BP (mmHg), Heart Rate (bpm) and Mean Arterial Pressure (MAP) before and after blood administration."),
        launcher("Shock Index Resuscitation Trend (Pre- vs. Post-Transfusion)",
          "Pre- vs. post-transfusion Shock Index reduction (Delta SI) achieved through intravascular volume restoration.", "gauge-high",
          chart("plot_si_whisker", "500px"), "Shock Index (SI = Heart Rate / Systolic BP) before vs. after blood transfusion. SI < 1.0 represents safe hemodynamics."))),

    nav_panel("Demographics & Injury Profile",
      layout_columns(col_widths = c(6, 6),
        launcher("Clinical Etiology: Trauma vs. Medical Split",
          "Proportion of prehospital transfusions for acute traumatic injury versus non-traumatic medical hemorrhage.", "scale-balanced",
          chart("plot_trauma_medical_split", "500px"), "Transfused patients categorized into acute traumatic injury vs. non-traumatic medical etiologies."),
        launcher("Trauma vs. Medical Split by EMS Agency", "Trauma versus medical transfusion case volumes for each EMS agency.", "hospital",
          chart("plot_etiology_agency", "500px"), "Cross-tabulation of trauma versus medical transfusion volume by agency.")),
      layout_columns(col_widths = c(4, 4, 4),
        launcher("Age Distribution", "Age distribution of transfused patients by EMS agency.", "users", chart("plot_age_hist", "500px")),
        launcher("Sex Split", "Proportion of patients receiving prehospital blood by sex (ePatient.25).", "venus-mars", chart("plot_gender_pie", "500px")),
        launcher("Race & Ethnicity Distribution", "Demographic profile by the NEMSIS race categories (ePatient.14).", "id-card", chart("plot_race_bar", "500px"))),
      layout_columns(col_widths = c(6, 6),
        launcher("Time of Day", "Hour of the 911 call, in the local time of the transporting agency (24-hour clock).", "clock",
          chart("plot_time_of_day", "500px"), "Local time of the transporting agency. Linked PCRs written in another time zone are converted to it."),
        launcher("Day of Week", "Patients transfused by day of the week (local date).", "calendar-days", chart("plot_weekday", "500px"))),
      layout_columns(col_widths = c(6, 6),
        launcher("External Cause of Injury (Trauma Subtypes)", "Trauma mechanisms including MVC/MCC, assault, falls and contact force.", "car-burst",
          chart("plot_injury_cause")),
        launcher("Primary Clinical Impression", "Primary provider impressions documented on the encounter (eSituation.11).", "stethoscope",
          chart("plot_primary_symptom", "600px")))),

    nav_panel("Geospatial Heat Map",
      launcher("Prehospital Transfusion Geospatial Performance Map",
        "Interactive map with transfusion density contours, ZIP-code clusters and Shock Index delta across the response area.", "map-location-dot",
        chart("plot_geospatial_map", "680px"),
        tagList(strong("Map Legend: "), strong("Glowing heat contours:"), " transfusion density hot-spots. ", strong("Bubbles:"),
          " at scene ZIP code centroids (eScene.19), sized by volume and coloured by average Shock Index delta (green = improved hemodynamics)."), lazy = TRUE)),

    nav_panel("Case Registry",
      launcher("SEMSTAR Prehospital Patient Registry",
        "Patient-level registry of demographics, vital signs, transfused units, PSAP and scene intervals and co-therapies, with filtering, sorting and CSV export. No identifiers.",
        "table", tagList(div(class = "d-flex justify-content-end mb-3", downloadButton("download_registry", "Download Filtered Registry (CSV)", class = "btn-sm")),
                         DTOutput("table_registry")))),

    nav_panel("Hospital Outcomes",
      layout_columns(col_widths = c(6, 6),
        launcher("Survival After Hospital Arrival", "Share of patients alive at arrival, 6, 12 and 72 hours and 30 days (SEMSTAR core 67-71).", "heart",
          chart("plot_survival", "500px"), "Share of patients with a known status at each time point, from the hospital follow-up records you can see."),
        launcher("ED Disposition", "Where patients went from the emergency department (SEMSTAR core 73-79).", "bed-pulse", chart("plot_dispo", "500px"))),
      card(card_header("Transfusion reactions in the first 24 hours"), tableOutput("reactions"))),

    nav_panel("SEMSTAR Metrics",
      navset_card_tab(
        nav_panel("Core metrics", div(class = "d-flex justify-content-end mb-2", downloadButton("report", "Download core metrics report", class = "btn-sm")),
                  tableOutput("metrics")),
        nav_panel("Expanded metrics", p(class = "text-muted small", "Expanded metrics this build has no field for are listed as \"Not collected\"."),
                  tableOutput("metrics_expanded")))),

    nav_panel("Stakeholder Reports",
      card(fill = FALSE, card_header("Monthly, quarterly and annual performance reports"), card_body(fillable = FALSE,
        p(class = "text-muted", "Choose who the report is for, its scope and its period. The report holds the records you can see, and no patient identifiers."),
        layout_columns(col_widths = c(3, 4, 2, 3), fill = FALSE,
          selectInput("rep_audience", "Report for", choices = stats::setNames(names(REPORT_AUDIENCES), unname(REPORT_AUDIENCES)), selectize = FALSE),
          uiOutput("rep_scope_ui"),
          selectInput("rep_period", "Period", choices = c("Month" = "month", "Quarter" = "quarter", "Year" = "year"), selected = "quarter", selectize = FALSE),
          uiOutput("rep_when_ui")),
        div(class = "d-flex align-items-center gap-3 mb-3", downloadButton("rep_download", "Export PDF", class = "btn-primary"),
            span(class = "text-muted small", "The report is shown below. Export it to keep or send a copy.")),
        uiOutput("rep_preview"),
        uiOutput("rep_screen")))),

    nav_panel("SEMSTAR Framework Info",
      layout_columns(col_widths = c(8, 4),
        card(card_header(strong("About the SEMSTAR Framework")),
          div(style = "padding:10px;font-size:.95em;line-height:1.6",
            h4("Standardized EMS Metrics for Survival in Transfusion and Advanced Resuscitation"),
            p("Prehospital blood transfusion (PHBT) programs have expanded rapidly. A major hurdle in clinical research and program evaluation is the lack of standardized reporting. The ",
              strong("SEMSTAR Framework"), " was established in 2026 by an international consensus of trauma surgeons, EMS physicians and data scientists to address this."),
            p("SEMSTAR standardizes a dataset of ", strong("86 Core Elements"), " and ", strong("82 Expanded Elements"),
              " spanning patient characteristics, clinical triggers, logistical timelines, transfusion volumes, concomitant therapies and safety metrics."),
            h5("Standardized Clinical Cohorts:"),
            tags$ul(
              tags$li(strong("Cohort 1: Hemorrhagic Circulatory Collapse (HCC)"), " - Patients in extremis: SBP < 70 mmHg, or SBP < 90 mmHg and heart rate > 108 bpm, or cardiac arrest."),
              tags$li(strong("Cohort 2: At Risk"), " - Evidence of active hemorrhage and hypoperfusion: pre-transfusion Shock Index >= 1.0 (excluding Cohort 1)."),
              tags$li(strong("Cohort 3: Low Risk"), " - Blood given on other clinical triggers, with a Shock Index < 1.0.")),
            h5("Resuscitative Best Practices Tracked in SEMSTAR:"),
            tags$ul(
              tags$li(strong("PSAP to Transfusion:"), " Total emergency system interval from the 911 call to blood initiation."),
              tags$li(strong("Scene Arrival to Transfusion:"), " Operational interval from arrival on scene to blood initiation."),
              tags$li(strong("TXA Co-Administration:"), " Tranexamic acid alongside blood products in hemorrhage."),
              tags$li(strong("Calcium Co-Administration:"), " Hypocalcemia is common in hemorrhagic shock and is worsened by citrate in blood products; programs track intravenous calcium.")),
            h5("How this dashboard counts:"),
            tags$ul(
              tags$li("One row is one patient. PCRs from several units or agencies that are linked to the same patient are combined; the transporting agency owns the patient."),
              tags$li("Vital signs before blood are the last set at or before the first blood product; vital signs after blood are the last set after it."),
              tags$li("You see the records your grants allow. Identifiers are never shown here.")))),
        card(card_header(strong("How to read the mapping")),
          div(style = "padding:10px;font-size:.9em;line-height:1.55",
            p("The table below lists all 86 core and 82 expanded SEMSTAR metrics with the data elements they map to (NEMSIS, NTDS, ITDX or manual entry) and the field that stores each one in TransfuseR."),
            p(strong("Not collected"), " marks a metric this build has no field for."),
            p("Search the table for an element number such as eVitals.10, a metric name, or a field.")))),
      card(card_header(strong("NEMSIS-to-SEMSTAR Variable Mapping (all core and expanded metrics)")), card_body(fillable = FALSE, DTOutput("table_nemsis_mapping")))),

    nav_spacer(),
    nav_item(uiOutput("who", inline = TRUE))
  )
}

# ---------------------------------------------------------------- server
server <- function(input, output, session) {
  con <- tf_connect()
  session$onSessionEnded(function() DBI::dbDisconnect(con))
  user <- reactiveVal(NULL)
  raw <- reactiveVal(NULL)
  checked <- reactiveVal(FALSE)
  dark <- reactiveVal(TRUE)

  observeEvent(session$clientData$url_search, {
    query <- parseQueryString(session$clientData$url_search)
    dark(identical(query$ui, "lcars") || !identical(query$theme, "light"))
    name <- tf_login(con, query$token)
    if (!is.null(name)) { user(name); raw(tf_load(con, name)) }
    if (identical(query$tab, "reports")) nav_select("tabs", "Stakeholder Reports")
    checked(TRUE)
  }, once = TRUE)
  observeEvent(input$refresh, raw(tf_load(con, user())))

  output$who <- renderUI(if (!is.null(user())) span(class = "small", user(), " · ", a(href = paste0(web_url, "/reports"), "Back to TransfuseR")))
  output$gate <- renderUI({
    if (!checked() || !is.null(user())) return(NULL)
    card(class = "m-3", card_body(h4("Open the dashboard from TransfuseR"),
      p("This page needs a link from the Reports page of TransfuseR. Links last 8 hours."),
      if (nzchar(web_url)) a(class = "btn btn-primary", href = paste0(web_url, "/reports"), "Go to TransfuseR")))
  })

  cases <- reactive({ req(raw()); case_table(raw()) })

  output$filters <- renderUI({
    req(raw())
    df <- cases()
    agencies <- sort(unique(c(df$Agency, unlist(strsplit(df$Agencies, ", ", fixed = TRUE)))))
    dates <- if (nrow(df)) range(df$IncidentDate, na.rm = TRUE) else c(Sys.Date() - 365, Sys.Date())
    genders <- sort(unique(df$Gender)); cohorts <- intersect(unname(COHORTS), unique(df$Cohort))
    tagList(
      selectInput("filter_agency", "EMS Agency", choices = c("All Agencies" = "all", stats::setNames(agencies, agencies)), selectize = FALSE),
      sliderInput("filter_age", "Patient Age (Years)", min = 0, max = 110, value = c(0, 110), step = 1),
      checkboxGroupInput("filter_gender", "Sex", choices = genders, selected = genders),
      checkboxGroupInput("filter_cohort", "Clinical Cohort Status", choices = cohorts, selected = cohorts),
      checkboxGroupInput("filter_etiology", "Clinical Etiology", choices = c("Trauma", "Medical"), selected = c("Trauma", "Medical")),
      dateRangeInput("filter_date", "Incident Date Range", start = dates[1], end = dates[2]),
      actionButton("refresh", "Reload data", class = "btn-sm"),
      hr(),
      div(class = "tf-note", strong("Reporting scope: "), "prehospital transfusions in the records you can see. Linked PCRs count as one patient.", br(),
          strong("Hospital outcomes: "), sprintf("%d follow-up record(s) you can see.", nrow(raw()$encounters)), br(),
          strong("Times: "), "local time of each patient's transporting agency, 24-hour clock.", br(),
          strong("Loaded: "), report_now()))
  })
  outputOptions(output, "filters", suspendWhenHidden = FALSE)

  none <- function(x) if (is.null(x)) character(0) else x
  df_filtered <- reactive({
    req(raw(), input$filter_agency, input$filter_date)
    filter_cases(cases(), input$filter_agency, input$filter_age, none(input$filter_gender), none(input$filter_cohort), none(input$filter_etiology), input$filter_date)
  })
  # The same patients in the underlying tables, for the outcome charts, the core metric table and the report.
  # A user with hospital access only has no EMS rows: their follow-up records are kept as they are.
  dat <- reactive({
    d <- raw()
    if (nrow(d$responses)) {
      ids <- d$responses$id[patient_label(d$responses) %in% df_filtered()$PatientID]
      d$responses <- d$responses[d$responses$id %in% ids, , drop = FALSE]
      for (name in c("vitals", "transfusions", "procedures", "medications", "arrests", "encounters")) {
        d[[name]] <- d[[name]][d[[name]]$response_id %in% ids, , drop = FALSE]
      }
      d$reactions <- d$reactions[d$reactions$encounter_id %in% d$encounters$id, , drop = FALSE]
    }
    d
  })
  metrics <- reactive(core_metrics(dat()))

  # ------------------------------------------------------------ helpers
  ink <- function() if (dark()) "#eee8d5" else "#073642"
  grid <- function() if (dark()) "rgba(255,255,255,.12)" else "rgba(0,43,54,.12)"
  agency_colours <- function(df) { a <- sort(unique(df$Agency)); stats::setNames(AGENCY_COLOURS[(seq_along(a) - 1) %% length(AGENCY_COLOURS) + 1], a) }
  # Give every chart the page's colours and a transparent background.
  styled <- function(p, legend = TRUE, ...) {
    axis <- list(gridcolor = grid(), zerolinecolor = grid(), linecolor = grid(), tickfont = list(color = ink()), titlefont = list(color = ink()))
    p %>% layout(paper_bgcolor = "rgba(0,0,0,0)", plot_bgcolor = "rgba(0,0,0,0)", font = list(color = ink()), xaxis = axis, yaxis = axis,
                 showlegend = legend, legend = list(orientation = "h", y = -0.2, font = list(color = ink())), ...) %>%
      config(displaylogo = FALSE)
  }
  gg <- function(build_plot, tooltip = "all", legend = TRUE, ...) {
    old <- options(transfuser.dark = dark()); on.exit(options(old))
    styled(ggplotly(build_plot(), tooltip = tooltip), legend = legend, ...)
  }
  # Charts are drawn in the background so a launcher card opens at once. A lazy chart waits until its card is open.
  plot_out <- function(id, make, lazy = FALSE) {
    output[[id]] <- renderPlotly({
      df <- df_filtered()
      validate(need(nrow(df) > 0, "No transfused patients for this selection."))
      make(df)
    })
    outputOptions(output, id, suspendWhenHidden = lazy)
  }
  med <- function(x) { x <- x[!is.na(x)]; if (length(x)) round(stats::median(x), 1) else NA_real_ }
  by_agency <- function(df, fun) do.call(rbind, lapply(split(df, df$Agency), fun))

  # ---------------------------------------------------------------- KPIs
  text_out <- function(id, make) { output[[id]] <- renderText(make(df_filtered())); outputOptions(output, id, suspendWhenHidden = FALSE) }
  text_out("kpi_total_patients", function(df) nrow(df))
  text_out("kpi_agency_split", function(df) {
    if (!nrow(df)) return("No patients")
    tab <- sort(table(df$Agency), decreasing = TRUE)
    paste(sprintf("%s: %d", names(tab), as.integer(tab)), collapse = " · ")
  })
  text_out("kpi_median_time", function(df) { m <- med(df$TimeToBlood); if (is.na(m)) "N/A" else paste0(m, " min") })
  text_out("kpi_median_psap_time", function(df) { m <- med(df$TimePSAPToBlood); if (is.na(m)) "N/A" else paste0(m, " min") })
  text_out("kpi_hcc_rate", function(df) if (!nrow(df)) "0.0%" else paste0(round(100 * mean(df$Cohort == COHORTS[["hcc"]]), 1), "%"))
  text_out("kpi_delta_si", function(df) { x <- df$DeltaSI[!is.na(df$DeltaSI)]; if (!length(x)) "N/A" else sprintf("%+.2f", mean(x)) })

  # -------------------------------------------------- executive summary
  plot_out("plot_timeline_distribution", function(df) {
    long <- rbind(data.frame(Interval = "Scene to Blood", Minutes = df$TimeToBlood, PatientID = df$PatientID, Agency = df$Agency),
                  data.frame(Interval = "PSAP to Blood", Minutes = df$TimePSAPToBlood, PatientID = df$PatientID, Agency = df$Agency))
    long <- long[!is.na(long$Minutes), ]
    validate(need(nrow(long) > 0, "No timing data for this selection."))
    styled(plot_ly(long, x = ~Interval, y = ~Minutes, color = ~Interval, colors = c(RED, TEAL), type = "box", boxpoints = "all", jitter = 0.3, pointpos = -1.8,
                   text = ~paste0("Patient: ", PatientID, "<br>Agency: ", Agency, "<br>Time: ", round(Minutes, 1), " min"), hoverinfo = "text"),
           legend = FALSE, margin = list(t = 20, b = 40, l = 60, r = 20)) %>% layout(yaxis = list(title = "Minutes"), xaxis = list(title = ""))
  })
  plot_out("plot_agency_timelines", function(df) {
    stats <- by_agency(df, function(x) data.frame(Agency = x$Agency[1], Med_Scene = med(x$TimeToBlood), Med_PSAP = med(x$TimePSAPToBlood), Count = nrow(x)))
    styled(plot_ly(stats, x = ~Agency) %>%
        add_bars(y = ~Med_Scene, name = "Scene to Blood", marker = list(color = TEAL), text = ~paste0(Med_Scene, " min"), textposition = "auto") %>%
        add_bars(y = ~Med_PSAP, name = "PSAP to Blood", marker = list(color = RED), text = ~paste0(Med_PSAP, " min"), textposition = "auto"),
      barmode = "group", margin = list(t = 20, b = 60, l = 60, r = 20)) %>% layout(yaxis = list(title = "Median Minutes"), xaxis = list(title = ""))
  })
  plot_out("plot_product_types", function(df) {
    sums <- by_agency(df, function(x) data.frame(Agency = x$Agency[1], Product = c("PRBC", "Plasma", "Platelets", "Whole Blood"),
      Units = c(sum(x$PRBC_Count), sum(x$Plasma_Count), sum(x$Platelet_Count), sum(x$WB_Count))))
    sums <- sums[sums$Units > 0, ]
    validate(need(nrow(sums) > 0, "No blood product units for this selection."))
    gg(function() ggplot(sums, aes(Product, Units, fill = Agency)) + geom_col(position = "dodge", alpha = 0.9) +
         scale_fill_manual(values = agency_colours(df)) + tf_theme() + labs(x = "Blood Product Type", y = "Total Units Administered", fill = "Agency"))
  })
  plot_out("plot_wbeu_agency", function(df) {
    w <- by_agency(df, function(x) data.frame(Agency = x$Agency[1], TotalWBEU = round(sum(x$WBEU), 1), Count = nrow(x)))
    gg(function() ggplot(w, aes(Agency, TotalWBEU, fill = Agency,
           text = paste0("Agency: ", Agency, "<br>Total WBEU Administered: ", TotalWBEU, " Units<br>Total Transfused Patients: ", Count))) +
         geom_col(alpha = 0.85, width = 0.4) + scale_fill_manual(values = agency_colours(df)) + tf_theme() +
         labs(x = NULL, y = "Total Transfused Volume (WBEU)"), tooltip = "text", legend = FALSE)
  })
  plot_out("plot_co_therapies", function(df) {
    co <- by_agency(df, function(x) data.frame(Agency = x$Agency[1], Therapy = c("Tranexamic Acid (TXA)", "Intravenous Calcium"),
      Percent = round(100 * c(mean(x$TXA_Given), mean(x$Calcium_Given)), 1)))
    gg(function() ggplot(co, aes(Agency, Percent, fill = Therapy)) + geom_col(position = "dodge", alpha = 0.85) +
         scale_fill_manual(values = c("Tranexamic Acid (TXA)" = GREEN, "Intravenous Calcium" = TEAL)) + ylim(0, 100) + tf_theme() +
         labs(x = "EMS Agency", y = "Administration Rate (%)", fill = "Therapy"))
  })
  plot_out("plot_avpu", function(df) {
    counts <- as.data.frame(table(AVPU = df$AVPU), responseName = "Count")
    gg(function() ggplot(counts, aes(AVPU, Count, fill = AVPU)) + geom_col(alpha = 0.85) + scale_fill_brewer(palette = "Set2") + tf_theme() +
         labs(x = "AVPU Status", y = "Patients"), legend = FALSE)
  })

  # ------------------------------------------------- clinical and shock
  plot_out("plot_physiological_space", function(df) {
    c2 <- data.frame(x = c(70, 70, 90, 90, 160), y = c(70, 108, 108, 160, 160))
    c3 <- data.frame(x = c(70, 70, 160, 170, 170), y = c(40, 70, 160, 160, 40))
    pts <- df[!is.na(df$SBP) & !is.na(df$HR), ]
    gg(function() ggplot() +
         annotate("rect", xmin = 40, xmax = 70, ymin = 40, ymax = 160, fill = RED, alpha = 0.14) +
         annotate("rect", xmin = 70, xmax = 90, ymin = 108, ymax = 160, fill = RED, alpha = 0.14) +
         geom_polygon(data = c2, aes(x, y), fill = ORANGE, alpha = 0.14) + geom_polygon(data = c3, aes(x, y), fill = GREEN, alpha = 0.14) +
         geom_vline(xintercept = c(70, 90), linetype = "dashed", colour = RED, alpha = 0.5) + geom_hline(yintercept = 108, linetype = "dashed", colour = RED, alpha = 0.5) +
         geom_abline(intercept = 0, slope = 1, linetype = "dotted", colour = ORANGE, linewidth = 0.7) +
         annotate("text", x = 55, y = 150, label = "Cohort 1: Severe HCC", colour = RED, fontface = "bold", size = 3.5) +
         annotate("text", x = 112, y = 145, label = "Cohort 2: At Risk (SI >= 1.0)", colour = ORANGE, fontface = "bold", size = 3.5) +
         annotate("text", x = 135, y = 60, label = "Cohort 3: Low Risk (SI < 1.0)", colour = GREEN, fontface = "bold", size = 3.5) +
         geom_point(data = pts, aes(SBP, HR, colour = Cohort, text = paste0("Patient: ", PatientID, "<br>Agency: ", Agency, "<br>SBP: ", SBP, " mmHg<br>HR: ", HR,
           " bpm<br>Shock Index: ", ShockIndex, "<br>", Cohort)), size = 3.2, alpha = 0.9) +
         scale_colour_manual(values = COHORT_COLOURS) + xlim(40, 170) + ylim(40, 160) + tf_theme() +
         labs(x = "Pre-Transfusion Systolic BP (mmHg)", y = "Pre-Transfusion Heart Rate (bpm)", colour = "Cohort Status"), tooltip = "text")
  })
  plot_out("plot_cohort_distribution", function(df) {
    counts <- as.data.frame(table(Cohort = factor(df$Cohort, levels = unname(COHORTS))), responseName = "Count")
    counts <- counts[counts$Count > 0, ]
    gg(function() ggplot(counts, aes(Cohort, Count, fill = Cohort, text = paste0(Cohort, "<br>", Count, " patients"))) + geom_col(alpha = 0.85) +
         scale_fill_manual(values = COHORT_COLOURS) + tf_theme() + labs(x = NULL, y = "Patients") + theme(axis.text.x = element_blank()),
       tooltip = "text", legend = FALSE)
  })
  plot_out("plot_vitals_whisker", function(df) {
    long <- rbind(
      data.frame(Metric = "Systolic BP", Timing = "Pre-Transfusion", Value = df$SBP), data.frame(Metric = "Heart Rate", Timing = "Pre-Transfusion", Value = df$HR),
      data.frame(Metric = "Mean Arterial Pressure", Timing = "Pre-Transfusion", Value = df$MAP),
      data.frame(Metric = "Systolic BP", Timing = "Post-Transfusion", Value = df$SBP_Post), data.frame(Metric = "Heart Rate", Timing = "Post-Transfusion", Value = df$HR_Post),
      data.frame(Metric = "Mean Arterial Pressure", Timing = "Post-Transfusion", Value = df$MAP_Post))
    long <- long[!is.na(long$Value), ]
    validate(need(nrow(long) > 0, "No vital signs for this selection."))
    long$Timing <- factor(long$Timing, levels = c("Pre-Transfusion", "Post-Transfusion"))
    suppressWarnings(styled(plot_ly(long, x = ~Metric, y = ~Value, color = ~Timing, colors = c(RED, TEAL), type = "box")) %>%
      layout(boxmode = "group", yaxis = list(title = "Value (mmHg / bpm)"), xaxis = list(title = "")))
  })
  plot_out("plot_si_whisker", function(df) {
    long <- rbind(data.frame(Timing = "Pre-Transfusion", Value = df$ShockIndex), data.frame(Timing = "Post-Transfusion", Value = df$ShockIndex_Post))
    long <- long[!is.na(long$Value), ]
    validate(need(nrow(long) > 0, "No vital signs for this selection."))
    long$Timing <- factor(long$Timing, levels = c("Pre-Transfusion", "Post-Transfusion"))
    styled(plot_ly(long, x = ~Timing, y = ~Value, color = ~Timing, colors = c(ORANGE, GREEN), type = "box", boxpoints = "all", jitter = 0.3, pointpos = -1.8), legend = FALSE,
           shapes = list(list(type = "line", xref = "paper", x0 = 0, x1 = 1, y0 = 1, y1 = 1, line = list(color = RED, dash = "dash", width = 1)))) %>%
      layout(yaxis = list(title = "Shock Index (HR / SBP)"), xaxis = list(title = "Clinical Timing"))
  })

  # --------------------------------------------- demographics and injury
  plot_out("plot_trauma_medical_split", function(df) {
    counts <- as.data.frame(table(Etiology = df$Etiology), responseName = "Count")
    styled(plot_ly(counts, labels = ~Etiology, values = ~Count, type = "pie", hole = 0.52, textinfo = "label+percent", hoverinfo = "label+value+percent",
                   marker = list(colors = unname(c(Trauma = RED, Medical = BLUE)[as.character(counts$Etiology)])), insidetextfont = list(color = "#fff", size = 13)),
           margin = list(t = 20, b = 40, l = 20, r = 20))
  })
  plot_out("plot_etiology_agency", function(df) {
    counts <- as.data.frame(table(Agency = df$Agency, Etiology = df$Etiology), responseName = "Count")
    styled(plot_ly(counts, x = ~Agency, y = ~Count, color = ~Etiology, colors = c(Medical = BLUE, Trauma = RED), type = "bar", text = ~Count, textposition = "auto"),
           barmode = "group", margin = list(t = 20, b = 60, l = 50, r = 20)) %>% layout(yaxis = list(title = "Patients Transfused"), xaxis = list(title = ""))
  })
  plot_out("plot_age_hist", function(df) {
    x <- df[!is.na(df$Age), ]
    validate(need(nrow(x) > 0, "No ages recorded for this selection."))
    gg(function() ggplot(x, aes(Age, fill = Agency)) + geom_histogram(binwidth = 5, boundary = 0, alpha = 0.85, position = "stack") +
         scale_fill_manual(values = agency_colours(df)) + tf_theme() + labs(x = "Age (Years)", y = "Patients", fill = "Agency"))
  })
  plot_out("plot_gender_pie", function(df) {
    counts <- as.data.frame(table(Sex = df$Gender), responseName = "Count")
    styled(plot_ly(counts, labels = ~Sex, values = ~Count, type = "pie", textinfo = "label+percent", insidetextorientation = "radial",
                   marker = list(colors = c(TEAL, BLUE, RED, ORANGE))), margin = list(l = 20, r = 20, t = 20, b = 20))
  })
  bar_by_agency <- function(df, column, margin_left = 60) {
    counts <- as.data.frame(table(Value = df[[column]], Agency = df$Agency), responseName = "Count")
    counts <- counts[counts$Count > 0, ]
    counts$Value <- stats::reorder(counts$Value, counts$Count, sum)
    gg(function() ggplot(counts, aes(Count, Value, fill = Agency)) + geom_col(alpha = 0.85, position = "stack") + scale_fill_manual(values = agency_colours(df)) +
         tf_theme() + labs(x = "Patients", y = NULL, fill = "Agency"), margin = list(l = margin_left, r = 30, t = 30, b = 50))
  }
  plot_out("plot_time_of_day", function(df) {
    x <- df[!is.na(df$LocalHour), ]
    validate(need(nrow(x) > 0, "No call times for this selection."))
    counts <- as.data.frame(table(Hour = factor(x$LocalHour, levels = 0:23), Agency = x$Agency), responseName = "Patients")
    counts$Label <- sprintf("%02d:00", as.integer(as.character(counts$Hour)))
    gg(function() ggplot(counts, aes(Label, Patients, fill = Agency, text = paste0(Label, " to ", sub(":00", ":59", Label), "<br>", Agency, ": ", Patients))) +
         geom_col(alpha = 0.9) + scale_fill_manual(values = agency_colours(df)) + tf_theme() +
         labs(x = "Hour of the 911 call (local time, 24-hour clock)", y = "Patients", fill = "Agency") + theme(axis.text.x = element_text(angle = 90, vjust = 0.5)), tooltip = "text")
  })
  plot_out("plot_weekday", function(df) {
    days <- c("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
    counts <- as.data.frame(table(Day = factor(df$Weekday, levels = days), Agency = df$Agency), responseName = "Patients")
    gg(function() ggplot(counts, aes(Day, Patients, fill = Agency)) + geom_col(alpha = 0.9) + scale_fill_manual(values = agency_colours(df)) + tf_theme() +
         labs(x = NULL, y = "Patients", fill = "Agency"))
  })
  plot_out("plot_race_bar", function(df) bar_by_agency(df, "Race", 160))
  plot_out("plot_injury_cause", function(df) bar_by_agency(df, "InjuryCause", 200))
  plot_out("plot_primary_symptom", function(df) bar_by_agency(df, "PrimarySymptom", 240))

  # ------------------------------------------------------------------ map
  plot_out("plot_geospatial_map", function(df) {
    x <- df[!is.na(df$Lat), ]
    validate(need(nrow(x) > 0, "No scene ZIP codes that can be placed on the map for this selection."))
    zips <- do.call(rbind, lapply(split(x, x$SceneZIP), function(z) data.frame(SceneZIP = z$SceneZIP[1], City = z$City[1], County = z$County[1],
      Lat = z$Lat[1], Lon = z$Lon[1], Count = nrow(z), AvgTime = round(mean(z$TimeToBlood, na.rm = TRUE), 1), AvgPSAPTime = round(mean(z$TimePSAPToBlood, na.rm = TRUE), 1),
      HCC_Rate = round(100 * mean(z$Cohort == COHORTS[["hcc"]]), 1), AvgDeltaSI = round(mean(z$DeltaSI, na.rm = TRUE), 2))))
    na_text <- function(v, unit = "") ifelse(is.na(v), "N/A", paste0(v, unit))
    spread <- max(diff(range(zips$Lat)), diff(range(zips$Lon)), 0.25)
    map <- plot_ly() %>%
      add_trace(data = zips, lat = ~Lat, lon = ~Lon, z = ~Count, type = "densitymapbox", radius = 35, colorscale = "Jet", showscale = FALSE, hoverinfo = "none") %>%
      add_trace(data = zips, lat = ~Lat, lon = ~Lon, type = "scattermapbox", mode = "markers",
        marker = list(size = ~(Count * 1.5 + 12), color = ~AvgDeltaSI, showscale = TRUE, opacity = 0.9,
                      # green = the Shock Index fell most (improved), red = little or no improvement
                      colorscale = list(list(0, "#1a9850"), list(0.5, "#fee08b"), list(1, "#d73027")),
                      colorbar = list(title = "Avg SI Delta<br>(Post-Pre)", thickness = 15, len = 0.8, y = 0.5, tickfont = list(color = ink()), titlefont = list(color = ink()))),
        text = ~paste0("<b>ZIP Code: ", SceneZIP, ifelse(City == "", "", paste0(" (", City, ifelse(County == "", "", paste0(", ", County, " Co")), ")")), "</b><br>",
          "Total Resuscitations: ", Count, "<br>Avg PSAP to Blood: ", na_text(AvgPSAPTime, " min"), "<br>Avg Scene to Blood: ", na_text(AvgTime, " min"),
          "<br>Avg SI Delta (Post-Pre): ", ifelse(is.na(AvgDeltaSI), "N/A", sprintf("%+.2f", AvgDeltaSI)), "<br>Cohort 1 (HCC) Rate: ", HCC_Rate, "%"),
        hoverinfo = "text") %>%
      layout(mapbox = list(style = "open-street-map", zoom = 8.1 - log2(spread),
                           center = list(lon = mean(range(zips$Lon)), lat = mean(range(zips$Lat)))),
             margin = list(l = 0, r = 0, b = 0, t = 0), paper_bgcolor = "rgba(0,0,0,0)", showlegend = FALSE) %>%
      config(displaylogo = FALSE)
    # Frame the map on the ZIP codes shown. The plotly binding always fits the map to these bounds.
    map <- plotly_build(map)
    pad <- spread * 0.15
    map$x$layout$mapbox[["_fitBounds"]] <- list(
      bounds = list(list(min(zips$Lon) - pad, min(zips$Lat) - pad), list(max(zips$Lon) + pad, max(zips$Lat) + pad)),
      options = list(padding = 30, duration = 0))
    map
  }, lazy = TRUE)

  # ------------------------------------------------------------- registry
  registry <- reactive({
    df <- df_filtered()
    yes <- function(x) ifelse(x, "Yes", "No")
    mins <- function(x) ifelse(is.na(x), "N/A", paste0(round(x, 1), " min"))
    products <- mapply(function(p, pl, plt, w) {
      out <- c(if (p > 0) paste0("PRBC (", p, ")"), if (pl > 0) paste0("Plasma (", pl, ")"), if (plt > 0) paste0("Plt (", plt, ")"), if (w > 0) paste0("Whole Blood (", w, ")"))
      if (length(out)) paste(out, collapse = ", ") else "Other"
    }, df$PRBC_Count, df$Plasma_Count, df$Platelet_Count, df$WB_Count)
    data.frame(`Registry #` = df$PatientID, `911 Call (local time)` = df$PSAPTime, `First Blood (local time)` = df$FirstBloodTime, `EMS Agency` = df$Agency, PCRs = df$PCRs, Etiology = df$Etiology, Age = df$Age, Sex = df$Gender,
      Race = df$Race, `Scene ZIP` = df$SceneZIP, `Vitals (BP/HR/SpO2)` = paste0("BP: ", df$SBP, "/", df$DBP, " | HR: ", df$HR, " | SpO2: ", df$SpO2, "%"),
      `Shock Index` = df$ShockIndex, `SEMSTAR Cohort` = df$Cohort, `Transfused Blood` = if (nrow(df)) as.character(unlist(products)) else character(0),
      `PSAP to Blood` = mins(df$TimePSAPToBlood), `Scene to Blood` = mins(df$TimeToBlood), `TXA Given?` = yes(df$TXA_Given),
      `Calcium Given?` = yes(df$Calcium_Given), `Cardiac Arrest?` = yes(df$CardiacArrest), check.names = FALSE, stringsAsFactors = FALSE)
  })
  output$table_registry <- renderDT(datatable(registry(), rownames = FALSE, style = "bootstrap5", class = "table-striped table-hover",
    options = list(pageLength = 10, scrollX = TRUE, order = list(list(1, "desc")))))
  outputOptions(output, "table_registry", suspendWhenHidden = FALSE)
  output$download_registry <- downloadHandler(
    filename = function() paste0("SEMSTAR_Registry_Export_", Sys.Date(), ".csv"),
    content = function(file) utils::write.csv(df_filtered(), file, row.names = FALSE))

  # ---------------------------------------------------- hospital outcomes
  outcome_out <- function(id, make, empty) {
    output[[id]] <- renderPlotly({
      old <- options(transfuser.dark = dark()); on.exit(options(old))
      plot <- make(dat())
      validate(need(!is.null(plot), empty))
      styled(ggplotly(plot), legend = FALSE)
    })
    outputOptions(output, id, suspendWhenHidden = FALSE)
  }
  outcome_out("plot_survival", plot_survival, "No hospital follow-up records that you can see for this selection.")
  outcome_out("plot_dispo", plot_ed_disposition, "No hospital follow-up records that you can see for this selection.")
  output$reactions <- renderTable({
    x <- dat()$reactions
    validate(need(nrow(x) > 0, "None recorded."))
    stats::setNames(as.data.frame(table(x$reaction), stringsAsFactors = FALSE), c("Reaction", "Patients"))
  })

  # ------------------------------------------- core metrics and the report
  output$metrics <- renderTable(metrics(), striped = TRUE, width = "100%")
  outputOptions(output, "metrics", suspendWhenHidden = FALSE)
  output$report <- downloadHandler(
    filename = function() paste0("semstar-core-report-", Sys.Date(), ".html"),
    content = function(file) {
      tmp <- file.path(tempdir(), "semstar_core_report.Rmd")
      file.copy(report_rmd, tmp, overwrite = TRUE)
      rmarkdown::render(tmp, output_file = file, quiet = TRUE, envir = new.env(parent = globalenv()),
        params = list(data = dat(), user = user(), agency = if (identical(input$filter_agency, "all")) "All agencies you can see" else input$filter_agency,
                      from = as.character(input$filter_date[1]), to = as.character(input$filter_date[2])))
    })

  output$metrics_expanded <- renderTable(expanded_metrics(dat()), striped = TRUE, width = "100%")
  outputOptions(output, "metrics_expanded", suspendWhenHidden = FALSE)
  output$table_nemsis_mapping <- renderDT(datatable(semstar_map, rownames = FALSE, style = "bootstrap5", class = "table-striped table-hover", filter = "top",
    options = list(pageLength = 25, scrollX = TRUE, order = list())))
  outputOptions(output, "table_nemsis_mapping", suspendWhenHidden = FALSE)

  # ------------------------------------------------- stakeholder reports
  output$rep_scope_ui <- renderUI({
    req(raw(), input$rep_audience)
    choices <- report_scopes(raw(), input$rep_audience)
    if (!length(choices)) return(div(class = "tf-note", "Nothing in your records for this kind of report."))
    selectInput("rep_scope", "Scope", choices = choices, selectize = FALSE)
  })
  output$rep_when_ui <- renderUI({
    req(raw(), input$rep_period)
    d <- raw()
    years <- sort(unique(c(as.integer(format(d$responses$incident_date, "%Y")), as.integer(format(d$encounters$arrival_date, "%Y")), d$monthly$report_year,
                           as.integer(format(Sys.Date(), "%Y")))), decreasing = TRUE)
    years <- years[!is.na(years)]
    year <- selectInput("rep_year", "Year", choices = years, selectize = FALSE)
    if (input$rep_period == "month") {
      last <- as.integer(format(seq(Sys.Date(), by = "-1 month", length.out = 2)[2], "%m"))
      layout_columns(col_widths = c(6, 6), fill = FALSE, year, selectInput("rep_n", "Month", choices = stats::setNames(1:12, month.name), selected = last, selectize = FALSE))
    } else if (input$rep_period == "quarter") {
      layout_columns(col_widths = c(6, 6), fill = FALSE, year, selectInput("rep_n", "Quarter", choices = stats::setNames(1:4, paste("Quarter", 1:4)),
                                                                           selected = max(1, (as.integer(format(Sys.Date(), "%m")) - 1) %/% 3), selectize = FALSE))
    } else year
  })
  stakeholder <- reactive({
    req(raw(), input$rep_audience, input$rep_scope, input$rep_period, input$rep_year)
    if (input$rep_period != "year") req(input$rep_n)
    validate(need(input$rep_scope %in% report_scopes(raw(), input$rep_audience), "Choose a scope."))
    stakeholder_data(raw(), input$rep_audience, input$rep_scope, report_period(input$rep_period, input$rep_year, if (input$rep_period == "year") 1 else input$rep_n))
  })
  output$rep_preview <- renderUI({
    rep <- stakeholder()
    h <- report_headlines(rep)
    value <- function(name) h$Value[h$Measure == name]
    div(class = "tf-note mb-3", style = "font-size:.95em",
      strong(paste0(rep$period$title, ": ", rep$scope_label)), " · ", rep$period$label, " (", format(rep$period$from, "%Y-%m-%d"), " to ", format(rep$period$to, "%Y-%m-%d"), ")", br(),
      sprintf("%s patients transfused · %s units · %s hospital follow-up records · %d monthly program reports in the period.",
              value("Patients transfused before hospital arrival"), value("Blood product units given"), value("Hospital follow-up records"), nrow(rep$monthly)))
  })
  # The report itself, rendered from the same R Markdown file as the PDF.
  output$rep_screen <- renderUI({
    rep <- stakeholder()
    file <- tempfile(fileext = ".html"); on.exit(unlink(file))
    withProgress(message = "Preparing the report", value = 0.5,
      render_stakeholder_report(rep, file, user(), stakeholder_rmd, format = "html", dark = dark()))
    div(class = "report-screen", HTML(paste(readLines(file, warn = FALSE, encoding = "UTF-8"), collapse = "\n")))
  })
  output$rep_download <- downloadHandler(
    filename = function() {
      rep <- stakeholder()
      clean <- function(x) gsub("[^A-Za-z0-9]+", "-", x)
      paste0("TransfuseR_", clean(rep$audience_label), "_", clean(rep$scope_label), "_", clean(rep$period$label), ".pdf")
    },
    content = function(file) render_stakeholder_report(stakeholder(), file, user(), stakeholder_rmd),
    contentType = "application/pdf")
}

shinyApp(ui, server)
