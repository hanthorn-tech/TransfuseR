# Third-party notices

TransfuseR's own code is released under the MIT License (see `LICENSE`). It runs on, and is built from, software and data that
others publish under their own terms. This file lists what asks for a notice. `AUTHORSHIP.md` has the full table of technologies and
their licenses.

## Included in this repository

- **Antonio typeface** (`web/src/app/fonts/`). Copyright 2020 The Antonio Project Authors
  (https://github.com/googlefonts/antonio). SIL Open Font License 1.1; the license is in `web/src/app/fonts/OFL.txt`
  and must stay with the font files.
- **ZIP code centroids** (`r/data/zcta_centroids.csv`): US Census Bureau Gazetteer, ZIP Code Tabulation Areas. Public domain.
- **Place and county names** (`r/data/places.csv`, `r/data/counties.csv`): the US Geological Survey Geographic Names Information
  System (GNIS) and the US Census Bureau county list. Public domain.

## Used at run time or when building

- **OpenStreetMap.** The dashboard map and the map in the PDF reports show map tiles from OpenStreetMap. Map data
  (c) OpenStreetMap contributors, available under the Open Database License (https://www.openstreetmap.org/copyright). The
  credit appears on the map. Tiles are fetched at run time, are not redistributed with TransfuseR, and are subject to the
  OpenStreetMap tile usage policy (https://operations.osmfoundation.org/policies/tiles/): a program with heavy use should run
  its own tile server.
- **Keycloak** 26 (Apache License 2.0, not modified), used unmodified from its published container image.
- **PostgreSQL** 16 (PostgreSQL License), from its published container image.
- **Node.js packages** (Next.js, React, NextAuth.js, `pg`, `jose` and their dependencies): MIT, ISC, Apache-2.0 and similar permissive
  licenses. Each package carries its own license file in `node_modules`, which is inside the web container image.
- **R and R packages** (Shiny, DT, R Markdown, knitr, ggplot2, plotly, DBI, RPostgres and others) in the dashboard container image,
  with TinyTeX / TeX Live for the PDF reports. Several are GPL-licensed. They are used unmodified from CRAN and the
  `rocker/shiny-verse` image; their source is available from CRAN (https://cran.r-project.org) and from the Rocker project
  (https://rocker-project.org). TransfuseR's own R code runs on them as a separate program and is MIT-licensed.

## Bundled in the Windows edition package

The Windows package (built by `scripts/package-windows.sh`, not kept in this repository) contains unmodified Windows builds
of PostgreSQL 16 (PostgreSQL License), Keycloak 26.0.8 (Apache-2.0), Eclipse Temurin JRE 21 (GPL-2.0 with the Classpath
Exception), Node.js 22 (MIT), pandoc (GPL-2 or later; source at https://github.com/jgm/pandoc) and TinyTeX (GPL-2; TeX Live
components under their own licenses). Each keeps its own license files in the package. Setup installs R packages from CRAN
under their own licenses; R itself is not bundled.

## Standards, names and measures

The SEMSTAR metrics and definitions are the work of the SEMSTAR investigators and are credited in `AUTHORSHIP.md` and on the
dashboard. TransfuseR is not a product of the SEMSTAR project and does not imply its endorsement.
