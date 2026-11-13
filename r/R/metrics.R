# SEMSTAR core metrics, computed from the records the signed-in user can see.
# `d` is the list returned by tf_load(): responses, vitals, transfusions, procedures, medications, arrests, encounters, reactions.

fmt_median <- function(x, unit = "min", digits = 0) {
  x <- x[!is.na(x)]
  if (!length(x)) return("no data")
  q <- stats::quantile(x, c(0.25, 0.5, 0.75), names = FALSE)
  sprintf("%s %s (IQR %s-%s, n = %d)", format(round(q[2], digits), nsmall = digits), unit,
          format(round(q[1], digits), nsmall = digits), format(round(q[3], digits), nsmall = digits), length(x))
}
fmt_share <- function(n, of) if (is.na(of) || of == 0) "no data" else sprintf("%d of %d (%.0f%%)", n, of, 100 * n / of)
count_yes <- function(x) fmt_share(sum(x == "yes", na.rm = TRUE), sum(x %in% c("yes", "no")))

#' Combine linked PCRs into one patient.
#'
#' One patient can have PCRs from several units and agencies. The result has one row per patient case in
#' `responses`, keyed by the case, and every child table points to the case. The master record (the transporting
#' unit's PCR) supplies the patient details, the agency and the destination times. The first notification and the
#' first arrival on scene come from whichever unit was first. Vital signs, procedures, medications and blood
#' products of all linked PCRs form one timeline.
collapse_cases <- function(d) {
  r <- d$responses
  first_time <- function(x) if (all(is.na(x))) x[1] else min(x, na.rm = TRUE)
  last_time <- function(x) if (all(is.na(x))) x[1] else max(x, na.rm = TRUE)
  first_known <- function(x) { x <- x[!is.na(x)]; if (length(x)) x[1] else NA }
  if (nrow(r)) {
    r <- r[order(r$case_id, !r$is_master, r$unit_notified_at), ]
    case_of <- stats::setNames(r$case_id, r$id)
    cases <- lapply(split(r, r$case_id), function(x) {
      m <- x[1, ]                                    # the master record comes first
      m$unit_notified_at <- first_time(x$unit_notified_at)
      m$arrived_scene_at <- first_time(x$arrived_scene_at)
      if (is.na(m$left_scene_at)) m$left_scene_at <- last_time(x$left_scene_at)
      if (is.na(m$arrived_destination_at)) m$arrived_destination_at <- last_time(x$arrived_destination_at)
      if ("psap_call_at" %in% names(x)) m$psap_call_at <- first_time(x$psap_call_at)
      for (col in intersect(c("age", "weight_kg", "sex", "race", "bleeding_cause", "bleeding_cause_code", "incident_location", "incident_zip",
                              "incident_city", "incident_county", "impression", "impression_code", "injury_code"), names(x))) {
        if (is.na(m[[col]])) m[[col]] <- first_known(x[[col]])
      }
      m$pcr_count <- nrow(x)
      m$agency_ids <- paste(unique(x$agency_id), collapse = ",")
      m$agencies <- paste(unique(x$agency_name), collapse = ", ")
      m$id <- m$case_id
      m
    })
    r <- do.call(rbind, cases)
    r <- r[order(r$unit_notified_at), ]
    rownames(r) <- NULL
    rekey <- function(x) { x$response_id <- unname(case_of[x$response_id]); x[!is.na(x$response_id), , drop = FALSE] }
    for (name in c("vitals", "transfusions", "procedures", "medications", "arrests")) d[[name]] <- rekey(d[[name]])
  } else {
    r$pcr_count <- integer(0); r$agency_ids <- character(0); r$agencies <- character(0)
  }
  d$responses <- r
  d$encounters$response_id <- d$encounters$case_id
  d
}

#' Responses with their first transfusion time, unit count, intervals and vital signs around the transfusion.
prepare_responses <- function(d) {
  r <- d$responses
  tx <- d$transfusions
  if (nrow(tx)) {
    first <- stats::aggregate(started_at ~ response_id, data = tx, FUN = min)
    names(first)[2] <- "first_transfusion_at"
    units <- as.data.frame(table(response_id = tx$response_id), responseName = "units", stringsAsFactors = FALSE)
  } else {
    first <- data.frame(response_id = character(0), first_transfusion_at = as.POSIXct(character(0), tz = "UTC"))
    units <- data.frame(response_id = character(0), units = integer(0))
  }
  r$first_transfusion_at <- first$first_transfusion_at[match(r$id, first$response_id)]
  r$units <- units$units[match(r$id, units$response_id)]
  r$units[is.na(r$units)] <- 0L
  r <- response_intervals(r)
  v <- vitals_around_transfusion(d$vitals, first)
  r <- cbind(r, v[match(r$id, v$response_id), setdiff(names(v), "response_id"), drop = FALSE])
  r$has_pre[is.na(r$has_pre)] <- FALSE
  r$has_post[is.na(r$has_post)] <- FALSE
  rownames(r) <- NULL
  r
}

#' The SEMSTAR core metric table: one row per metric, with its source elements.
core_metrics <- function(d, r = prepare_responses(d)) {
  rows <- list()
  add <- function(section, metric, value, source) rows[[length(rows) + 1]] <<- data.frame(Section = section, Metric = metric, Value = value, Source = source)
  transfused <- r[r$units > 0, , drop = FALSE]
  n <- nrow(transfused)
  tx <- d$transfusions

  add("Volume", "Patients transfused before hospital arrival", as.character(n), "eMedications.03")
  add("Volume", "Blood product units transfused", as.character(nrow(tx)), "eMedications.03")
  if ("pcr_count" %in% names(r)) add("Volume", "Patients with linked PCRs from more than one unit", fmt_share(sum(transfused$pcr_count > 1), n), "Linked PCRs count as one patient")
  for (p in sort(unique(tx$product))) add("Blood product given", p, fmt_share(sum(tx$product == p), nrow(tx)), "eMedications.03 (SEMSTAR core 52-58)")
  add("Timing", "On-scene time", fmt_median(transfused$scene_min), "eTimes.09 - eTimes.06 (SEMSTAR core 4)")
  add("Timing", "Unit notified to first blood product", fmt_median(transfused$notified_to_transfusion_min), "eMedications.01 - eTimes.03 (SEMSTAR core 2, 5)")
  add("Timing", "Arrival on scene to first blood product", fmt_median(transfused$scene_to_transfusion_min), "eMedications.01 - eTimes.06")
  if (nrow(tx)) add("Timing", "Transfusion duration per unit", fmt_median(interval_minutes(tx$started_at, tx$stopped_at)), "Manual entry (SEMSTAR core 6)")

  add("Vital signs", "Initial Shock Index", fmt_median(transfused$initial_si, "", 2), "eVitals.10 / eVitals.06 (SEMSTAR core 38)")
  add("Vital signs", "Shock Index just before blood", fmt_median(transfused$pre_si, "", 2), "SEMSTAR core 39")
  add("Vital signs", "Shock Index first set after blood", fmt_median(transfused$post_si, "", 2), "SEMSTAR core 43, 45")
  add("Vital signs", "Shock Index at hospital hand-off", fmt_median(transfused$final_si, "", 2), "SEMSTAR core 50")
  add("Vital signs", "Initial Shock Index of 1.0 or more", fmt_share(sum(transfused$initial_si >= 1, na.rm = TRUE), sum(!is.na(transfused$initial_si))), "SEMSTAR core 38")
  add("Vital signs", "Vital signs recorded before and after blood", fmt_share(sum(transfused$has_pre & transfused$has_post), n), "eVitals.01 (NASEMSO monitoring metric)")

  causes <- sort(table(transfused$bleeding_cause[!is.na(transfused$bleeding_cause)]), decreasing = TRUE)
  for (cause in names(causes)) add("Cause of bleeding", cause, fmt_share(causes[[cause]], n), "eSituation.11/.12, eInjury.01 (SEMSTAR core 9-20)")

  arrests <- d$arrests[d$arrests$response_id %in% transfused$id, , drop = FALSE]
  add("Cardiac arrest", "Cardiac arrest documented", fmt_share(length(unique(arrests$response_id[grepl("^Yes", arrests$cardiac_arrest)])), n), "eArrest.01 (SEMSTAR core 21-22)")
  meds <- d$medications[d$medications$response_id %in% transfused$id, , drop = FALSE]
  med_share <- function(pattern) fmt_share(length(unique(meds$response_id[grepl(pattern, meds$medication, ignore.case = TRUE)])), n)
  add("Additional medications", "TXA given", med_share("tranexamic|TXA"), "eMedications.03 (SEMSTAR core 61)")
  add("Additional medications", "Calcium given", med_share("calcium"), "eMedications.03 (SEMSTAR core 62-63)")

  e <- d$encounters
  add("Hospital outcome", "Patients with hospital follow-up", as.character(nrow(e)), "Hospital follow-up records you can see")
  if (nrow(e)) {
    add("Hospital outcome", "Alive at hospital arrival", count_yes(e$alive_at_arrival), "ED Discharge Disposition (SEMSTAR core 67)")
    add("Hospital outcome", "Alive at 6 hours", count_yes(e$alive_6h), "Manual entry (SEMSTAR core 68)")
    add("Hospital outcome", "Alive at 12 hours", count_yes(e$alive_12h), "Manual entry (SEMSTAR core 69)")
    add("Hospital outcome", "Alive at 72 hours", count_yes(e$alive_72h), "Manual entry (SEMSTAR core 70)")
    add("Hospital outcome", "Alive at 30 days", count_yes(e$alive_30d), "Manual entry (SEMSTAR core 71)")
    add("Hospital outcome", "Death attributed to hemorrhage", count_yes(e$death_from_hemorrhage), "Manual entry (SEMSTAR core 81)")
    add("Hospital outcome", "Transfusion reaction in first 24 hours", count_yes(e$transfusion_reaction_24h), "Manual entry (SEMSTAR core 86)")
    add("Hospital outcome", "Hospital length of stay", fmt_median(interval_days(e$ed_arrival_at, e$hospital_discharge_at), "days", 1), "Hospital Discharge Date - ED/Hospital Arrival Date")
    dispo <- sort(table(e$ed_disposition[!is.na(e$ed_disposition)]), decreasing = TRUE)
    for (dn in names(dispo)) add("ED disposition", dn, fmt_share(dispo[[dn]], sum(!is.na(e$ed_disposition))), "ED Discharge Disposition (SEMSTAR core 73-79)")
  }
  do.call(rbind, rows)
}

#' Keep the records of one agency and one date range. Follow-up records keep to the same responses when both sides are visible.
filter_data <- function(d, agency = "all", from = NULL, to = NULL) {
  r <- d$responses
  # An agency's patients are those with a PCR from that agency, whether or not it transported them.
  if (!identical(agency, "all")) {
    r <- if ("agency_ids" %in% names(r)) r[grepl(agency, r$agency_ids, fixed = TRUE), , drop = FALSE] else r[r$agency_id == agency, , drop = FALSE]
  }
  if (!is.null(from)) r <- r[as.Date(r$unit_notified_at) >= as.Date(from), , drop = FALSE]
  if (!is.null(to)) r <- r[as.Date(r$unit_notified_at) <= as.Date(to), , drop = FALSE]
  keep <- function(x) x[x$response_id %in% r$id, , drop = FALSE]
  e <- d$encounters
  if (nrow(d$responses)) e <- keep(e) else {
    if (!is.null(from)) e <- e[is.na(e$ed_arrival_at) | as.Date(e$ed_arrival_at) >= as.Date(from), , drop = FALSE]
    if (!is.null(to)) e <- e[is.na(e$ed_arrival_at) | as.Date(e$ed_arrival_at) <= as.Date(to), , drop = FALSE]
  }
  list(responses = r, vitals = keep(d$vitals), transfusions = keep(d$transfusions), procedures = keep(d$procedures),
       medications = keep(d$medications), arrests = keep(d$arrests), encounters = e,
       reactions = d$reactions[d$reactions$encounter_id %in% e$id, , drop = FALSE], agencies = d$agencies, user = d$user)
}
