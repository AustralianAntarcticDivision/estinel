# Settings shared by the pipeline, the workers and the scripts in pawsey/

estinel_config <- function() {
  list(
    bucket     = Sys.getenv("ESTINEL_BUCKET", "estinel"),
    # outputs go under this prefix in the bucket: "" is production, anything
    # else (e.g. "test/setonix") is a trial that cannot touch the live site
    prefix     = Sys.getenv("ESTINEL_PREFIX", ""),
    endpoint   = "https://projects.pawsey.org.au",
    provider   = "https://earth-search.aws.element84.com/v1/search",
    collection = "sentinel-2-c1-l2a",
    # re-query this many days before each marker: picks up scenes that failed
    # or reached the STAC catalogue late (finished scenes are skipped)
    lookback_days = as.integer(Sys.getenv("ESTINEL_LOOKBACK_DAYS", "10")),
    # process nearest to here first (Casey Station), newest first
    priority_lonlat = c(110.5267, -66.2825)
  )
}

vsi_root <- function(cfg = estinel_config()) {
  paste(c("/vsis3", cfg$bucket, if (nzchar(cfg$prefix)) cfg$prefix), collapse = "/")
}

url_root <- function(cfg = estinel_config()) sub("^/vsis3", cfg$endpoint, vsi_root(cfg))

#' GDAL settings for the Pawsey object store
#'
#' Keys come from PAWSEY_AWS_ACCESS_KEY_ID / PAWSEY_AWS_SECRET_ACCESS_KEY when
#' set, otherwise GDAL reads the profile named by AWS_PROFILE. GDAL does all the
#' reading, writing and listing, so this is the only place credentials matter.
set_gdal_envs <- function() {
  key <- Sys.getenv("PAWSEY_AWS_ACCESS_KEY_ID")
  if (nzchar(key)) {
    Sys.setenv(AWS_ACCESS_KEY_ID = key,
               AWS_SECRET_ACCESS_KEY = Sys.getenv("PAWSEY_AWS_SECRET_ACCESS_KEY"))
  } else if (!nzchar(Sys.getenv("AWS_PROFILE"))) {
    stop("no Pawsey credentials: set PAWSEY_AWS_ACCESS_KEY_ID and ",
         "PAWSEY_AWS_SECRET_ACCESS_KEY, or AWS_PROFILE")
  }
  Sys.setenv(
    AWS_REGION = "",
    AWS_S3_ENDPOINT = "https://projects.pawsey.org.au",
    AWS_VIRTUAL_HOSTING = "NO",
    CPL_VSIL_USE_TEMP_FILE_FOR_RANDOM_WRITE = "YES",
    GDAL_HTTP_MAX_RETRY = "4",
    GDAL_HTTP_RETRY_DELAY = "10"
  )
}
