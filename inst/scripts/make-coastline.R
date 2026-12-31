# inst/docs/coastline.json for the browser map: Natural Earth (public domain),
# 1:50m south of 58S, 1:110m elsewhere. A list of lines, each [lon, lat, lon, lat, ...]
lines <- function(x, digits) {
  g <- sf::st_cast(sf::st_geometry(x), "LINESTRING")
  lapply(g, function(l) { m <- round(unclass(l)[, 1:2], digits); m <- m[c(TRUE, rowSums(abs(diff(m))) > 0), , drop = FALSE]; c(t(m)) })
}
mlat <- function(l) mean(l[c(FALSE, TRUE)])
north <- Filter(function(l) mlat(l) > -58, lines(rnaturalearthdata::coastline110, 1))
south <- Filter(function(l) mlat(l) <= -58, lines(rnaturalearthdata::coastline50, 2))
out <- Filter(function(l) length(l) >= 6, c(north, south))
writeLines(jsonlite::toJSON(out, digits = 2), "inst/docs/coastline.json")
