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
report_rmd <- normalizePath(file.path("..", "reports", "semstar_metrics_report.Rmd"), mustWork = FALSE)
stakeholder_rmd <- normalizePath(file.path("..", "reports", "stakeholder_report.Rmd"), mustWork = FALSE)
# Every SEMSTAR core and expanded metric with its data elements and where it is stored (generated from the model).
semstar_map <- utils::read.csv(file.path("..", "r", "data", "semstar_mapping.csv"), check.names = FALSE, stringsAsFactors = FALSE)


# The SEMSTAR paper and its authors, shown on the SEMSTAR Framework Info tab.
SEMSTAR_PAPER_URL <- "https://doi.org/10.1136/tsaco-2025-002217"
SEMSTAR_AUTHORS <- paste("Matthew J Levy, Holly O'Byrne, Kaytlin Hack, Amanda Staudt, Remle Crowe, Eric A Bank, Joshua B Brown, Timothy Brown, Armand Cayer, David Edwards, Gabriel H Gan, Eric Garfinkel, Craig Goolsby, Frances Guyette, Ryan B Fransman, John B Holcomb, Dionne Huggins, Donald H Jenkins, Michelle Kobayashi, N Clay Mann, Asa M Margolis, Kevin Nicholes, Shaun Patterson, Art Samaras, Randall Schaefer, Philip Spinella, David Vitberg, Christopher M Wend, Kelsey Wilhelm, Christopher Winckler, Tung-Lin Jesse Yuan and Jon Krohmer.")

# ----------------------------------------------------------------- theme
# Same look as the web application: Solarized colours, frosted-glass cards, teal accent. Dark unless ?theme=light.
theme_for <- function(dark) {
  if (dark) bs_theme(version = 5, bg = "#073642", fg = "#eee8d5", primary = "#2aa198", secondary = "#586e75", "border-radius" = "12px")
  else bs_theme(version = 5, bg = "#fdf6e3", fg = "#073642", primary = "#1f8a82", secondary = "#93a1a1", "border-radius" = "12px")
}
css_for <- function(dark, alt = FALSE, red = FALSE) {
  v <- if (alt && red) ALT_PALETTE_RED else if (alt) ALT_PALETTE else if (dark) list(page = "linear-gradient(160deg,#002b36 0%,#073642 55%,#001f28 130%)", glass = "rgba(7,54,66,.62)", solid = "#06303b",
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

"
  css2 <- "
    /* Screen sizes: a wide desktop or TV is scaled up; a phone gets tighter spacing and tables that scroll inside the page. */
    html{-webkit-text-size-adjust:100vw}
    img,svg,canvas{max-width:100vw}
    @media (min-width:2300px) and (min-height:1300px){html{zoom:1.2}}
    @media (min-width:3000px) and (min-height:1800px){html{zoom:1.7}}
    @media (max-width:1100px){
      .navbar .navbar-brand{white-space:normal;font-size:.95rem;max-width:70vw}
      .navbar .nav-link{padding:.6rem .8rem !important}
      .report-screen{max-width:100vw}
      .report-screen table,.table-responsive,.dataTables_wrapper{display:block;overflow-x:auto;max-width:100vw}
      .btn,.form-select,.form-control{min-height:44px}
    }
    @media (max-width:640px){
      .bslib-page-navbar>.navbar,.navbar{padding:.35rem .6rem}
      .bslib-value-box .value-box-value{font-size:1.5rem}
      .launcher-card .card-header{font-size:1rem}
      .launcher-card[data-full-screen='true']{top:.5rem !important;left:.5rem !important;right:.5rem !important;bottom:.5rem !important}
      .card-body{padding:.6rem}
      .d-flex.align-items-center.gap-3{flex-wrap:wrap}
    }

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
  paste0(sprintf(css, v$page, v$glass, v$solid, v$line, v$top, v$ink, v$muted, v$accent, v$soft), gsub("%%", "%", css2, fixed = TRUE), COMPACT_CSS, if (alt && red) ALT_CSS_RED else if (alt) ALT_CSS else "")
}
# Compact tiles; written after the rules above so that they win.
COMPACT_CSS <- "
    /* Compact, professional tiles: as many to a row as the screen has room for, with modest icons and corners. */
    .launcher-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(340px,100vw),1fr));gap:1rem;margin-top:1rem}
    .launcher-grid>.card{margin:0}
    .launcher-card[data-full-screen='false']{min-height:132px !important}
    .launcher-card .launcher-body{padding:.6rem !important;gap:.15rem}
    .launcher-icon,.launcher-card .launcher-icon{width:34px !important;height:34px !important;font-size:.95rem !important}
    .launcher-stat{margin:2px 0 4px;line-height:1.1;text-align:center}
    .launcher-stat .stat-value{display:block;font-size:1.55rem;font-weight:700;color:var(--tf-accent);font-variant-numeric:tabular-nums}
    .launcher-stat .stat-label{display:block;font-size:.7rem;color:var(--tf-muted);text-transform:uppercase;letter-spacing:.04em;margin-top:2px}
    .launcher-card[data-full-screen='false']{min-height:158px !important}
    .launcher-title{font-size:.98rem !important}
    .launcher-desc{font-size:.8rem !important}
    .btn-launch-report{padding:3px 14px !important;font-size:.74rem !important}
    .card,.bslib-value-box{border-radius:10px !important}
    .bslib-value-box .value-box-showcase{display:none !important}
    .bslib-value-box .value-box-value{font-size:1.7rem !important}
"

# Alternate display, chosen in the web application.
ALT_RED_SWAP <- c("#8899ff" = "#dfdfdf", "#baa4e5" = "#cc2233", "#eb943a" = "#ff0000", "#ea9c72" = "#d66a60", "#d29b7f" = "#9d361e")
ALT_PALETTE <- list(page = "#000", glass = "#000", solid = "#000", line = "rgba(186,164,229,.4)", top = "#000", ink = "#fcc19f", muted = "#d29b7f",
                    accent = "#eb943a", soft = "rgba(136,153,255,.22)")
ALT_CSS <- "
    @font-face{font-family:'Antonio';font-weight:400;font-display:swap;src:url('fonts/Antonio-400.woff2') format('woff2')}
    @font-face{font-family:'Antonio';font-weight:700;font-display:swap;src:url('fonts/Antonio-700.woff2') format('woff2')}
    body,.navbar,.card,.btn,h1,h2,h3,h4,h5,.form-control,.form-select,table{font-family:'Antonio','Arial Narrow',sans-serif !important;letter-spacing:.02em}
    body{font-size:1.15rem}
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

# The second palette: the same frame in red alert colours (colour values from the ha-lcars "LCARS Red Alert" theme,
# MIT License, Copyright (c) 2024 Jesse Wisener). Dark red panels carry white text.
ALT_PALETTE_RED <- list(page = "#000", glass = "#000", solid = "#000", line = "rgba(204,34,51,.4)", top = "#000", ink = "#dfdfdf", muted = "#d66a60",
                        accent = "#ff0000", soft = "rgba(204,34,51,.22)")
ALT_CSS_RED <- paste0(Reduce(function(css, k) gsub(k, ALT_RED_SWAP[[k]], css, fixed = TRUE), names(ALT_RED_SWAP), ALT_CSS), "
    .navbar .nav-link.active,.btn,.btn-launch-report{color:#fff !important}
    @media (prefers-reduced-motion:no-preference){.navbar{animation:tf-red-alert 2.4s ease-in-out infinite}}
    @keyframes tf-red-alert{50%{border-bottom-color:#5a0d14}}")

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
# The key figure shown on each tile, between the icon and the title: tile title -> output id (see stat_out() in the server).
LAUNCHER_STATS <- c("Transfusion Timelines" = "stat_timelines", "Agency Timelines" = "stat_agencies", "Product Volumes" = "stat_products",
  "Resuscitation Intensity (WBEU)" = "stat_wbeu", "Resuscitation Co-Therapies" = "stat_cotherapies", "Patient Acuity (Shock Index)" = "stat_acuity",
  "Heart Rate vs. SBP Physiological Mapping" = "stat_hrsbp", "Patient Severity Stratification & Shock Index" = "stat_cohort",
  "Physiological Resuscitation Response (Pre- vs. Post-Transfusion)" = "stat_vitals", "Shock Index Resuscitation Trend (Pre- vs. Post-Transfusion)" = "stat_si",
  "Clinical Etiology: Trauma vs. Medical Split" = "stat_etiology", "Trauma vs. Medical Split by EMS Agency" = "stat_etiology_agency", "Age Distribution" = "stat_age",
  "Sex Split" = "stat_sex", "Race & Ethnicity Distribution" = "stat_race", "Time of Day" = "stat_hour", "Day of Week" = "stat_day",
  "External Cause of Injury (Trauma Subtypes)" = "stat_injury", "Primary Clinical Impression" = "stat_impression",
  "Prehospital Transfusion Geospatial Performance Map" = "stat_zips", "SEMSTAR Prehospital Patient Registry" = "stat_registry",
  "Survival After Hospital Arrival" = "stat_survival", "ED Disposition" = "stat_ed",
  "Blood Stewardship" = "stat_m_stewardship", "% Administered" = "stat_m_pct_administered", "PHBT per Call" = "stat_m_per_call",
  "PHBT per 911 Call" = "stat_m_per_911", "PHBT per Transport" = "stat_m_per_transport", "PHBT per Patient Contact" = "stat_m_per_contact")
launcher <- function(title, desc, icon_name, content, footer = NULL, lazy = FALSE) {
  card(class = "launcher-card", full_screen = TRUE,
    card_header(div(class = "d-flex justify-content-between align-items-center w-100", span(strong(title)),
      tags$button(type = "button", class = "btn btn-sm btn-outline-secondary btn-exit-card", title = "Exit full screen view",
        onclick = "event.stopPropagation(); var c = $(this).closest('.launcher-card')[0]; if (window.bslib && bslib.Card) { var i = bslib.Card.getInstance(c); if (i) i.exitFullScreen(); } else { $('#bslib-full-screen-overlay .bslib-full-screen-exit').click(); }",
        icon("compress"), " Return to Dashboard"))),
    div(class = "launcher-body", div(class = "launcher-icon", icon(icon_name)),
        if (title %in% names(LAUNCHER_STATS)) div(class = "launcher-stat", uiOutput(LAUNCHER_STATS[[title]], inline = TRUE)),
        div(class = "launcher-title", title),
        div(class = "launcher-desc", desc), div(class = "btn-launch-report", icon("expand"), "Launch Full-Screen Report")),
    div(class = if (lazy) "report-content lazy" else "report-content", content),
    if (!is.null(footer)) card_footer(footer))
}
chart <- function(id, height = "550px") plotlyOutput(id, height = height)
kpi <- function(title, id, icon_name, note) value_box(title = title, value = textOutput(id), showcase = icon(icon_name), showcase_layout = "top right", p(class = "small", note))

# -------------------------------------------------------------------- UI
ui <- function(request) {
  ui_q <- parseQueryString(request$QUERY_STRING)$ui
  alt <- isTRUE(ui_q %in% c("lcars", "lcars-red")); red <- identical(ui_q, "lcars-red")
  dark <- alt || !identical(parseQueryString(request$QUERY_STRING)$theme, "light")
  page_navbar(
    title = "Prehospital Blood Program Performance (SEMSTAR)",
    id = "tabs",
    window_title = "TransfuseR dashboard",
    theme = theme_for(dark),
    header = tagList(tags$head(tags$style(HTML(css_for(dark, alt, red))), tags$script(HTML(launcher_js))), uiOutput("gate")),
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
      div(class = "launcher-grid",
      tagList(
        launcher("Transfusion Timelines", "PSAP call vs. scene arrival intervals.", "clock", chart("plot_timeline_distribution"),
                 "Interval from 911 call and scene arrival to first blood."),
        launcher("Agency Timelines", "Operational intervals by EMS agency.", "chart-bar", chart("plot_agency_timelines"),
                 "Median operational intervals stratified by agency.")),
      tagList(
        launcher("Product Volumes", "Blood products transfused by agency.", "droplet", chart("plot_product_types")),
        launcher("Resuscitation Intensity (WBEU)", "Whole Blood Equivalent Units by agency.", "flask", chart("plot_wbeu_agency"),
                 "1 WBEU = 1 Unit Whole Blood or (1 PRBC + 1 Plasma). Components = 0.5 WBEU.")),
      tagList(
        launcher("Resuscitation Co-Therapies", "TXA and Calcium adherence rates.", "notes-medical", chart("plot_co_therapies")),
        launcher("Patient Acuity (Shock Index)", "Shock Index of the first set and just before blood.", "gauge-high", chart("plot_acuity"),
                 "Shock Index = heart rate / systolic pressure. 1.0 or more (dashed line) is the SEMSTAR threshold.")))),
    nav_panel("Clinical & Shock Analysis",
      div(class = "launcher-grid",
      tagList(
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
      tagList(
        launcher("Physiological Resuscitation Response (Pre- vs. Post-Transfusion)",
          "Multi-vital comparison of Systolic Blood Pressure, Heart Rate and Mean Arterial Pressure before and after blood product administration.",
          "chart-line", chart("plot_vitals_whisker", "500px"),
          "Box-and-whisker plot comparing Systolic BP (mmHg), Heart Rate (bpm) and Mean Arterial Pressure (MAP) before and after blood administration."),
        launcher("Shock Index Resuscitation Trend (Pre- vs. Post-Transfusion)",
          "Pre- vs. post-transfusion Shock Index reduction (Delta SI) achieved through intravascular volume restoration.", "gauge-high",
          chart("plot_si_whisker", "500px"), "Shock Index (SI = Heart Rate / Systolic BP) before vs. after blood transfusion. SI < 1.0 represents safe hemodynamics.")))),
    nav_panel("Demographics & Injury Profile",
      div(class = "launcher-grid",
      tagList(
        launcher("Clinical Etiology: Trauma vs. Medical Split",
          "Proportion of prehospital transfusions for acute traumatic injury versus non-traumatic medical hemorrhage.", "scale-balanced",
          chart("plot_trauma_medical_split", "500px"), "Transfused patients categorized into acute traumatic injury vs. non-traumatic medical etiologies."),
        launcher("Trauma vs. Medical Split by EMS Agency", "Trauma versus medical transfusion case volumes for each EMS agency.", "hospital",
          chart("plot_etiology_agency", "500px"), "Cross-tabulation of trauma versus medical transfusion volume by agency.")),
      tagList(
        launcher("Age Distribution", "Age distribution of transfused patients by EMS agency.", "users", chart("plot_age_hist", "500px")),
        launcher("Sex Split", "Proportion of patients receiving prehospital blood by sex (ePatient.25).", "venus-mars", chart("plot_gender_pie", "500px")),
        launcher("Race & Ethnicity Distribution", "Demographic profile by the NEMSIS race categories (ePatient.14).", "id-card", chart("plot_race_bar", "500px"))),
      tagList(
        launcher("Time of Day", "Hour of the 911 call, in the local time of the transporting agency (24-hour clock).", "clock",
          chart("plot_time_of_day", "500px"), "Local time of the transporting agency. Linked PCRs written in another time zone are converted to it."),
        launcher("Day of Week", "Patients transfused by day of the week (local date).", "calendar-days", chart("plot_weekday", "500px"))),
      tagList(
        launcher("External Cause of Injury (Trauma Subtypes)", "Trauma mechanisms including MVC/MCC, assault, falls and contact force.", "car-burst",
          chart("plot_injury_cause")),
        launcher("Primary Clinical Impression", "Primary provider impressions documented on the encounter (eSituation.11).", "stethoscope",
          chart("plot_primary_symptom", "600px"))))),
    # One report on each of these two pages, so it is shown full size at once instead of behind a tile.
    nav_panel("Geospatial Heat Map",
      card(fill = FALSE, card_header(strong("Prehospital Transfusion Geospatial Performance Map")), card_body(fillable = FALSE,
        p(class = "text-muted small", "Where patients were given prehospital blood (PHBT): density contours and the number of PHBT patients for each scene ZIP code."),
        chart("plot_geospatial_map", "68vh"),
        p(class = "small mt-2", strong("Map legend: "), strong("Glowing heat contours:"), " transfusion density hot-spots. ", strong("Bubbles:"),
          " at scene ZIP code centroids (eScene.19), sized and coloured by the number of PHBT patients from that ZIP code (red = most).")))),

    nav_panel("Case Registry",
      card(fill = FALSE, card_header(strong("SEMSTAR Prehospital Patient Registry")), card_body(fillable = FALSE,
        div(class = "d-flex flex-wrap justify-content-between align-items-center gap-2 mb-3",
            span(class = "text-muted small", "Patient-level demographics, vital signs, transfused units, intervals and co-therapies, with filtering, sorting and CSV export. No identifiers."),
            downloadButton("download_registry", "Download Filtered Registry (CSV)", class = "btn-sm")),
        DTOutput("table_registry")))),

    nav_panel("Hospital Outcomes",
      layout_columns(col_widths = c(6, 6),
        launcher("Survival After Hospital Arrival", "Share of patients alive at arrival, 6, 12 and 72 hours and 30 days (SEMSTAR core 67-71).", "heart",
          chart("plot_survival", "500px"), "Share of patients with a known status at each time point, from the hospital follow-up records you can see."),
        launcher("ED Disposition", "Where patients went from the emergency department (SEMSTAR core 73-79).", "bed-pulse", chart("plot_dispo", "500px"))),
      card(card_header("Transfusion reactions in the first 24 hours"), tableOutput("reactions"))),

    nav_panel("Program Measures",
      p(class = "text-muted px-1", "Program measures that are not SEMSTAR metrics. They use the monthly program reports (units received and returned, and the call, scene, transport and patient contact volumes) with the units and patients counted from the PCRs. A month that lacks a figure shows nothing for the measures that need it."),
      div(class = "launcher-grid",
      tagList(
        launcher("Blood Stewardship", "(Administered + returned) / received.", "scale-balanced", chart("plot_m_stewardship"), "Units used or returned, as a share of the units received."),
        launcher("% Administered", "Administered / received.", "syringe", chart("plot_m_pct_administered"), "The share of the units received that were given to patients.")),
      tagList(
        launcher("PHBT per Call", "Patients given blood per 1,000 EMS responses.", "truck-medical", chart("plot_m_per_call"), "Uses the total EMS responses of the monthly report."),
        launcher("PHBT per 911 Call", "Patients given blood per 1,000 scene responses.", "phone-volume", chart("plot_m_per_911"), "Uses the EMS scene responses of the monthly report.")),
      tagList(
        launcher("PHBT per Transport", "Patients given blood per 1,000 patient transports.", "truck-arrow-right", chart("plot_m_per_transport"), "Uses the EMS patient transport volume of the monthly report."),
        launcher("PHBT per Patient Contact", "Patients given blood per 1,000 patient contacts.", "user-injured", chart("plot_m_per_contact"), "Uses the EMS patient contact volume of the monthly report."))),
      card(card_header("Program measures for the selected agency and dates"), card_body(fillable = FALSE, tableOutput("measure_table"),
        p(class = "text-muted small", "Rates are patients given blood per 1,000. Months without the needed figure are left out of that rate. Administered is counted from the PCRs; received and returned come from the monthly inventory.")))),

    nav_panel("SEMSTAR Metrics",
      navset_card_tab(
        nav_panel("Core metrics", div(class = "d-flex justify-content-end mb-2", downloadButton("report", "Download core & expanded metrics (PDF)", class = "btn-sm")),
                  tableOutput("metrics")),
        nav_panel("Expanded metrics", div(class = "d-flex justify-content-between align-items-center mb-2",
                    span(class = "text-muted small", "Expanded metrics this build has no field for are listed as \"Not collected\"."),
                    downloadButton("report_expanded", "Download core & expanded metrics (PDF)", class = "btn-sm")),
                  tableOutput("metrics_expanded")))),

    nav_panel("Stakeholder Reports",
      card(fill = FALSE, card_header("Monthly, quarterly and annual performance reports"), card_body(fillable = FALSE,
        p(class = "text-muted", "Choose who the report is for, its scope and its period. The report holds the records you can see, and no patient identifiers."),
        layout_columns(col_widths = c(3, 4, 2, 3), fill = FALSE,
          selectInput("rep_audience", "Report for", choices = stats::setNames(names(REPORT_AUDIENCES), unname(REPORT_AUDIENCES)), selectize = FALSE),
          uiOutput("rep_scope_ui"),
          selectInput("rep_period", "Period", choices = c("Month" = "month", "Quarter" = "quarter", "Year" = "year", "Months from to" = "custom"), selected = "quarter", selectize = FALSE),
          uiOutput("rep_when_ui")),
        layout_columns(col_widths = c(4, 8), fill = FALSE,
          radioButtons("rep_kind", "Report", choices = c("Short report" = "short", "Full report: the short report and the dashboard charts" = "full"), selected = "short"),
          conditionalPanel("input.rep_kind == 'full'",
            checkboxGroupInput("rep_sections", "Charts in the full report", choices = stats::setNames(names(REPORT_SECTIONS), unname(REPORT_SECTIONS)),
                               selected = names(REPORT_SECTIONS), inline = TRUE))),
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
        div(
        card(card_header(strong("The SEMSTAR paper")),
          div(style = "padding:10px;font-size:.9em;line-height:1.55",
            p("The SEMSTAR framework, its core and expanded metrics and its outcome definitions are the work of the SEMSTAR project authors. The paper is open access in ",
              em("Trauma Surgery & Acute Care Open"), ":"),
            p(a(href = SEMSTAR_PAPER_URL, target = "_blank", rel = "noopener", id = "semstar_paper",
                strong("Establishing the Standardized EMS Metrics for Survival in Transfusion and Advanced Resuscitation: the SEMSTAR project"))),
            p(class = "text-muted", "Levy MJ, O'Byrne H, Hack K, et al. ", em("Trauma Surg Acute Care Open"), " 2026;11:e002217. doi:10.1136/tsaco-2025-002217"),
            p(strong("Authors: "), SEMSTAR_AUTHORS),
            p(class = "text-muted", "TransfuseR records and reports these metrics. It is not a product of the SEMSTAR project or its authors."))),
        card(card_header(strong("How to read the mapping")),
          div(style = "padding:10px;font-size:.9em;line-height:1.55",
            p("The table below lists all 86 core and 82 expanded SEMSTAR metrics with the data elements they map to (NEMSIS, NTDS, ITDX or manual entry) and the field that stores each one in TransfuseR."),
            p(strong("Not collected"), " marks a metric this build has no field for."),
            p("Search the table for an element number such as eVitals.10, a metric name, or a field."))))),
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
    dark(isTRUE(query$ui %in% c("lcars", "lcars-red")) || !identical(query$theme, "light"))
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

  # ------------------------------------------------- the key figure of each tile
  pct <- function(x) if (is.na(x)) "—" else sprintf("%.0f%%", 100 * x)
  top_of <- function(v) { v <- v[!is.na(v) & v != "" & v != "Unknown/Not Recorded" & v != "Not Specified"]; if (!length(v)) return(c("—", "")); t <- sort(table(v), decreasing = TRUE); c(pct(t[[1]] / length(v)), names(t)[1]) }
  stat_out <- function(id, make, source = df_filtered) {
    output[[id]] <- renderUI({
      x <- tryCatch(make(source()), error = function(e) c("—", ""))
      tagList(span(class = "stat-value", x[1]), if (length(x) > 1 && nzchar(x[2])) span(class = "stat-label", x[2]))
    })
    outputOptions(output, id, suspendWhenHidden = FALSE)
  }
  nz <- function(v) as.character(format(v, big.mark = ","))
  stat_out("stat_timelines", function(df) { m <- med(df$TimeToBlood); c(if (is.na(m)) "—" else paste0(m, " min"), "median, scene to first blood") })
  stat_out("stat_agencies", function(df) c(length(unique(df$Agency)), "EMS agencies"))
  stat_out("stat_products", function(df) c(nz(sum(df$Units)), "blood product units"))
  stat_out("stat_wbeu", function(df) c(format(round(sum(df$WBEU), 1), nsmall = 1), "whole blood equivalent units"))
  stat_out("stat_cotherapies", function(df) c(paste(pct(mean(df$TXA_Given)), "TXA"), paste(pct(mean(df$Calcium_Given)), "calcium")))
  stat_out("stat_acuity", function(df) { k <- !is.na(df$ShockIndex); c(if (any(k)) pct(mean(df$ShockIndex[k] >= 1)) else "—", sprintf("Shock Index 1.0 or more before blood (%d patients)", sum(k))) })
  stat_out("stat_hrsbp", function(df) c(sum(!is.na(df$SBP) & !is.na(df$HR)), "patients plotted"))
  stat_out("stat_cohort", function(df) c(pct(mean(df$Cohort == COHORTS[["hcc"]])), "in hemorrhagic collapse"))
  stat_out("stat_vitals", function(df) { d <- stats::median(df$SBP_Post - df$SBP, na.rm = TRUE); c(if (is.na(d)) "—" else sprintf("%+.0f mmHg", d), "median systolic change") })
  stat_out("stat_si", function(df) { d <- mean(df$DeltaSI, na.rm = TRUE); c(if (is.nan(d)) "—" else sprintf("%+.2f", d), "mean Shock Index change") })
  stat_out("stat_etiology", function(df) c(pct(mean(df$Etiology == "Trauma")), "trauma"))
  stat_out("stat_etiology_agency", function(df) c(paste(sum(df$Etiology == "Trauma"), "/", sum(df$Etiology == "Medical")), "trauma / medical patients"))
  stat_out("stat_age", function(df) { m <- stats::median(df$Age, na.rm = TRUE); c(if (is.na(m)) "—" else round(m), "median age, years") })
  stat_out("stat_sex", function(df) c(pct(mean(df$Gender == "Female")), "female"))
  stat_out("stat_race", function(df) top_of(df$Race))
  stat_out("stat_hour", function(df) { h <- df$LocalHour[!is.na(df$LocalHour)]; c(if (length(h)) sprintf("%02d:00", as.integer(names(sort(table(h), decreasing = TRUE))[1])) else "—", "busiest hour of the 911 call") })
  stat_out("stat_day", function(df) { d <- df$Weekday[!is.na(df$Weekday)]; c(if (length(d)) names(sort(table(d), decreasing = TRUE))[1] else "—", "busiest day") })
  stat_out("stat_injury", function(df) top_of(df$InjuryCause))
  stat_out("stat_impression", function(df) c(length(unique(df$PrimarySymptom[df$PrimarySymptom != "Not Specified"])), "different impressions"))
  stat_out("stat_zips", function(df) c(length(unique(df$SceneZIP[!is.na(df$Lat)])), "scene ZIP codes"))
  stat_out("stat_registry", function(df) c(nz(nrow(df)), "patients in the registry"))
  stat_out("stat_survival", function(d) { e <- d$encounters; k <- e$alive_30d %in% c("yes", "no"); c(if (any(k)) pct(mean(e$alive_30d[k] == "yes")) else "—", "alive at 30 days") }, source = dat)
  stat_out("stat_ed", function(d) c(nz(nrow(d$encounters)), "hospital follow-up records"), source = dat)

  # ------------------------------------------------ program measures (not SEMSTAR)
  measures <- reactive({
    req(raw(), input$filter_agency, input$filter_date)
    d <- raw()
    ids <- if (identical(input$filter_agency, "all")) NULL else d$agencies$id[d$agencies$name == input$filter_agency]
    program_measures(d, ids, input$filter_date[1], input$filter_date[2])
  })
  for (k in names(PROGRAM_MEASURES)) local({
    key <- k
    output[[paste0("plot_m_", key)]] <- renderPlotly({
      plot <- chart_measure(measures(), key)
      validate(need(!is.null(plot), "No month has the monthly figures this measure needs. Enter them on the monthly program report."))
      gg(function() plot, tooltip = "text")
    })
    outputOptions(output, paste0("plot_m_", key), suspendWhenHidden = TRUE)
    stat_out(paste0("stat_m_", key), function(x) {
      t <- measure_totals(x); t <- t[nrow(t), ]
      c(fmt_measure(t[[key]], key), if (key %in% c("stewardship", "pct_administered")) "of units received" else "patients per 1,000")
    }, source = measures)
  })
  output$measure_table <- renderTable({ t <- measure_totals(measures()); validate(need(!is.null(t) && nrow(t) > 0, "No monthly program report in this selection.")); measure_table(t) }, striped = TRUE, align = "lrrrrrrrrrr")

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
    plot <- chart_product_types(df)
    validate(need(!is.null(plot), "No blood product units for this selection."))
    gg(function() plot)
  })
  plot_out("plot_wbeu_agency", function(df) {
    plot <- chart_wbeu(df)
    validate(need(!is.null(plot), "No blood product units for this selection."))
    gg(function() plot, tooltip = "text", legend = FALSE)
  })
  plot_out("plot_co_therapies", function(df) {
    plot <- chart_co_therapies(df)
    validate(need(!is.null(plot), "No patients for this selection."))
    gg(function() plot)
  })
  plot_out("plot_acuity", function(df) {
    plot <- chart_si_acuity(df)
    validate(need(!is.null(plot), "No Shock Index (heart rate and systolic pressure) before blood for this selection."))
    gg(function() plot)
  })

  # ------------------------------------------------- clinical and shock
  plot_out("plot_physiological_space", function(df) {
    plot <- chart_physiological_space(df)
    validate(need(!is.null(plot), "No vital signs for this selection."))
    gg(function() plot, tooltip = "text")
  })
  plot_out("plot_cohort_distribution", function(df) {
    plot <- chart_cohorts(df)
    validate(need(!is.null(plot), "No patients for this selection."))
    gg(function() plot, tooltip = "text", legend = FALSE)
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
    plot <- chart_age(df)
    validate(need(!is.null(plot), "No ages recorded for this selection."))
    gg(function() plot)
  })
  plot_out("plot_gender_pie", function(df) {
    counts <- as.data.frame(table(Sex = df$Gender), responseName = "Count")
    styled(plot_ly(counts, labels = ~Sex, values = ~Count, type = "pie", textinfo = "label+percent", insidetextorientation = "radial",
                   marker = list(colors = c(TEAL, BLUE, RED, ORANGE))), margin = list(l = 20, r = 20, t = 20, b = 20))
  })
  bar_by_agency <- function(df, column, margin_left = 60) {
    plot <- chart_bar_by_agency(df, column)
    validate(need(!is.null(plot), "Nothing recorded for this selection."))
    gg(function() plot, margin = list(l = margin_left, r = 30, t = 30, b = 50))
  }
  plot_out("plot_time_of_day", function(df) {
    plot <- chart_time_of_day(df)
    validate(need(!is.null(plot), "No call times for this selection."))
    gg(function() plot, tooltip = "text")
  })
  plot_out("plot_weekday", function(df) {
    plot <- chart_weekday(df)
    validate(need(!is.null(plot), "No patients for this selection."))
    gg(function() plot)
  })
  plot_out("plot_race_bar", function(df) bar_by_agency(df, "Race", 160))
  plot_out("plot_injury_cause", function(df) bar_by_agency(df, "InjuryCause", 200))
  plot_out("plot_primary_symptom", function(df) bar_by_agency(df, "PrimarySymptom", 240))

  # ------------------------------------------------------------------ map
  plot_out("plot_geospatial_map", function(df) {
    zips <- scene_zip_summary(df)
    validate(need(!is.null(zips), "No scene ZIP codes that can be placed on the map for this selection."))
    na_text <- function(v, unit = "") ifelse(is.na(v), "N/A", paste0(v, unit))
    spread <- max(diff(range(zips$Lat)), diff(range(zips$Lon)), 0.25)
    map <- plot_ly() %>%
      add_trace(data = zips, lat = ~Lat, lon = ~Lon, z = ~Count, type = "densitymapbox", radius = 35, colorscale = "Jet", showscale = FALSE, hoverinfo = "none") %>%
      add_trace(data = zips, lat = ~Lat, lon = ~Lon, type = "scattermapbox", mode = "markers",
        marker = list(size = ~(Count * 1.5 + 12), color = ~Count, showscale = TRUE, opacity = 0.9,
                      # the more patients were given blood from a ZIP code, the redder
                      colorscale = list(list(0, "#fee08b"), list(1, "#d73027")),
                      colorbar = list(title = "PHBT patients<br>per ZIP code", thickness = 15, len = 0.8, y = 0.5, tickfont = list(color = ink()), titlefont = list(color = ink()))),
        text = ~paste0("<b>ZIP Code: ", SceneZIP, ifelse(City == "", "", paste0(" (", City, ifelse(County == "", "", paste0(", ", County, " Co")), ")")), "</b><br>",
          "PHBT patients: ", Count, "<br>Avg PSAP to Blood: ", na_text(AvgPSAPTime, " min"), "<br>Avg Scene to Blood: ", na_text(AvgTime, " min"),
          "<br>Cohort 1 (HCC) Rate: ", HCC_Rate, "%"),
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
  # One PDF with the core and the expanded metrics, for the patients of the current filters. The same report from both tabs.
  metrics_report <- function() downloadHandler(
    filename = function() paste0("TransfuseR_SEMSTAR_Core_and_Expanded_Metrics_", Sys.Date(), ".pdf"),
    content = function(file) render_metrics_report(dat(), file, user(),
      agency = if (identical(input$filter_agency, "all")) "All agencies you can see" else input$filter_agency,
      from = as.character(input$filter_date[1]), to = as.character(input$filter_date[2]), rmd = report_rmd),
    contentType = "application/pdf")
  output$report <- metrics_report()
  output$report_expanded <- metrics_report()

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
    } else if (input$rep_period == "custom") {
      # Any run of whole months, such as March to October 2026.
      this <- as.integer(format(Sys.Date(), "%Y")); last <- seq(Sys.Date(), by = "-1 month", length.out = 2)[2]
      months <- stats::setNames(1:12, month.name)
      layout_columns(col_widths = c(3, 3, 3, 3), fill = FALSE,
        selectInput("rep_from_month", "From month", choices = months, selected = 1, selectize = FALSE),
        selectInput("rep_from_year", "Year", choices = years, selected = this, selectize = FALSE),
        selectInput("rep_to_month", "To month", choices = months, selected = as.integer(format(last, "%m")), selectize = FALSE),
        selectInput("rep_to_year", "Year", choices = years, selected = as.integer(format(last, "%Y")), selectize = FALSE))
    } else year
  })
  stakeholder <- reactive({
    req(raw(), input$rep_audience, input$rep_scope, input$rep_period)
    validate(need(input$rep_scope %in% report_scopes(raw(), input$rep_audience), "Choose a scope."))
    period <- if (input$rep_period == "custom") {
      req(input$rep_from_month, input$rep_from_year, input$rep_to_month, input$rep_to_year)
      validate(need(as.integer(input$rep_to_year) * 12 + as.integer(input$rep_to_month) >= as.integer(input$rep_from_year) * 12 + as.integer(input$rep_from_month),
                    "The last month is before the first month."))
      report_period_range(input$rep_from_year, input$rep_from_month, input$rep_to_year, input$rep_to_month)
    } else {
      req(input$rep_year); if (input$rep_period != "year") req(input$rep_n)
      report_period(input$rep_period, input$rep_year, if (input$rep_period == "year") 1 else input$rep_n)
    }
    stakeholder_data(raw(), input$rep_audience, input$rep_scope, period)
  })
  # The short report, or the full report with the chart sections that are ticked.
  report <- reactive({
    rep <- stakeholder()
    rep$sections <- if (identical(input$rep_kind, "full")) intersect(names(REPORT_SECTIONS), input$rep_sections) else character(0)
    rep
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
    rep <- report()
    file <- tempfile(fileext = ".html"); on.exit(unlink(file))
    withProgress(message = "Preparing the report", value = 0.5,
      render_stakeholder_report(rep, file, user(), stakeholder_rmd, format = "html", dark = dark()))
    div(class = "report-screen", HTML(paste(readLines(file, warn = FALSE, encoding = "UTF-8"), collapse = "\n")))
  })
  output$rep_download <- downloadHandler(
    filename = function() {
      rep <- report()
      clean <- function(x) gsub("[^A-Za-z0-9]+", "-", x)
      paste0("TransfuseR_", clean(rep$audience_label), "_", clean(rep$scope_label), "_", clean(rep$period$label), if (length(rep$sections)) "_Full" else "_Short", ".pdf")
    },
    content = function(file) render_stakeholder_report(report(), file, user(), stakeholder_rmd),
    contentType = "application/pdf")
}

shinyApp(ui, server)
