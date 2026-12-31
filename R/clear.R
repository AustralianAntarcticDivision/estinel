# Can the ground be seen? The Sentinel-2 scene classification calls snow cloud
# (clear views of the Wilkins runway came out as 100% cloud), so it is not used.
# Instead: the ground stays put and cloud does not. An image that shows the same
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

#' Codes for one site's images (rows of the catalogue). Thumbnails are kept in
#' `cache`, so a daily run fetches only new ones; delete it to start again.
#' A fault here must not stop the catalogue: the codes just say "cannot tell".
site_clear <- function(x, root, collection, cache) {
  set_gdal_envs()
  tryCatch({
    dir.create(cache, showWarnings = FALSE, recursive = TRUE)
    file <- file.path(cache, paste0(x$SITE_ID[1], ".rds"))
    have <- if (file.exists(file)) tryCatch(readRDS(file), error = function(e) list()) else list()
    day <- format(x$solarday)
    new <- which(x$complete & !day %in% names(have))
    got <- lapply(new, function(i) read_thumb(sprintf("%s/thumbs/%s/%s/%s_%s_stretch.png", root, collection,
                                                      format(x$solarday[i], "%Y/%m/%d"), x$location[i], day[i])))
    names(got) <- day[new]
    have <- c(have, Filter(Negate(is.null), got))
    if (length(new)) { saveRDS(have, tmp <- paste0(file, ".tmp")); file.rename(tmp, file) }
    ok <- which(x$complete & day %in% names(have))
    score <- rep(NA_real_, nrow(x))
    if (length(ok)) score[ok] <- ground_match(do.call(rbind, lapply(have[day[ok]], as.integer)), as.integer(x$solarday[ok]))
    dplyr::mutate(x[c("location", "solarday")], match = score, clear = clear_code(score))
  }, error = function(e) {
    message("clear days not worked out for ", x$location[1], ": ", conditionMessage(e))
    dplyr::mutate(x[c("location", "solarday")], match = NA_real_, clear = "-")
  })
}
