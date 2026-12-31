# make the missing views of images already in the bucket: repair.R <workers>
targets::tar_source()
cfg <- estinel_config(); root <- vsi_root(cfg)
cl <- parallel::makePSOCKcluster(as.integer(commandArgs(TRUE)[1]))
invisible(parallel::clusterEvalQ(cl, { targets::tar_source(); set_gdal_envs() }))
parallel::clusterExport(cl, c("cfg", "root"))
im <- dplyr::bind_rows(parallel::parLapplyLB(cl, list_years(root, cfg$collection), function(y) list_images(root, cfg$collection, y)))
im <- im[!im$complete & im$location %in% read_locations()$location, ]
tif <- sprintf("%s/%s/%s/%s_%s.tif", root, cfg$collection, format(im$solarday, "%Y/%m/%d"), im$location, im$solarday)
message(length(tif), " images with a missing view")
out <- unlist(parallel::parLapplyLB(cl, tif, function(f) tryCatch({ build_views(f, root); "made" }, error = conditionMessage)))
print(table(out))
