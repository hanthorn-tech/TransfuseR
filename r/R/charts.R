# Charts shared by the dashboard and the report. Each takes prepared data and returns a ggplot,
# or NULL when there is nothing to draw.

tf_theme <- function() ggplot2::theme_minimal(base_size = 13) + ggplot2::theme(panel.grid.minor = ggplot2::element_blank(), plot.title.position = "plot")
TF_RED <- "#9b1c2e"

plot_time_to_blood <- function(r) {
  x <- r[r$units > 0 & !is.na(r$notified_to_transfusion_min), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  ggplot2::ggplot(x, ggplot2::aes(notified_to_transfusion_min)) +
    ggplot2::geom_histogram(binwidth = 5, boundary = 0, fill = TF_RED, colour = "white") +
    ggplot2::geom_vline(xintercept = stats::median(x$notified_to_transfusion_min), linetype = "dashed") +
    ggplot2::labs(title = "Unit notified to first blood product", subtitle = "Dashed line: median. eMedications.01 - eTimes.03",
                  x = "Minutes", y = "Patients") + tf_theme()
}

plot_scene_time <- function(r) {
  x <- r[r$units > 0 & !is.na(r$scene_min), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  ggplot2::ggplot(x, ggplot2::aes(scene_min)) +
    ggplot2::geom_histogram(binwidth = 5, boundary = 0, fill = "#5d6b7a", colour = "white") +
    ggplot2::labs(title = "On-scene time", subtitle = "eTimes.09 - eTimes.06 (SEMSTAR core 4)", x = "Minutes", y = "Patients") + tf_theme()
}

plot_monthly <- function(r) {
  x <- r[r$units > 0, , drop = FALSE]
  if (!nrow(x)) return(NULL)
  x$month <- as.Date(format(x$unit_notified_at, "%Y-%m-01"))
  agg <- stats::aggregate(units ~ month + agency_name, data = x, FUN = length)
  ggplot2::ggplot(agg, ggplot2::aes(month, units, fill = agency_name)) + ggplot2::geom_col() +
    ggplot2::scale_x_date(date_labels = "%b %Y") +
    ggplot2::labs(title = "Patients transfused each month", x = NULL, y = "Patients", fill = "Agency") + tf_theme() +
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
    ggplot2::geom_boxplot(fill = "#f3d9dd", colour = TF_RED, outlier.alpha = 0.5) +
    ggplot2::geom_hline(yintercept = 1, linetype = "dashed") +
    ggplot2::labs(title = "Shock Index before and after blood", subtitle = "Heart rate / systolic pressure (eVitals.10 / eVitals.06). Dashed line: 1.0",
                  x = NULL, y = "Shock Index") + tf_theme()
}

bar_counts <- function(values, title, subtitle = NULL, fill = TF_RED) {
  values <- values[!is.na(values)]
  if (!length(values)) return(NULL)
  tab <- as.data.frame(table(value = values), stringsAsFactors = FALSE)
  tab$value <- stats::reorder(tab$value, tab$Freq)
  ggplot2::ggplot(tab, ggplot2::aes(Freq, value)) + ggplot2::geom_col(fill = fill) +
    ggplot2::geom_text(ggplot2::aes(label = Freq), hjust = -0.3, size = 4) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.12))) +
    ggplot2::labs(title = title, subtitle = subtitle, x = "Count", y = NULL) + tf_theme()
}
plot_products <- function(d) bar_counts(d$transfusions$product, "Blood product units given", "eMedications.03 (SEMSTAR core 52-58)")
plot_causes <- function(r) bar_counts(r$bleeding_cause[r$units > 0], "Cause of bleeding", "SEMSTAR core 9-20", "#5d6b7a")
plot_ed_disposition <- function(d) bar_counts(d$encounters$ed_disposition, "ED disposition", "ED Discharge Disposition (SEMSTAR core 73-79)", "#5d6b7a")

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
  ggplot2::ggplot(rows, ggplot2::aes(point, pct)) + ggplot2::geom_col(fill = TF_RED) +
    ggplot2::geom_text(ggplot2::aes(label = sprintf("%.0f%%\n(n = %d)", pct, known)), vjust = -0.2, size = 4) +
    ggplot2::scale_y_continuous(limits = c(0, 118), breaks = seq(0, 100, 25)) +
    ggplot2::labs(title = "Alive after hospital arrival", subtitle = "Share of patients with a known status (SEMSTAR core 67-71)", x = NULL, y = "Percent alive") + tf_theme()
}

#' Registry table for display: one row per EMS response, no identifiers.
registry_table <- function(r) {
  if (!nrow(r)) return(data.frame())
  data.frame(
    `Unit notified (UTC)` = format(r$unit_notified_at, "%Y-%m-%d %H:%M"), Agency = r$agency_name, Age = r$age, Sex = r$sex,
    `Cause of bleeding` = r$bleeding_cause, Units = r$units, `Scene min` = round(r$scene_min), `Notified to blood min` = round(r$notified_to_transfusion_min),
    `Initial SI` = round(r$initial_si, 2), `Hand-off SI` = round(r$final_si, 2), check.names = FALSE, stringsAsFactors = FALSE)
}
