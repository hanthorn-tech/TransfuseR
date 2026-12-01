# Charts shared by the dashboard and the report. Each takes prepared data and returns a ggplot,
# or NULL when there is nothing to draw.

# Charts follow the dashboard theme: options(transfuser.dark = TRUE) draws light text on a transparent background.
TF_TEAL <- "#2aa198"
TF_BLUE <- "#268bd2"
# Colours for the agencies of a chart: 20 distinct ones, enough for a state (more agencies than that reuse them).
TF_PALETTE <- c("#2aa198", "#268bd2", "#b58900", "#6c71c4", "#cb4b16", "#859900", "#d33682", "#93a1a1", "#8c564b", "#17becf", "#e377c2", "#7f7f00", "#1f4e79", "#c0392b", "#16a085", "#8e44ad", "#d35400", "#2c3e50", "#7d6608", "#ad1457")
tf_palette <- function(n) TF_PALETTE[(seq_len(max(n, 1)) - 1) %% length(TF_PALETTE) + 1]
TF_RED <- "#dc322f"
tf_dark <- function() isTRUE(getOption("transfuser.dark", FALSE))
tf_theme <- function() {
  ink <- if (tf_dark()) "#b8c4c4" else "#073642"
  grid <- if (tf_dark()) "#ffffff22" else "#002b3622"
  ggplot2::theme_minimal(base_size = 13) +
    ggplot2::theme(panel.grid.minor = ggplot2::element_blank(), plot.title.position = "plot",
      text = ggplot2::element_text(colour = ink), axis.text = ggplot2::element_text(colour = ink),
      plot.title = ggplot2::element_text(colour = if (tf_dark()) "#eee8d5" else "#002b36", face = "bold"),
      panel.grid.major = ggplot2::element_line(colour = grid),
      plot.background = ggplot2::element_rect(fill = "transparent", colour = NA),
      panel.background = ggplot2::element_rect(fill = "transparent", colour = NA),
      legend.background = ggplot2::element_rect(fill = "transparent", colour = NA),
      legend.key = ggplot2::element_rect(fill = "transparent", colour = NA))
}
tf_ink <- function() if (tf_dark()) "#eee8d5" else "#073642"

plot_time_to_blood <- function(r) {
  x <- r[r$units > 0 & !is.na(r$notified_to_transfusion_min), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  ggplot2::ggplot(x, ggplot2::aes(notified_to_transfusion_min)) +
    ggplot2::geom_histogram(binwidth = 5, boundary = 0, fill = TF_TEAL, colour = NA, alpha = 0.9) +
    ggplot2::geom_vline(xintercept = stats::median(x$notified_to_transfusion_min), linetype = "dashed", colour = tf_ink()) +
    ggplot2::labs(title = "Unit notified to first blood product", subtitle = "Dashed line: median. eMedications.01 - eTimes.03",
                  x = "Minutes", y = "Patients") + tf_theme()
}

plot_scene_time <- function(r) {
  x <- r[r$units > 0 & !is.na(r$scene_min), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  ggplot2::ggplot(x, ggplot2::aes(scene_min)) +
    ggplot2::geom_histogram(binwidth = 5, boundary = 0, fill = TF_BLUE, colour = NA, alpha = 0.9) +
    ggplot2::labs(title = "On-scene time", subtitle = "eTimes.09 - eTimes.06 (SEMSTAR core 4)", x = "Minutes", y = "Patients") + tf_theme()
}

plot_monthly <- function(r) {
  x <- r[r$units > 0, , drop = FALSE]
  if (!nrow(x)) return(NULL)
  day <- if ("incident_date" %in% names(x)) x$incident_date else as.Date(x$unit_notified_at)      # local date of the patient
  x$month <- as.Date(format(day, "%Y-%m-01"))
  agg <- stats::aggregate(units ~ month + agency_name, data = x, FUN = length)
  ggplot2::ggplot(agg, ggplot2::aes(month, units, fill = agency_name)) + ggplot2::geom_col() +
    ggplot2::scale_fill_manual(values = tf_palette(length(unique(agg$agency_name)))) +
    ggplot2::scale_x_date(date_labels = "%b %Y") +
    ggplot2::labs(title = "Patients transfused each month", x = NULL, y = "Patients", fill = "Transporting agency") + tf_theme() +
    ggplot2::theme(legend.position = "bottom")
}

plot_shock_index <- function(r) {
  x <- r[r$units > 0, , drop = FALSE]
  if (!nrow(x)) return(NULL)
  stages <- c(initial_si = "Initial", pre_si = "Just before blood", post_si = "First set after blood", final_si = "Hospital hand-off")
  long <- do.call(rbind, lapply(names(stages), function(k) data.frame(stage = rep(stages[[k]], nrow(x)), si = x[[k]])))
  long <- long[!is.na(long$si), , drop = FALSE]
  if (is.null(long) || !nrow(long)) return(NULL)
  long$stage <- factor(long$stage, levels = unname(stages))
  ggplot2::ggplot(long, ggplot2::aes(stage, si)) +
    ggplot2::geom_boxplot(fill = "#2aa19855", colour = TF_TEAL, outlier.alpha = 0.6) +
    ggplot2::geom_hline(yintercept = 1, linetype = "dashed", colour = TF_RED) +
    ggplot2::labs(title = "Shock Index before and after blood", subtitle = "Heart rate / systolic pressure (eVitals.10 / eVitals.06). Dashed line: 1.0",
                  x = NULL, y = "Shock Index") + tf_theme()
}

bar_counts <- function(values, title, subtitle = NULL, fill = TF_TEAL) {
  values <- values[!is.na(values)]
  if (!length(values)) return(NULL)
  tab <- as.data.frame(table(value = values), stringsAsFactors = FALSE)
  tab$value <- stats::reorder(tab$value, tab$Freq)
  ggplot2::ggplot(tab, ggplot2::aes(Freq, value)) + ggplot2::geom_col(fill = fill) +
    ggplot2::geom_text(ggplot2::aes(label = Freq), hjust = -0.3, size = 4, colour = tf_ink()) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.12))) +
    ggplot2::labs(title = title, subtitle = subtitle, x = "Count", y = NULL) + tf_theme()
}
plot_products <- function(d) bar_counts(d$transfusions$product, "Blood product units given", "eMedications.03 (SEMSTAR core 52-58)")
plot_causes <- function(r) bar_counts(r$bleeding_cause[r$units > 0], "Cause of bleeding", "SEMSTAR core 9-20", TF_BLUE)
plot_ed_disposition <- function(d) bar_counts(d$encounters$ed_disposition, "ED disposition", "ED Discharge Disposition (SEMSTAR core 73-79)", TF_BLUE)

plot_survival <- function(d) {
  e <- d$encounters
  if (!nrow(e)) return(NULL)
  points <- c(alive_at_arrival = "Arrival", alive_6h = "6 hours", alive_12h = "12 hours", alive_72h = "72 hours", alive_30d = "30 days")
  rows <- do.call(rbind, lapply(names(points), function(k) {
    known <- sum(e[[k]] %in% c("yes", "no"))
    data.frame(point = points[[k]], pct = if (known) 100 * sum(e[[k]] == "yes", na.rm = TRUE) / known else NA_real_, known = known)
  }))
  rows <- rows[!is.na(rows$pct), , drop = FALSE]
  if (!nrow(rows)) return(NULL)
  rows$point <- factor(rows$point, levels = unname(points))
  ggplot2::ggplot(rows, ggplot2::aes(point, pct)) + ggplot2::geom_col(fill = TF_TEAL) +
    ggplot2::geom_text(ggplot2::aes(label = sprintf("%.0f%%\n(n = %d)", pct, known)), vjust = -0.2, size = 3.4, lineheight = 0.95, colour = tf_ink()) +
    ggplot2::scale_y_continuous(limits = c(0, 132), breaks = seq(0, 100, 25)) +
    ggplot2::labs(title = "Alive after hospital arrival", subtitle = "Share of patients with a known status (SEMSTAR core 67-71)", x = NULL, y = "Percent alive") + tf_theme()
}

#' Registry table for display: one row per EMS response, no identifiers.
registry_table <- function(r) {
  if (!nrow(r)) return(data.frame())
  data.frame(
    `Registry #` = patient_label(r), `First unit notified (local time)` = local_time(r$unit_notified_at, if ("zone" %in% names(r)) r$zone else "America/New_York"), `Transporting agency` = r$agency_name,
    PCRs = if ("pcr_count" %in% names(r)) r$pcr_count else 1L, Age = r$age, Sex = r$sex,
    `Cause of bleeding` = r$bleeding_cause, Units = r$units, `Scene min` = round(r$scene_min), `Notified to blood min` = round(r$notified_to_transfusion_min),
    `Initial SI` = round(r$initial_si, 2), `Hand-off SI` = round(r$final_si, 2), check.names = FALSE, stringsAsFactors = FALSE)
}
