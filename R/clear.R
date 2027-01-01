# Can the ground be seen? The Sentinel-2 scene classification calls snow cloud
# (clear views of the Wilkins runway came out as 100% cloud), mostly as thin
# cirrus, so it is only the fallback: see mask_guess(). First choice: the ground stays put and cloud does not. An image that shows the same
# features as several other days at its site is clear. Works on the thumbnails.

box9 <- outer(1:75, 1:75, function(i, j) +(abs(i - j) <= 4))
box_mean <- function(x, w) (box9 %*% x %*% box9) / w

#' Local detail of a 75 x 75 grey image, brightness and contrast removed
ground_detail <- function(g) {
  m <- +(g > 0); w <- box9 %*% m %*% box9 + 1e-6
  h <- (g - box_mean(g * m, w)) * m
  h <- pmax(-3, pmin(3, h / (sqrt(pmax(0, box_mean(h * h, w))) + 1.5))) * m
  h / (sqrt(sum(h^2)) + 1e-9)
}

#' How well each image matches the others: its fifth best correlation with
#' images from other passes (0 none, 1 the same). `grey` is days x 5625.
ground_match <- function(grey, days, k = 5) {
  if (length(days) <= k) return(rep(NA_real_, length(days)))
  h <- t(apply(grey, 1, function(g) ground_detail(matrix(as.numeric(g), 75))))
  r <- tcrossprod(h)
  r[abs(outer(days, days, "-")) < 4] <- -1   # the same cloud, a day or two on
  apply(r, 1, function(v) sort(v, decreasing = TRUE)[k])
}

#' One character an image: 2 clear, 1 partly, 0 cloudy, "-" cannot tell.
#' Where the surface moves (sea ice, icebergs) clear days do not match either,
#' so unless a fair share of a site's images match, a low score means nothing.
clear_code <- function(match, min_images = 30, min_share = 0.15) {
  code <- ifelse(is.na(match), "-", ifelse(match >= 0.5, "2", ifelse(match >= 0.2, "1", "0")))
  fixed <- length(match) >= min_images && mean(match >= 0.5, na.rm = TRUE) >= min_share
  if (!fixed) code[code != "2"] <- "-"
  code
}

#' A weaker answer where the ground cannot be matched, from the share of an image
#' the scene classification calls cloud: c probably clear, p partly, x probably
#' cloudy, "-" no mask. Checked against 1,205 images rated by eye: of those
#' clear_code() cannot tell, 87 of 114 good ones came out c and 227 of 265 bad ones x.
mask_guess <- function(cloud) {
  ifelse(is.na(cloud), "-", ifelse(cloud < 0.2, "c", ifelse(cloud < 0.7, "p", "x")))
}

#' Share of the pixels with data that are cloud: medium (8) or high (9)
#' probability. Not thin cirrus (10), which is what clear snow is often called.
cloud_share <- function(scl) {
  scl <- scl[!is.na(scl) & scl > 0]
  if (length(scl)) mean(scl %in% 8:9) else NA_real_
}

read_mask <- function(path) {
  tryCatch({
    ds <- methods::new(gdalraster::GDALRaster, path); on.exit(ds$close())
    cloud_share(ds$read(1, 0, 0, ds$dim()[1], ds$dim()[2], ds$dim()[1], ds$dim()[2]))
  }, error = function(e) NULL)      # not kept, so the next run tries again
}

read_thumb <- function(path) {
  tmp <- tempfile(tmpdir = "/vsimem", fileext = ".png")
  on.exit(gdalraster::vsi_unlink(tmp))
  tryCatch({
    vsi_write(vsi_read(path), tmp)
    ds <- methods::new(gdalraster::GDALRaster, tmp); on.exit(ds$close(), add = TRUE, after = FALSE)
    b <- lapply(1:3, function(i) ds$read(i, 0, 0, ds$dim()[1], ds$dim()[2], 75, 75))
    g <- 0.299 * b[[1]] + 0.587 * b[[2]] + 0.114 * b[[3]]
    g[is.na(g)] <- 0
    as.raw(round(g))
  }, error = function(e) NULL)
}

#' Read what is not in an .rds of earlier results, and keep it there
#' @param keys a name for each of `paths`
#' @param read returns NULL for a failure
read_cached <- function(file, keys, paths, read) {
  have <- if (file.exists(file)) tryCatch(readRDS(file), error = function(e) list()) else list()
  new <- !keys %in% names(have)
  have <- c(have, Filter(Negate(is.null), stats::setNames(lapply(paths[new], read), keys[new])))
  if (any(new)) { saveRDS(have, tmp <- paste0(file, ".tmp")); file.rename(tmp, file) }
  have
}

#' Codes for one site's images (rows of the catalogue). What is read is kept in
#' `cache`, so a daily run fetches only new images; delete it to start again.
#' A fault here must not stop the catalogue: the codes just say "cannot tell".
site_clear <- function(x, root, collection, cache) {
  set_gdal_envs()
  tryCatch({
    dir.create(cache, showWarnings = FALSE, recursive = TRUE)
    day <- format(x$solarday)
    stem <- sprintf("%s/%s/%s_%s", collection, format(x$solarday, "%Y/%m/%d"), x$location, day)
    have <- read_cached(file.path(cache, paste0(x$SITE_ID[1], ".rds")), day[x$complete],
                        sprintf("%s/thumbs/%s_stretch.png", root, stem)[x$complete], read_thumb)
    ok <- which(x$complete & day %in% names(have))
    score <- rep(NA_real_, nrow(x))
    if (length(ok)) score[ok] <- ground_match(do.call(rbind, lapply(have[day[ok]], as.integer)), as.integer(x$solarday[ok]))
    code <- clear_code(score)
    ask <- which(x$complete & x$mask & code == "-")
    masks <- read_cached(file.path(cache, paste0(x$SITE_ID[1], "-mask.rds")), day[ask],
                         sprintf("%s/%s_scl.tif", root, stem)[ask], read_mask)
    code[ask] <- mask_guess(vapply(masks[day[ask]], function(v) if (is.null(v)) NA_real_ else v, 0))
    dplyr::mutate(x[c("location", "solarday")], match = score, clear = code)
  }, error = function(e) {
    message("clear days not worked out for ", x$location[1], ": ", conditionMessage(e))
    dplyr::mutate(x[c("location", "solarday")], match = NA_real_, clear = "-")
  })
}
