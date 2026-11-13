# Render the SEMSTAR core metrics report outside the dashboard.
#   Rscript reports/render.R <report token> <output.html>
# The token comes from the web application (Reports page), so the report holds only the records that user can see.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) stop("usage: Rscript reports/render.R <report token> <output.html>")
r_dir <- Sys.getenv("TRANSFUSER_R_DIR", "/srv/transfuser/r/R")
for (f in list.files(r_dir, full.names = TRUE)) source(f)
con <- tf_connect()
user <- tf_login(con, args[1])
if (is.null(user)) stop("The report token is not valid or has expired.")
data <- filter_data(tf_load(con, user))   # one row per patient: linked PCRs are combined
DBI::dbDisconnect(con)
rmd <- file.path(tempdir(), "semstar_core_report.Rmd")
file.copy(file.path(dirname(r_dir), "..", "reports", "semstar_core_report.Rmd"), rmd, overwrite = TRUE)
dates <- if (nrow(data$responses)) as.character(range(as.Date(data$responses$unit_notified_at))) else c("", "")
rmarkdown::render(rmd, output_file = normalizePath(args[2], mustWork = FALSE), quiet = TRUE,
  params = list(data = data, user = user, from = dates[1], to = dates[2]))
cat("report written to", args[2], "\n")
