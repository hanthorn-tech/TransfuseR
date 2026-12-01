# A street map behind the scene locations in the printed reports. Map tiles come from OpenStreetMap (map data
# (c) OpenStreetMap contributors) and are kept on disk after the first use, so a report asks for the few tiles it needs once.
# Without internet access the map is drawn without a street map, as before.

TILE_URL <- "https://tile.openstreetmap.org/%d/%d/%d.png"
TILE_AGENT <- "TransfuseR report (map tiles, cached)"
MERC <- 20037508.342789244

#' Web Mercator coordinates (metres) of longitude and latitude.
lonlat_to_mercator <- function(lon, lat) list(x = lon * MERC / 180, y = log(tan((90 + lat) * pi / 360)) / pi * MERC)

tile_of <- function(lon, lat, z) {
  n <- 2^z; rad <- lat * pi / 180
  list(x = floor((lon + 180) / 360 * n), y = floor((1 - log(tan(rad) + 1 / cos(rad)) / pi) / 2 * n))
}

#' One tile as a 256 x 256 x 3 array, or NULL when it cannot be had.
tile_image <- function(z, x, y, cache = Sys.getenv("TRANSFUSER_TILE_CACHE", file.path(tempdir(), "tf-tiles"))) {
  dir.create(file.path(cache, z, x), recursive = TRUE, showWarnings = FALSE)
  file <- file.path(cache, z, x, paste0(y, ".png"))
  if (!file.exists(file) || file.size(file) < 100) {
    h <- curl::new_handle(useragent = TILE_AGENT, timeout = 15, connecttimeout = 6)
    res <- tryCatch(curl::curl_fetch_memory(sprintf(TILE_URL, z, x, y), h), error = function(e) NULL)
    if (is.null(res) || res$status_code != 200) return(NULL)
    writeBin(res$content, file)
  }
  img <- tryCatch(png::readPNG(file), error = function(e) NULL)
  if (is.null(img)) return(NULL)
  if (length(dim(img)) == 2) img <- array(rep(img, 3), c(dim(img), 3))
  img[, , 1:3, drop = FALSE]
}

#' A street map that covers the longitude and latitude ranges, at most `max_across` tiles wide and high. Returns the picture
#' with its extent in Web Mercator metres, or NULL when the tiles cannot be fetched.
street_basemap <- function(lon, lat, max_across = 4) {
  lon <- range(lon); lat <- range(lat)
  z <- 14
  while (z > 3) {
    a <- tile_of(lon[1], lat[2], z); b <- tile_of(lon[2], lat[1], z)
    if ((b$x - a$x + 1) <= max_across && (b$y - a$y + 1) <= max_across) break
    z <- z - 1
  }
  a <- tile_of(lon[1], lat[2], z); b <- tile_of(lon[2], lat[1], z)
  xs <- a$x:b$x; ys <- a$y:b$y
  canvas <- array(1, c(256 * length(ys), 256 * length(xs), 3))
  for (i in seq_along(ys)) for (j in seq_along(xs)) {
    t <- tile_image(z, xs[j], ys[i])
    if (is.null(t)) return(NULL)
    canvas[(i - 1) * 256 + 1:256, (j - 1) * 256 + 1:256, ] <- t
  }
  n <- 2^z
  list(raster = grDevices::as.raster(canvas), zoom = z,
       xmin = -MERC + min(xs) / n * 2 * MERC, xmax = -MERC + (max(xs) + 1) / n * 2 * MERC,
       ymax = MERC - min(ys) / n * 2 * MERC, ymin = MERC - (max(ys) + 1) / n * 2 * MERC)
}
