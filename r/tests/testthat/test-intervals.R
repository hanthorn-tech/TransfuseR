t0 <- as.POSIXct("2026-03-01 10:00:00", tz = "UTC")
at <- function(min) t0 + min * 60

test_that("interval_minutes gives minutes and treats negative intervals as missing", {
  expect_equal(interval_minutes(at(0), at(17)), 17)
  expect_equal(interval_minutes(at(0), at(90.5)), 90.5)
  expect_true(is.na(interval_minutes(at(10), at(0))))
  expect_true(is.na(interval_minutes(NA, at(0))))
  expect_equal(interval_minutes(c(at(0), at(5)), c(at(8), at(5))), c(8, 0))
})

test_that("interval_days gives days", {
  expect_equal(interval_days(at(0), at(0) + 3.5 * 86400), 3.5)
  expect_true(is.na(interval_days(at(0) + 86400, at(0))))
})

test_that("shock_index is heart rate over systolic pressure", {
  expect_equal(shock_index(120, 80), 1.5)
  expect_equal(shock_index(c(90, 100), c(120, 100)), c(0.75, 1))
  expect_true(is.na(shock_index(120, 0)))
  expect_true(is.na(shock_index(120, NA)))
})

test_that("response_intervals derives every interval from the stored times", {
  r <- data.frame(id = c("a", "b"))
  r$unit_notified_at <- c(at(0), at(0))
  r$arrived_scene_at <- c(at(9), at(12))
  r$left_scene_at <- c(at(27), NA)
  r$arrived_destination_at <- c(at(55), at(70))
  r$first_transfusion_at <- c(at(21), NA)
  out <- response_intervals(r)
  expect_equal(out$response_min, c(9, 12))
  expect_equal(out$scene_min, c(18, NA))                 # SEMSTAR core 4
  expect_equal(out$transport_min, c(28, NA))
  expect_equal(out$prehospital_min, c(55, 70))
  expect_equal(out$notified_to_transfusion_min, c(21, NA))
  expect_equal(out$scene_to_transfusion_min, c(12, NA))
})

test_that("vital signs are placed around the first transfusion", {
  vitals <- data.frame(response_id = c("a", "a", "a", "a", "b"), heart_rate = c(130, 136, 118, 104, 90), sbp = c(80, 76, 96, 110, 120))
  vitals$taken_at <- c(at(13), at(19), at(30), at(55), at(15))
  first <- data.frame(response_id = "a")
  first$first_transfusion_at <- at(21)
  v <- vitals_around_transfusion(vitals, first)
  a <- v[v$response_id == "a", ]
  expect_equal(c(a$initial_hr, a$pre_hr, a$post_hr, a$final_hr), c(130, 136, 118, 104))
  expect_equal(a$initial_si, 130 / 80)
  expect_equal(a$pre_si, 136 / 76)
  expect_equal(a$post_si, 118 / 96)
  expect_equal(a$final_si, 104 / 110)
  expect_true(a$has_pre && a$has_post)
  b <- v[v$response_id == "b", ]                           # no transfusion: only initial and final are known
  expect_equal(b$initial_hr, 90)
  expect_true(is.na(b$pre_hr) && is.na(b$post_hr))
  expect_false(b$has_pre || b$has_post)
})
