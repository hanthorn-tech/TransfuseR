# Program measures that are not SEMSTAR metrics (r/R/measures.R). Made-up data only.
mk <- function() {
  list(
    monthly = data.frame(id = c("m1", "m2", "m3"), agency_id = "a", agency_name = "Test EMS", report_year = 2026, report_month = c(3, 4, 5),
                         scene_responses = c(100, 200, NA), total_responses = c(150, 300, NA), transport_volume = c(80, NA, NA), patient_contact_volume = c(120, 240, NA),
                         stringsAsFactors = FALSE),
    inventory = data.frame(monthly_id = c("m1", "m1", "m2", "m3"), product_category = c("whole_blood", "prbc", "whole_blood", "whole_blood"), supplier_id = NA,
                           units_received = c(10, 2, 20, 8), units_returned = c(3, 2, 8, NA), units_expired = c(1, 0, NA, 0),
                           units_wasted = c(0, 1, 2, 0), stringsAsFactors = FALSE),
    responses = data.frame(id = c("r1", "r2", "r3", "r4"), agency_id = "a", agency_name = "Test EMS", case_id = c("c1", "c2", "c3", "c3"),
                           incident_date = as.Date(c("2026-03-05", "2026-03-20", "2026-04-02", "2026-04-02")), stringsAsFactors = FALSE),
    transfusions = data.frame(response_id = c("r1", "r2", "r2", "r3", "r4"), stringsAsFactors = FALSE))
}

test_that("units given and patients are counted from the PCRs by the agency's month", {
  x <- program_measures(mk())
  expect_equal(x$administered, c(3, 2, 0))
  expect_equal(x$patients, c(2, 1, 0))          # two PCRs of one patient are one patient
})

test_that("blood stewardship and % administered use units of every product", {
  x <- program_measures(mk())
  expect_equal(x$received, c(12, 20, 8))
  expect_equal(x$lost, c(2, 2, 0))                   # expired + wasted; a blank counts as none
  expect_equal(x$stewardship[1], 1 - 2 / 12)         # 1 - (expired + wasted) / received
  expect_equal(x$pct_administered[1], 3 / 12)
  expect_equal(x$stewardship[3], 1)                  # nothing lost: 100%, even though nothing was given or returned
})

test_that("units on hand or used in a later month are not a loss", {
  d <- mk(); d$inventory$units_expired <- 0; d$inventory$units_wasted <- 0
  x <- program_measures(d)
  expect_true(all(x$stewardship == 1))
  expect_equal(measure_totals(x)$stewardship, 1)
})

test_that("PHBT rates are per 1,000 and missing denominators give no rate, never zero", {
  x <- program_measures(mk())
  expect_equal(x$per_call[1], 1000 * 2 / 150)
  expect_equal(x$per_911[2], 1000 * 1 / 200)
  expect_equal(x$per_transport[1], 1000 * 2 / 80)
  expect_true(is.na(x$per_transport[2]))              # no transport volume entered for April
  expect_true(is.na(x$per_call[3]))
  expect_equal(x$per_contact[2], 1000 * 1 / 240)
})

test_that("the period totals leave out months that lack the figure", {
  t <- measure_totals(program_measures(mk()))
  one <- t[t$agency == "Test EMS", ]
  expect_equal(one$per_transport, 1000 * 2 / 80)        # only March has transports
  expect_equal(one$per_call, 1000 * 3 / 450)            # March and April
  expect_equal(one$stewardship, 1 - 4 / 40)              # 1 - (expired + wasted) / received over the three months
  expect_equal(one$pct_administered, 5 / 40)
})

test_that("a month without an inventory has no stewardship", {
  d <- mk(); d$inventory <- d$inventory[d$inventory$monthly_id != "m3", ]
  x <- program_measures(d)
  expect_true(is.na(x$stewardship[3])); expect_true(is.na(x$pct_administered[3]))
})

test_that("agency and month limits apply", {
  expect_equal(nrow(program_measures(mk(), agency_ids = "zzz")), 0)
  expect_equal(nrow(program_measures(mk(), from = as.Date("2026-04-15"))), 2)
  expect_equal(nrow(program_measures(mk(), to = as.Date("2026-03-31"))), 1)
})

test_that("the table shows percentages and dashes", {
  tb <- measure_table(measure_totals(program_measures(mk())))
  expect_true("Expired or wasted" %in% names(tb))
  # shiny/app.R renders this table with align = "lrrrrrrrrrrr": one letter per column. Change both together.
  expect_equal(ncol(tb), nchar("lrrrrrrrrrrr"))
  expect_true(all(c("Blood stewardship", "% administered", "PHBT per call", "PHBT per 911 call", "PHBT per transport", "PHBT per patient contact") %in% names(tb)))
  expect_match(tb[["% administered"]][1], "%$")
})
