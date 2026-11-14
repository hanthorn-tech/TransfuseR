# The cleaning helpers of the importers (r/import/clean.R). Plain functions: no database.
source(file.path("..", "..", "import", "clean.R"))

test_that("codes lose thousands separators and trailing .0, and blanks become NA", {
  expect_equal(tf_code(c("2,516,009", "9923001", " 3,708,041 ", "59.0", "E11.9", "", "NULL", NA)),
               c("2516009", "9923001", "3708041", "59", "E11.9", NA, NA, NA))
  expect_equal(tf_code("1,2"), "1,2")   # not a thousands separator
})

test_that("numbers and integers read thousands separators and reject fractions for integers", {
  expect_equal(tf_number(c("1,234.5", "7.0", "", "x")), c(1234.5, 7, NA, NA))
  expect_equal(tf_int(c("59", "59.5", "1,200", NA)), c(59L, NA, 1200L, NA))
})

test_that("times are read in the agency's time zone, in every format the export uses", {
  eastern <- tf_time(c("02/02/2024 19:11:59", "2026-06-04 22:49:42.0", "06/01/26 08:30", "7/4/2025 6:05 PM"), "America/New_York")
  expect_equal(format(eastern, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
               c("2024-02-03 00:11:59", "2026-06-05 02:49:42", "2026-06-01 12:30:00", "2025-07-04 22:05:00"))   # EST in winter, EDT in summer
  central <- tf_time("02/02/2024 19:11:59", "America/Chicago")
  expect_equal(as.numeric(central) - as.numeric(eastern[1]), 3600)                                             # Alabama is an hour later
  expect_true(is.na(tf_time("not a time"))); expect_true(is.na(tf_time("13/45/2024 10:00")))
  expect_equal(format(tf_time("2026-06-04T22:49:42Z", "America/New_York"), "%H:%M", tz = "UTC"), "22:49")     # a stated zone wins
})

test_that("a 12-hour time is read when every value in the column has AM or PM", {
  expect_equal(format(tf_time(c("3/9/2026 9:38 AM", "10/12/2026 5:36 PM"), "America/New_York"), "%Y-%m-%d %H:%M", tz = "UTC"), c("2026-03-09 13:38", "2026-10-12 21:36"))
})

test_that("two-digit years are not read as year 26", {
  expect_equal(format(tf_time("06/01/26 08:30", "UTC"), "%Y"), "2026")
  expect_equal(as.character(tf_date("6/1/26")), "2026-06-01")
})

test_that("collapse reduces a joined export to one row per item and keeps sets of multi values", {
  df <- data.frame(rec = c("a", "a", "a", "b", "b"), when = c("t1", "t1", "t1", "t1", "t1"),
                   complication = c("1", "2", "2", "9", NA), size = c("18", NA, "18", NA, NA), stringsAsFactors = FALSE)
  out <- tf_collapse(df, c("rec", "when"), multi = "complication")
  expect_equal(nrow(out$data), 2)
  expect_equal(out$data$complication[[1]], c("1", "2"))
  expect_equal(out$data$complication[[2]], "9")
  expect_equal(out$data$size, c("18", NA))
  expect_equal(length(out$conflicts), 0)
})

test_that("collapse reports two different values for the same item instead of hiding them", {
  df <- data.frame(rec = c("a", "a"), rhythm = c("x", "y"), stringsAsFactors = FALSE)
  out <- tf_collapse(df, "rec")
  expect_equal(out$data$rhythm, "x")
  expect_equal(unname(out$conflicts[["rhythm"]]), 1L)
})

test_that("drug class use is yes, no, or unknown when nothing was recorded", {
  expect_equal(tf_drug_class_use(list(c("11289", "4603"), c("4603"), character(), NA_character_), c("11289", "1364430")),
               c("yes", "no", NA, NA))
})

test_that("facility time zones follow the state, and split by position where a state has two", {
  source(file.path("..", "..", "import", "lists.R"))
  expect_equal(tf_facility_zone(c("GA", "AL", "TN", "TN", "FL", "FL"), c("33,-84", "33,-86", "36.1,-86.8", "35.9,-83.9", "30.4,-87.2", "30.4,-81.6")),
               c("1027005", "1027007", "1027007", "1027005", "1027007", "1027005"))
})
