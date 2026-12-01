# Stakeholder reports: monthly, quarterly and annual, for an EMS agency, a hospital, a blood supplier, a state or the
# whole system. stakeholder_data() gathers what a report needs; reports/stakeholder_report.Rmd lays it out, on screen
# (HTML) in the dashboard and as a PDF for export.

REPORT_AUDIENCES <- c(agency = "EMS agency", hospital = "Hospital", supplier = "Blood supplier", state = "State", system = "All agencies")

#' The calendar period of a report: type is "month", "quarter" or "year"; n is the month (1-12) or quarter (1-4).
report_period <- function(type, year, n = 1) {
  year <- as.integer(year); n <- as.integer(n)
  if (type == "month") {
    from <- as.Date(sprintf("%d-%02d-01", year, n)); label <- format(from, "%B %Y")
    to <- seq(from, by = "month", length.out = 2)[2] - 1
  } else if (type == "quarter") {
    from <- as.Date(sprintf("%d-%02d-01", year, (n - 1) * 3 + 1)); label <- sprintf("Quarter %d, %d", n, year)
    to <- seq(from, by = "3 months", length.out = 2)[2] - 1
  } else {
    from <- as.Date(sprintf("%d-01-01", year)); to <- as.Date(sprintf("%d-12-31", year)); label <- sprintf("Calendar year %d", year)
  }
  list(type = type, from = from, to = to, label = label, title = c(month = "Monthly report", quarter = "Quarterly report", year = "Annual report")[[type]])
}

#' A period of whole months, such as March to October 2026: from the first day of the first month to the last day of the last.
report_period_range <- function(from_year, from_month, to_year, to_month) {
  from <- as.Date(sprintf("%d-%02d-01", as.integer(from_year), as.integer(from_month)))
  last <- as.Date(sprintf("%d-%02d-01", as.integer(to_year), as.integer(to_month)))
  if (last < from) stop("The last month is before the first month.")
  to <- seq(last, by = "month", length.out = 2)[2] - 1
  label <- if (format(from, "%Y") == format(last, "%Y")) {
    if (from == last) format(from, "%B %Y") else sprintf("%s to %s", format(from, "%B"), format(last, "%B %Y"))
  } else sprintf("%s to %s", format(from, "%B %Y"), format(last, "%B %Y"))
  list(type = "custom", from = from, to = to, label = label, title = "Report for the period")
}

#' The agencies with an active prehospital blood program: the ones the reports are for. An agency that has not been set up for
#' PHBT has nothing to report, so it is not offered, and the state and system reports leave it out.
phbt_agencies <- function(d) {
  a <- d$agencies
  if (!"is_phbt_program" %in% names(a)) return(a)
  a[!is.na(a$is_phbt_program) & a$is_phbt_program, , drop = FALSE]
}

#' The scopes a user can choose for an audience, from the records they can see: a named vector id -> name.
report_scopes <- function(d, audience) {
  named <- function(x) stats::setNames(x$id, x$name)
  switch(audience,
    agency = named(phbt_agencies(d)),
    hospital = named(d$facilities[d$facilities$id %in% d$encounters$facility_id, , drop = FALSE]),
    supplier = named(d$suppliers[d$suppliers$status == "approved", , drop = FALSE]),
    state = { st <- sort(unique(stats::na.omit(phbt_agencies(d)$state))); stats::setNames(st, st) },
    system = c("All agencies you can see" = "all"))
}

#' The scene counties a report can be limited to, from the records the user can see: a named vector FIPS code -> "Baldwin County, GA".
#' Only counties with at least one response are offered. The county is where the scene was, not where the patient lives.
report_counties <- function(d) {
  codes <- sort(unique(stats::na.omit(as.character(d$responses$incident_county))))
  codes <- codes[nzchar(codes)]
  if (!length(codes)) return(character(0))
  tab <- lookup_table("counties.csv", c("fips", "name", "state"))
  i <- match(codes, tab$fips)
  label <- ifelse(is.na(i), codes, paste0(tab$name[i], ", ", tab$state[i]))
  stats::setNames(codes, label)[order(label)]
}

#' Everything one report needs. `d` is the data from tf_load(); `scope` is an id from report_scopes(). `sections` names
#' the chart sections of the full report (see REPORT_SECTIONS); without any, the report is the short report.
#' `county` is one or more scene county FIPS codes from report_counties(): only patients whose scene was in those counties are
#' reported, whichever agency or hospital they belong to. Program forms and program measures are the agency's, not a county's, so
#' a county report leaves them out.
stakeholder_data <- function(d, audience, scope, period, sections = character(0), county = NULL) {
  county <- if (length(county)) as.character(county) else NULL
  from <- period$from; to <- period$to
  within <- function(day) !is.na(day) & day >= from & day <= to
  agencies <- phbt_agencies(d)
  scope_label <- switch(audience,
    agency = agencies$name[match(scope, agencies$id)], hospital = d$facilities$name[match(scope, d$facilities$id)],
    supplier = d$suppliers$name[match(scope, d$suppliers$id)], state = paste("State of", scope), system = "All agencies")
  agency_ids <- switch(audience, agency = scope, state = agencies$id[agencies$state %in% scope], system = agencies$id, character(0))

  r <- d$responses[within(d$responses$incident_date), , drop = FALSE]
  e <- d$encounters
  if (audience %in% c("agency", "state", "system")) {
    r <- r[vapply(strsplit(r$agency_ids, ",", fixed = TRUE), function(a) any(a %in% agency_ids), logical(1)), , drop = FALSE]
  } else if (audience == "hospital") {
    e <- e[e$facility_id == scope & within(e$arrival_date), , drop = FALSE]
    r <- d$responses[d$responses$id %in% e$response_id, , drop = FALSE]
  } else if (audience == "supplier") {
    r <- r[r$id %in% d$transfusions$response_id[d$transfusions$supplier_id %in% scope], , drop = FALSE]
  }
  if (!is.null(county)) {
    r <- r[as.character(r$incident_county) %in% county, , drop = FALSE]
    if (audience == "hospital") e <- e[e$response_id %in% r$id, , drop = FALSE]
  }
  out <- d
  out$responses <- r
  for (name in c("vitals", "transfusions", "procedures", "medications", "arrests")) out[[name]] <- d[[name]][d[[name]]$response_id %in% r$id, , drop = FALSE]
  if (audience == "supplier") out$transfusions <- out$transfusions[out$transfusions$supplier_id %in% scope, , drop = FALSE]
  if (audience != "hospital") e <- if (nrow(d$responses)) e[e$response_id %in% r$id, , drop = FALSE] else e[within(e$arrival_date), , drop = FALSE]
  out$encounters <- e
  for (name in c("reactions", "labs", "hospital_procedures")) out[[name]] <- d[[name]][d[[name]]$encounter_id %in% e$id, , drop = FALSE]

  # Program forms in the period. Units transfused are counted from the PCRs, by the agency that gave them.
  m <- d$monthly
  m$month_start <- as.Date(sprintf("%d-%02d-01", m$report_year, m$report_month))
  m <- m[m$month_start >= as.Date(format(from, "%Y-%m-01")) & m$month_start <= to & (audience == "supplier" | m$agency_id %in% agency_ids), , drop = FALSE]
  if (!is.null(county)) m <- m[0, , drop = FALSE]
  inv <- merge(d$inventory, m[, c("id", "agency_name", "month_start")], by.x = "monthly_id", by.y = "id")
  if (audience == "supplier") inv <- inv[inv$supplier_id %in% scope, , drop = FALSE]
  given <- d$transfusions[d$transfusions$response_id %in% (if (is.null(county)) d$responses$id[within(d$responses$incident_date)] else r$id), , drop = FALSE]
  given <- if (audience == "supplier") given[given$supplier_id %in% scope, , drop = FALSE] else given[given$agency_id %in% agency_ids, , drop = FALSE]

  county_label <- if (is.null(county)) NULL else paste(names(report_counties(d))[match(county, report_counties(d))], collapse = "; ")
  if (!is.null(county_label)) scope_label <- paste0(scope_label, " (scene county: ", county_label, ")")
  list(audience = audience, audience_label = REPORT_AUDIENCES[[audience]], scope = scope, scope_label = scope_label, period = period, county = county, county_label = county_label,
       sections = intersect(names(REPORT_SECTIONS), sections),
       measures = if (is.null(county) && audience %in% c("agency", "state", "system")) measure_totals(program_measures(d, agency_ids, from, to)) else NULL,
       data = out, cases = case_table(out), monthly = m, inventory = inventory_summary(inv, given), inventory_rows = inv, units_given = given)
}

#' Inventory by product for a period: what was on hand when the period started (carried over from the month before),
#' and what was received, transfused (counted from PCRs), returned, expired and wasted.
inventory_summary <- function(inv, given) {
  products <- c(whole_blood = "Whole blood", prbc = "Packed red cells", plasma = "Plasma (liquid or fresh frozen)", dried_plasma = "Freeze-dried plasma", other = "Other blood products")
  total <- function(code, column) sum(inv[[column]][inv$product_category == code], na.rm = TRUE)
  rows <- lapply(names(products), function(code) {
    first <- inv[inv$product_category == code, , drop = FALSE]
    first <- first[first$month_start == suppressWarnings(min(first$month_start)), , drop = FALSE]
    received <- total(code, "units_received"); lost <- total(code, "units_expired") + total(code, "units_wasted")
    data.frame(Product = products[[code]], `On hand at start` = sum(first$units_on_hand, na.rm = TRUE), Received = received, Transfused = sum(given$product_category == code), Returned = total(code, "units_returned"),
               Expired = total(code, "units_expired"), Wasted = total(code, "units_wasted"),
               `Lost` = if (received > 0) sprintf("%.0f%%", 100 * lost / received) else "", check.names = FALSE, stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  # Lost = expired plus wasted, as a share of units received
  out[out$Received > 0 | out$Transfused > 0 | out$`On hand at start` > 0, , drop = FALSE]
}

#' One line per agency for system and state reports.
agency_comparison <- function(cases, monthly) {
  if (!nrow(cases)) return(data.frame())
  med <- function(x) { x <- x[!is.na(x)]; if (length(x)) sprintf("%.0f", stats::median(x)) else "" }
  rows <- lapply(split(cases, cases$Agency), function(x) {
    transports <- sum(monthly$transport_volume[monthly$agency_name == x$Agency[1]], na.rm = TRUE)
    data.frame(Agency = x$Agency[1], Patients = nrow(x), Units = sum(x$Units), `Scene to blood, min` = med(x$TimeToBlood), `911 to blood, min` = med(x$TimePSAPToBlood),
               `HCC` = sprintf("%.0f%%", 100 * mean(x$Cohort == COHORTS[["hcc"]])), TXA = sprintf("%.0f%%", 100 * mean(x$TXA_Given)),
               `Units per 1,000 transports` = if (transports > 0) sprintf("%.1f", 1000 * sum(x$Units) / transports) else "", check.names = FALSE, stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows); rownames(out) <- NULL
  out[order(-out$Patients), , drop = FALSE]
}

#' Headline figures of a report.
report_headlines <- function(rep) {
  x <- rep$cases; e <- rep$data$encounters
  med <- function(v, unit = " min") { v <- v[!is.na(v)]; if (length(v)) paste0(round(stats::median(v), 1), unit) else "no data" }
  pct <- function(v) if (length(v)) sprintf("%.0f%%", 100 * mean(v)) else "no data"
  data.frame(Measure = c("Patients transfused before hospital arrival", "Blood product units given", "Whole Blood Equivalent Units", "Patients with PCRs from more than one unit",
      "Scene arrival to first blood (median)", "911 call to first blood (median)", "Hemorrhagic circulatory collapse (Cohort 1)", "Trauma",
      "TXA given", "Calcium given", "Shock Index change after blood (mean)", "Hospital follow-up records", "Alive at 30 days"),
    Value = c(nrow(x), sum(x$Units), format(sum(x$WBEU)), sum(x$PCRs > 1), med(x$TimeToBlood), med(x$TimePSAPToBlood), pct(x$Cohort == COHORTS[["hcc"]]),
      pct(x$Etiology == "Trauma"), pct(x$TXA_Given), pct(x$Calcium_Given), if (any(!is.na(x$DeltaSI))) sprintf("%+.2f", mean(x$DeltaSI, na.rm = TRUE)) else "no data",
      nrow(e), if (nrow(e)) count_yes(e$alive_30d) else "no data"), stringsAsFactors = FALSE)
}

plot_time_of_day <- function(cases) {
  x <- cases[!is.na(cases$LocalHour), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  counts <- as.data.frame(table(Hour = factor(x$LocalHour, levels = 0:23)), responseName = "Patients")
  ggplot2::ggplot(counts, ggplot2::aes(Hour, Patients)) + ggplot2::geom_col(fill = TF_TEAL) +
    ggplot2::scale_x_discrete(labels = sprintf("%02d", 0:23)) +
    ggplot2::labs(title = "Time of day of the 911 call", subtitle = "Local time of the transporting agency, 24-hour clock", x = "Hour", y = "Patients") + tf_theme()
}

#' Text that is safe inside the LaTeX of the PDF report. On screen (HTML) the text is left as it is.
tex <- function(x) {
  if (!knitr::is_latex_output()) return(as.character(x))
  x <- gsub("\\\\", "/", as.character(x))
  gsub("([&%$#_{}])", "\\\\\\1", x)
}

#' The time now in the system's reporting time zone (TRANSFUSER_TIME_ZONE), on a 24-hour clock.
report_now <- function() {
  zone <- Sys.getenv("TRANSFUSER_TIME_ZONE", "America/New_York")
  paste(format(Sys.time(), "%Y-%m-%d %H:%M", tz = zone), format(Sys.time(), "%Z", tz = zone))
}

#' Render a stakeholder report: "pdf" for export, or "html" for the screen (a fragment that the dashboard shows
#' in the page, with the charts embedded). `dark` draws the on-screen charts for the dashboard's dark mode.
render_stakeholder_report <- function(rep, file, user, rmd = "/srv/transfuser/reports/stakeholder_report.Rmd", format = c("pdf", "html"), dark = FALSE) {
  format <- match.arg(format)
  work <- tempfile("report"); dir.create(work)
  on.exit(unlink(work, recursive = TRUE))
  old <- options(transfuser.dark = format == "html" && isTRUE(dark)); on.exit(options(old), add = TRUE)
  tmp <- file.path(work, "stakeholder_report.Rmd")
  file.copy(rmd, tmp, overwrite = TRUE)
  # The on-screen fragment sits inside the dashboard page, so its headings get no element ids of their own.
  out <- rmarkdown::render(tmp, output_format = if (format == "html") rmarkdown::html_fragment(fig_retina = 2, section_divs = FALSE, md_extensions = "-auto_identifiers") else NULL,
    output_file = paste0("report.", format), output_dir = work, quiet = TRUE, envir = new.env(parent = globalenv()),
    params = list(rep = rep, user = user, generated = report_now(), build = Sys.getenv("TRANSFUSER_BUILD", "development")))
  file.copy(out, file, overwrite = TRUE)
  invisible(file)
}

#' Render the SEMSTAR core and expanded metrics report to a PDF file. `d` is the data from tf_load(), already filtered.
render_metrics_report <- function(d, file, user, agency = "All agencies you can see", from = "", to = "", rmd = "/srv/transfuser/reports/semstar_metrics_report.Rmd") {
  work <- tempfile("report"); dir.create(work)
  on.exit(unlink(work, recursive = TRUE))
  old <- options(transfuser.dark = FALSE); on.exit(options(old), add = TRUE)
  tmp <- file.path(work, "semstar_metrics_report.Rmd")
  file.copy(rmd, tmp, overwrite = TRUE)
  out <- rmarkdown::render(tmp, output_file = "report.pdf", output_dir = work, quiet = TRUE, envir = new.env(parent = globalenv()),
    params = list(data = d, user = user, agency = agency, from = from, to = to, generated = report_now(), build = Sys.getenv("TRANSFUSER_BUILD", "development")))
  file.copy(out, file, overwrite = TRUE)
  invisible(file)
}
