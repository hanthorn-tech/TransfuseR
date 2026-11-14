# Builds the lookup tables that turn place and county codes into names (r/data/places.csv, r/data/counties.csv).
# Public data: the USGS Geographic Names Information System (place codes, NEMSIS eScene.17) and the US Census Bureau county
# list (county FIPS codes, NEMSIS eScene.21). Needs internet access. Plain R:
#   scripts/build-places.sh GA AL          writes r/data/places.csv for those states and r/data/counties.csv
args <- commandArgs(trailingOnly = TRUE)
what <- args[1]
get <- function(url) { f <- tempfile(); utils::download.file(url, f, quiet = TRUE, mode = "wb"); f }
if (identical(what, "counties")) {
  x <- utils::read.delim(get("https://www2.census.gov/geo/docs/reference/codes2020/national_county2020.txt"), sep = "|", colClasses = "character")
  out <- data.frame(fips = paste0(x$STATEFP, x$COUNTYFP), name = x$COUNTYNAME, state = x$STATE, stringsAsFactors = FALSE)
  utils::write.csv(out, stdout(), row.names = FALSE)
} else if (identical(what, "places")) {
  out <- NULL
  for (st in args[-1]) {
    zip <- get(sprintf("https://prd-tnm.s3.amazonaws.com/StagedProducts/GeographicNames/DomesticNames/DomesticNames_%s_Text.zip", st))
    dir <- tempfile(); utils::unzip(zip, exdir = dir)
    x <- utils::read.delim(list.files(dir, pattern = "^DomesticNames_.*\\.txt$", recursive = TRUE, full.names = TRUE), sep = "|", quote = "", colClasses = "character", fileEncoding = "UTF-8-BOM")
    x <- x[x$feature_class %in% c("Populated Place", "Civil"), ]
    name <- sub("^(City|Town|Village|Borough) of ", "", x$feature_name)
    out <- rbind(out, data.frame(feature_id = x$feature_id, name = name, state = st, county = x$county_name, stringsAsFactors = FALSE))
  }
  out <- out[order(out$state, out$name), ]
  utils::write.csv(out, stdout(), row.names = FALSE)
} else stop("usage: build_places.R counties | places <state abbreviation>...")
