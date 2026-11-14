# Cleaning helpers for the importers. Pure functions on character vectors: no database access, easy to test.
# An export is never trusted: blanks, thousands separators in codes, several date formats and rows repeated by a
# join all show up in real files.

#' Trim, and turn the usual empty markers into NA.
tf_blank <- function(x) {
  x <- trimws(as.character(x))
  x[x %in% c("", "NA", "NULL", "null", "N/A")] <- NA_character_
  x
}

#' A code as NEMSIS writes it. Spreadsheets add thousands separators ("2,516,009") and a trailing ".0" to whole numbers.
tf_code <- function(x) {
  x <- tf_blank(x)
  sep <- !is.na(x) & grepl("^[0-9]{1,3}(,[0-9]{3})+$", x)
  x[sep] <- gsub(",", "", x[sep])
  x <- sub("^([0-9]+)\\.0+$", "\\1", x)
  x
}

tf_number <- function(x) suppressWarnings(as.numeric(gsub(",", "", tf_blank(x))))
tf_int <- function(x) { n <- tf_number(x); ifelse(is.na(n) | n != round(n), NA_integer_, as.integer(n)) }

TF_TIME_FORMATS <- c("%m/%d/%Y %H:%M:%S", "%m/%d/%Y %H:%M", "%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M",
                     "%m/%d/%y %H:%M:%S", "%m/%d/%y %H:%M", "%m/%d/%Y %I:%M:%S %p", "%m/%d/%Y %I:%M %p")
TF_DATE_FORMATS <- c("%m/%d/%Y", "%Y-%m-%d", "%m/%d/%y")

#' Date and time as written in the file -> an instant (UTC). Times in a file carry no time zone, so they are read
#' as local time in `zone`, the time zone of the agency. A value ending in Z or an offset is read as given.
tf_time <- function(x, zone = "America/New_York") {
  x <- tf_blank(x)
  out <- rep(NA_real_, length(x))
  zone <- rep_len(as.character(zone), length(x))
  zone[is.na(zone) | zone == ""] <- "America/New_York"
  x2 <- sub("\\.[0-9]+$", "", x)
  ok_year <- function(p) !is.na(p) & as.integer(format(p, "%Y", tz = "UTC")) >= 1990 & as.integer(format(p, "%Y", tz = "UTC")) <= 2100
  utc <- !is.na(x2) & grepl("(Z|[+-][0-9]{2}:?[0-9]{2})$", x2)
  if (any(utc)) {
    y <- sub("Z$", "+0000", sub("([+-][0-9]{2}):([0-9]{2})$", "\\1\\2", x2[utc]))
    p <- as.POSIXct(strptime(sub("T", " ", y), "%Y-%m-%d %H:%M:%S%z", tz = "UTC"))
    out[utc] <- ifelse(ok_year(p), as.numeric(p), NA_real_)
  }
  ampm <- !is.na(x2) & grepl("[AaPp][Mm]$", x2)   # "6:05 PM": the 12-hour formats only, or the PM would be dropped
  for (z in unique(zone[!is.na(x2) & !utc])) {
    i <- which(zone == z & !is.na(x2) & !utc)
    for (f in TF_TIME_FORMATS) {
      todo <- i[is.na(out[i]) & ampm[i] == grepl("%p", f, fixed = TRUE)]
      if (!length(todo)) break
      p <- as.POSIXct(strptime(x2[todo], f, tz = z))
      out[todo] <- ifelse(ok_year(p), as.numeric(p), NA_real_)
    }
  }
  as.POSIXct(out, origin = "1970-01-01", tz = "UTC")
}

tf_date <- function(x) {
  x <- tf_blank(x)
  out <- as.Date(rep(NA_real_, length(x)), origin = "1970-01-01")
  for (f in TF_DATE_FORMATS) {
    todo <- which(is.na(out) & !is.na(x))
    if (!length(todo)) break
    p <- as.Date(strptime(sub(" .*$", "", x[todo]), f, tz = "UTC"))
    p[!is.na(p) & (as.integer(format(p, "%Y")) < 1990 | as.integer(format(p, "%Y")) > 2100)] <- NA
    out[todo] <- p
  }
  out
}

#' A joined export repeats the same fact many times. Reduce the rows to one per key.
#' `keys` identify the item; `multi` columns may hold several values for one item and become a sorted set (a list);
#' every other column keeps its first value. Returns the table and, for each column, how many items had two
#' different values (they are reported, not hidden).
tf_collapse <- function(df, keys, multi = character()) {
  keys <- intersect(keys, names(df))
  if (!nrow(df)) return(list(data = df, conflicts = integer()))
  key <- do.call(paste, c(lapply(keys, function(k) ifelse(is.na(df[[k]]), "", df[[k]])), sep = "\001"))
  first_row <- !duplicated(key)
  id <- match(key, key[first_row])
  n <- sum(first_row)
  out <- df[first_row, keys, drop = FALSE]
  conflicts <- integer()
  for (col in setdiff(names(df), keys)) {
    v <- df[[col]]; has <- !is.na(v)
    if (col %in% multi) {
      sets <- split(v[has], factor(id[has], levels = seq_len(n)))
      out[[col]] <- unname(lapply(sets, function(s) sort(unique(s))))
    } else {
      pair <- unique(data.frame(id = id[has], v = v[has], stringsAsFactors = FALSE))
      conflicts[col] <- sum(duplicated(pair$id))
      first <- rep(NA_character_, n)
      pick <- !duplicated(pair$id)
      first[pair$id[pick]] <- pair$v[pick]
      out[[col]] <- first
    }
  }
  rownames(out) <- NULL
  list(data = out, conflicts = conflicts[conflicts > 0])
}

#' Anticoagulant and antiplatelet use worked out from a list of current medication codes (RxNorm).
#' "yes" when a listed drug is present; "no" when the list has other drugs; NA when no medications were recorded.
tf_drug_class_use <- function(meds, codes) {
  vapply(meds, function(m) {
    m <- m[!is.na(m)]
    if (!length(m)) NA_character_ else if (any(m %in% codes)) "yes" else "no"
  }, character(1))
}
