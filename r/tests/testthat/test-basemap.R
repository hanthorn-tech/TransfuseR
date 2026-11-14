# The street map behind the scene locations: the coordinate maths (no network) and the acuity chart.
test_that("longitude and latitude become Web Mercator metres", {
  m <- lonlat_to_mercator(c(0, 180, -84.39), c(0, 0, 33.75))
  expect_equal(m$x[1:2], c(0, MERC)); expect_equal(m$y[1], 0, tolerance = 1e-6)
  expect_equal(m$x[3], -84.39 * MERC / 180)
  expect_true(m$y[3] > 3.9e6 && m$y[3] < 4.1e6)       # Atlanta is about 4.0 million metres north of the equator on this projection
})

test_that("a longitude and latitude fall in the right map tile", {
  expect_equal(unlist(tile_of(-84.39, 33.75, 10)), c(x = 271, y = 409))
  expect_equal(unlist(tile_of(0.0001, 0.0001, 1)), c(x = 1, y = 0))
})

test_that("the acuity chart counts the patients with no Shock Index before blood", {
  df <- data.frame(Agency = c("A", "A", "B"), ShockIndex = c(1.2, NA, 0.7), InitialSI = c(0.9, 1.1, NA), stringsAsFactors = FALSE)
  p <- chart_si_acuity(df)
  expect_s3_class(p, "ggplot")
  expect_match(p$labels$subtitle, "1 of 3 patients have no Shock Index before blood")
  expect_null(chart_si_acuity(data.frame(Agency = "A", ShockIndex = NA_real_, InitialSI = NA_real_)))
})

