#!/usr/bin/env Rscript
# Command line for the importers. Plain R: it needs no AI and no network.
#   Rscript r/import/run.R pcr   <folder> --user <username> [--source "Name of the ePCR"] [--dry-run] [--demo]   ("eso" is the same, source ESO)
#   Rscript r/import/run.R movement <log.csv> --agency <state agency ID> --prefix <cooler prefix> [--supplier <name>] --user <username> [--state GA] [--dry-run]
#   Rscript r/import/run.R lists <agencies.csv> <facilities.csv> --user <username> [--state GA] [--dry-run] [--demo]
# The database connection comes from the PG* environment variables (the owner role: importing writes data).
args <- commandArgs(trailingOnly = TRUE)
here <- Sys.getenv("TRANSFUSER_IMPORT_DIR", "/srv/transfuser/r/import")
for (f in c("clean.R", "eso.R", "lists.R", "movement.R")) source(file.path(here, f))
flag <- function(name) name %in% args
opt <- function(name) { i <- match(name, args); if (is.na(i) || i == length(args)) NULL else args[i + 1] }
pos <- args[!args %in% c("--dry-run", "--demo") & !seq_along(args) %in% (match(c("--user", "--state", "--agency", "--prefix", "--supplier", "--source"), args) + 1)]
pos <- pos[!pos %in% c("--user", "--state", "--agency", "--prefix", "--supplier", "--source")]
con <- DBI::dbConnect(RPostgres::Postgres(), timezone = "UTC", timezone_out = "UTC")
on.exit(DBI::dbDisconnect(con))
show <- function(x) cat(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null"), "\n")
what <- pos[1]
if (what %in% c("eso", "pcr") && length(pos) >= 2) {
  show(eso_import(con, pos[2], user = opt("--user"), demo = flag("--demo"), dry_run = flag("--dry-run"), source = opt("--source") %||% if (identical(what, "eso")) "ESO" else "CSV import"))
} else if (identical(what, "lists") && length(pos) >= 3) {
  show(import_state_lists(con, pos[2], pos[3], state = opt("--state") %||% "GA", user = opt("--user"), demo = flag("--demo"), dry_run = flag("--dry-run")))
} else if (identical(what, "movement") && length(pos) >= 2 && !is.null(opt("--agency"))) {
  show(import_movement(con, pos[2], agency_id = opt("--agency"), state = opt("--state") %||% "GA", prefix = opt("--prefix") %||% "AHN", supplier = opt("--supplier"), user = opt("--user"), demo = flag("--demo"), dry_run = flag("--dry-run")))
} else {
  cat("Usage:\n  run.R pcr <folder> --user <username> [--source \"Name of the ePCR\"] [--dry-run] [--demo]\n  run.R lists <agencies.csv> <facilities.csv> --user <username> [--state GA] [--dry-run] [--demo]\n"); quit(status = 2)
}
