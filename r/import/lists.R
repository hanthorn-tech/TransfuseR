# Import of the state EMS agency list and facility list (the NEMSIS state data set files of a state).
#
#   Rscript r/import/run.R lists <agencies.csv> <facilities.csv> --user <username> [--state GA] [--dry-run]
#
# Agencies: every row (Unique State ID, Number, Name). Facilities: only hospitals and free-standing emergency
# departments, the places a patient is taken to. Running it again
# updates names and addresses and never makes a second copy: an agency is found by its state ID, a hospital by its
# state location code. Records an Admin has changed by hand elsewhere (the program fields) are not touched.

# The facility types that are loaded (dFacility.01), by the name the state list uses.
TF_FACILITY_TYPES <- c(Hospital = "1701005", "Freestanding Emergency Department" = "1701021")
TF_STATE_ZONES <- c(AL = "1027007", FL = "1027005", GA = "1027005", NC = "1027005", SC = "1027005", TN = "1027007")

# Eastern or Central by position where a state straddles the line (longitude west of the line is Central).
tf_facility_zone <- function(state, gps) {
  lon <- suppressWarnings(as.numeric(sub("^.*,\\s*", "", gps)))
  z <- unname(TF_STATE_ZONES[state]); z[is.na(z)] <- "1027005"
  z[state == "TN" & !is.na(lon) & lon > -85.5] <- "1027005"
  z[state == "FL" & !is.na(lon) & lon < -85.0] <- "1027007"
  z
}

read_state_csv <- function(path) {
  df <- utils::read.csv(path, colClasses = "character", check.names = FALSE, fileEncoding = "UTF-8-BOM", na.strings = character())
  df <- df[, names(df) != "", drop = FALSE]
  df[] <- lapply(df, tf_blank)
  df
}

#' State names in "Other Hospital <State>" placeholders, for hospitals the list gives no state.
tf_state_from_name <- function(name, states) {
  hit <- vapply(names(states), function(n) grepl(n, name, fixed = TRUE), TRUE)
  if (any(hit)) unname(states[names(states)[which(hit)[1]]]) else NA_character_
}

import_state_lists <- function(con, agencies_csv, facilities_csv, state = "GA", user = NULL, demo = FALSE, dry_run = FALSE) {
  st <- DBI::dbGetQuery(con, "select code, source_label as abbr, label from transfuser.choice_option where set_code = 'ansi.state'")
  state_code <- st$code[match(state, st$abbr)]
  if (is.na(state_code)) stop(sprintf("Unknown state %s", state))
  dflag <- if (demo) "true" else "false"
  uid <- NA_character_
  if (!is.null(user)) {
    u <- DBI::dbGetQuery(con, "select id, is_demo from transfuser.app_user where lower(username) = lower($1)", params = list(user))
    if (!nrow(u)) stop(sprintf("User %s does not exist.", user))
    if (u$is_demo && !demo) stop("A demo user cannot import real data.")
    uid <- u$id
  } else if (!demo) stop("Say who is importing: --user <username>.")
  DBI::dbBegin(con)
  if (!is.na(uid)) DBI::dbExecute(con, "select set_config('app.user_id', $1, true)", params = list(uid))
  out <- tryCatch({
    # ---- agencies
    a <- read_state_csv(agencies_csv)
    a <- a[!is.na(a[["Unique State ID"]]) & !is.na(a[["Name"]]), , drop = FALSE]
    a <- a[!duplicated(a[["Unique State ID"]]), , drop = FALSE]
    before <- DBI::dbGetQuery(con, "select count(*) n from transfuser.agency where state = $1 and is_demo = $2::boolean", params = list(state_code, dflag))$n
    for (i in seq_len(nrow(a))) DBI::dbExecute(con,
      "insert into transfuser.agency (state, state_agency_id, agency_number, name, time_zone, daylight_savings, is_phbt_program, is_demo)
       values ($1, $2, $3, $4, $5, '9923003', false, $6::boolean)
       on conflict (state, state_agency_id) do update set name = excluded.name, agency_number = coalesce(excluded.agency_number, transfuser.agency.agency_number)",
      params = list(state_code, a[["Unique State ID"]][i], a[["Number"]][i], a[["Name"]][i], unname(TF_STATE_ZONES[state]), dflag))
    after <- DBI::dbGetQuery(con, "select count(*) n from transfuser.agency where state = $1 and is_demo = $2::boolean", params = list(state_code, dflag))$n

    # ---- hospitals and free-standing emergency departments (no nursing homes, dialysis centers, ...)
    f <- read_state_csv(facilities_csv)
    f <- f[f[["Type"]] %in% names(TF_FACILITY_TYPES) & !is.na(f[["Location Code"]]) & !is.na(f[["Name"]]), , drop = FALSE]
    f <- f[!duplicated(f[["Location Code"]]), , drop = FALSE]
    names_to_abbr <- stats::setNames(st$abbr, st$label)
    f$State[is.na(f$State)] <- vapply(f$Name[is.na(f$State)], tf_state_from_name, "", states = names_to_abbr)
    des <- DBI::dbGetQuery(con, "select code, label from transfuser.choice_option where set_code = 'dFacility.04'")
    zone <- tf_facility_zone(f$State, f$GPS)
    added <- 0L; updated <- 0L; unmapped <- character()
    for (i in seq_len(nrow(f))) {
      sc <- st$code[match(f$State[i], st$abbr)]
      if (is.na(sc)) next
      labs <- trimws(strsplit(ifelse(is.na(f[["Hospital Designations"]][i]), "", f[["Hospital Designations"]][i]), "\n")[[1]])
      hit <- des$code[match(labs, des$label)]
      unmapped <- union(unmapped, labs[is.na(hit) & nzchar(labs)])
      desig <- tf_array(hit[!is.na(hit)])
      phone <- sub("\\s*\\(.*$", "", strsplit(ifelse(is.na(f$Phones[i]), "", f$Phones[i]), "\n")[[1]][1]); if (!nzchar(phone)) phone <- NA_character_
      street <- paste(na.omit(c(f[["Street Address"]][i], f[["Street Address 2"]][i])), collapse = ", "); if (!nzchar(street)) street <- NA_character_
      have <- DBI::dbGetQuery(con, "select c.facility_id from transfuser.facility_location_code c join transfuser.facility f on f.id = c.facility_id where c.state = $1 and c.code = $2 and f.is_demo = $3::boolean",
                              params = list(state_code, f[["Location Code"]][i], dflag))
      if (nrow(have)) {
        DBI::dbExecute(con, "update transfuser.facility set name = $2, address_street = coalesce($3, address_street), address_city = coalesce($4, address_city), address_zip = coalesce($5, address_zip),
                              phone = coalesce($6, phone), designations = coalesce($7::text[], designations) where id = $1::uuid",
                       params = list(have$facility_id, f$Name[i], street, f$City[i], f[["ZIP Code"]][i], phone, desig))
        updated <- updated + 1L
      } else {
        id <- DBI::dbGetQuery(con, "insert into transfuser.facility (name, state, facility_type, designations, address_street, address_city, address_zip, phone, time_zone, daylight_savings, is_demo)
                                    values ($1, $2, $10, $3::text[], $4, $5, $6, $7, $8, '9923003', $9::boolean) returning id",
                              params = list(f$Name[i], sc, desig, street, f$City[i], f[["ZIP Code"]][i], phone, zone[i], dflag, unname(TF_FACILITY_TYPES[f$Type[i]])))$id
        DBI::dbExecute(con, "insert into transfuser.facility_location_code (facility_id, state, code, is_demo) values ($1::uuid, $2, $3, $4::boolean)", params = list(id, state_code, f[["Location Code"]][i], dflag))
        added <- added + 1L
      }
    }
    list(state = state, agencies_in_file = nrow(a), agencies_added = after - before, agencies_updated = nrow(a) - (after - before),
         facilities_in_file = nrow(f), facilities_added = added, facilities_updated = updated,
         hospital_designations_not_in_nemsis_list = as.list(unmapped), dry_run = dry_run)
  }, error = function(e) { try(DBI::dbRollback(con), silent = TRUE); stop(e) })
  if (dry_run) DBI::dbRollback(con) else DBI::dbCommit(con)
  out
}
