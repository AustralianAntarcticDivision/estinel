# Whole-object reads and writes. GDAL reports a failed upload by return value,
# so check it: an unchecked write looks like success.

vsi_read <- function(path) {
  con <- new(gdalraster::VSIFile, path, "r")
  on.exit(con$close())
  con$ingest(-1)
}

vsi_write <- function(bytes, path) {
  con <- new(gdalraster::VSIFile, path, "w")
  n <- con$write(bytes)
  closed <- con$close()
  if (as.numeric(n) != length(bytes) || closed != 0) stop("write failed: ", path)
  invisible(path)
}
