# Place and county codes become names in the reports.
test_that("place codes become place names and names are left alone", {
  expect_equal(place_name(c("332301", "2404648", "Macon", "", NA)), c("Macon", "Rome", "Macon", "", ""))
})
test_that("a place code that is not in the table is left out, never printed as a number", {
  expect_equal(place_name("999999999"), "")
})
test_that("county FIPS codes become county names", {
  expect_equal(county_name(c("13021", "13115", "Floyd", "13999")), c("Bibb County", "Floyd County", "Floyd", ""))
})
