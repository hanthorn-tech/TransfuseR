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

test_that("linked PCRs are combined into one patient", {
  # Patient 1: a ground crew (g) gives blood, a flight (f) transports and is the master record. Patient 2: one PCR (s).
  responses <- data.frame(id = c("g", "f", "s"), case_id = c("p1", "p1", "p2"), is_master = c(FALSE, TRUE, TRUE),
    agency_id = c("ground", "air", "ground"), agency_name = c("Ground", "Air", "Ground"), age = c(40, NA, 61),
    bleeding_cause = c("MVC victim", NA, "GI bleed"), stringsAsFactors = FALSE)
  responses$unit_notified_at <- c(at(0), at(12), at(100))
  responses$arrived_scene_at <- c(at(8), at(25), at(108))
  responses$left_scene_at <- c(at(30), at(32), at(120))
  responses$arrived_destination_at <- c(as.POSIXct(NA, tz = "UTC"), at(50), at(140))
  transfusions <- data.frame(response_id = c("g", "f", "s"), product = c("Whole blood", "Plasma", "Whole blood"), stringsAsFactors = FALSE)
  transfusions$started_at <- c(at(15), at(36), at(112))
  transfusions$stopped_at <- c(at(25), at(46), at(122))
  vitals <- data.frame(response_id = c("g", "f"), heart_rate = c(130, 100), sbp = c(80, 100))
  vitals$taken_at <- c(at(10), at(48))
  encounters <- data.frame(id = "e1", case_id = "p1", alive_30d = "yes", stringsAsFactors = FALSE)
  d <- collapse_cases(list(responses = responses, transfusions = transfusions, vitals = vitals,
    procedures = data.frame(response_id = character(0)), medications = data.frame(response_id = character(0), medication = character(0)),
    arrests = data.frame(response_id = c("g", "f"), cardiac_arrest = c("Yes, After Any EMS Arrival", "Yes, After Any EMS Arrival"), stringsAsFactors = FALSE),
    encounters = encounters, reactions = data.frame(encounter_id = character(0)), agencies = data.frame(id = c("ground", "air"), name = c("Ground", "Air"))))

  expect_equal(nrow(d$responses), 2)
  p1 <- d$responses[d$responses$id == "p1", ]
  expect_equal(p1$agency_name, "Air")                      # the transporting agency owns the patient
  expect_equal(p1$pcr_count, 2)
  expect_equal(p1$age, 40)                                 # filled from the linked PCR when the master has none
  expect_equal(p1$unit_notified_at, at(0))                 # first unit notified
  expect_equal(p1$arrived_destination_at, at(50))          # the transporting unit's arrival
  expect_equal(sort(unique(d$transfusions$response_id)), c("p1", "p2"))
  expect_equal(d$encounters$response_id, "p1")

  r <- prepare_responses(d)
  one <- r[r$id == "p1", ]
  expect_equal(one$units, 2)                               # blood from both units
  expect_equal(one$notified_to_transfusion_min, 15)        # ground crew's blood, counted from the first notification
  expect_equal(c(one$initial_hr, one$final_hr), c(130, 100))  # one vital sign timeline across both PCRs
  m <- core_metrics(d, r)
  expect_equal(value(m, "Patients transfused before hospital arrival"), "2")
  expect_equal(value(m, "Blood product units transfused"), "3")
  expect_equal(value(m, "Patients with linked PCRs from more than one unit"), "1 of 2 (50%)")
  expect_equal(value(m, "Cardiac arrest documented"), "1 of 2 (50%)")   # documented on both PCRs, counted once
  expect_equal(nrow(filter_data(d, agency = "ground")$responses), 2)    # the ground agency keeps the flown patient
  expect_equal(nrow(filter_data(d, agency = "air")$responses), 1)
})
