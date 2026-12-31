# offline tests, from the repo root:  Rscript tests/testthat.R
targets::tar_source()
testthat::test_dir("tests/testthat", env = globalenv(), stop_on_failure = TRUE)
