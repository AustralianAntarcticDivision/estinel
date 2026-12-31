# A scene is one site on one solar day: the unit of work

#' Split the STAC results into scenes, in the order they should run
order_scenes <- function(stac, priority_lonlat) {
  x <- dplyr::distinct(stac, location, red, .keep_all = TRUE)  # yearly queries overlap
  x <- x[x$solarday >= x$start_solarday, ]
  km <- round(distance_km(x$lon, x$lat, priority_lonlat))
  key <- paste(x$location, x$solarday)
  o <- order(km, -as.numeric(x$solarday), x$location)
  x$tar_group <- match(key, unique(key[o]))
  dplyr::arrange(x, tar_group)
}

#' Make everything for one scene; anything already in the bucket is kept
process_scene <- function(scene, root) {
  out <- tibble::tibble(location = scene$location[1], SITE_ID = scene$SITE_ID[1],
                        solarday = scene$solarday[1], ok = FALSE, clear = NA_real_, error = NA_character_)
  tryCatch({
    scl <- build_scl_dsn(scene, root = root)
    if (!is.na(scl)) out$clear <- filter_fun(read_dsn(scl))
    rgb <- build_image_dsn(scene, rootdir = root)
    if (is.na(rgb$outfile)) stop("RGB composite failed")
    build_views(rgb$outfile, root)
    out$ok <- TRUE
  }, error = function(e) out$error <<- conditionMessage(e))
  out
}

#' The three stretched views of an RGB tif, and their thumbnails
build_views <- function(tif, root) {
  for (type in c("q128", "histeq", "stretch")) {
    png <- build_image_png(list(outfile = tif), type = type)
    if (is.na(png)) stop("view failed: ", type)
    if (is.na(build_thumb(png, root = root))) stop("thumbnail failed: ", type)
  }
}

#' Stop if most scenes failed: that is an outage, not bad imagery
check_scenes <- function(scenes, max_failed = 0.5) {
  bad <- scenes[!scenes$ok, ]
  message(nrow(scenes), " scenes, ", nrow(bad), " failed")
  if (nrow(bad)) print(utils::head(dplyr::count(bad, error, sort = TRUE), 10))
  if (nrow(scenes) >= 10 && nrow(bad) / nrow(scenes) > max_failed) stop("most scenes failed: nothing published")
  scenes
}
