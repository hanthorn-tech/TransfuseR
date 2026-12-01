#!/usr/bin/env Rscript
# The import service: the web application's "Import PCRs" page hands the uploaded CSV files to this small HTTP service, which
# checks them, shows what an import would do (a dry run) and, when the person confirms, imports them. Plain R, no AI.
#
# It is the only part of TransfuseR that writes imported PCRs, and it runs with the database owner role, so:
#   - it listens on the internal network only (127.0.0.1 by default) and answers only requests that carry IMPORT_TOKEN;
#   - it checks again, itself, that the person is an active user with Data Entry or Admin access, and the importer
#     imports only the PCRs of agencies that person enters data for;
#   - uploaded files are kept in a private folder (TRANSFUSER_UPLOAD_DIR) only between the check and the import,
#     deleted after the import or when cancelled, and any left over are deleted after 24 hours;
#   - the same set of files is not imported twice (their SHA-256 checksums are kept with the import log).
#
#   POST /check   {user, source, files: {response: "<csv text>", vitals: "...", ...}, column_map: "<csv text>"}
#   POST /run     {user, upload_id}
#   POST /cancel  {user, upload_id}
here <- Sys.getenv("TRANSFUSER_IMPORT_DIR", "/srv/transfuser/r/import")
for (f in c("clean.R", "eso.R")) source(file.path(here, f))
if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a)) b else a

TOKEN <- Sys.getenv("IMPORT_TOKEN")
if (nchar(TOKEN) < 24) stop("IMPORT_TOKEN must be set (at least 24 characters).")
UPLOADS <- Sys.getenv("TRANSFUSER_UPLOAD_DIR", file.path(tempdir(), "transfuser-uploads"))
dir.create(UPLOADS, recursive = TRUE, showWarnings = FALSE, mode = "0700")
HOST <- Sys.getenv("IMPORT_HOST", "127.0.0.1")
PORT <- as.integer(Sys.getenv("IMPORT_PORT", "8090"))
MAX_FILE <- 25 * 1024^2                     # one file
MAX_BODY <- 120 * 1024^2                    # one request
KEEP_HOURS <- 24
IMPORT_ROLES <- "{admin,all_data_entry,all_ems_data_entry,ems_data_entry,agency_admin}"

http_error <- function(message, status = 400L) stop(structure(class = c("tf_http", "error", "condition"), list(message = message, call = NULL, status = status)))
reply <- function(status, body) list(status = status, headers = list("Content-Type" = "application/json", "Cache-Control" = "no-store"),
                                     body = as.character(jsonlite::toJSON(body, auto_unbox = TRUE, null = "null", na = "null")))

connect <- function() DBI::dbConnect(RPostgres::Postgres(), timezone = "UTC", timezone_out = "UTC")

#' The person importing: an active user with Data Entry or Admin access. A demo user's imports are demo data.
importer <- function(con, username) {
  if (!is.character(username) || !nzchar(username)) http_error("Say who is importing.", 403L)
  u <- DBI::dbGetQuery(con, "select id, username, is_demo, active from transfuser.app_user where lower(username) = lower($1)", params = list(username))
  if (!nrow(u) || !isTRUE(u$active)) http_error("This user cannot import.", 403L)
  ok <- DBI::dbGetQuery(con, "select exists (select 1 from transfuser.user_grant where user_id = $1::uuid and role = any($2::text[])) as ok", params = list(u$id, IMPORT_ROLES))$ok
  if (!isTRUE(ok)) http_error("Importing PCRs needs Data Entry or Admin access.", 403L)
  u
}

upload_dir <- function(id) {
  if (!is.character(id) || !grepl("^[0-9a-f]{32}$", id)) http_error("Unknown upload.", 404L)
  d <- file.path(UPLOADS, id)
  if (!dir.exists(d)) http_error("This upload is no longer there (it was imported, cancelled, or is more than a day old). Upload the files again.", 404L)
  d
}
meta_of <- function(d) jsonlite::fromJSON(file.path(d, "meta.json"), simplifyVector = TRUE)
checksums <- function(d, names) stats::setNames(as.list(vapply(names, function(n) as.character(openssl::sha256(file(file.path(d, paste0(n, ".csv"))))), "")), names)

#' Delete uploads that were never imported.
sweep <- function() {
  for (d in list.dirs(UPLOADS, recursive = FALSE)) {
    age <- difftime(Sys.time(), file.info(d)$mtime, units = "hours")
    if (!is.na(age) && age > KEEP_HOURS) unlink(d, recursive = TRUE)
  }
}

check_upload <- function(con, body) {
  u <- importer(con, body$user)
  files <- body$files
  if (!is.list(files) || !length(files)) http_error("Add the files to import.")
  bad <- setdiff(names(files), unname(ESO_FILES))
  if (length(bad)) http_error(sprintf("%s is not one of the standard import files.", paste0(bad[1], ".csv")))
  if (is.null(files$response)) http_error("response.csv is needed in every import: it holds the agency, the times and the PCR number.")
  texts <- c(files, if (!is.null(body$column_map)) list(column_map = body$column_map))
  for (n in names(texts)) {
    x <- texts[[n]]
    if (!is.character(x) || length(x) != 1) http_error(sprintf("%s.csv could not be read.", n))
    if (nchar(x, type = "bytes") > MAX_FILE) http_error(sprintf("%s.csv is larger than %d MB.", n, MAX_FILE / 1024^2), 413L)
    if (!validUTF8(x)) http_error(sprintf("%s.csv is not UTF-8 text. Save it as CSV UTF-8.", n))
  }
  id <- paste(as.character(openssl::rand_bytes(16)), collapse = "")
  d <- file.path(UPLOADS, id); dir.create(d, mode = "0700")
  ok <- FALSE
  on.exit(if (!ok) unlink(d, recursive = TRUE), add = TRUE)
  for (n in names(texts)) writeBin(charToRaw(texts[[n]]), file.path(d, paste0(n, ".csv")))

  # Every file must say which PCR each row belongs to.
  raw <- tryCatch(eso_read(d), error = function(e) http_error(paste("The files could not be read:", conditionMessage(e))))
  for (kind in names(raw$data)) {
    df <- raw$data[[kind]]
    if (!"eRecord.01" %in% names(df)) http_error(sprintf("%s.csv has no column for the PCR record ID (eRecord.01). Name the column eRecord.01 or map it in column_map.csv.", ESO_FILES[[kind]]))
  }
  if (!nrow(raw$data$response)) http_error("response.csv has no rows.")
  sums <- checksums(d, names(files))
  if (!is.null(body$column_map)) sums$column_map <- as.character(openssl::sha256(file(file.path(d, "column_map.csv"))))
  # The same files imported before: nothing to do. Corrected files have other checksums and go ahead.
  same <- DBI::dbGetQuery(con, paste("select d.created_at, u.username from transfuser.data_import d left join transfuser.app_user u on u.id = d.created_by",
                                     "where d.dry_run is not true and d.summary -> 'files' = $1::jsonb and d.is_demo = $2::boolean order by d.created_at desc limit 1"),
                          params = list(as.character(jsonlite::toJSON(sums, auto_unbox = TRUE)), u$is_demo))
  if (nrow(same)) http_error(sprintf("These files were already imported on %s UTC by %s. Upload corrected files to change PCRs.", format(same$created_at, "%Y-%m-%d %H:%M"), same$username %||% "someone"), 409L)

  source <- if (is.character(body$source) && nzchar(trimws(body$source))) substr(trimws(body$source), 1, 80) else "CSV import"
  preview <- eso_import(con, d, user = u$username, demo = u$is_demo, dry_run = TRUE, source = source, files = sums)
  jsonlite::write_json(list(user = u$username, source = source, files = sums, checked = format(Sys.time(), tz = "UTC")), file.path(d, "meta.json"), auto_unbox = TRUE)
  ok <- TRUE
  rows <- list(); for (kind in names(raw$data)) rows[[ESO_FILES[[kind]]]] <- nrow(raw$data[[kind]])
  list(upload_id = id, files = lapply(names(files), function(n) list(name = paste0(n, ".csv"), rows = rows[[n]], sha256 = sums[[n]])), preview = preview)
}

run_upload <- function(con, body) {
  u <- importer(con, body$user)
  d <- upload_dir(body$upload_id); m <- meta_of(d)
  if (!identical(tolower(m$user), tolower(u$username))) http_error("This upload belongs to someone else.", 403L)
  now <- checksums(d, setdiff(names(m$files), "column_map"))
  if (!identical(unlist(now), unlist(m$files[names(now)]))) http_error("The files changed after they were checked. Upload them again.", 409L)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)   # the files are deleted after the import, whatever happens
  eso_import(con, d, user = u$username, demo = u$is_demo, dry_run = FALSE, source = m$source, files = m$files)
}

cancel_upload <- function(con, body) {
  u <- importer(con, body$user)
  d <- upload_dir(body$upload_id); m <- meta_of(d)
  if (!identical(tolower(m$user), tolower(u$username))) http_error("This upload belongs to someone else.", 403L)
  unlink(d, recursive = TRUE)
  list(cancelled = TRUE)
}

handle <- function(req) {
  tryCatch({
    if (!identical(req$REQUEST_METHOD, "POST")) http_error("Not found.", 404L)
    if (!identical(req$HTTP_X_IMPORT_TOKEN, TOKEN)) http_error("Not allowed.", 401L)
    route <- switch(req$PATH_INFO, "/check" = check_upload, "/run" = run_upload, "/cancel" = cancel_upload, NULL)
    if (is.null(route)) http_error("Not found.", 404L)
    raw <- req$rook.input$read()
    if (length(raw) > MAX_BODY) http_error("The upload is too large.", 413L)
    body <- tryCatch(jsonlite::fromJSON(rawToChar(raw), simplifyVector = FALSE), error = function(e) http_error("The request could not be read."))
    sweep()
    con <- connect(); on.exit(DBI::dbDisconnect(con), add = TRUE)
    reply(200L, route(con, body))
  }, tf_http = function(e) reply(e$status, list(error = conditionMessage(e))),
     error = function(e) { message("import service: ", conditionMessage(e)); reply(500L, list(error = paste("The import failed:", conditionMessage(e)))) })
}

if (sys.nframe() == 0L) {
  message(sprintf("TransfuseR import service on %s:%d", HOST, PORT))
  httpuv::runServer(HOST, PORT, list(call = handle))
}
