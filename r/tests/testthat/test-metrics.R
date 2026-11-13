t0 <- as.POSIXct("2026-03-01 10:00:00", tz = "UTC")
at <- function(min) t0 + min * 60

fixture <- function() {
  responses <- data.frame(id = c("a", "b", "c"), agency_id = c("x", "x", "y"), agency_name = c("X", "X", "Y"),
    bleeding_cause = c("MVC victim", "GI bleed", "MVC victim"), stringsAsFactors = FALSE)
  responses$unit_notified_at <- c(at(0), at(0), at(0))
  responses$arrived_scene_at <- c(at(10), at(8), at(6))
  responses$left_scene_at <- c(at(30), at(20), at(26))
  responses$arrived_destination_at <- c(at(60), at(50), at(40))
  transfusions <- data.frame(response_id = c("a", "a", "b"), product = c("Whole blood", "Whole blood", "Plasma"), stringsAsFactors = FALSE)
  transfusions$started_at <- c(at(20), at(31), at(15))
  transfusions$stopped_at <- c(at(30), at(41), at(25))
  vitals <- data.frame(response_id = c("a", "a", "b"), heart_rate = c(120, 100, 110), sbp = c(80, 100, 110))
  vitals$taken_at <- c(at(12), at(40), at(10))
  encounters <- data.frame(id = c("e1", "e2"), response_id = c("a", "b"), alive_at_arrival = c("yes", "yes"), alive_6h = c("yes", "no"),
    alive_12h = c("yes", "no"), alive_72h = c("yes", "no"), alive_30d = c("yes", "no"), death_from_hemorrhage = c(NA, "yes"),
    transfusion_reaction_24h = c("no", "no"), ed_disposition = c("Operating Room (Hybrid OR)", "Intensive Care Unit (ICU)"), stringsAsFactors = FALSE)
  encounters$ed_arrival_at <- c(at(60), at(50))
  encounters$hospital_discharge_at <- c(at(60) + 4 * 86400, at(50) + 86400)
  list(responses = responses, transfusions = transfusions, vitals = vitals,
    procedures = data.frame(response_id = character(0)), medications = data.frame(response_id = "a", medication = "Tranexamic Acid (TXA)", stringsAsFactors = FALSE),
    arrests = data.frame(response_id = "b", cardiac_arrest = "Yes, Prior to Any EMS Arrival", stringsAsFactors = FALSE),
    encounters = encounters, reactions = data.frame(encounter_id = character(0)), agencies = data.frame(id = c("x", "y"), name = c("X", "Y")))
}
value <- function(m, metric) m$Value[m$Metric == metric]

test_that("core metrics are computed from the fixed test set", {
  d <- fixture()
  r <- prepare_responses(d)
  expect_equal(r$units, c(2, 1, 0))
  expect_equal(r$notified_to_transfusion_min, c(20, 15, NA))
  m <- core_metrics(d, r)
  expect_equal(value(m, "Patients transfused before hospital arrival"), "2")
  expect_equal(value(m, "Blood product units transfused"), "3")
  expect_equal(value(m, "Whole blood"), "2 of 3 (67%)")
  expect_match(value(m, "On-scene time"), "^16 min")                       # median of 20 and 12
  expect_match(value(m, "Unit notified to first blood product"), "^18 min")  # median of 20 and 15 is 17.5, shown as 18
  expect_match(value(m, "Initial Shock Index"), "^1.25")                  # median of 1.5 and 1.0
  expect_equal(value(m, "Initial Shock Index of 1.0 or more"), "2 of 2 (100%)")
  expect_equal(value(m, "Vital signs recorded before and after blood"), "1 of 2 (50%)")
  expect_equal(value(m, "MVC victim"), "1 of 2 (50%)")                    # the untransfused MVC response is not counted
  expect_equal(value(m, "Cardiac arrest documented"), "1 of 2 (50%)")
  expect_equal(value(m, "TXA given"), "1 of 2 (50%)")
  expect_equal(value(m, "Alive at 30 days"), "1 of 2 (50%)")
  expect_equal(value(m, "Death attributed to hemorrhage"), "1 of 1 (100%)")
  expect_match(value(m, "Hospital length of stay"), "^2.5 days")
})

test_that("filter_data keeps one agency and its child records", {
  f <- filter_data(fixture(), agency = "y")
  expect_equal(f$responses$id, "c")
  expect_equal(nrow(f$transfusions), 0)
  expect_equal(nrow(f$encounters), 0)
  expect_equal(value(core_metrics(f), "Patients transfused before hospital arrival"), "0")
})

test_that("a user with no EMS records still gets metrics and no chart errors", {
  d <- fixture()
  empty <- filter_data(d, agency = "none")
  empty$encounters <- d$encounters            # a hospital-only user: follow-up records, no EMS responses
  r <- prepare_responses(empty)
  expect_equal(nrow(r), 0)
  m <- core_metrics(empty, r)
  expect_equal(value(m, "Patients transfused before hospital arrival"), "0")
  expect_equal(value(m, "On-scene time"), "no data")
  expect_equal(value(m, "Alive at 30 days"), "1 of 2 (50%)")
  expect_null(plot_shock_index(r))
  expect_null(plot_time_to_blood(r))
  expect_null(plot_monthly(r))
  expect_null(plot_causes(r))
  expect_s3_class(plot_survival(empty), "ggplot")
  expect_equal(nrow(registry_table(r)), 0)
})
