# The per-patient table behind the dashboard: one row for each transfused patient, with the timings, vital signs,
# products, co-therapies, clinical cohort, etiology and scene location that the charts and the map use.

BLOOD <- c(prbc = "71493000", plasma = "116861002", platelets = "180208003", whole_blood = "33389009")
COHORTS <- c(hcc = "Cohort 1: Hemorrhagic Circulatory Collapse (HCC)", at_risk = "Cohort 2: At Risk (Shock Index >= 1.0)",
             low_risk = "Cohort 3: Low Risk (Shock Index < 1.0)", unknown = "Unknown (Incomplete Vitals)")
TRAUMA_GROUPS <- c("Transport Accident (MVC/MCC)", "Assault / Violence", "Fall", "Contact / Mechanical Force", "Self-Harm", "Other Trauma / Injury")
TRAUMA_BLEEDING <- c("shooting", "stabbing", "blast", "mvc", "fall", "assault", "pedestrian_struck")

#' Group an ICD-10 external cause code (eInjury.01) into a trauma subtype.
decode_injury_cause <- function(code) {
  code <- trimws(as.character(code))
  out <- rep("Other Trauma / Injury", length(code))
  out[grepl("^K|^I|^R", code)] <- "Medical / Non-Traumatic"
  out[grepl("^X7|^X8[0-3]", code)] <- "Self-Harm"
  out[grepl("^X9[2-9]|^Y0", code)] <- "Assault / Violence"
  out[grepl("^W[2-4]", code)] <- "Contact / Mechanical Force"
  out[grepl("^W[0-1]", code)] <- "Fall"
  out[grepl("^V", code)] <- "Transport Accident (MVC/MCC)"
  out[is.na(code) | code == ""] <- "Not Specified"
  out
}

#' Trauma or Medical. The SEMSTAR cause of bleeding decides when it is recorded; otherwise the cause of injury
#' and the primary impression code do.
classify_etiology <- function(bleeding_cause_code, injury_group, impression_code) {
  known <- !is.na(bleeding_cause_code) & bleeding_cause_code != ""
  trauma <- ifelse(known, bleeding_cause_code %in% TRAUMA_BLEEDING,
                   injury_group %in% TRAUMA_GROUPS | grepl("^[ST]", ifelse(is.na(impression_code), "", impression_code)) |
                     (!is.na(impression_code) & impression_code == "G89.11"))
  ifelse(trauma, "Trauma", "Medical")
}

#' SEMSTAR clinical cohort from the vital signs just before blood and the arrest status.
classify_cohort <- function(sbp, hr, arrest) {
  out <- rep(COHORTS[["unknown"]], length(sbp))
  both <- !is.na(sbp) & !is.na(hr)
  out[both & hr / sbp < 1] <- COHORTS[["low_risk"]]
  out[both & hr / sbp >= 1] <- COHORTS[["at_risk"]]
  out[both & (sbp < 70 | (sbp < 90 & hr > 108))] <- COHORTS[["hcc"]]
  out[!is.na(sbp) & sbp < 90] <- COHORTS[["hcc"]]      # severe hypotension counts even when the heart rate is missing
  out[!is.na(arrest) & arrest] <- COHORTS[["hcc"]]
  unname(out)
}

zip_cache <- new.env()
#' ZIP code centroids (US Census ZCTA gazetteer): zip, lat, lon.
zip_centroids <- function(path = file.path(dirname(Sys.getenv("TRANSFUSER_R_DIR", "/srv/transfuser/r/R")), "data", "zcta_centroids.csv")) {
  if (is.null(zip_cache$data)) {
    zip_cache$data <- if (file.exists(path)) utils::read.csv(path, colClasses = c("character", "numeric", "numeric")) else
      data.frame(zip = character(0), lat = numeric(0), lon = numeric(0))
  }
  zip_cache$data
}

#' One row per transfused patient. `d` is the data from tf_load() (linked PCRs already combined).
case_table <- function(d, r = prepare_responses(d), centroids = zip_centroids()) {
  r <- r[r$units > 0, , drop = FALSE]
  n <- nrow(r)
  tx <- d$transfusions; vit <- d$vitals; meds <- d$medications; arr <- d$arrests
  count_of <- function(code) vapply(r$id, function(id) sum(tx$response_id == id & tx$product_code == code, na.rm = TRUE), numeric(1))
  capped <- function(x, max) { x[!is.na(x) & (x < 0 | x > max)] <- NA_real_; x }
  col <- function(name, default = NA) if (name %in% names(r)) r[[name]] else rep(default, n)

  # Vital signs just before the first blood product (or the earliest set), and the last set after it.
  pick <- function(id, first_tx, after) {
    v <- vit[vit$response_id == id, , drop = FALSE]
    v <- v[order(v$taken_at), , drop = FALSE]
    if (!nrow(v)) return(NULL)
    if (after) { v <- v[!is.na(first_tx) & v$taken_at > first_tx, , drop = FALSE]; if (nrow(v)) v[nrow(v), ] else NULL }
    else { b <- v[!is.na(first_tx) & v$taken_at <= first_tx, , drop = FALSE]; if (nrow(b)) b[nrow(b), ] else v[1, ] }
  }
  vital <- function(after, field) vapply(seq_len(n), function(i) {
    row <- pick(r$id[i], r$first_transfusion_at[i], after)
    if (is.null(row) || is.null(row[[field]])) NA_real_ else as.numeric(row[[field]])
  }, numeric(1))
  avpu <- vapply(seq_len(n), function(i) {
    row <- pick(r$id[i], r$first_transfusion_at[i], FALSE)
    if (is.null(row) || is.null(row$avpu) || is.na(row$avpu)) "Unknown/Not Recorded" else as.character(row$avpu)
  }, character(1))
  map_of <- function(sbp, dbp) ifelse(is.na(sbp) | is.na(dbp), NA_real_, round((sbp + 2 * dbp) / 3, 1))
  given <- function(pattern) r$id %in% meds$response_id[grepl(pattern, meds$medication, ignore.case = TRUE)]

  sbp <- vital(FALSE, "sbp"); dbp <- vital(FALSE, "dbp"); hr <- vital(FALSE, "heart_rate")
  sbp_post <- vital(TRUE, "sbp"); dbp_post <- vital(TRUE, "dbp"); hr_post <- vital(TRUE, "heart_rate")
  psap <- col("psap_call_at"); psap[is.na(psap)] <- r$unit_notified_at[is.na(psap)]     # fall back to the unit notified time
  zone <- as.character(col("zone", "America/New_York"))                                  # the master record's time zone
  incident_date <- if ("incident_date" %in% names(r)) r$incident_date else local_date(r$unit_notified_at, zone)
  impression_code <- as.character(col("impression_code")); injury_group <- decode_injury_cause(col("injury_code"))
  arrest <- r$id %in% arr$response_id[grepl("^Yes", arr$cardiac_arrest)] | (!is.na(impression_code) & impression_code == "I46.9")
  prbc <- count_of(BLOOD[["prbc"]]); plasma <- count_of(BLOOD[["plasma"]]); plt <- count_of(BLOOD[["platelets"]]); wb <- count_of(BLOOD[["whole_blood"]])
  zip <- as.character(col("incident_zip")); where <- match(zip, centroids$zip)
  si <- round(shock_index(hr, sbp), 2); si_post <- round(shock_index(hr_post, sbp_post), 2)
  # The first set that has both a heart rate and a systolic pressure (the one just before blood is ShockIndex).
  initial_si <- vapply(r$id, function(id) {
    v <- vit[vit$response_id == id & !is.na(vit$heart_rate) & !is.na(vit$sbp), , drop = FALSE]
    if (!nrow(v)) NA_real_ else { v <- v[order(v$taken_at), , drop = FALSE]; round(shock_index(v$heart_rate[1], v$sbp[1]), 2) }
  }, numeric(1))
  etiology <- classify_etiology(as.character(col("bleeding_cause_code")), injury_group, impression_code)
  text_or <- function(x, default) { x <- as.character(x); x[is.na(x) | x == ""] <- default; x }

  data.frame(
    PatientID = patient_label(r),
    Agency = as.character(r$agency_name), Agencies = text_or(col("agencies"), ""), PCRs = as.integer(col("pcr_count", 1L)),
    Age = as.numeric(r$age), Gender = text_or(col("sex"), "Unknown"), Race = text_or(col("race"), "Unknown/Not Recorded"),
    # Local time of the master record's agency, 24-hour clock. LocalHour is the hour of the 911 call, for time-of-day analysis.
    IncidentDate = incident_date, PSAPTime = local_time(psap, zone), SceneArrivalTime = local_time(r$arrived_scene_at, zone),
    FirstBloodTime = local_time(r$first_transfusion_at, zone), LocalHour = local_hour(psap, zone),
    Weekday = if (n) format(incident_date, "%A") else character(0), TimeZone = zone,
    TimeToBlood = capped(interval_minutes(r$arrived_scene_at, r$first_transfusion_at), 180),
    TimePSAPToBlood = capped(interval_minutes(psap, r$first_transfusion_at), 300),
    PRBC_Count = prbc, Plasma_Count = plasma, Platelet_Count = plt, WB_Count = wb, Units = as.numeric(r$units),
    WBEU = wb + (prbc + plasma) / 2,                                   # 1 WBEU = 1 whole blood, or 1 PRBC + 1 plasma
    TXA_Given = given("tranexamic|TXA"), Calcium_Given = given("calcium"),
    SBP = sbp, DBP = dbp, HR = hr, MAP = map_of(sbp, dbp), SpO2 = vital(FALSE, "spo2"), RR = vital(FALSE, "resp_rate"), AVPU = avpu,
    ShockIndex = si, InitialSI = initial_si, SBP_Post = sbp_post, HR_Post = hr_post, MAP_Post = map_of(sbp_post, dbp_post), ShockIndex_Post = si_post, DeltaSI = si_post - si,
    SceneZIP = zip, City = place_name(text_or(col("incident_city"), "")), County = county_name(text_or(col("incident_county"), "")),
    Lat = centroids$lat[where], Lon = centroids$lon[where],
    InjuryCause = injury_group, PrimarySymptom = text_or(col("impression"), "Not Specified"), CardiacArrest = arrest,
    Etiology = etiology, Cohort = classify_cohort(sbp, hr, arrest), TXA_Eligible = etiology == "Trauma",
    BleedingCause = text_or(col("bleeding_cause"), "Not Specified"), stringsAsFactors = FALSE)
}

#' The label of a patient in tables, charts and exports: the registry number that TransfuseR gives each patient
#' (shared by the linked PCRs and the hospital record; not an identifier). Records without one get a short code.
patient_label <- function(r) {
  if (!nrow(r)) return(character(0))
  short <- paste0("P-", toupper(substr(gsub("-", "", r$id), 1, 8)))
  registry <- if ("registry_number" %in% names(r)) as.character(r$registry_number) else rep(NA_character_, nrow(r))
  ifelse(is.na(registry) | registry == "", short, registry)
}

#' Apply the dashboard's sidebar filters to the per-patient table.
filter_cases <- function(df, agency = "all", age = c(0, 120), gender = NULL, cohort = NULL, etiology = NULL, dates = NULL) {
  if (!identical(agency, "all")) df <- df[df$Agency == agency | vapply(strsplit(df$Agencies, ", ", fixed = TRUE), function(a) agency %in% a, logical(1)), , drop = FALSE]
  df <- df[is.na(df$Age) | (df$Age >= age[1] & df$Age <= age[2]), , drop = FALSE]
  if (!is.null(gender)) df <- df[df$Gender %in% gender, , drop = FALSE]
  if (!is.null(cohort)) df <- df[df$Cohort %in% cohort, , drop = FALSE]
  if (!is.null(etiology)) df <- df[df$Etiology %in% etiology, , drop = FALSE]
  if (!is.null(dates)) df <- df[is.na(df$IncidentDate) | (df$IncidentDate >= as.Date(dates[1]) & df$IncidentDate <= as.Date(dates[2])), , drop = FALSE]
  df
}
