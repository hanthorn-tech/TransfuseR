# Monthly PHBT inventory from a blood movement log (an incident report log of units received into, returned from and
# given from coolers). Plain R, no AI:
#
#   scripts/import.sh movement <log.csv> --agency <state agency ID> --prefix AHN --user <username> [--supplier <name>] [--state GA] [--dry-run]
#
# Only rows whose cooler starts with --prefix count (a hospital's coolers can share one log). For each month of the log:
#   received = "Receive" events, returned = "Return to Blood Bank" events, on hand at the start of the month = units
#   received before the month and not yet returned or given. Units given are NOT entered: TransfuseR counts them from the
#   PCRs, and the report lists every month where the log and the PCRs disagree. Expired and wasted are not in a log: they
#   stay empty, and units received but never returned or given are listed so they can be accounted for.
# With --supplier every row is for that blood supplier (the name must match a supplier already listed); rows that were made
# without one take it. Reports are made as drafts. A report or a figure that is already there is never overwritten.

tf_product_of <- function(description) {
  d <- tolower(description)
  ifelse(grepl("whole blood", d), "whole_blood",
  ifelse(grepl("red blood cells|rbc", d), "prbc",
  ifelse(grepl("dried|freeze", d), "dried_plasma", ifelse(grepl("plasma", d), "plasma", "other"))))
}

read_movement_log <- function(path) {
  lines <- readLines(path, encoding = "UTF-8", warn = FALSE)
  i <- grep('^"?Description"?,', sub("^﻿", "", lines))[1]
  if (is.na(i)) stop("This does not look like a blood movement log: no Description header was found.")
  df <- utils::read.csv(text = paste(sub("^﻿", "", lines[i:length(lines)]), collapse = "\n"), colClasses = "character", check.names = FALSE, na.strings = character())
  df[] <- lapply(df, tf_blank)
  df[!is.na(df$Description), , drop = FALSE]
}

import_movement <- function(con, path, agency_id, state = "GA", prefix = "AHN", supplier = NULL, user = NULL, demo = FALSE, dry_run = FALSE) {
  dflag <- if (demo) "true" else "false"
  st <- DBI::dbGetQuery(con, "select code from transfuser.choice_option where set_code = 'ansi.state' and source_label = $1", params = list(state))$code
  ag <- DBI::dbGetQuery(con, "select id, name, transfuser.agency_zone(id) as zone from transfuser.agency where state = $1 and state_agency_id = $2 and is_demo = $3::boolean", params = list(st, agency_id, dflag))
  if (!nrow(ag)) stop(sprintf("Agency %s %s is not in TransfuseR.", state, agency_id))
  sup_id <- NA_character_
  if (!is.null(supplier)) {
    sp <- DBI::dbGetQuery(con, "select id from transfuser.blood_supplier where lower(name) = lower($1) and status = 'approved' and is_demo = $2::boolean", params = list(supplier, dflag))
    if (nrow(sp) != 1) stop(sprintf("There is no approved supplier named '%s'.", supplier)); sup_id <- sp$id
  }
  uid <- NA_character_
  if (!is.null(user)) {
    u <- DBI::dbGetQuery(con, "select id, is_demo from transfuser.app_user where lower(username) = lower($1)", params = list(user))
    if (!nrow(u)) stop(sprintf("User %s does not exist.", user)); if (u$is_demo && !demo) stop("A demo user cannot import real data."); uid <- u$id
  } else if (!demo) stop("Say who is importing: --user <username>.")

  log <- read_movement_log(path)
  mine <- startsWith(ifelse(is.na(log[["To Cooler"]]), "", log[["To Cooler"]]), prefix) | startsWith(ifelse(is.na(log[["From Cooler"]]), "", log[["From Cooler"]]), prefix)
  log <- log[mine, , drop = FALSE]
  kind <- c("Blood Control Numbers - Receive" = "receive", "Cooler - Return to Blood Bank" = "return", "Cooler - Administer" = "given")[log[["Event Description"]]]
  ev <- data.frame(at = tf_time(log[["Reported On"]], ag$zone), kind = unname(kind), unit = log[["Control Number"]], product = tf_product_of(log$Description), stringsAsFactors = FALSE)
  ev <- ev[!is.na(ev$at) & !is.na(ev$kind), ]
  local <- function(x) as.POSIXlt(x, tz = ag$zone)
  ev$year <- local(ev$at)$year + 1900; ev$month <- local(ev$at)$mon + 1
  if (!nrow(ev)) stop(sprintf("No row of the log is for a cooler starting with %s.", prefix))

  # one life per unit: when it came in and when it went out (returned or given)
  units <- do.call(rbind, lapply(split(ev, ev$unit), function(d) data.frame(unit = d$unit[1], product = d$product[1],
    came = suppressWarnings(min(d$at[d$kind == "receive"])), left = suppressWarnings(min(d$at[d$kind != "receive"])), how = if (any(d$kind != "receive")) d$kind[d$kind != "receive"][1] else NA_character_, stringsAsFactors = FALSE)))
  units$came[is.infinite(as.numeric(units$came))] <- NA; units$left[is.infinite(as.numeric(units$left))] <- NA

  months <- unique(ev[order(ev$year, ev$month), c("year", "month")])
  zone <- ag$zone
  month_start <- function(y, m) as.POSIXct(sprintf("%04d-%02d-01 00:00:00", y, m), tz = zone)
  pcr <- DBI::dbGetQuery(con, "select extract(year from r.unit_notified_at at time zone transfuser.agency_zone(r.agency_id))::int y, extract(month from r.unit_notified_at at time zone transfuser.agency_zone(r.agency_id))::int m, transfuser.product_category(t.product_code, t.product_subtype) as product, count(*)::int n
                          from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id where r.agency_id = $1::uuid group by 1, 2, 3", params = list(ag$id))

  out <- list(); made <- 0L; kept <- 0L; filled <- 0L
  DBI::dbBegin(con); if (!is.na(uid)) DBI::dbExecute(con, "select set_config('app.user_id', $1, true)", params = list(uid))
  tryCatch({
    for (k in seq_len(nrow(months))) {
      y <- months$year[k]; m <- months$month[k]; ms <- month_start(y, m)
      rep <- DBI::dbGetQuery(con, "select id from transfuser.agency_monthly_report where agency_id = $1::uuid and report_year = $2 and report_month = $3 and is_demo = $4::boolean", params = list(ag$id, y, m, dflag))
      if (nrow(rep)) { rid <- rep$id; kept <- kept + 1L } else {
        rid <- DBI::dbGetQuery(con, "insert into transfuser.agency_monthly_report (agency_id, report_year, report_month, status, is_demo) values ($1::uuid, $2, $3, 'draft', $4::boolean) returning id", params = list(ag$id, y, m, dflag))$id
        made <- made + 1L
      }
      for (p in unique(ev$product[ev$year == y & ev$month == m])) {
        inm <- ev[ev$year == y & ev$month == m & ev$product == p, ]
        on_hand <- sum(units$product == p & !is.na(units$came) & units$came < ms & (is.na(units$left) | units$left >= ms))
        row <- list(on_hand = on_hand, received = sum(inm$kind == "receive"), returned = sum(inm$kind == "return"))
        given_log <- sum(inm$kind == "given"); given_pcr <- sum(pcr$n[pcr$y == y & pcr$m == m & pcr$product == p])
        have <- DBI::dbGetQuery(con, "select id, units_on_hand, units_received, units_returned from transfuser.agency_monthly_inventory where monthly_id = $1::uuid and product_category = $2 and (supplier_id is not distinct from $3::uuid or ($3::uuid is not null and supplier_id is null))", params = list(rid, p, sup_id))
        if (!nrow(have)) {
          DBI::dbExecute(con, "insert into transfuser.agency_monthly_inventory (monthly_id, product_category, supplier_id, units_on_hand, units_received, units_returned, is_demo) values ($1::uuid, $2, $7::uuid, $3, $4, $5, $6::boolean)",
                         params = list(rid, p, row$on_hand, row$received, row$returned, dflag, sup_id))
        } else {
          DBI::dbExecute(con, "update transfuser.agency_monthly_inventory set supplier_id = coalesce(supplier_id, $5::uuid), units_on_hand = coalesce(units_on_hand, $2), units_received = coalesce(units_received, $3), units_returned = coalesce(units_returned, $4) where id = $1::uuid",
                         params = list(have$id, row$on_hand, row$received, row$returned, sup_id)); filled <- filled + 1L
        }
        out[[length(out) + 1]] <- data.frame(month = sprintf("%04d-%02d", y, m), product = p, on_hand_at_start = row$on_hand, received = row$received, returned = row$returned,
                                             given_in_log = given_log, transfused_in_pcrs = given_pcr, on_hand_at_end = row$on_hand + row$received - row$returned - given_log, stringsAsFactors = FALSE)
      }
    }
    if (dry_run) DBI::dbRollback(con) else DBI::dbCommit(con)
  }, error = function(e) { try(DBI::dbRollback(con), silent = TRUE); stop(e) })
  tab <- do.call(rbind, out)
  open <- units[is.na(units$left), c("unit", "product")]
  list(agency = ag$name, rows_for_the_prefix = nrow(ev), units = nrow(units), reports_made = made, reports_already_there = kept, inventory_rows_filled_in = filled,
       months = lapply(seq_len(nrow(tab)), function(i) as.list(tab[i, ])),
       months_where_the_log_and_the_pcrs_differ = lapply(which(tab$given_in_log != tab$transfused_in_pcrs), function(i) as.list(tab[i, c("month", "product", "given_in_log", "transfused_in_pcrs")])),
       units_received_but_not_returned_or_given = as.list(open$unit), dry_run = dry_run)
}
