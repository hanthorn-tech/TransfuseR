# The charts of the dashboard as ggplot objects, so the same charts can be printed in the reports.
# Each takes the per-patient table from case_table() and returns a ggplot, or NULL when there is nothing to draw.
# The dashboard turns most of them into interactive charts; the few it draws natively in plotly (box plots, pies and
# the map) have a printed twin here.

AGENCY_COLOURS <- c("#2aa198", "#268bd2", "#b58900", "#6c71c4", "#cb4b16", "#859900", "#d33682", "#93a1a1")
COHORT_COLOURS <- stats::setNames(c("#d9534f", "#f0ad4e", "#22b14c", "#8a8f93"), unname(COHORTS))
RED <- "#d9534f"; TEAL <- "#2aa198"; BLUE <- "#268bd2"; GREEN <- "#22b14c"; ORANGE <- "#f0ad4e"

agency_colours <- function(df) { a <- sort(unique(df$Agency)); stats::setNames(AGENCY_COLOURS[(seq_along(a) - 1) %% length(AGENCY_COLOURS) + 1], a) }
chart_median <- function(x) { x <- x[!is.na(x)]; if (length(x)) round(stats::median(x), 1) else NA_real_ }
chart_by_agency <- function(df, fun) do.call(rbind, lapply(split(df, df$Agency), fun))
#' Long agency names on a category axis, wrapped.
wrap_labels <- function(width = 18) function(x) vapply(x, function(v) paste(strwrap(v, width), collapse = "\n"), character(1))

# -------------------------------------------------------- executive summary
chart_timelines <- function(df) {
  long <- rbind(data.frame(Interval = "Scene to Blood", Minutes = df$TimeToBlood), data.frame(Interval = "PSAP to Blood", Minutes = df$TimePSAPToBlood))
  long <- long[!is.na(long$Minutes), , drop = FALSE]
  if (!nrow(long)) return(NULL)
  ggplot2::ggplot(long, ggplot2::aes(Interval, Minutes, colour = Interval, fill = Interval)) +
    ggplot2::geom_boxplot(alpha = 0.25, outlier.shape = NA, width = 0.5) + ggplot2::geom_jitter(width = 0.12, height = 0, alpha = 0.7, size = 1.4) +
    ggplot2::scale_colour_manual(values = c("PSAP to Blood" = RED, "Scene to Blood" = TEAL)) + ggplot2::scale_fill_manual(values = c("PSAP to Blood" = RED, "Scene to Blood" = TEAL)) +
    tf_theme() + ggplot2::theme(legend.position = "none") + ggplot2::labs(x = NULL, y = "Minutes")
}
chart_agency_timelines <- function(df) {
  stats <- chart_by_agency(df, function(x) data.frame(Agency = x$Agency[1], Interval = c("Scene to Blood", "PSAP to Blood"),
    Minutes = c(chart_median(x$TimeToBlood), chart_median(x$TimePSAPToBlood))))
  stats <- stats[!is.na(stats$Minutes), , drop = FALSE]
  if (!nrow(stats)) return(NULL)
  ggplot2::ggplot(stats, ggplot2::aes(Agency, Minutes, fill = Interval)) + ggplot2::geom_col(position = ggplot2::position_dodge(width = 0.8), width = 0.75, alpha = 0.9) +
    ggplot2::geom_text(ggplot2::aes(label = Minutes), position = ggplot2::position_dodge(width = 0.8), vjust = -0.4, size = 3, colour = tf_ink()) +
    ggplot2::scale_fill_manual(values = c("Scene to Blood" = TEAL, "PSAP to Blood" = RED)) + ggplot2::scale_x_discrete(labels = wrap_labels()) +
    ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = c(0, 0.14))) +
    tf_theme() + ggplot2::theme(legend.position = "bottom") + ggplot2::labs(x = NULL, y = "Median Minutes", fill = NULL)
}
chart_product_types <- function(df) {
  sums <- chart_by_agency(df, function(x) data.frame(Agency = x$Agency[1], Product = c("PRBC", "Plasma", "Platelets", "Whole Blood"),
    Units = c(sum(x$PRBC_Count), sum(x$Plasma_Count), sum(x$Platelet_Count), sum(x$WB_Count))))
  sums <- sums[sums$Units > 0, , drop = FALSE]
  if (!nrow(sums)) return(NULL)
  ggplot2::ggplot(sums, ggplot2::aes(Product, Units, fill = Agency)) + ggplot2::geom_col(position = "dodge", alpha = 0.9) +
    ggplot2::scale_fill_manual(values = agency_colours(df)) + tf_theme() + ggplot2::labs(x = "Blood Product Type", y = "Total Units Administered", fill = "Agency")
}
chart_wbeu <- function(df) {
  w <- chart_by_agency(df, function(x) data.frame(Agency = x$Agency[1], TotalWBEU = round(sum(x$WBEU), 1), Count = nrow(x)))
  ggplot2::ggplot(w, ggplot2::aes(Agency, TotalWBEU, fill = Agency,
      text = paste0("Agency: ", Agency, "<br>Total WBEU Administered: ", TotalWBEU, " Units<br>Total Transfused Patients: ", Count))) +
    ggplot2::geom_col(alpha = 0.85, width = 0.4) + ggplot2::scale_fill_manual(values = agency_colours(df)) + tf_theme() +
    ggplot2::labs(x = NULL, y = "Total Transfused Volume (WBEU)")
}
chart_co_therapies <- function(df) {
  co <- chart_by_agency(df, function(x) data.frame(Agency = x$Agency[1], Therapy = c("Tranexamic Acid (TXA)", "Intravenous Calcium"),
    Percent = round(100 * c(mean(x$TXA_Given), mean(x$Calcium_Given)), 1)))
  ggplot2::ggplot(co, ggplot2::aes(Agency, Percent, fill = Therapy)) + ggplot2::geom_col(position = "dodge", alpha = 0.85) +
    ggplot2::scale_fill_manual(values = c("Tranexamic Acid (TXA)" = GREEN, "Intravenous Calcium" = TEAL)) + ggplot2::ylim(0, 100) + tf_theme() +
    ggplot2::labs(x = "EMS Agency", y = "Administration Rate (%)", fill = "Therapy")
}
#' Patient acuity: the Shock Index (heart rate / systolic pressure) of the first set of vital signs and of the set just before
#' blood, for each EMS agency. 1.0 or more (dashed line) is the SEMSTAR threshold. Patients without a usable value are counted.
chart_si_acuity <- function(df) {
  if (!nrow(df)) return(NULL)
  long <- rbind(data.frame(Agency = df$Agency, Stage = "First set", SI = df$InitialSI, stringsAsFactors = FALSE),
                data.frame(Agency = df$Agency, Stage = "Just before blood", SI = df$ShockIndex, stringsAsFactors = FALSE))
  none <- sum(is.na(df$ShockIndex)); long <- long[!is.na(long$SI) & is.finite(long$SI), , drop = FALSE]
  if (!nrow(long)) return(NULL)
  long$Stage <- factor(long$Stage, levels = c("First set", "Just before blood"))
  ggplot2::ggplot(long, ggplot2::aes(Agency, SI, fill = Stage)) +
    ggplot2::geom_boxplot(alpha = 0.55, outlier.alpha = 0.6, position = ggplot2::position_dodge(width = 0.8)) +
    ggplot2::geom_hline(yintercept = 1, linetype = "dashed", colour = TF_RED) +
    ggplot2::scale_fill_manual(values = c("First set" = TF_BLUE, "Just before blood" = TF_TEAL)) + tf_theme() +
    ggplot2::labs(subtitle = sprintf("Heart rate / systolic pressure. Dashed line: 1.0. %d of %d patients have no Shock Index before blood.", none, nrow(df)),
                  x = "EMS Agency", y = "Shock Index", fill = NULL)
}

# ------------------------------------------------------- clinical and shock
chart_physiological_space <- function(df) {
  c2 <- data.frame(x = c(70, 70, 90, 90, 160), y = c(70, 108, 108, 160, 160))
  c3 <- data.frame(x = c(70, 70, 160, 170, 170), y = c(40, 70, 160, 160, 40))
  pts <- df[!is.na(df$SBP) & !is.na(df$HR), , drop = FALSE]
  ggplot2::ggplot() +
    ggplot2::annotate("rect", xmin = 40, xmax = 70, ymin = 40, ymax = 160, fill = RED, alpha = 0.14) +
    ggplot2::annotate("rect", xmin = 70, xmax = 90, ymin = 108, ymax = 160, fill = RED, alpha = 0.14) +
    ggplot2::geom_polygon(data = c2, ggplot2::aes(x, y), fill = ORANGE, alpha = 0.14) + ggplot2::geom_polygon(data = c3, ggplot2::aes(x, y), fill = GREEN, alpha = 0.14) +
    ggplot2::geom_vline(xintercept = c(70, 90), linetype = "dashed", colour = RED, alpha = 0.5) + ggplot2::geom_hline(yintercept = 108, linetype = "dashed", colour = RED, alpha = 0.5) +
    ggplot2::geom_abline(intercept = 0, slope = 1, linetype = "dotted", colour = ORANGE, linewidth = 0.7) +
    ggplot2::annotate("text", x = 55, y = 150, label = "Cohort 1: Severe HCC", colour = RED, fontface = "bold", size = 3.5) +
    ggplot2::annotate("text", x = 112, y = 145, label = "Cohort 2: At Risk (SI >= 1.0)", colour = ORANGE, fontface = "bold", size = 3.5) +
    ggplot2::annotate("text", x = 135, y = 60, label = "Cohort 3: Low Risk (SI < 1.0)", colour = GREEN, fontface = "bold", size = 3.5) +
    ggplot2::geom_point(data = pts, ggplot2::aes(SBP, HR, colour = Cohort, text = paste0("Patient: ", PatientID, "<br>Agency: ", Agency, "<br>SBP: ", SBP, " mmHg<br>HR: ", HR,
      " bpm<br>Shock Index: ", ShockIndex, "<br>", Cohort)), size = 3.2, alpha = 0.9) +
    ggplot2::scale_colour_manual(values = COHORT_COLOURS) + ggplot2::xlim(40, 170) + ggplot2::ylim(40, 160) + tf_theme() +
    ggplot2::labs(x = "Pre-Transfusion Systolic BP (mmHg)", y = "Pre-Transfusion Heart Rate (bpm)", colour = "Cohort Status")
}
chart_cohorts <- function(df) {
  counts <- as.data.frame(table(Cohort = factor(df$Cohort, levels = unname(COHORTS))), responseName = "Count")
  counts <- counts[counts$Count > 0, , drop = FALSE]
  if (!nrow(counts)) return(NULL)
  ggplot2::ggplot(counts, ggplot2::aes(Cohort, Count, fill = Cohort, text = paste0(Cohort, "<br>", Count, " patients"))) + ggplot2::geom_col(alpha = 0.85) +
    ggplot2::scale_fill_manual(values = COHORT_COLOURS) + tf_theme() + ggplot2::labs(x = NULL, y = "Patients") + ggplot2::theme(axis.text.x = ggplot2::element_blank())
}
chart_vitals <- function(df) {
  part <- function(metric, timing, value) data.frame(Metric = metric, Timing = timing, Value = value)
  long <- rbind(part("Systolic BP", "Pre-Transfusion", df$SBP), part("Heart Rate", "Pre-Transfusion", df$HR), part("Mean Arterial Pressure", "Pre-Transfusion", df$MAP),
                part("Systolic BP", "Post-Transfusion", df$SBP_Post), part("Heart Rate", "Post-Transfusion", df$HR_Post), part("Mean Arterial Pressure", "Post-Transfusion", df$MAP_Post))
  long <- long[!is.na(long$Value), , drop = FALSE]
  if (!nrow(long)) return(NULL)
  long$Timing <- factor(long$Timing, levels = c("Pre-Transfusion", "Post-Transfusion"))
  ggplot2::ggplot(long, ggplot2::aes(Metric, Value, fill = Timing, colour = Timing)) + ggplot2::geom_boxplot(alpha = 0.3, position = ggplot2::position_dodge(width = 0.8), width = 0.7) +
    ggplot2::scale_fill_manual(values = c("Pre-Transfusion" = RED, "Post-Transfusion" = TEAL)) + ggplot2::scale_colour_manual(values = c("Pre-Transfusion" = RED, "Post-Transfusion" = TEAL)) +
    tf_theme() + ggplot2::theme(legend.position = "bottom") + ggplot2::labs(x = NULL, y = "Value (mmHg / bpm)", fill = NULL, colour = NULL)
}
chart_shock_index <- function(df) {
  long <- rbind(data.frame(Timing = "Pre-Transfusion", Value = df$ShockIndex), data.frame(Timing = "Post-Transfusion", Value = df$ShockIndex_Post))
  long <- long[!is.na(long$Value), , drop = FALSE]
  if (!nrow(long)) return(NULL)
  long$Timing <- factor(long$Timing, levels = c("Pre-Transfusion", "Post-Transfusion"))
  ggplot2::ggplot(long, ggplot2::aes(Timing, Value, fill = Timing, colour = Timing)) + ggplot2::geom_boxplot(alpha = 0.3, outlier.shape = NA, width = 0.5) +
    ggplot2::geom_jitter(width = 0.12, height = 0, alpha = 0.7, size = 1.4) + ggplot2::geom_hline(yintercept = 1, linetype = "dashed", colour = RED) +
    ggplot2::scale_fill_manual(values = c("Pre-Transfusion" = ORANGE, "Post-Transfusion" = GREEN)) + ggplot2::scale_colour_manual(values = c("Pre-Transfusion" = ORANGE, "Post-Transfusion" = GREEN)) +
    tf_theme() + ggplot2::theme(legend.position = "none") + ggplot2::labs(x = "Clinical Timing", y = "Shock Index (HR / SBP)")
}

# ------------------------------------------------- demographics and injury
#' A pie, or a ring when hole is TRUE, with the share of each slice written on it.
chart_pie <- function(values, colours = NULL, hole = FALSE) {
  values <- values[!is.na(values) & values != ""]
  if (!length(values)) return(NULL)
  counts <- as.data.frame(table(Group = values), responseName = "Count", stringsAsFactors = FALSE)
  counts <- counts[counts$Count > 0, , drop = FALSE]
  counts$Label <- sprintf("%s\n%d (%.0f%%)", counts$Group, counts$Count, 100 * counts$Count / sum(counts$Count))
  p <- ggplot2::ggplot(counts, ggplot2::aes(x = 2, y = Count, fill = Group)) + ggplot2::geom_col(width = 1, colour = if (tf_dark()) "#002b36" else "white") +
    ggplot2::geom_text(ggplot2::aes(x = 3.05, label = Label), position = ggplot2::position_stack(vjust = 0.5), size = 2.9, colour = tf_ink(), lineheight = 0.95) +
    ggplot2::coord_polar(theta = "y", clip = "off") + ggplot2::xlim(if (hole) 0.4 else 1.5, 3.4) + tf_theme() +
    ggplot2::theme(axis.text = ggplot2::element_blank(), axis.title = ggplot2::element_blank(), panel.grid = ggplot2::element_blank(),
                   panel.grid.major = ggplot2::element_blank(), legend.position = "none")
  if (is.null(colours)) p + ggplot2::scale_fill_manual(values = rep(c(TEAL, BLUE, RED, ORANGE, "#6c71c4", "#859900"), length.out = nrow(counts)))
  else p + ggplot2::scale_fill_manual(values = colours)
}
chart_etiology <- function(df) chart_pie(df$Etiology, c(Trauma = RED, Medical = BLUE), hole = TRUE)
chart_sex <- function(df) chart_pie(df$Gender)
chart_etiology_agency <- function(df) {
  counts <- as.data.frame(table(Agency = df$Agency, Etiology = df$Etiology), responseName = "Count")
  if (!nrow(counts)) return(NULL)
  ggplot2::ggplot(counts, ggplot2::aes(Agency, Count, fill = Etiology)) + ggplot2::geom_col(position = ggplot2::position_dodge(width = 0.8), width = 0.75, alpha = 0.9) +
    ggplot2::geom_text(ggplot2::aes(label = Count), position = ggplot2::position_dodge(width = 0.8), vjust = -0.4, size = 3, colour = tf_ink()) +
    ggplot2::scale_fill_manual(values = c(Medical = BLUE, Trauma = RED)) + ggplot2::scale_x_discrete(labels = wrap_labels()) +
    ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = c(0, 0.14))) + tf_theme() +
    ggplot2::theme(legend.position = "bottom") + ggplot2::labs(x = NULL, y = "Patients Transfused", fill = NULL)
}
chart_age <- function(df) {
  x <- df[!is.na(df$Age), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  ggplot2::ggplot(x, ggplot2::aes(Age, fill = Agency)) + ggplot2::geom_histogram(binwidth = 5, boundary = 0, alpha = 0.85, position = "stack") +
    ggplot2::scale_fill_manual(values = agency_colours(df)) + tf_theme() + ggplot2::labs(x = "Age (Years)", y = "Patients", fill = "Agency")
}
#' Horizontal bars of one column of the patient table, stacked by agency: race, cause of injury, primary impression.
chart_bar_by_agency <- function(df, column) {
  counts <- as.data.frame(table(Value = df[[column]], Agency = df$Agency), responseName = "Count")
  counts <- counts[counts$Count > 0, , drop = FALSE]
  if (!nrow(counts)) return(NULL)
  counts$Value <- stats::reorder(counts$Value, counts$Count, sum)
  ggplot2::ggplot(counts, ggplot2::aes(Count, Value, fill = Agency)) + ggplot2::geom_col(alpha = 0.85, position = "stack") + ggplot2::scale_fill_manual(values = agency_colours(df)) +
    tf_theme() + ggplot2::labs(x = "Patients", y = NULL, fill = "Agency")
}
chart_time_of_day <- function(df) {
  x <- df[!is.na(df$LocalHour), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  counts <- as.data.frame(table(Hour = factor(x$LocalHour, levels = 0:23), Agency = x$Agency), responseName = "Patients")
  counts$Label <- sprintf("%02d:00", as.integer(as.character(counts$Hour)))
  ggplot2::ggplot(counts, ggplot2::aes(Label, Patients, fill = Agency, text = paste0(Label, " to ", sub(":00", ":59", Label), "<br>", Agency, ": ", Patients))) +
    ggplot2::geom_col(alpha = 0.9) + ggplot2::scale_fill_manual(values = agency_colours(df)) + tf_theme() +
    ggplot2::labs(x = "Hour of the 911 call (local time, 24-hour clock)", y = "Patients", fill = "Agency") +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 90, vjust = 0.5))
}
chart_weekday <- function(df) {
  days <- c("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
  counts <- as.data.frame(table(Day = factor(df$Weekday, levels = days), Agency = df$Agency), responseName = "Patients")
  if (!nrow(counts)) return(NULL)
  ggplot2::ggplot(counts, ggplot2::aes(Day, Patients, fill = Agency)) + ggplot2::geom_col(alpha = 0.9) + ggplot2::scale_fill_manual(values = agency_colours(df)) + tf_theme() +
    ggplot2::labs(x = NULL, y = "Patients", fill = "Agency")
}

# ---------------------------------------------------------------------- map
#' One row per scene ZIP code that can be placed on a map: patients, average intervals, HCC rate and Shock Index change.
scene_zip_summary <- function(df) {
  x <- df[!is.na(df$Lat), , drop = FALSE]
  if (!nrow(x)) return(NULL)
  out <- do.call(rbind, lapply(split(x, x$SceneZIP), function(z) data.frame(SceneZIP = z$SceneZIP[1], City = z$City[1], County = z$County[1],
    Lat = z$Lat[1], Lon = z$Lon[1], Count = nrow(z), AvgTime = round(mean(z$TimeToBlood, na.rm = TRUE), 1), AvgPSAPTime = round(mean(z$TimePSAPToBlood, na.rm = TRUE), 1),
    HCC_Rate = round(100 * mean(z$Cohort == COHORTS[["hcc"]]), 1), AvgDeltaSI = round(mean(z$DeltaSI, na.rm = TRUE), 2), stringsAsFactors = FALSE)))
  rownames(out) <- NULL
  out
}
#' The printed twin of the dashboard's heat map: a bubble for each scene ZIP code at its centroid, sized by the number
#' of patients given blood (PHBT) there, on a street map (OpenStreetMap) when the map tiles can be
#' fetched, and on a plain background when they cannot.
chart_scene_map <- function(df) {
  zips <- scene_zip_summary(df)
  if (is.null(zips)) return(NULL)
  pad <- max(diff(range(zips$Lon)), diff(range(zips$Lat)), 0.1) * 0.2
  lon <- range(zips$Lon) + c(-pad, pad); lat <- range(zips$Lat) + c(-pad, pad * 1.6)
  base <- tryCatch(street_basemap(lon, lat), error = function(e) NULL)
  fill_scale <- ggplot2::scale_fill_gradient(low = "#fee08b", high = "#d73027", breaks = function(l) unique(round(pretty(l, 4))), guide = ggplot2::guide_colourbar(title = "PHBT patients"))
  label <- ggplot2::aes(label = ifelse(City == "", SceneZIP, paste0(City, " ", SceneZIP)))
  if (is.null(base)) {
    return(ggplot2::ggplot(zips, ggplot2::aes(Lon, Lat)) +
      ggplot2::geom_point(ggplot2::aes(size = Count, fill = Count), shape = 21, colour = tf_ink(), alpha = 0.85) +
      ggplot2::geom_text(label, size = 2.5, vjust = -1.6, colour = tf_ink(), check_overlap = TRUE) +
      ggplot2::scale_size_area(max_size = 11) + fill_scale +
      ggplot2::coord_quickmap(xlim = lon, ylim = lat) + tf_theme() +
      ggplot2::labs(x = "Longitude", y = "Latitude", size = "PHBT patients", fill = "PHBT patients"))
  }
  m <- lonlat_to_mercator(zips$Lon, zips$Lat); zips$X <- m$x; zips$Y <- m$y
  view_x <- lonlat_to_mercator(lon, lat)$x; view_y <- lonlat_to_mercator(lon, lat)$y
  ggplot2::ggplot(zips, ggplot2::aes(X, Y)) +
    ggplot2::annotation_raster(base$raster, xmin = base$xmin, xmax = base$xmax, ymin = base$ymin, ymax = base$ymax, interpolate = TRUE) +
    ggplot2::geom_point(ggplot2::aes(size = Count, fill = Count), shape = 21, colour = "#073642", alpha = 0.85) +
    ggplot2::geom_text(ggplot2::aes(label = ifelse(City == "", SceneZIP, paste0(City, " ", SceneZIP))), size = 2.5, vjust = -1.6, colour = "#073642", check_overlap = TRUE) +
    ggplot2::scale_size_area(max_size = 11, guide = "none") + fill_scale +
    ggplot2::coord_fixed(xlim = pmax(pmin(view_x, base$xmax), base$xmin), ylim = pmax(pmin(view_y, base$ymax), base$ymin), expand = FALSE) + tf_theme() +
    ggplot2::theme(axis.text = ggplot2::element_blank(), axis.ticks = ggplot2::element_blank(), axis.title = ggplot2::element_blank(), panel.grid = ggplot2::element_blank()) +
    ggplot2::labs(size = "PHBT patients", fill = "PHBT patients", caption = "Map data (c) OpenStreetMap contributors")
}
#' The table that goes with the map.
scene_zip_table <- function(df) {
  zips <- scene_zip_summary(df)
  if (is.null(zips)) return(NULL)
  zips <- zips[order(-zips$Count, zips$SceneZIP), , drop = FALSE]
  na_text <- function(v, fmt = "%s") ifelse(is.na(v), "", sprintf(fmt, v))
  data.frame(`Scene ZIP` = zips$SceneZIP, City = zips$City, County = zips$County, Patients = zips$Count, `Scene to blood, min` = na_text(zips$AvgTime),
             `911 to blood, min` = na_text(zips$AvgPSAPTime), HCC = sprintf("%.0f%%", zips$HCC_Rate),
             check.names = FALSE, stringsAsFactors = FALSE)
}

# ---------------------------------------------------------- report sections
# The chart sections of the full stakeholder report. They follow the tabs of the dashboard.
REPORT_SECTIONS <- c(executive = "Executive summary charts", clinical = "Clinical and shock analysis", demographics = "Demographics and injury profile",
                     map = "Scene locations", outcomes = "Hospital outcome charts")

#' The charts of one section: a list of list(title, plot, height in inches, note). `df` is the per-patient table and
#' `d` the underlying data of the report.
report_charts <- function(section, df, d) {
  item <- function(title, plot, height = 2.55, note = NULL) list(title = title, plot = plot, height = height, note = note)
  below <- function(plot, ...) if (is.null(plot)) NULL else plot + ggplot2::theme(legend.position = "bottom", legend.direction = "vertical", ...)
  rows <- function(column) max(2.55, min(8, 0.9 + 0.17 * length(unique(df[[column]]))))   # a taller chart for a long list of bars
  if (section != "outcomes" && !nrow(df)) return(list())
  switch(section,
    executive = list(
      item("Transfusion timelines", chart_timelines(df), note = "Minutes from the 911 call and from scene arrival to the first blood product. Each dot is one patient."),
      item("Agency timelines", chart_agency_timelines(df), note = "Median minutes by EMS agency."),
      item("Product volumes", chart_product_types(df), note = "Blood product units given, by agency."),
      item("Resuscitation intensity (WBEU)", chart_wbeu(df) + ggplot2::theme(legend.position = "none"),
           note = "1 Whole Blood Equivalent Unit = 1 unit of whole blood, or 1 unit of packed red cells plus 1 unit of plasma."),
      item("Resuscitation co-therapies", chart_co_therapies(df), note = "Share of patients who were given tranexamic acid and calcium."),
      item("Patient acuity (Shock Index)", chart_si_acuity(df), note = "Shock Index of the first set and of the set just before blood.")),
    clinical = list(
      item("Heart rate vs. systolic blood pressure", below(chart_physiological_space(df)), 5.4,
           "Vital signs just before the first blood product, in the SEMSTAR clinical zones. Red: Cohort 1, hemorrhagic circulatory collapse. Orange: Cohort 2, at risk (Shock Index of 1.0 or more). Green: Cohort 3, low risk."),
      item("Patient severity stratification", { p <- chart_cohorts(df); if (is.null(p)) NULL else p + ggplot2::theme(legend.position = "right") + ggplot2::labs(fill = NULL) }, 2.8),
      item("Vital signs before and after blood", chart_vitals(df), 3, "Systolic blood pressure (mmHg), heart rate (bpm) and mean arterial pressure before and after the first blood product."),
      item("Shock Index before and after blood", chart_shock_index(df), 2.8, "Shock Index = heart rate / systolic blood pressure. Below the dashed line (1.0) is safe hemodynamics.")),
    demographics = list(
      item("Clinical etiology: trauma vs. medical", chart_etiology(df), 2.6),
      item("Trauma vs. medical by EMS agency", chart_etiology_agency(df)),
      item("Age distribution", chart_age(df)),
      item("Sex", chart_sex(df), 2.6),
      item("Race and ethnicity", chart_bar_by_agency(df, "Race"), rows("Race"), "NEMSIS race categories (ePatient.14)."),
      item("Time of day", chart_time_of_day(df), 3, "Hour of the 911 call in the local time of the transporting agency, 24-hour clock."),
      item("Day of week", chart_weekday(df), note = "Local date."),
      item("External cause of injury", chart_bar_by_agency(df, "InjuryCause"), rows("InjuryCause")),
      item("Primary clinical impression", chart_bar_by_agency(df, "PrimarySymptom"), rows("PrimarySymptom"), "eSituation.11")),
    map = list(item("Scene locations by ZIP code", chart_scene_map(df), 4.6,
      "Scene ZIP codes (eScene.19), sized and coloured by the patients given blood (PHBT) from each. Map data (c) OpenStreetMap contributors.")),
    outcomes = list(
      item("Survival after hospital arrival", if (nrow(d$encounters)) plot_survival(d) else NULL, 2.9),
      item("ED disposition", if (nrow(d$encounters)) plot_ed_disposition(d) else NULL)),
    list())
}
