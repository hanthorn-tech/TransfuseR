# Interval calculations. The database stores timestamps only; every interval is derived here.

#' Minutes from one timestamp to another. A negative interval is a data error and is returned as NA.
interval_minutes <- function(from, to) {
  out <- as.numeric(difftime(to, from, units = "mins"))
  out[!is.na(out) & out < 0] <- NA_real_
  out
}

#' Days from one timestamp to another (hospital length of stay). Negative values are NA.
interval_days <- function(from, to) {
  out <- as.numeric(difftime(to, from, units = "days"))
  out[!is.na(out) & out < 0] <- NA_real_
  out
}

#' Shock Index: heart rate (eVitals.10) divided by systolic blood pressure (eVitals.06).
shock_index <- function(heart_rate, sbp) {
  out <- heart_rate / sbp
  out[is.na(sbp) | sbp <= 0] <- NA_real_
  out
}

#' Add the response intervals to a data frame of EMS responses.
#'
#' Needs unit_notified_at (eTimes.03), arrived_scene_at (eTimes.06), left_scene_at (eTimes.09),
#' arrived_destination_at (eTimes.11) and first_transfusion_at (earliest eMedications.01 of a blood product).
response_intervals <- function(responses) {
  responses$response_min <- interval_minutes(responses$unit_notified_at, responses$arrived_scene_at)
  # SEMSTAR core 4: duration of on-scene time = eTimes.09 - eTimes.06
  responses$scene_min <- interval_minutes(responses$arrived_scene_at, responses$left_scene_at)
  responses$transport_min <- interval_minutes(responses$left_scene_at, responses$arrived_destination_at)
  responses$prehospital_min <- interval_minutes(responses$unit_notified_at, responses$arrived_destination_at)
  # NASEMSO benchmark: time to blood product initiation, from EMS notification
  responses$notified_to_transfusion_min <- interval_minutes(responses$unit_notified_at, responses$first_transfusion_at)
  responses$scene_to_transfusion_min <- interval_minutes(responses$arrived_scene_at, responses$first_transfusion_at)
  responses
}

#' Place each response's vital signs around its first transfusion (SEMSTAR core 32-51).
#'
#' Returns one row per response with the initial set (earliest), the proximate set before blood
#' (latest at or before the first transfusion), the proximate set after blood (earliest after it)
#' and the final set (latest, taken as the hospital hand-off set).
vitals_around_transfusion <- function(vitals, first_transfusion) {
  cols <- c("response_id", paste0(rep(c("initial", "pre", "post", "final"), each = 3), c("_hr", "_sbp", "_si")), "has_pre", "has_post")
  if (is.null(vitals) || nrow(vitals) == 0) {
    return(as.data.frame(setNames(replicate(length(cols), logical(0), simplify = FALSE), cols)))
  }
  vitals <- vitals[order(vitals$response_id, vitals$taken_at), ]
  vitals$tx <- first_transfusion$first_transfusion_at[match(vitals$response_id, first_transfusion$response_id)]
  pick <- function(rows, which_row) {
    if (length(which_row) == 0 || is.na(which_row)) return(c(NA_real_, NA_real_, NA_real_))
    r <- rows[which_row, ]
    c(r$heart_rate, r$sbp, shock_index(r$heart_rate, r$sbp))
  }
  out <- lapply(split(vitals, vitals$response_id), function(rows) {
    before <- which(!is.na(rows$tx) & rows$taken_at <= rows$tx)
    after <- which(!is.na(rows$tx) & rows$taken_at > rows$tx)
    values <- c(pick(rows, 1), pick(rows, if (length(before)) max(before) else NA), pick(rows, if (length(after)) min(after) else NA), pick(rows, nrow(rows)))
    data.frame(response_id = rows$response_id[1], t(values), has_pre = length(before) > 0, has_post = length(after) > 0)
  })
  out <- do.call(rbind, out)
  names(out) <- cols
  rownames(out) <- NULL
  out
}
