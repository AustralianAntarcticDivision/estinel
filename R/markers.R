# One small JSON per site in <bucket>/markers: the newest solar day processed

read_markers <- function(root, sites) {
  set_gdal_envs()
  one <- function(id) {
    path <- sprintf("%s/markers/%s.json", root, id)
    if (!gdalraster::vsi_stat(path, "exists")) return(as.Date(NA))
    # an unreadable marker is an error, not a reason to redo ten years
    as.Date(jsonlite::fromJSON(rawToChar(vsi_read(path)))$last_solarday)
  }
  tibble::tibble(SITE_ID = sites$SITE_ID, location = sites$location,
                 last_solarday = do.call(c, lapply(sites$SITE_ID, one)))
}

#' New marker values: never earlier than the marker already there
next_markers <- function(scenes, markers) {
  done <- scenes[scenes$ok, ]
  new <- dplyr::summarise(dplyr::group_by(done, SITE_ID, location),
                          newest = max(solarday), n_images = dplyr::n(), .groups = "drop")
  new <- dplyr::left_join(new, markers, by = c("SITE_ID", "location"))
  new$last_solarday <- pmax(new$newest, new$last_solarday, na.rm = TRUE)
  new$newest <- NULL
  new
}

write_markers <- function(root, new) {
  set_gdal_envs()
  for (i in seq_len(nrow(new))) {
    js <- jsonlite::toJSON(list(
      SITE_ID = new$SITE_ID[i], location = new$location[i],
      last_solarday = format(new$last_solarday[i]), n_images = new$n_images[i],
      last_updated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    ), auto_unbox = TRUE, pretty = TRUE)
    vsi_write(charToRaw(js), sprintf("%s/markers/%s.json", root, new$SITE_ID[i]))
  }
  nrow(new)
}

#' One row per STAC query. Sites with no marker (or one over a year old) are
#' split into yearly pieces, as the search returns at most 300 items.
prepare_queries <- function(windows, markers, now = Sys.time(), lookback_days = 10,
                            default_start = as.Date("2015-01-01"), chunk_days = 365) {
  x <- dplyr::left_join(windows, markers, by = c("SITE_ID", "location"))
  x$start_solarday <- dplyr::coalesce(x$last_solarday - lookback_days, default_start)
  end <- as.Date(now) + 1
  buffer <- (abs(x$lon / 15) + 12) * 3600
  out <- lapply(seq_len(nrow(x)), function(i) {
    from <- x$start_solarday[i]
    starts <- if (as.numeric(end - from) > chunk_days) seq(from, end, by = "1 year") else from
    ends <- c(starts[-1] - 1, end)
    row <- x[rep(i, length(starts)), ]
    row$chunk_id <- seq_along(starts)
    row$start <- format(as.POSIXct(format(starts), tz = "UTC") - buffer[i], "%Y-%m-%dT%H:%M:%SZ")
    row$end <- format(as.POSIXct(format(ends + 1), tz = "UTC") + buffer[i], "%Y-%m-%dT%H:%M:%SZ")
    row
  })
  dplyr::bind_rows(out)
}
