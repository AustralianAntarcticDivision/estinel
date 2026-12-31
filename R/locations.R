# The sites. inst/extdata/locations.csv is public; ESTINEL_PRIVATE_LOCATIONS
# (default locations-private.csv, gitignored) holds coordinates that must not
# be committed. Same columns in both; blank resolution/radius take the defaults.

read_locations <- function(public = "inst/extdata/locations.csv",
                           private = Sys.getenv("ESTINEL_PRIVATE_LOCATIONS", "locations-private.csv")) {
  # a missing private file would silently drop those sites from the catalogue
  if (nzchar(private) && !file.exists(private)) {
    stop("private locations file not found: ", private,
         " (set ESTINEL_PRIVATE_LOCATIONS= to run without it)")
  }
  files <- c(public, if (nzchar(private)) private)
  x <- dplyr::bind_rows(lapply(files, utils::read.csv, stringsAsFactors = FALSE), .id = "file")
  x$private <- x$file == "2"  # coordinates of these are left out of the catalogue
  x$file <- NULL
  finish_locations(x)
}

finish_locations <- function(x) {
  defaults <- c(resolution = 10, radiusx = 3000, radiusy = 3000)
  for (v in names(defaults)) x[[v]] <- dplyr::coalesce(as.numeric(x[[v]]), defaults[[v]])
  x$purpose[is.na(x$purpose) | !nzchar(x$purpose)] <- "none"
  bad <- !nzchar(x$location) | is.na(x$lon) | is.na(x$lat) | abs(x$lon) > 180 | abs(x$lat) > 90
  if (any(bad)) stop("bad location rows: ", paste(which(bad), collapse = ", "))
  if (anyDuplicated(x$location)) {
    stop("duplicate locations: ", paste(unique(x$location[duplicated(x$location)]), collapse = ", "))
  }
  # the id is a hash of the name: renaming a site orphans its marker
  x$SITE_ID <- sprintf("site_%s", vapply(x$location, digest::digest, "", algo = "murmur32", USE.NAMES = FALSE))
  tibble::as_tibble(x)
}

select_locations <- function(x, which = "ALL") {
  if (identical(which, "ALL")) return(x)
  want <- trimws(strsplit(which, ",")[[1]])
  if (length(miss <- setdiff(want, x$location))) stop("unknown locations: ", paste(miss, collapse = ", "))
  x[x$location %in% want, ]
}

#' Great-circle distance in km
distance_km <- function(lon, lat, from) {
  r <- pi / 180
  a <- sin((lat - from[2]) * r / 2)^2 +
    cos(lat * r) * cos(from[2] * r) * sin((lon - from[1]) * r / 2)^2
  2 * 6371 * asin(pmin(1, sqrt(a)))
}
