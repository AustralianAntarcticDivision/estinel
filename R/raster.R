# Reading, warping, stretching and writing rasters

is_cloud <- function(x) {
  grepl("^/vsi", x)
}

vsicurl_for <- function(x, pc = FALSE) {
  if (pc) {
    #pc_url_signing=yes
    out <- sprintf("/vsicurl?pc_url_signing=yes&url=%s",x)
  } else {
    out <- sprintf("/vsicurl/%s", x)
  }
  out
}

warp_to_dsn <- function(dsn, target_ext = NULL, target_crs = NULL, target_res = NULL, target_dim = NULL, resample = "near") {
  args <- character()
  t_srs <- ""
  if (!is.null(target_crs)) {
    t_srs <- target_crs
  }
  if (!is.null(target_ext)) {
    
    args <- c(args, "-te", target_ext[c(1, 3, 2, 4)])
  }
  if (!is.null(target_res)) {
    target_res <- rep(target_res, length.out = 2L)
    
    args <- c(args, "-tr", target_res)
  }
  if (!is.null(target_dim)) {
    target_dim <- rep(target_dim, length.out = 2L)
    args <- c(args, "-ts", target_dim)
  }
  chk <- try(gdalraster::warp(dsn, tf <- tempfile(fileext = ".tif"), t_srs = t_srs, cl_arg = args, quiet = TRUE), silent = TRUE)
  if (inherits(chk, "try-error")) return(NA_character_)
  tf
}

read_dsn <- function(x) {
  if (is.null(x) || is.na(x)) return(NULL)
  ds <- try(new(gdalraster::GDALRaster, x[[1]]))
  if (inherits(ds, "try-error")) {
    print("oops read_dsn error")
    return(NULL)
  }
  on.exit(ds$close(), add = TRUE)
  gdalraster::read_ds(ds)
}

filter_fun <- function(.x) {
  if (is.null(.x)) return(NA_real_)
  .x <- unlist(.x, use.names = F)
  if (all(is.na(.x))) return(NA_real_)
  ## 0, 1, 2, 3, 
  mean(.x %in%  c(1, 3, 8, 9, 10), na.rm = TRUE) 
}

stretch_histeq <- function(x, ...) {
  ## stretch as if all the pixels were in the same band (not memory safe)
  rv <- terra::stretch(terra::rast(matrix(terra::values(x))), histeq = TRUE, maxcell = terra::ncell(x))
  ## set the values to the input, then stretch to 0,255
  terra::stretch(terra::setValues(x, c(terra::values(rv))), histeq = FALSE, maxcell = terra::ncell(x))
}

stretch_q128 <- function(xx, n = 128L, type = 7L) {
  q <- quantile(terra::values(xx), seq(0, 1, length.out = n), type = type, names = FALSE, na.rm = TRUE)
  terra::stretch(terra::setValues(xx, q[cut(terra::values(xx), unique(q), labels = F, include.lowest = T)]))
}

put_bytes_at <- function(input, output) {
  tempv <- tempfile(fileext = ".tif", tmpdir = "/vsimem")
  on.exit(gdalraster::vsi_unlink(tempv))
  gdalraster::translate(input, tempv, cl_arg = c("-co", "COMPRESS=DEFLATE", "-co", "TILED=NO"), quiet = TRUE)
  vsi_write(vsi_read(tempv), output)
}

build_warped_composite <- function(assets, 
                                   band_names = c("red", "green", "blue"),
                                   suffix = "",
                                   resample = "near", 
                                   rootdir = tempdir(),
                                   return_tibble = TRUE) {
  
  set_gdal_envs()
  
  # === COMMON SETUP ===
  res <- assets$resolution[1]
  collection <- assets$collection[1]
  date <- assets$solarday[1]
  location <- assets$location[1L]
  
  # Build output path
  root <- sprintf("%s/%s/%s", rootdir, collection, format(date, "%Y/%m/%d"))
  outfile <- sprintf("%s/%s_%s%s.tif", root, location, format(date), suffix)
  
  # Prepare tibble return (if needed)
  if (return_tibble) {
    result <- tibble::tibble(
      outfile = NA_character_, 
      location = location,
      SITE_ID = assets$SITE_ID[1],
      solarday = date,
      scl_tif = if("scl_tif" %in% names(assets)) assets$scl_tif[1] else NA_character_,
      assets = list(assets)
    )
  }
  
  # === CHECK IF EXISTS ===
  if (gdalraster::vsi_stat(outfile, "exists")) {
    if (return_tibble) {
      result$outfile <- outfile
      return(result)
    } else {
      return(outfile)
    }
  }
  
  # === CREATE DIRECTORY ===
  if (!dir.exists(root) && !is_cloud(root)) {
    dir.create(root, showWarnings = FALSE, recursive = TRUE)
  }
  
  # === EXTRACT TARGET EXTENT AND CRS ===
  crs <- assets$crs[1]
  ex <- unlist(assets[1L, c("xmin", "xmax", "ymin", "ymax")], use.names = FALSE)
  
  # === WARP BANDS ===
  warped_bands <- vector("list", length(band_names))
  
  for (i in seq_along(band_names)) {
    band_name <- band_names[i]
    
    # Get source URLs for this band
    band_col <- band_name
    
    # Handle PC vs Element84 naming
    if (grepl("windows.net", assets[[1]][1L])) {
      # Planetary Computer uses different band names
      band_mapping <- c(red = "B04", green = "B03", blue = "B02", scl = "SCL")
      if (band_name %in% names(band_mapping)) {
        band_col <- band_mapping[band_name]
      }
    }
    
    # Extract URLs
    dsns <- assets[[band_col]]
    if (band_col == "scl" || band_col == "SCL") {
      # SCL might be under different column name
      if (is.na(dsns)[1]) dsns <- assets[["SCL"]]
    }
    
    dsns <- dsns[!is.na(dsns)]
    
    if (length(dsns) < 1) {
      if (return_tibble) return(result) else return(NA_character_)
    }
    
    # Add vsicurl wrapper
    for (ii in seq_along(dsns)) {
      dsns[ii] <- vsicurl_for(dsns[ii], pc = grepl("windows.net", dsns[ii]))
    }
    
    # Warp this band
    warped <- try(
      warp_to_dsn(dsns, 
                  target_crs = crs, 
                  target_res = res, 
                  target_ext = ex, 
                  resample = resample)[[1]], 
      silent = TRUE
    )
    
    if (inherits(warped, "try-error")) {
      if (return_tibble) return(result) else return(NA_character_)
    }
    
    warped_bands[[i]] <- warped
  }
  
  # === BUILD OUTPUT ===
  if (length(warped_bands) == 1) {
    # Single band - use directly
    final_file <- warped_bands[[1]]
  } else {
    # Multiple bands - build VRT
    vrt <- try(vapour::buildvrt(unlist(warped_bands)), silent = TRUE)
    if (inherits(vrt, "try-error")) {
      if (return_tibble) return(result) else return(NA_character_)
    }
    final_file <- vrt
  }
  
  # === WRITE TO S3 ===
  write_result <- try(put_bytes_at(final_file, outfile), silent = TRUE)
  
  if (inherits(write_result, "try-error")) {
    if (return_tibble) return(result) else return(NA_character_)
  }
  
  # === RETURN ===
  if (return_tibble) {
    result$outfile <- outfile
    result
  } else {
    outfile
  }
}

build_image_dsn <- function(assets, resample = "near", rootdir = tempdir()) {
  build_warped_composite(
    assets,
    band_names = c("red", "green", "blue"),
    suffix = "",
    resample = resample,
    rootdir = rootdir,
    return_tibble = TRUE
  )
}

build_scl_dsn <- function(assets, div = NULL, root = tempdir()) {
  # Note: div parameter ignored in new implementation
  # (was never actually used in original code)
  build_warped_composite(
    assets,
    band_names = "scl",
    suffix = "_scl",
    resample = "near",
    rootdir = root,
    return_tibble = FALSE
  )
}

build_image_png <- function(x, force = FALSE, type) {
  set_gdal_envs()
  test <- try({
    dsn <- x[["outfile"]]
    if (length(dsn) > 1) {
      print("bad")
      print(dsn)
    }
    set_gdal_envs()
    
    if (is.na(dsn)) return(NA_character_)
    #gsub("tif$", "png", dsn)
    outpng <- gsub("\\.tif$", sprintf("_%s.png", type),  dsn)
    if (gdalraster::vsi_stat(outpng, "exists")) {
      if (!force) {
        return(outpng)  ## silently ignore
      }
    }
    Sys.unsetenv("AWS_NO_SIGN_REQUEST")
    if (!fs::dir_exists(dirname(outpng))) {
      if (!is_cloud(outpng))  {
        fs::dir_create(dirname(outpng))
      }
    }
    r <- terra::rast(dsn, raw = TRUE)
    if (type == "q128") {
      r <- stretch_q128(r)
    }
    if (type == "histeq") {
      r <- stretch_histeq(r)
    }
    if (type == "stretch") {
      r <- terra::stretch(r)
    }
    terra::writeRaster(r, outpng, 
                       overwrite = TRUE, datatype = "INT1U", NAflag = NA)
  })
  if (inherits(test, "try-error")) return(NA_character_)
  outpng
}

build_thumb <- function(dsn, force = FALSE, root = "/vsis3/estinel") {
  set_gdal_envs()
  test <- try({
    if (is.na(dsn)) {
      print("bad dsn!!")
      return(NA_character_)
    }
    outfile <- sub(root, paste0(root, "/thumbs"), dsn, fixed = TRUE)
    if (gdalraster::vsi_stat(outfile, "exists")) {
      if (!force) {
        return(outfile)
      }
    }
    ## bug #1973 don't use terra::resample here
    Sys.setenv(GDAL_PAM_ENABLED = "NO")
    on.exit(Sys.setenv(GDAL_PAM_ENABLED = "YES"), add = TRUE)
    trans <- gdalraster::translate(dsn, tf <- tempfile(fileext = ".png", tmpdir = "/vsimem"), cl_arg = c("-outsize", "12.5%", "12.5%"))
    con <- new(gdalraster::VSIFile, tf, "r")
    bytes <- con$ingest(-1)
    con$close()
    gdalraster::vsi_unlink(tf)
    vsi_write(bytes, outfile)
  })
  if (inherits(test, "try-error")) return(NA_character_)
  outfile
  
}
