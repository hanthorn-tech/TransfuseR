# Run with: Rscript r/tests/testthat.R   (from the repository root, or inside the dashboard container)
library(testthat)
root <- if (dir.exists("r/R")) "r" else if (dir.exists("/srv/transfuser/r/R")) "/srv/transfuser/r" else ".."
for (f in list.files(file.path(root, "R"), full.names = TRUE)) source(f)
test_dir(file.path(root, "tests", "testthat"), stop_on_failure = TRUE)
