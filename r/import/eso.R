# Import of PCRs from CSV files, from any ePCR software that can export the 11 standard files (docs/import-formats.md; in the web
# application under Admin, Import). No AI is involved: this is plain R.
#
#   Rscript r/import/run.R pcr <folder> --user <username> [--source "Name of the ePCR"] [--dry-run] [--demo]
# (`eso` is the same command, from when the first export was an ESO export.)
#
# Column headers are NEMSIS element IDs (eVitals.10). An export with other headers brings a column_map.csv in the folder (file,column,element);
# without one, the headers of an ESO export (response_03, treatment_05, ...) are mapped by r/import/eso_columns.csv.
#
# What it does, in order:
#   1. reads the CSV files in the folder and gives the placeholder column names (response_03, treatment_05, ...)
#      their NEMSIS element names (r/import/eso_columns.csv);
#   2. cleans them: blanks, thousands separators in codes, date formats, and rows repeated by a join;
#   3. keeps every code, even one that is not in the lists: the code is added to the list as "not in the list"
#      (category unlisted) so it can be counted, trended and later added to the list for good;
#   4. adds the records. A PCR already in the database is corrected from the files: a value the files hold that differs from the
#      stored one replaces it (a destination given later, a corrected time), an empty value in the files never erases one, and
#      child rows (vitals, medications, blood units, ...) are matched by their time and code, then corrected or added. Nothing is
#      ever deleted. Every change is listed, old and new value, so a dry run shows exactly what a real run would change.
#      Importing the same files again changes nothing.
#   5. writes what happened to Data import (an Admin can read it) and prints the same report.
#
# Times in a file carry no time zone; they are read as local time in the time zone of the record's agency.

TF_IMPORT_DIR <- local({
  here <- tryCatch(dirname(sys.frame(1)$ofile), error = function(e) NULL)
  if (is.null(here) || !nzchar(here)) here <- Sys.getenv("TRANSFUSER_IMPORT_DIR", "/srv/transfuser/r/import")
  here
})

eso_targets <- function(dir = TF_IMPORT_DIR) utils::read.csv(file.path(dir, "eso_targets.csv"), colClasses = "character")
eso_columns <- function(dir = TF_IMPORT_DIR) utils::read.csv(file.path(dir, "eso_columns.csv"), colClasses = "character")
#' The map from the headers of the export to NEMSIS element IDs: the column_map.csv in the export's folder when there is one, else the ESO headers.
export_column_map <- function(folder) {
  own <- file.path(folder, "column_map.csv")
  if (!file.exists(own)) return(eso_columns())
  m <- utils::read.csv(own, colClasses = "character", fileEncoding = "UTF-8-BOM", strip.white = TRUE)
  names(m) <- tolower(trimws(names(m)))
  if (!all(c("file", "column", "element") %in% names(m))) stop("column_map.csv needs the columns file, column and element.")
  m$file <- sub("\\.csv$", "", trimws(m$file), ignore.case = TRUE)
  m[nzchar(m$column) & nzchar(m$element), c("file", "column", "element")]
}

# How a child row in the files finds the row it corrects in the database: the first key whose columns the row has.
# No key (cardiac arrest): the PCR's one row. A row that finds nothing is added.
TF_MATCH <- list(vital_sign = list("taken_at"), procedure_performed = list(c("performed_at", "procedure_code"), "procedure_code"),
                 medication_administered = list(c("administered_at", "medication_code"), "medication_code"), transfusion = list("unit_number", "started_at"),
                 airway_management = list("decision_at", "confirmed_at", character(0)), cardiac_arrest = list(character(0)))
# Changes listed in a summary, at most.
TF_MAX_CHANGES <- 500L

# The file that holds each kind of data.
ESO_FILES <- c(response = "response", patient = "patient", impression = "patient_impression", conditions = "patient_history",
               current_medications = "patient_medication", allergies = "patient_allergies", vitals = "vitals",
               medications = "medications", treatment = "treatment", airway = "airway", arrest = "arrest")
# Columns that may hold several values for one item, and what identifies an item.
ESO_MULTI <- c("ePatient.14", "eInjury.02", "eMedications.08", "eProcedures.07", "eAirway.01", "eAirway.04", "eAirway.08", "eAirway.09",
               "eArrest.03", "eArrest.04", "eArrest.09", "eArrest.12", "eArrest.17", "eHistory.08", "eHistory.12", "eHistory.06")
ESO_KEYS <- list(response = "eRecord.01", patient = "eRecord.01", impression = "eRecord.01", conditions = "eRecord.01",
                 current_medications = "eRecord.01", allergies = "eRecord.01", arrest = "eRecord.01",
                 vitals = c("eRecord.01", "eVitals.01"),
                 medications = c("eRecord.01", "eMedications.01", "eMedications.03", "eMedications.04", "eMedications.05", "eMedications.905"),
                 treatment = c("eRecord.01", "eProcedures.01", "eProcedures.03", "eProcedures.04", "eProcedures.13"),
                 airway = c("eRecord.01", "eAirway.02", "eAirway.03", "eAirway.10", "eAirway.11"))

#' Read the files of an export. Everything is read as text: cleaning decides what each value is.
eso_read <- function(dir) {
  cols <- export_column_map(dir)
  out <- list(); notes <- character()
  for (kind in names(ESO_FILES)) {
    f <- file.path(dir, paste0(ESO_FILES[[kind]], ".csv"))
    if (!file.exists(f)) { notes <- c(notes, sprintf("%s.csv is not in the folder", ESO_FILES[[kind]])); next }
    df <- utils::read.csv(f, colClasses = "character", check.names = FALSE, fileEncoding = "UTF-8-BOM", na.strings = character(), strip.white = TRUE)
    names(df) <- sub("^\\xef\\xbb\\xbf", "", names(df), useBytes = TRUE)
    m <- cols[cols$file %in% c(kind, ESO_FILES[[kind]]), ]
    hit <- match(names(df), m$column)
    names(df)[!is.na(hit)] <- m$element[hit[!is.na(hit)]]
    df[] <- lapply(df, tf_blank)
    out[[kind]] <- df
  }
  list(data = out, notes = notes)
}

#' Clean and collapse every file to one row per item. Returns the tables and a report of what was repeated or conflicting.
eso_prepare <- function(raw) {
  tg <- eso_targets()
  prepared <- list(); report <- list(rows_read = list(), items = list(), conflicts = list(), ignored_columns = list())
  for (kind in names(raw)) {
    df <- raw[[kind]]
    wanted <- unique(c(ESO_KEYS[[kind]], tg$element[tg$kind == kind],
                       if (kind == "response") c("dAgency.01", "dAgency.02", "dAgency.04", "eResponse.03", "eResponse.04", "eDisposition.01", "eDisposition.02")))
    report$ignored_columns[[kind]] <- setdiff(names(df), wanted)
    df <- df[, intersect(names(df), wanted), drop = FALSE]
    for (e in tg$element[tg$kind == kind & tg$type %in% c("code", "codes")]) if (e %in% names(df)) df[[e]] <- tf_code(df[[e]])
    for (e in c("eDisposition.02", "eDisposition.01")) if (e %in% names(df) && kind == "response") df[[e]] <- tf_blank(df[[e]])
    df <- df[!is.na(df[["eRecord.01"]]), , drop = FALSE]
    report$rows_read[[kind]] <- nrow(df)
    res <- tf_collapse(df, ESO_KEYS[[kind]], intersect(ESO_MULTI, names(df)))
    prepared[[kind]] <- res$data
    report$items[[kind]] <- nrow(res$data)
    report$conflicts[[kind]] <- as.list(res$conflicts)
  }
  list(data = prepared, report = report)
}

# ------------------------------------------------------------------------------ database
eso_pg_type <- function(con, table) {
  r <- DBI::dbGetQuery(con, "select column_name, udt_name from information_schema.columns where table_schema = 'transfuser' and table_name = $1", params = list(table))
  stats::setNames(r$udt_name, r$column_name)
}
tf_array <- function(x) if (length(x)) paste0("{", paste0('"', gsub('(["\\\\])', "\\\\\\1", x), '"', collapse = ","), "}") else NA_character_

#' Turn the cleaned values of one item into column values for the table `tab` (a slice of eso_targets).
eso_values <- function(row, tab, zone) {
  vals <- list()
  for (i in seq_len(nrow(tab))) {
    t <- tab[i, ]; v <- row[[t$element]]
    if (is.null(v) || (!is.list(v) && is.na(v)) || (is.list(v) && !length(v[[1]]))) next
    x <- switch(t$type,
      text = v, code = v, codes = tf_array(unlist(v)),
      int = { n <- tf_int(v); if (is.na(n)) NULL else as.character(n) },
      number = { n <- tf_number(v); if (is.na(n)) NULL else format(n, scientific = FALSE, trim = TRUE) },
      time = { p <- tf_time(v, zone); if (is.na(p)) NULL else format(p, "%Y-%m-%d %H:%M:%S+00", tz = "UTC") },
      abo = c("37906001" = "A", "37906003" = "B", "37906005" = "AB", "37906007" = "O")[v],
      rh = c("37907001" = "negative", "37907003" = "positive")[v],
      fin = NULL, NULL)
    if (!is.null(x) && length(x) == 1 && !is.na(x)) vals[[t$column]] <- unname(x)
  }
  vals
}

eso_insert <- function(con, table, values, types) {
  cols <- names(values)
  ph <- sprintf("$%d::%s", seq_along(cols), ifelse(types[cols] == "_text", "text[]", types[cols]))
  ph <- sub("::int4$", "::integer", ph); ph <- sub("::bool$", "::boolean", ph)
  DBI::dbGetQuery(con, sprintf("insert into transfuser.%s (%s) values (%s) returning id", table, paste(cols, collapse = ", "), paste(ph, collapse = ", ")),
                  params = unname(as.list(unlist(values))))$id
}

#' Register every code that is not in its list, so nothing is refused. Returns how often each one was used.
eso_register_unlisted <- function(con, prepared, targets) {
  seen <- list()
  for (i in seq_len(nrow(targets))) {
    t <- targets[i, ]
    if (!t$type %in% c("code", "codes") || !nzchar(t$set) || !t$kind %in% names(prepared)) next
    if (t$set == "nasemso.blood_product") next   # a medication row is a blood product only if its code is on this list
    v <- prepared[[t$kind]][[t$element]]
    if (is.null(v)) next
    v <- unlist(v); v <- v[!is.na(v)]
    if (length(v)) seen[[length(seen) + 1]] <- data.frame(set = t$set, code = v, stringsAsFactors = FALSE)
  }
  if (!length(seen)) return(data.frame(set = character(), code = character(), uses = integer()))
  all <- do.call(rbind, seen)
  use <- stats::aggregate(list(uses = all$code), list(set = all$set, code = all$code), length)
  have <- DBI::dbGetQuery(con, "select set_code, code from transfuser.choice_option")
  miss <- use[!paste(use$set, use$code) %in% paste(have$set_code, have$code), ]
  if (nrow(miss)) for (i in seq_len(nrow(miss)))
    DBI::dbExecute(con, "insert into transfuser.choice_option (set_code, code, label, category, sort_order, active) values ($1, $2, $3, 'unlisted', 9999, false) on conflict do nothing",
                   params = list(miss$set[i], miss$code[i], sprintf("Code %s (not in the list)", miss$code[i])))
  miss
}

#' Import. `user` is the signed-in person recorded as the author; `demo` marks everything as demo data (for tests).
#' A dry run does everything and then undoes it, so the report shows exactly what a real run would do.
eso_import <- function(con, dir, user = NULL, demo = FALSE, dry_run = FALSE, source = "CSV import", files = NULL, log = message) {
  started <- Sys.time()
  raw <- eso_read(dir)
  if (!"response" %in% names(raw$data)) stop("response.csv is needed: it holds the agency, the times and the PCR number.")
  prep <- eso_prepare(raw$data)
  P <- prep$data; tg <- eso_targets()

  uid <- NA_character_
  if (!is.null(user)) {
    u <- DBI::dbGetQuery(con, "select id, is_demo from transfuser.app_user where lower(username) = lower($1)", params = list(user))
    if (!nrow(u)) stop(sprintf("User %s does not exist.", user))
    if (u$is_demo && !demo) stop("A demo user cannot import real data.")
    uid <- u$id
  } else if (!demo) stop("Say who is importing: --user <username>.")
  as_user <- function() if (!is.na(uid)) DBI::dbExecute(con, "select set_config('app.user_id', $1, true)", params = list(uid))
  # A real run commits every PCR on its own, so one bad PCR never holds back the others. A dry run is one transaction
  # that is undone at the end, with a savepoint around every PCR.
  if (dry_run) { DBI::dbBegin(con); as_user() }
  begin <- function() if (dry_run) DBI::dbExecute(con, "savepoint rec") else { DBI::dbBegin(con); as_user() }
  finish <- function() if (dry_run) DBI::dbExecute(con, "release savepoint rec") else DBI::dbCommit(con)
  undo <- function() if (dry_run) try(DBI::dbExecute(con, "rollback to savepoint rec"), silent = TRUE) else try(DBI::dbRollback(con), silent = TRUE)
  on.exit(if (dry_run) try(DBI::dbRollback(con), silent = TRUE), add = TRUE)

  # Codes outside the lists are kept: they join the list as "not in the list".
  if (!dry_run) { DBI::dbBegin(con); as_user() }
  unlisted <- eso_register_unlisted(con, P, tg)
  if (!dry_run) DBI::dbCommit(con)

  types <- list(); for (t in unique(tg$table)) types[[t]] <- eso_pg_type(con, t)
  blood <- DBI::dbGetQuery(con, "select code from transfuser.choice_option where set_code = 'nasemso.blood_product'")$code
  dflag <- if (demo) "true" else "false"
  suppliers <- DBI::dbGetQuery(con, "select id, isbt_fin from transfuser.blood_supplier where isbt_fin is not null and status = 'approved' and is_demo = $1::boolean", params = list(dflag))
  codes <- DBI::dbGetQuery(con, "select f.id, c.code from transfuser.facility_location_code c join transfuser.facility f on f.id = c.facility_id where f.is_demo = $1::boolean", params = list(dflag))
  fnames <- DBI::dbGetQuery(con, "select id, lower(name) as name from transfuser.facility where is_demo = $1::boolean", params = list(dflag))
  drugs <- utils::read.csv(file.path(TF_IMPORT_DIR, "anticoagulants.csv"), colClasses = "character")

  res <- P$response
  stats <- c(records = nrow(res), added = 0L, existing = 0L, changed = 0L, unchanged = 0L, failed = 0L)
  problems <- character(); no_agency <- character(); unplaced <- 0L; filled <- character(); other_state <- character(); skipped_start <- 0L
  not_yours <- 0L; changes <- list(); fields_changed <- 0L
  split_by <- function(kind) { d <- P[[kind]]; if (is.null(d)) NULL else split(d, d[["eRecord.01"]]) }
  kinds <- c("patient", "impression", "conditions", "current_medications", "allergies", "vitals", "medications", "treatment", "airway", "arrest")
  kid <- stats::setNames(lapply(kinds, split_by), kinds)
  added <- c(vital_sign = 0L, medication_administered = 0L, transfusion = 0L, procedure_performed = 0L, airway_management = 0L, cardiac_arrest = 0L)
    cast_of <- function(table, col) { t <- types[[table]][[col]]; if (t == "_text") "text[]" else if (t == "int4") "integer" else if (t == "bool") "boolean" else t }
  vals_of <- function(row, kind, table, zone) eso_values(as.list(row), tg[tg$kind == kind & tg$table == table, ], zone)

  for (r in seq_len(nrow(res))) {
    row <- res[r, , drop = FALSE]; rec <- row[["eRecord.01"]]
    rec_added <- added * 0L; rec_state <- ""; rec_changes <- list(); stand_in_used <- FALSE
    begin()
    ok <- tryCatch({
      st <- tf_code(row[["dAgency.04"]]); if (!is.na(st) && grepl("^[0-9]$", st)) st <- paste0("0", st); sid <- row[["dAgency.01"]]
      ag <- DBI::dbGetQuery(con, "select id, transfuser.agency_zone(id) as zone, phbt_start_date from transfuser.agency where state = $1 and state_agency_id = $2 and is_demo = $3::boolean", params = list(st, sid, dflag))
      if (!nrow(ag)) {
        # Mutual aid across a state line: the record can carry the other state. The agency is then the only one with that state ID.
        ag <- DBI::dbGetQuery(con, "select id, transfuser.agency_zone(id) as zone, phbt_start_date from transfuser.agency where state_agency_id = $1 and is_demo = $2::boolean", params = list(sid, dflag))
        if (nrow(ag) == 1) other_state <- c(other_state, sprintf("%s (state %s on the record)", substr(rec, 1, 8), st)) else ag <- ag[0, ]
      }
      if (!nrow(ag)) { no_agency <- union(no_agency, paste(st, sid)); stop("the agency is not in TransfuseR: load the state agency list first") }
      # The person importing must be allowed to enter data for the agency (Data Entry or Admin, for that agency or for all).
      if (!is.na(uid) && !isTRUE(DBI::dbGetQuery(con, "select transfuser.can_write_agency($1::uuid) as ok", params = list(ag$id))$ok))
        stop(structure(class = c("tf_not_yours", "error", "condition"), list(message = "not an agency the user enters data for", call = NULL)))
      zone <- ag$zone

      vals <- vals_of(row, "response", "ems_response", zone)
      for (k in c("patient", "impression", "conditions", "current_medications", "allergies")) {
        d <- kid[[k]][[rec]]; if (!is.null(d)) vals <- c(vals, vals_of(d[1, , drop = FALSE], k, "ems_response", zone))
      }
      if (is.null(vals$anticoagulant_use) && !is.null(vals$current_medications)) {
        m <- unlist(row_codes(P$current_medications, rec))
        use <- function(cls) { v <- tf_drug_class_use(list(m), drugs$code[drugs$class == cls]); if (is.na(v)) NULL else v }
        vals$anticoagulant_use <- use("anticoagulant"); vals$antiplatelet_use <- use("antiplatelet")
      }
      # Destination: a hospital location code, else the name. Optional: it can arrive in a later export.
      dest <- NA_character_; given <- FALSE
      for (e in c("eDisposition.02", "eDisposition.01")) {
        d <- if (e %in% names(row)) row[[e]] else NA_character_
        if (is.na(d)) next
        given <- TRUE
        dest <- codes$id[match(d, codes$code)]
        if (is.na(dest)) dest <- fnames$id[match(tolower(d), fnames$name)]
        if (!is.na(dest)) break
      }
      if (!is.na(dest)) vals$destination_facility_id <- dest else if (given) unplaced <- unplaced + 1L
      # Unit notified is required. When the export leaves it blank, the nearest earlier time stands in, and it is reported.
      if (is.null(vals$unit_notified_at)) {
        stand_in <- intersect(c("dispatch_notified_at", "psap_call_at", "unit_enroute_at"), names(vals))
        if (!length(stand_in)) stop("no unit notified time and no time to stand in for it")
        vals$unit_notified_at <- vals[[stand_in[1]]]; filled <- c(filled, sprintf("%s (%s)", substr(rec, 1, 8), stand_in[1])); stand_in_used <- TRUE
      }

      # Before the agency's PHBT program started there is nothing to report: a PCR of that time (a transfer between hospitals, for
      # example) is left out. The start date is on the agency's page.
      if (!is.na(ag$phbt_start_date)) {
        local_day <- as.Date(format(as.POSIXct(vals$unit_notified_at, tz = "UTC"), "%Y-%m-%d", tz = zone))
        if (local_day < as.Date(ag$phbt_start_date)) stop(structure(class = c("tf_skip", "error", "condition"), list(message = "before the PHBT program start", call = NULL)))
      }
      have <- DBI::dbGetQuery(con, "select r.id from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where r.agency_id = $1::uuid and i.pcr_number = $2 and r.is_demo = $3::boolean",
                              params = list(ag$id, rec, dflag))
      existing <- nrow(have) > 0
      # Correct one stored row from the files: every value that differs replaces the stored one, and is listed.
      correct <- function(table, row_id, values) {
        for (col in names(values)) {
          if (is.null(types[[table]][[col]]) || col %in% c("id", "response_id", "agency_id", "is_demo")) next
          cur <- DBI::dbGetQuery(con, sprintf("select %s::text as old, (%s is distinct from $1::%s) as differs from transfuser.%s where id = $2::uuid",
                                              col, col, cast_of(table, col), table), params = list(values[[col]], row_id))
          if (!isTRUE(cur$differs)) next
          DBI::dbExecute(con, sprintf("update transfuser.%s set %s = $1::%s where id = $2::uuid", table, col, cast_of(table, col)), params = list(values[[col]], row_id))
          rec_changes[[length(rec_changes) + 1]] <<- list(table = table, field = col, old = cur$old, new = values[[col]])
        }
      }
      if (existing) {
        id <- have$id; rec_state <- "existing"
        if (stand_in_used) vals$unit_notified_at <- NULL   # a stand-in time never replaces a stored one
        correct("ems_response", id, vals)
        ids <- DBI::dbGetQuery(con, "select incident_number, response_number from transfuser_phi.response_identifier where response_id = $1::uuid", params = list(id))
        id_cols <- c(incident_number = "eResponse.03", response_number = "eResponse.04")
        for (col in names(id_cols)) {
          new <- if (id_cols[[col]] %in% names(row)) row[[id_cols[[col]]]] else NA_character_
          if (is.na(new) || identical(ids[[col]], new)) next
          DBI::dbExecute(con, sprintf("update transfuser_phi.response_identifier set %s = $1 where response_id = $2::uuid", col), params = list(new, id))
          DBI::dbExecute(con, "insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo) values ($1::uuid, 'write', 'response_identifier', $2::uuid, $3, $4::boolean)",
                         params = list(uid, id, paste(col, "(import correction)"), dflag))
          rec_changes[[length(rec_changes) + 1]] <- list(table = "response_identifier", field = col, old = "(identifier)", new = "(identifier)")
        }
      } else {
        vals$agency_id <- ag$id; vals$is_demo <- dflag
        id <- eso_insert(con, "ems_response", vals, types$ems_response)
        DBI::dbExecute(con, "insert into transfuser_phi.response_identifier (response_id, pcr_number, pcr_number_source, incident_number, response_number) values ($1::uuid, $2, $5, $3, $4)",
                       params = list(id, rec, row[["eResponse.03"]], row[["eResponse.04"]], source))
        DBI::dbExecute(con, "insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo) values ($1::uuid, 'write', 'response_identifier', $2::uuid, 'pcr_number,incident_number,response_number (import)', $3::boolean)",
                       params = list(uid, id, dflag))
        rec_state <- "added"
      }

      # For a PCR that is already there, each child row finds the row it corrects (TF_MATCH); one that finds none is added.
      add_child <- function(table, values) {
        values$response_id <- id
        if (existing) {
          for (key in TF_MATCH[[table]]) {
            if (!all(key %in% names(values))) next
            where <- c("response_id = $1::uuid", sprintf("%s = $%d::%s", key, seq_along(key) + 1L, vapply(key, function(k) cast_of(table, k), "")))
            hit <- DBI::dbGetQuery(con, sprintf("select id from transfuser.%s where %s order by created_at limit 1", table, paste(where, collapse = " and ")),
                                   params = c(list(id), unname(values[key])))
            if (nrow(hit)) { correct(table, hit$id, values); return(invisible()) }
            break
          }
        }
        eso_insert(con, table, values, types[[table]]); rec_added[[table]] <<- rec_added[[table]] + 1L
        if (existing) rec_changes[[length(rec_changes) + 1]] <<- list(table = table, field = "(row added)", old = NA, new = NA)
      }
      each <- function(kind, table, keep) {
        d <- kid[[kind]][[rec]]; if (is.null(d)) return()
        for (j in seq_len(nrow(d))) { v <- vals_of(d[j, , drop = FALSE], kind, table, zone); if (keep(v)) add_child(table, v) }
      }
      each("vitals", "vital_sign", function(v) !is.null(v$taken_at))
      each("treatment", "procedure_performed", function(v) !is.null(v$procedure_code))
      each("airway", "airway_management", function(v) length(v) > 0)
      each("arrest", "cardiac_arrest", function(v) !is.null(v$cardiac_arrest))
      m <- kid$medications[[rec]]
      if (!is.null(m)) for (j in seq_len(nrow(m))) {
        mr <- m[j, , drop = FALSE]; code <- mr[["eMedications.03"]]
        if (!is.na(code) && code %in% blood) {
          v <- vals_of(mr, "medications", "transfusion", zone)
          fin <- if ("eMedications.909" %in% names(mr)) mr[["eMedications.909"]] else NA_character_
          if (!is.na(fin)) { s <- suppliers$id[match(toupper(fin), suppliers$isbt_fin)]; if (!is.na(s)) v$supplier_id <- s }
          if (!is.null(v$started_at)) add_child("transfusion", v)
        } else {
          v <- vals_of(mr, "medications", "medication_administered", zone)
          if (!is.null(v$medication_code)) add_child("medication_administered", v)
        }
      }
      DBI::dbExecute(con, "set constraints all immediate")   # the NASEMSO transfusion rule is checked now, not at the end
      DBI::dbExecute(con, "set constraints all deferred")    # and back, so the next PCR of a dry run is built up the same way
      TRUE
    }, error = function(e) {
      undo()
      if (inherits(e, "tf_skip")) { skipped_start <<- skipped_start + 1L; return(FALSE) }
      if (inherits(e, "tf_not_yours")) { not_yours <<- not_yours + 1L; return(FALSE) }
      stats[["failed"]] <<- stats[["failed"]] + 1L
      problems <<- c(problems, sprintf("%s: %s", substr(rec, 1, 8), gsub("\\s+", " ", sub("\n.*", "", conditionMessage(e)))))
      FALSE
    })
    if (isTRUE(ok)) {
      finish(); added <- added + rec_added
      if (nzchar(rec_state)) stats[[rec_state]] <- stats[[rec_state]] + 1L
      if (identical(rec_state, "existing")) {
        if (length(rec_changes)) {
          stats[["changed"]] <- stats[["changed"]] + 1L; fields_changed <- fields_changed + length(rec_changes)
          for (ch in rec_changes) if (length(changes) < TF_MAX_CHANGES) changes[[length(changes) + 1]] <- c(list(pcr = substr(rec, 1, 8)), ch)
        } else stats[["unchanged"]] <- stats[["unchanged"]] + 1L
      }
    }
  }

  summary <- list(
    records = as.list(stats), rows_read = prep$report$rows_read, items_after_cleaning = prep$report$items,
    child_rows_added = as.list(added), conflicts = prep$report$conflicts,
    ignored_columns = prep$report$ignored_columns[vapply(prep$report$ignored_columns, length, 1L) > 0],
    changes = changes, values_changed = fields_changed, changes_listed = length(changes),
    left_out_not_your_agency = not_yours,
    missing_files = as.list(raw$notes), unit_notified_taken_from_another_time = as.list(filled), left_out_before_the_program_start = skipped_start, agency_found_by_state_id_only = as.list(other_state), agencies_not_found = as.list(no_agency), destinations_not_matched = unplaced,
    codes_not_in_list = if (nrow(unlisted)) lapply(split(unlisted, unlisted$set), function(d) stats::setNames(as.list(d$uses), d$code)) else list(),
    problems = as.list(problems), files = files, dry_run = dry_run, seconds = round(as.numeric(difftime(Sys.time(), started, units = "secs")), 1))
  if (!dry_run) {
    DBI::dbBegin(con); as_user()
    DBI::dbExecute(con, "insert into transfuser.data_import (source_system, directory, dry_run, summary, is_demo) values ($4, $1, false, $2::jsonb, $3::boolean)",
                   params = list(basename(dir), as.character(jsonlite::toJSON(summary, auto_unbox = TRUE, null = "null")), dflag, source))
    DBI::dbCommit(con)
  }
  summary
}

# the codes of one record from a collapsed one-column list table
row_codes <- function(d, rec) { if (is.null(d)) return(NULL); r <- d[d[["eRecord.01"]] == rec, , drop = FALSE]; if (!nrow(r)) NULL else r[[setdiff(names(r), "eRecord.01")[1]]][[1]] }
