# estinel: Sentinel-2 imagery for a list of sites, published on Pawsey.
#
#   sites -> STAC search -> one branch per scene (site x solar day)
#         -> markers -> catalogue of everything in the bucket
#
# The bucket is the memory: scenes already there are skipped and the markers
# say where each site is up to, so the _targets store can be deleted any time.
# Settings: R/config.R. Running it on Setonix: pawsey/README.md
library(targets)

tar_source()
set_gdal_envs()
cfg <- estinel_config()
workers <- as.integer(Sys.getenv("ESTINEL_WORKERS", "6"))

# thumbnails already fetched; safe to delete, the next run fetches them again
thumbs <- normalizePath(file.path(tar_config_get("store"), "user", "thumbs"), mustWork = FALSE)

tar_option_set(
  controller = if (workers > 1) crew::crew_controller_local(workers = workers, seconds_idle = 60),
  format = "qs",
  packages = c("gdalraster", "terra", "vapour"),
  storage = "worker", retrieval = "worker",
  cue = tar_cue(mode = "always")
)

list(
  tar_target(locations, select_locations(read_locations(), Sys.getenv("ESTINEL_LOCATIONS", "ALL")),
             deployment = "main"),
  tar_target(windows, dplyr::bind_rows(lapply(seq_len(nrow(locations)), function(i) mk_spatial_window(locations[i, ]))),
             deployment = "main"),
  tar_target(markers, read_markers(vsi_root(cfg), locations), deployment = "main"),
  tar_target(queries, getstac_query_adaptive(
    prepare_queries(windows, markers, lookback_days = cfg$lookback_days), cfg$provider, cfg$collection),
    deployment = "main"),
  tar_target(stac, fetch_stac(queries), pattern = map(queries)),

  # nearest to Casey first, newest first
  tar_target(scenes, order_scenes(stac, cfg$priority_lonlat), iteration = "group", deployment = "main"),
  tar_target(made, process_scene(scenes, vsi_root(cfg)), pattern = map(scenes)),
  tar_target(checked, check_scenes(made), deployment = "main"),

  # progress is saved before publishing, so a publishing fault cannot lose it
  tar_target(marked, write_markers(vsi_root(cfg), next_markers(checked, markers)), deployment = "main"),

  tar_target(years, {marked; list_years(vsi_root(cfg), cfg$collection)}, deployment = "main"),
  tar_target(images, list_images(vsi_root(cfg), cfg$collection, years), pattern = map(years)),
  tar_target(catalog, make_catalog(images, read_locations()), deployment = "main"),
  # which images show the ground, for the map's timeline
  tar_target(by_site, unname(split(catalog, catalog$location)), iteration = "list", deployment = "main"),
  tar_target(clear, site_clear(by_site, vsi_root(cfg), cfg$collection, thumbs), pattern = map(by_site)),
  tar_target(published, publish_catalog(dplyr::left_join(catalog, clear, by = c("location", "solarday")),
                                        vsi_root(cfg), cfg$collection, url_root(cfg)),
             deployment = "main")
)
