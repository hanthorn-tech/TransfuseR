# Render a report outside the dashboard.
#   Rscript reports/render.R <report token> <output.pdf>
#       the SEMSTAR core and expanded metrics report (PDF)
#   Rscript reports/render.R <report token> <output.pdf> <audience> <scope name> <month|quarter|year> <year> [month or quarter] [short|full] [scene county name or FIPS]
#       a stakeholder report; the optional last argument limits it to patients whose scene was in that county ("Baldwin County, GA" or 13009); audience is agency, hospital, supplier, state or system. The period "custom" takes the first
#       month as YYYY-MM in place of the year and the last month as YYYY-MM in place of the month or quarter. "full" adds every chart of the
#       dashboard to the short report. An output file that ends in
#       .html gives the on-screen version (an HTML fragment, as the dashboard shows it); anything else gives the PDF.
# The token comes from the web application (Reports page), so the report holds only the records that user can see.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) stop("usage: Rscript reports/render.R <report token> <output file> [audience scope period year n]")
r_dir <- Sys.getenv("TRANSFUSER_R_DIR", "/srv/transfuser/r/R")
for (f in list.files(r_dir, full.names = TRUE)) source(f)
reports_dir <- file.path(dirname(r_dir), "..", "reports")
con <- tf_connect()
user <- tf_login(con, args[1])
if (is.null(user)) stop("The report token is not valid or has expired.")
data <- tf_load(con, user)
DBI::dbDisconnect(con)
out <- normalizePath(args[2], mustWork = FALSE)

if (length(args) >= 6) {
  scopes <- report_scopes(data, args[3])
  scope <- if (args[3] == "system") "all" else scopes[[args[4]]]
  if (is.null(scope)) stop("Scope not found: ", args[4])
  sections <- if (length(args) >= 8 && args[8] == "full") names(REPORT_SECTIONS) else character(0)
  n <- if (length(args) >= 7 && nzchar(args[7])) args[7] else 1
  period <- if (args[5] == "custom") report_period_range(substr(args[6], 1, 4), substr(args[6], 6, 7), substr(n, 1, 4), substr(n, 6, 7)) else report_period(args[5], args[6], n)
  county <- NULL
  if (length(args) >= 9 && nzchar(args[9])) {
    counties <- report_counties(data)
    county <- if (args[9] %in% counties) args[9] else counties[tolower(names(counties)) == tolower(args[9])]
    if (!length(county)) stop("Scene county not found in your records: ", args[9])
  }
  render_stakeholder_report(stakeholder_data(data, args[3], scope, period, sections, county), out, user,
                            file.path(reports_dir, "stakeholder_report.Rmd"), format = if (grepl("\\.html$", out)) "html" else "pdf")
} else {
  data <- filter_data(data)
  dates <- if (nrow(data$responses)) as.character(range(data$responses$incident_date)) else c("", "")
  render_metrics_report(data, out, user, from = dates[1], to = dates[2], rmd = file.path(reports_dir, "semstar_metrics_report.Rmd"))
}
cat("report written to", args[2], "\n")
