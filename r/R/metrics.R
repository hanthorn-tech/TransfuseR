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
                              "incident_city", "incident_county", "impression", "impression_code", "injury_code", "anticoagulant_use",
                              "antiplatelet_use", "airway_self_protected", "destination_facility_id"), names(x))) {
        if (is.na(m[[col]])) m[[col]] <- first_known(x[[col]])
      }
      # One patient, one clock: every time of the patient is read in the master record's time zone,
      # also for a linked PCR that was written in another time zone.
      if ("zone" %in% names(x)) m$incident_date <- local_date(m$unit_notified_at, m$zone)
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
    r$pcr_count <- integer(0); r$agency_ids <- character(0); r$agencies <- character(0); r$incident_date <- as.Date(character(0))
  }
  d$responses <- r
  d$encounters$response_id <- d$encounters$case_id
  if ("zone" %in% names(d$encounters)) d$encounters$arrival_date <- local_date(d$encounters$ed_arrival_at, d$encounters$zone)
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
  day <- if ("incident_date" %in% names(r)) r$incident_date else as.Date(r$unit_notified_at)
  if (!is.null(from)) { keep_day <- day >= as.Date(from); r <- r[keep_day, , drop = FALSE]; day <- day[keep_day] }
  if (!is.null(to)) r <- r[day <= as.Date(to), , drop = FALSE]
  keep <- function(x) x[x$response_id %in% r$id, , drop = FALSE]
  e <- d$encounters
  if (nrow(d$responses)) e <- keep(e) else {
    if (!is.null(from)) e <- e[is.na(e$ed_arrival_at) | as.Date(e$ed_arrival_at) >= as.Date(from), , drop = FALSE]
    if (!is.null(to)) e <- e[is.na(e$ed_arrival_at) | as.Date(e$ed_arrival_at) <= as.Date(to), , drop = FALSE]
  }
  out <- d
  out$responses <- r; out$encounters <- e
  for (name in c("vitals", "transfusions", "procedures", "medications", "arrests")) out[[name]] <- keep(d[[name]])
  for (name in intersect(c("reactions", "labs", "hospital_procedures"), names(d))) out[[name]] <- d[[name]][d[[name]]$encounter_id %in% e$id, , drop = FALSE]
  out
}


# ------------------------------------------------------------ SEMSTAR expanded
#' The SEMSTAR expanded metric table for the records in `d`. Metrics that this build does not collect are listed as
#' "Not collected" so the gap is visible.
expanded_metrics <- function(d, r = prepare_responses(d)) {
  rows <- list()
  add <- function(section, metric, value, source) rows[[length(rows) + 1]] <<- data.frame(Section = section, Metric = metric, Value = value, Source = source)
  tr <- r[r$units > 0, , drop = FALSE]; n <- nrow(tr)
  has <- function(x, name) if (name %in% names(x)) x[[name]] else rep(NA, nrow(x))
  mine <- function(x) x[x$response_id %in% tr$id, , drop = FALSE]
  share_ids <- function(ids) fmt_share(length(unique(ids)), n)
  matching <- function(x, column, pattern) unique(x$response_id[grepl(pattern, has(x, column), ignore.case = TRUE)])
  e <- d$encounters; labs <- d$labs; hp <- d$hospital_procedures; vit <- mine(d$vitals); proc <- mine(d$procedures); med <- mine(d$medications)
  tx <- mine(d$transfusions); arr <- mine(d$arrests)

  add("Patient", "Patient age (years)", fmt_median(tr$age, "years"), "ePatient.15, ePatient.16 (expanded 1)")
  for (s in sort(unique(stats::na.omit(has(tr, "sex"))))) add("Patient", paste("Sex:", s), fmt_share(sum(tr$sex == s, na.rm = TRUE), n), "ePatient.25 (expanded 2)")
  for (a in sort(unique(tr$agency_name))) add("Patient", paste("EMS agency:", a), fmt_share(sum(tr$agency_name == a), n), "eResponse.02 (expanded 3)")
  add("Comorbidities", "Alcohol or drug use indicators documented", fmt_share(sum(has(tr, "alcohol_drug_indicator") %in% TRUE), n), "eHistory.17 (expanded 5)")
  add("Comorbidities", "Anticoagulation", count_yes(has(tr, "anticoagulant_use")), "eHistory.12 (expanded 6)")
  add("Comorbidities", "Antiplatelet use", count_yes(has(tr, "antiplatelet_use")), "eHistory.12 (expanded 7)")
  add("Comorbidities", "Alcohol dependence in the medical history (ICD-10 F10.2)", fmt_share(sum(has(tr, "alcohol_dependence") %in% TRUE), n), "eHistory.08 (expanded 4)")
  add("Cause of bleeding", "Medical or chronic wound", fmt_share(sum(has(tr, "bleeding_cause_code") == "chronic_wound", na.rm = TRUE), n), "Manual entry (expanded 8)")
  add("Cardiac arrest", "Bystander CPR initiated", fmt_share(sum(grepl("Bystander|Family", has(arr, "who_initiated_cpr"))), nrow(arr)), "eArrest.20 (expanded 9)")
  rhythm <- function(label, pattern, pea = NULL) {
    ids <- unique(c(matching(arr, "first_rhythm", pattern), matching(vit[!duplicated(vit$response_id[order(vit$taken_at)]), , drop = FALSE], "rhythm", pattern)))
    if (!is.null(pea)) ids <- intersect(ids, arr$response_id[has(arr, "pea_qrs") == pea])
    add("Initial cardiac rhythm", label, share_ids(ids), "eVitals.03, eArrest.11 (expanded 10-17)")
  }
  rhythm("Asystole", "Asystole"); rhythm("PEA, wide complex", "PEA", "wide"); rhythm("PEA, narrow complex", "PEA", "narrow")
  rhythm("Ventricular fibrillation", "Ventricular Fibrillation"); rhythm("Ventricular tachycardia", "Ventricular Tachycardia")
  rhythm("Normal sinus rhythm", "^Sinus Rhythm"); rhythm("Sinus tachycardia", "Sinus Tachycardia"); rhythm("Sinus bradycardia", "Sinus Bradycardia")
  intervention <- function(label, pattern, number, also_route = NULL) {
    ids <- matching(proc, "procedure", pattern)
    if (!is.null(also_route)) ids <- unique(c(ids, matching(med, "route", also_route)))
    add("Prehospital interventions", label, share_ids(ids), sprintf("eProcedures.03 (expanded %s)", number))
  }
  intervention("Chest seal", "chest seal|occlusive", "18"); intervention("Needle thoracostomy", "needle.*(decompress|thorac)|decompression", "19")
  intervention("NIPPV", "CPAP|BiPAP|non-invasive", "20", "CPAP|BiPAP"); intervention("Nonrebreather mask", "non-?rebreather", "21", "Non-Rebreather")
  intervention("Nasal cannula", "nasal cannula", "22", "Nasal Cannula"); intervention("Bag-mask ventilation", "bag.?valve|BVM", "23", "BVM|Bag Valve")
  intervention("Extraglottic airway", "supraglottic|extraglottic|laryngeal|King|i-gel", "24")

  # vital signs before and after the first blood product
  if (nrow(vit)) {
    vit$tx <- tr$first_transfusion_at[match(vit$response_id, tr$id)]
    pre <- vit[!is.na(vit$tx) & vit$taken_at <= vit$tx, , drop = FALSE]; post <- vit[!is.na(vit$tx) & vit$taken_at > vit$tx, , drop = FALSE]
    agg <- function(x, column, fun) { x <- x[!is.na(x[[column]]), , drop = FALSE]; if (nrow(x)) as.numeric(tapply(x[[column]], x$response_id, fun)) else numeric(0) }
    add("Vital signs", "Highest heart rate before blood", fmt_median(agg(pre, "heart_rate", max), "bpm"), "eVitals.10 (expanded 25)")
    add("Vital signs", "Lowest systolic pressure before blood", fmt_median(agg(pre, "sbp", min), "mmHg"), "eVitals.06 (expanded 26)")
    add("Vital signs", "BP by automated cuff before blood", share_ids(pre$response_id[grepl("Automated", has(pre, "bp_method"))]), "eVitals.08 (expanded 27)")
    add("Vital signs", "Highest heart rate after blood", fmt_median(agg(post, "heart_rate", max), "bpm"), "eVitals.10 (expanded 28)")
    add("Vital signs", "Lowest systolic pressure after blood", fmt_median(agg(post, "sbp", min), "mmHg"), "eVitals.06 (expanded 29)")
    add("Vital signs", "Respiratory rate after blood", fmt_median(agg(post, "resp_rate", stats::median), "/min"), "eVitals.14 (expanded 30)")
  }
  add("Route", "Blood given by intraosseous route", share_ids(matching(tx, "route", "Intraosseous")), "eMedications.04 (expanded 31)")
  add("Route", "Blood given through existing vascular access", share_ids(unique(c(matching(tx, "route", "Portacath"), matching(proc, "access_location", "Central|PICC|Portacath")))),
      "eMedications.04, eProcedures.13 (expanded 32)")
  add("Additional medications", "4F-PCC", share_ids(matching(med, "medication", "prothrombin|PCC|Kcentra")), "eMedications.03 (expanded 33)")
  add("Additional medications", "Vitamin K", share_ids(matching(med, "medication", "vitamin K|phytonadione")), "eMedications.03 (expanded 34)")
  add("Additional medications", "Recombinant factor", share_ids(matching(med, "medication", "factor VII|factor VIII|factor IX|recombinant")), "eMedications.03 (expanded 35)")

  ne <- nrow(e)
  add("Hospital", "Patients with hospital follow-up", as.character(ne), "Hospital follow-up records you can see")
  if (ne) {
    lab_value <- function(label, code, unit, digits, number) {
      x <- labs$value[labs$lab_code == code & labs$encounter_id %in% e$id]
      add("Hospital labs", label, fmt_median(x, unit, digits), sprintf("Manual entry (expanded %s)", number))
    }
    lab_value("Initial hemoglobin", "hemoglobin", "g/dL", 1, "36"); lab_value("Initial ionized calcium", "ionized_calcium", "mmol/L", 2, "37")
    lab_value("Initial platelets", "platelets", "x10^9/L", 0, "38"); lab_value("Initial INR", "inr", "", 1, "39")
    add("Hospital labs", "TEG recorded", fmt_share(length(unique(labs$encounter_id[labs$lab_code == "teg"])), ne), "Manual entry (expanded 40)")
    lab_value("Initial lactate", "lactate", "mmol/L", 1, "41"); lab_value("Initial base deficit", "base_deficit", "mEq/L", 1, "41")
    for (bt in sort(unique(stats::na.omit(e$blood_type)))) add("Hospital labs", paste("Blood type", bt), fmt_share(sum(e$blood_type == bt, na.rm = TRUE), sum(!is.na(e$blood_type))), "Manual entry (expanded 42)")
    add("Hospital labs", "Rh negative", fmt_share(sum(e$rh_status == "negative", na.rm = TRUE), sum(!is.na(e$rh_status))), "Manual entry (expanded 43)")
    add("Hospital labs", "Antibodies documented", fmt_share(sum(!is.na(e$antibodies) & e$antibodies != ""), ne), "Manual entry (expanded 44)")
    add("Hospital labs", "hCG qualitative positive", fmt_share(sum(e$hcg_qualitative == "Positive", na.rm = TRUE), sum(e$hcg_qualitative %in% c("Positive", "Negative"))), "Manual entry (expanded 45)")
    for (cat in c("Thoracotomy and/or sternotomy", "Tube or finger thoracostomy", "Exploratory laparotomy", "Angiography", "REBOA", "Intubation", "Anticoagulation reversal")) {
      add("Hospital interventions", cat, fmt_share(length(unique(hp$encounter_id[hp$category == cat & hp$encounter_id %in% e$id])), ne), "ICD-10 Hospital Procedures (expanded 46-53)")
    }
    add("Hospital interventions", "TXA given in the ED", count_yes(e$ed_txa), "Manual entry (expanded 52)")
    add("Outcome", "Alive at 24 hours", count_yes(e$alive_24h), "Manual entry (expanded 54)")
    dead <- e$ed_disposition_code %in% "5" | e$hospital_disposition_code %in% "5"
    known <- !is.na(e$ed_disposition_code) | !is.na(e$hospital_disposition_code)
    add("Outcome", "Discharged alive from hospital", fmt_share(sum(known & !dead), sum(known)), "ED and Hospital Discharge Disposition (expanded 55)")
    add("Outcome", "ICU length of stay", fmt_median(e$icu_los_days, "days", 1), "Total ICU Length of Stay (expanded 56)")
    add("Outcome", "Discharged to inpatient rehab", fmt_share(sum(e$hospital_disposition_code %in% "11"), sum(!is.na(e$hospital_disposition_code))), "Hospital Discharge Disposition 11 (expanded 57)")
    add("Outcome", "Discharged to skilled nursing or long term care", fmt_share(sum(e$hospital_disposition_code %in% c("7", "12")), sum(!is.na(e$hospital_disposition_code))), "Hospital Discharge Disposition 7, 12 (expanded 58)")
    add("Outcome", "Hospital length of stay", fmt_median(interval_days(e$ed_arrival_at, e$hospital_discharge_at), "days", 1), "Hospital Discharge Date - ED/Hospital Arrival Date (expanded 59)")
    add("Outcome", "Days until death after arrival", fmt_median(interval_days(e$ed_arrival_at, e$death_at), "days", 1), "Manual entry (expanded 60)")
    rx <- d$reactions[d$reactions$encounter_id %in% e$id, , drop = FALSE]
    for (kind in sort(unique(rx$reaction))) add("Transfusion reaction in first 24 hours", kind, fmt_share(length(unique(rx$encounter_id[rx$reaction == kind])), ne), "Manual entry (expanded 70-82)")
    if (!nrow(rx)) add("Transfusion reaction in first 24 hours", "Any reaction type recorded", fmt_share(0, ne), "Manual entry (expanded 70-82)")
  }
  add("Injury severity", "AIS highest value by body region (8 regions)", "Not collected", "AIS Predot Code, AIS Severity (expanded 61-68). SME review pending")
  add("Injury severity", "ISS highest value, face", "Not collected", "ITDX (expanded 69). SME review pending")
  do.call(rbind, rows)
}
