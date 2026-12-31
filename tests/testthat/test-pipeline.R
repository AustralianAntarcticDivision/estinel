site <- function(n = 1, ...) tibble::tibble(SITE_ID = paste0("s", seq_len(n)), location = paste0("L", seq_len(n)), lon = 110.5, lat = -66.3, ...)
D <- as.Date

test_that("locations are valid and ids are stable", {
  x <- read_locations(testthat::test_path("../../inst/extdata/locations.csv"), private = "")
  expect_gt(nrow(x), 70)
  # changing how ids are made would orphan every marker in the bucket
  expect_equal(x$SITE_ID[x$location == "Casey_Station"], "site_01be423e")
  expect_error(read_locations(testthat::test_path("../../inst/extdata/locations.csv"), private = "nope.csv"), "not found")
  expect_error(select_locations(x, "Atlantis"), "unknown")
  expect_equal(select_locations(x, "Hobart, Casey_Station")$location, c("Hobart", "Casey_Station"))
})

test_that("queries look back from the marker and split long spans", {
  now <- as.POSIXct("2026-12-30", tz = "UTC")  # so that no yearly piece starts on the last day
  q <- prepare_queries(site(2), tibble::tibble(SITE_ID = c("s1", "s2"), location = c("L1", "L2"),
                                               last_solarday = D(c("2026-12-20", NA))), now)
  expect_equal(q$start_solarday[q$location == "L1"], D("2026-12-10"))
  expect_equal(sum(q$location == "L1"), 1)
  expect_equal(sum(q$location == "L2"), 12)
  expect_true(all(q$start < q$end))
  expect_gt(max(q$end), "2027-01-01")
})

test_that("markers never go backwards and ignore failures", {
  s <- tibble::tibble(SITE_ID = "s1", location = "L1", solarday = D(c("2026-12-05", "2026-12-09")), ok = c(TRUE, FALSE))
  m <- tibble::tibble(SITE_ID = "s1", location = "L1", last_solarday = D("2026-12-08"))
  expect_equal(next_markers(s, m)$last_solarday, D("2026-12-08"))
  m$last_solarday <- D(NA)
  expect_equal(next_markers(s, m)$last_solarday, D("2026-12-05"))
})

test_that("scenes run nearest to Casey first, then newest", {
  s <- tibble::tibble(location = c("Hobart", "Casey", "Casey", "Casey"), lon = c(147.3, 110.5, 110.5, 110.5), lat = c(-42.9, -66.3, -66.3, -66.3),
                      solarday = D(c("2026-12-31", "2026-12-01", "2026-12-29", "2026-12-29")), start_solarday = D("2026-11-01"), red = letters[1:4])
  o <- order_scenes(s, c(110.5267, -66.2825))
  expect_equal(o$tar_group, c(1, 1, 2, 3))
  expect_equal(o$location, c("Casey", "Casey", "Casey", "Hobart"))
  expect_equal(o$solarday[1], D("2026-12-29"))
})

test_that("an outage stops the run, a few failures do not", {
  s <- tibble::tibble(ok = rep(c(TRUE, FALSE), c(2, 10)), error = "x")
  expect_error(suppressMessages(check_scenes(s)), "most scenes failed")
  expect_no_error(suppressMessages(check_scenes(s[1:4, ])))
})

test_that("an image with a missing view is kept but marked", {
  st <- "12/29/Khan Yunis_2026-12-29"
  f <- paste0(st, c(".tif", "_scl.tif", "_q128.png", "_histeq.png", "_stretch.png"))
  expect_equal(parse_images(f)$location, "Khan Yunis")
  expect_true(parse_images(f)$complete)
  expect_false(parse_images(f[-5])$complete)
})

test_that("catalogue JSON keeps the shape the browser reads", {
  x <- tibble::tibble(location = c("A", "A", "A", "B"), SITE_ID = c("s1", "s1", "s1", "s2"),
                      purpose = c("base,heard", "base,heard", "base,heard", "none"),
                      lon = c(110.5, 110.5, 110.5, 0), lat = -66.3, radiusx = 3000, radiusy = 2000, complete = c(TRUE, TRUE, FALSE, TRUE),
                      solarday = D(c("2026-12-28", "2026-12-29", "2026-12-30", "2026-12-29")))
  j <- jsonlite::fromJSON(catalog_json(x, "c", "https://h/b"), simplifyVector = FALSE)$locations
  expect_length(j, 2)
  expect_equal(unlist(j[[1]]$purpose), c("base", "heard"))
  expect_equal(j[[1]]$lon, 110.5)
  expect_true(j[[1]]$near_casey)
  expect_false(j[[2]]$near_casey)
  expect_equal(j[[2]]$lat, -66.3)
  expect_length(j[[1]]$images, 2)  # the empty image is hidden
  m <- jsonlite::fromJSON(sites_json(x, "c", "https://h/b"), simplifyVector = FALSE)
  expect_equal(vapply(m$sites, `[[`, "", "name"), c("A", "B"))
  expect_equal(m$sites[[1]]$size, 6000)
  expect_equal(m$base, "https://h/b")
  expect_equal(vapply(m$sites, `[[`, "", "id"), vapply(j, `[[`, "", "id"))
  expect_true(m$sites[[1]]$near_casey)
  expect_equal(m$sites[[1]]$purpose, list("base", "heard"))
  expect_equal(as.Date(unlist(m$sites[[1]]$days)), D(c("2026-12-28", "2026-12-29")))
  expect_length(m$sites[[2]]$days, 1)  # still an array
  im <- j[[1]]$images[[2]]
  expect_equal(im$date, "2026-12-29")
  expect_equal(im$url$view_hist, "https://h/b/c/2026/12/29/A_2026-12-29_histeq.png")
  expect_equal(im$thumbnail$view_q128, "https://h/b/thumbs/c/2026/12/29/A_2026-12-29_q128.png")
  expect_equal(im$download, "https://h/b/c/2026/12/29/A_2026-12-29.tif")
})
