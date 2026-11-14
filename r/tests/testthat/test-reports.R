test_that("report periods are calendar months, quarters and years", {
  m <- report_period("month", 2026, 2)
  expect_equal(c(m$from, m$to), as.Date(c("2026-02-01", "2026-02-28")))
  expect_equal(m$label, "February 2026")
  q <- report_period("quarter", 2026, 4)
  expect_equal(c(q$from, q$to), as.Date(c("2026-10-01", "2026-12-31")))
  y <- report_period("year", 2025)
  expect_equal(c(y$from, y$to), as.Date(c("2025-01-01", "2025-12-31")))
  expect_equal(y$title, "Annual report")
})

test_that("local time follows the record's own time zone", {
  t <- as.POSIXct("2026-07-04 03:30:00", tz = "UTC")
  expect_equal(local_time(c(t, t), c("America/New_York", "America/Chicago")), c("2026-07-03 23:30", "2026-07-03 22:30"))
  expect_equal(local_hour(t, "America/New_York"), 23L)
  expect_equal(local_date(t, "America/Chicago"), as.Date("2026-07-03"))          # the local date, not the UTC date
  winter <- as.POSIXct("2026-01-15 03:30:00", tz = "UTC")
  expect_equal(local_time(winter, "America/New_York"), "2026-01-14 22:30")       # standard time
})

test_that("inventory summary counts transfused units from the PCRs", {
  inv <- data.frame(product_category = c("whole_blood", "whole_blood", "prbc"), units_received = c(6, 4, 3), units_returned = c(1, 1, 0),
    units_expired = c(1, 0, 0), units_wasted = c(0, 1, 0), units_on_hand = c(3, 2, 1), month_start = as.Date(c("2026-01-01", "2026-02-01", "2026-02-01")))
  given <- data.frame(product_category = c("whole_blood", "whole_blood", "whole_blood", "plasma"))
  s <- inventory_summary(inv, given)
  wb <- s[s$Product == "Whole blood", ]
  expect_equal(c(wb$`On hand at start`, wb$Received, wb$Transfused, wb$Returned, wb$Expired, wb$Wasted), c(3, 10, 3, 2, 1, 1))   # on hand when the period started: the first month's count
  expect_equal(wb$Lost, "20%")                       # expired plus wasted, of units received
  expect_equal(s$Transfused[s$Product == "Plasma (liquid or fresh frozen)"], 1)   # given, though none was recorded as received
  expect_false("Freeze-dried plasma" %in% s$Product)
})

test_that("a custom period is whole months, from the first day to the last", {
  p <- report_period_range(2026, 3, 2026, 10)
  expect_equal(c(as.character(p$from), as.character(p$to)), c("2026-03-01", "2026-10-31"))
  expect_equal(p$label, "March to October 2026")
  expect_equal(report_period_range(2026, 11, 2027, 2)$label, "November 2026 to February 2027")
  expect_equal(report_period_range(2026, 2, 2026, 2)$label, "February 2026")
  expect_equal(as.character(report_period_range(2024, 2, 2024, 2)$to), "2024-02-29")
  expect_error(report_period_range(2026, 5, 2026, 4))
})

test_that("only agencies with a prehospital blood program are offered to the reports", {
  d <- list(agencies = data.frame(id = c("a", "b", "c"), name = c("Alpha", "Bravo", "Charlie"), state = c("GA", "GA", "AL"), is_phbt_program = c(TRUE, FALSE, NA), stringsAsFactors = FALSE),
            facilities = data.frame(id = character(), name = character()), encounters = data.frame(facility_id = character()), suppliers = data.frame(id = character(), name = character(), status = character()))
  expect_equal(unname(report_scopes(d, "agency")), "a")
  expect_equal(unname(report_scopes(d, "state")), "GA")        # Alabama has no PHBT agency
  expect_equal(phbt_agencies(d)$name, "Alpha")
})
