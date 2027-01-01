# The catalogue the browser reads. It is built from what is in the bucket, not
# from the current run, so a run that missed something cannot lose old images.

list_years <- function(root, collection) {
  set_gdal_envs()
  y <- gdalraster::vsi_read_dir(file.path(root, collection))
  y <- sub("/$", "", y)
  y <- sort(y[grepl("^[0-9]{4}$", y)], decreasing = TRUE)
  if (!length(y)) stop("no imagery listed under ", root, "/", collection)
  y
}

list_images <- function(root, collection, year) {
  set_gdal_envs()
  f <- gdalraster::vsi_read_dir(file.path(root, collection, year), max_files = 0, recursive = TRUE)
  if (!length(f)) stop("empty listing for ", year)
  parse_images(f)
}

#' Images in a listing. `complete` is FALSE when a view is missing. That is an
#' empty image (no data over the site, so no view can be made) or a failed one,
#' which the next run or pawsey/repair.sh completes. The browser is not shown
#' either. `mask` is FALSE where there is no cloud mask (many, 2018 to 2022).
parse_images <- function(files) {
  rx <- "^(.*)_([0-9]{4}-[0-9]{2}-[0-9]{2})\\.tif$"
  b <- basename(files)
  tif <- grepl(rx, b)
  stem <- sub("\\.tif$", "", files[tif])
  has <- lapply(c("q128", "histeq", "stretch"), function(v) paste0(stem, "_", v, ".png") %in% files)
  tibble::tibble(location = sub(rx, "\\1", b[tif]), solarday = as.Date(sub(rx, "\\2", b[tif])),
                 complete = Reduce(`&`, has), mask = paste0(stem, "_scl.tif") %in% files)
}

make_catalog <- function(images, locations) {
  x <- dplyr::inner_join(images, locations[c("location", "SITE_ID", "purpose", "lon", "lat", "radiusx", "radiusy")], by = "location")
  orphans <- setdiff(images$location, locations$location)
  if (length(orphans)) message("in the bucket but not a current location: ", paste(orphans, collapse = ", "))
  dplyr::arrange(dplyr::distinct(x, location, solarday, .keep_all = TRUE), location, solarday)
}

catalog_json <- function(x, collection, url_root, near_km = 500) {
  x <- x[x$complete, ]
  q <- function(s) vapply(s, function(v) as.character(jsonlite::toJSON(v, auto_unbox = TRUE)), "", USE.NAMES = FALSE)
  date <- format(x$solarday)
  id <- sprintf("%s/%s/%s_%s", collection, format(x$solarday, "%Y/%m/%d"), x$location, date)
  views <- function(base) sprintf(
    '{"view_q128":"%1$s/%2$s_q128.png","view_hist":"%1$s/%2$s_histeq.png","view_stretch":"%1$s/%2$s_stretch.png"}', base, id)
  img <- sprintf('{"id":"%s","url":%s,"thumbnail":%s,"download":"%s/%s.tif","date":"%s"}',
                 id, views(url_root), views(paste0(url_root, "/thumbs")), url_root, id, date)
  site <- vapply(split(seq_len(nrow(x)), factor(x$location, unique(x$location))), function(i) {
    purpose <- trimws(strsplit(x$purpose[i[1]], ",")[[1]])
    k <- i[1]
    # for the map: position and whether it is near Casey
    where <- sprintf('"lon":%.5f,"lat":%.5f,', x$lon[k], x$lat[k])
    near <- distance_km(x$lon[k], x$lat[k], c(110.5267, -66.2825)) < near_km
    sprintf('{"id":%s,"name":%s,"purpose":%s,%s"near_casey":%s,"images":[\n%s\n]}', q(x$SITE_ID[i[1]]), q(x$location[i[1]]),
            jsonlite::toJSON(purpose), where,
            tolower(near), paste(img[i], collapse = ",\n"))
  }, "")
  sprintf('{"locations":[\n%s\n]}\n', paste(site, collapse = ",\n"))
}

#' The small file both pages read: each site once, its images as days since
#' 1970-01-01. The pages build image addresses from these, so this is 0.5 MB
#' where image-catalog.json, with every address written out, is 75 MB.
#' `clear` has a character for each day: see clear_code() and mask_guess().
sites_json <- function(x, collection, url_root, near_km = 500) {
  x <- x[x$complete, ]
  site <- lapply(split(x, factor(x$location, unique(x$location))), function(s) {
    list(id = s$SITE_ID[1], name = s$location[1], purpose = trimws(strsplit(s$purpose[1], ",")[[1]]),
         lon = round(s$lon[1], 5), lat = round(s$lat[1], 5),
         size = 2 * max(s$radiusx[1], s$radiusy[1]),
         near_casey = distance_km(s$lon[1], s$lat[1], c(110.5267, -66.2825)) < near_km,
         clear = paste(s$clear, collapse = ""), days = I(as.integer(s$solarday)))
  })
  for (i in seq_along(site)) site[[i]]$purpose <- I(site[[i]]$purpose)
  as.character(jsonlite::toJSON(list(base = url_root, collection = collection, sites = unname(site)), auto_unbox = TRUE, digits = 5))
}

#' Publish the catalogue, unless it has lost images
#'
#' An S3 listing that stops early looks like a short one. The catalogue only
#' ever grows, so one smaller than the last published is refused. Hidden images
#' are counted too: hiding one is not losing it.
publish_catalog <- function(x, root, collection, url_root,
                            allow_shrink = nzchar(Sys.getenv("ESTINEL_ALLOW_SHRINK"))) {
  set_gdal_envs()
  count <- paste0(root, "/catalog/image-count.txt")
  if (gdalraster::vsi_stat(count, "exists")) {
    was <- as.integer(rawToChar(vsi_read(count)))
    if (nrow(x) < was && !allow_shrink) {
      stop("catalogue would shrink from ", was, " to ", nrow(x),
           " images: not published (ESTINEL_ALLOW_SHRINK=1 if that is intended)")
    }
  }
  message(sum(x$complete), " images in the catalogue, ", sum(!x$complete), " hidden (empty or missing a view)")
  js <- charToRaw(catalog_json(x, collection, url_root))
  vsi_write(js, paste0(root, "/catalog/image-catalog.json"))
  vsi_write(charToRaw(sites_json(x, collection, url_root)), paste0(root, "/catalog/map-sites.json"))
  vsi_write(charToRaw(as.character(nrow(x))), count)
  local <- file.path(targets::tar_config_get("store"), "image-catalog.json.gz")
  con <- gzfile(local, "wb"); writeBin(js, con); close(con)
  local
}
