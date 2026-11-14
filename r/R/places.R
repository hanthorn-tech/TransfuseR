# Place and county names. NEMSIS stores the scene city as a USGS place code (eScene.17, for example 332301) and the
# county as the five-digit Census FIPS code (eScene.21, for example 13021). Reports show names. Text that is already a name
# is left as it is; a code that is not in the lookup tables is left out (an empty name), never printed as a number.
# The tables are r/data/places.csv and r/data/counties.csv (scripts/build-places.sh makes them).

lookup_cache <- new.env()
lookup_table <- function(file, columns) {
  if (is.null(lookup_cache[[file]])) {
    path <- file.path(dirname(Sys.getenv("TRANSFUSER_R_DIR", "/srv/transfuser/r/R")), "data", file)
    lookup_cache[[file]] <- if (file.exists(path)) utils::read.csv(path, colClasses = "character") else stats::setNames(data.frame(matrix(character(), 0, length(columns))), columns)
  }
  lookup_cache[[file]]
}

is_code <- function(x) !is.na(x) & grepl("^[0-9]+$", x)

#' Place names for place codes (USGS feature IDs).
place_name <- function(x) {
  x <- as.character(x); code <- is_code(x)
  if (any(code)) { tab <- lookup_table("places.csv", c("feature_id", "name", "state", "county")); x[code] <- tab$name[match(x[code], tab$feature_id)] }
  x[is.na(x)] <- ""
  x
}

#' County names for county FIPS codes.
county_name <- function(x) {
  x <- as.character(x); code <- is_code(x)
  if (any(code)) { tab <- lookup_table("counties.csv", c("fips", "name", "state")); x[code] <- tab$name[match(x[code], tab$fips)] }
  x[is.na(x)] <- ""
  x
}
