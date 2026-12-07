# Program measures that are not SEMSTAR metrics. They join the monthly program reports (received, returned and volumes
# entered by the agency) with the units and patients counted from the PCRs.
#
#   Blood stewardship  = 1 - (expired + wasted) / received
#   % administered     = administered / received
#   PHBT per call      = patients given blood / EMS responses            (total_responses)
#   PHBT per 911 call  = patients given blood / EMS scene responses      (scene_responses)
#   PHBT per transport = patients given blood / EMS patient transports   (transport_volume)
#   PHBT per contact   = patients given blood / EMS patient contacts     (patient_contact_volume)
#
# "Administered" is every blood product unit given (counted from the PCRs). "Received", "returned", "expired" and "wasted" are
# the units of all products on the monthly inventory. Stewardship counts only the units lost (expired or wasted): a unit still
# on hand at the end of a month, or given or returned in a later month, is not a loss. A PHBT is a patient who was given blood before reaching the hospital. A month that
# lacks the figures a measure needs shows nothing for that measure; it is never counted as zero.

PROGRAM_MEASURES <- c(
  stewardship = "Blood stewardship", pct_administered = "% administered", per_call = "PHBT per call", per_911 = "PHBT per 911 call",
  per_transport = "PHBT per transport", per_contact = "PHBT per patient contact")
MEASURE_NOTES <- c(
  stewardship = "1 - (expired + wasted) / received. The share of the units received that were not lost to expiry or waste.",
  pct_administered = "Administered / received. The share of the units received that were given to patients.",
  per_call = "Patients given blood per 1,000 EMS responses (all calls).",
  per_911 = "Patients given blood per 1,000 EMS scene responses (911 calls).",
  per_transport = "Patients given blood per 1,000 EMS patient transports.",
  per_contact = "Patients given blood per 1,000 EMS patient contacts.")

#' One row for each agency and month: the counts and the measures. `d` is the data of tf_load(); `agency_ids` limits the
#' agencies (NULL for all) and `from`/`to` are dates that limit the months.
program_measures <- function(d, agency_ids = NULL, from = NULL, to = NULL) {
  m <- d$monthly
  empty <- function() data.frame(agency = character(), month = as.Date(character()), received = numeric(), returned = numeric(), lost = numeric(), administered = numeric(),
                                 patients = numeric(), calls = numeric(), scene = numeric(), transports = numeric(), contacts = numeric(), stringsAsFactors = FALSE)
  if (is.null(m)) m <- data.frame(id = character(), agency_id = character(), agency_name = character(), report_year = integer(), report_month = integer())
  m$month <- as.Date(sprintf("%d-%02d-01", m$report_year, m$report_month))
  inv <- d$inventory
  if (!is.null(inv) && nrow(inv)) {
    z <- function(v) if (is.null(v)) 0 else ifelse(is.na(v), 0, v)
    inv <- data.frame(monthly_id = inv$monthly_id, units_received = z(inv$units_received), units_returned = z(inv$units_returned),
                      units_lost = z(inv$units_expired) + z(inv$units_wasted))
    got <- stats::aggregate(cbind(units_received, units_returned, units_lost) ~ monthly_id, data = inv, FUN = sum)
    m <- merge(m, got, by.x = "id", by.y = "monthly_id", all.x = TRUE)
  } else { m$units_received <- NA_real_; m$units_returned <- NA_real_; m$units_lost <- NA_real_ }

  # administered units and patients, counted from the PCRs by the agency that gave the blood, in the agency's local month
  r <- d$responses; t <- d$transfusions
  pcr <- data.frame(agency_id = character(), agency = character(), month = as.Date(character()), administered = numeric(), patients = numeric(), stringsAsFactors = FALSE)
  if (!is.null(r) && nrow(r) && !is.null(t) && nrow(t)) {
    t <- t[t$response_id %in% r$id, , drop = FALSE]
    r$month <- as.Date(format(r$incident_date, "%Y-%m-01"))
    if (nrow(t)) {
      u <- merge(t[, "response_id", drop = FALSE], r[, c("id", "agency_id", "agency_name", "month", "case_id")], by.x = "response_id", by.y = "id")
      key <- paste(u$agency_id, u$month)
      pcr <- do.call(rbind, lapply(split(u, key), function(x) data.frame(agency_id = x$agency_id[1], agency = x$agency_name[1], month = x$month[1],
               administered = nrow(x), patients = length(unique(x$case_id)), stringsAsFactors = FALSE)))
    }
  }
  months <- unique(rbind(data.frame(agency_id = m$agency_id, month = m$month), data.frame(agency_id = pcr$agency_id, month = pcr$month)))
  if (!nrow(months)) return(empty())
  names_of <- unique(rbind(data.frame(agency_id = m$agency_id, agency = m$agency_name), data.frame(agency_id = pcr$agency_id, agency = pcr$agency)))
  out <- merge(months, names_of[!duplicated(names_of$agency_id), ], by = "agency_id")
  out <- merge(out, m[, c("agency_id", "month", "units_received", "units_returned", "units_lost", "scene_responses", "total_responses", "transport_volume", "patient_contact_volume")],
               by = c("agency_id", "month"), all.x = TRUE)
  out <- merge(out, pcr[, c("agency_id", "month", "administered", "patients")], by = c("agency_id", "month"), all.x = TRUE)
  out$administered[is.na(out$administered)] <- 0; out$patients[is.na(out$patients)] <- 0
  names(out)[names(out) == "units_received"] <- "received"; names(out)[names(out) == "units_returned"] <- "returned"; names(out)[names(out) == "units_lost"] <- "lost"
  names(out)[names(out) == "total_responses"] <- "calls"; names(out)[names(out) == "scene_responses"] <- "scene"
  names(out)[names(out) == "transport_volume"] <- "transports"; names(out)[names(out) == "patient_contact_volume"] <- "contacts"
  if (!is.null(agency_ids)) out <- out[out$agency_id %in% agency_ids, , drop = FALSE]
  if (!is.null(from)) out <- out[out$month >= as.Date(format(as.Date(from), "%Y-%m-01")), , drop = FALSE]
  if (!is.null(to)) out <- out[out$month <= as.Date(to), , drop = FALSE]
  out <- out[order(out$agency, out$month), , drop = FALSE]
  rownames(out) <- NULL
  measure_values(out)
}

# A ratio, or NA when the denominator is missing or zero (a month without the figure is not a zero).
ratio <- function(n, d) ifelse(is.na(d) | d <= 0, NA_real_, n / d)

#' Add the six measures to rows of counts. Rates per 1,000; stewardship and % administered as fractions.
measure_values <- function(x) {
  x$stewardship <- 1 - ratio(ifelse(is.na(x$lost), 0, x$lost), x$received)
  x$pct_administered <- ratio(x$administered, x$received)
  x$per_call <- 1000 * ratio(x$patients, x$calls)
  x$per_911 <- 1000 * ratio(x$patients, x$scene)
  x$per_transport <- 1000 * ratio(x$patients, x$transports)
  x$per_contact <- 1000 * ratio(x$patients, x$contacts)
  x
}

#' The measures over a whole period, one row for each agency (and a total). Counts are summed only over the months that
#' have the figure the measure needs, so a month without a denominator does not pull a rate down.
measure_totals <- function(x) {
  if (is.null(x) || !nrow(x)) return(x)
  one <- function(df, label) {
    has <- function(col) !is.na(df[[col]])
    rate <- function(col) { k <- has(col) & df[[col]] > 0; if (any(k)) 1000 * sum(df$patients[k]) / sum(df[[col]][k]) else NA_real_ }
    k <- has("received") & df$received > 0
    data.frame(agency = label, months = nrow(df), received = sum(df$received, na.rm = TRUE), returned = sum(df$returned, na.rm = TRUE), lost = sum(df$lost, na.rm = TRUE), administered = sum(df$administered), patients = sum(df$patients),
      stewardship = if (any(k)) 1 - sum(df$lost[k], na.rm = TRUE) / sum(df$received[k]) else NA_real_,
      pct_administered = if (any(k)) sum(df$administered[k]) / sum(df$received[k]) else NA_real_,
      per_call = rate("calls"), per_911 = rate("scene"), per_transport = rate("transports"), per_contact = rate("contacts"), stringsAsFactors = FALSE)
  }
  rows <- lapply(split(x, x$agency), function(df) one(df, df$agency[1]))
  if (length(rows) > 1) rows[[length(rows) + 1]] <- one(x, "All agencies")
  do.call(rbind, rows)
}

fmt_measure <- function(v, kind) {
  ifelse(is.na(v), "—", if (kind %in% c("stewardship", "pct_administered")) sprintf("%.0f%%", 100 * v) else sprintf("%.1f", v))
}

#' The measures as a printable table (percentages and per-1,000 rates as text, "—" where a figure is missing).
measure_table <- function(totals) {
  if (is.null(totals) || !nrow(totals)) return(data.frame())
  out <- data.frame(Agency = totals$agency, Received = totals$received, Returned = totals$returned, `Expired or wasted` = totals$lost, Administered = totals$administered, `Patients given blood` = totals$patients, check.names = FALSE, stringsAsFactors = FALSE)
  for (k in names(PROGRAM_MEASURES)) out[[PROGRAM_MEASURES[[k]]]] <- fmt_measure(totals[[k]], k)
  out
}

#' A monthly chart of one measure, a line for each agency.
chart_measure <- function(x, measure) {
  x <- x[!is.na(x[[measure]]), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  pctm <- measure %in% c("stewardship", "pct_administered")
  x$value <- if (pctm) 100 * x[[measure]] else x[[measure]]
  x$tip <- sprintf("%s<br>%s: %s", x$agency, format(x$month, "%b %Y"), if (pctm) sprintf("%.0f%%", x$value) else sprintf("%.1f per 1,000", x$value))
  g <- ggplot2::ggplot(x, ggplot2::aes(month, value, colour = agency, group = agency, text = tip)) +
    ggplot2::geom_line(linewidth = 1) + ggplot2::geom_point(size = 2.2) +
    ggplot2::scale_colour_manual(values = tf_palette(length(unique(x$agency)))) +
    ggplot2::scale_x_date(date_labels = "%b %Y") +
    ggplot2::labs(title = PROGRAM_MEASURES[[measure]], subtitle = MEASURE_NOTES[[measure]], x = NULL, colour = "EMS agency",
                  y = if (pctm) "Percent" else "Patients per 1,000") + tf_theme() + ggplot2::theme(legend.position = "bottom")
  if (pctm) g <- g + ggplot2::scale_y_continuous(limits = c(0, NA))
  g
}
