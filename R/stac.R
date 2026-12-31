# STAC queries and results

getstac_query_adaptive <- function(query_specs, provider, collection, limit = 300) {
  llnames <- c("lonmin", "lonmax", "latmin", "latmax")
  
  query_specs$provider <- provider
  query_specs$collection <- collection
  query_specs$query <- NA_character_
  
  for (i in seq_len(nrow(query_specs))) {
    llex <- unlist(query_specs[i, llnames])
    date <- c(query_specs$start[i], query_specs$end[i])
    
    href <- sds::stacit(llex, date, limit = limit, 
                        collections = collection, 
                        provider = provider)
    query_specs$query[i] <- href
  }
  
  query_specs
}

#' Fetch one STAC search. A failed request is an error, not "no imagery".
fetch_stac <- function(x, tries = 4) {
  js <- NULL
  for (i in seq_len(tries)) {
    js <- tryCatch(jsonlite::fromJSON(x$query), error = identity)
    if (!inherits(js, "error")) break
    if (i < tries) Sys.sleep(5 * 2^(i - 1))
  }
  if (inherits(js, "error")) stop("STAC search failed for ", x$location, ": ", conditionMessage(js))
  matched <- js$numberMatched %||% js$context$matched
  got <- NROW(js$features)
  if (!is.null(matched) && matched > got) warning(x$location, ": search matched ", matched, " but returned ", got)
  stac_items(js, x)
}

#' One row per STAC item: the site's columns, asset links and solar day
stac_items <- function(js, site) {
  if (NROW(js$features) < 1) return(NULL)
  p <- js$features$properties
  items <- tibble::as_tibble(lapply(js$features$assets, function(a) a$href))
  items$datetime <- as.POSIXct(strptime(p$datetime, "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC"))
  lon <- p$`proj:centroid`$lon %||% vapply(js$features$bbox, function(b) mean(b[c(1, 3)]), 0)
  # local solar time, then the nearest midnight: file names depend on this
  items$solarday <- as.Date(round(items$datetime - lon / 15 * 3600, "days"))
  dplyr::bind_cols(site[rep(1L, nrow(items)), setdiff(names(site), names(items))], items)
}
