#!/usr/bin/env bash
# Rebuild the place and county name lookups (r/data/places.csv, r/data/counties.csv) from the USGS and Census Bureau lists.
#   scripts/build-places.sh GA AL      the states whose places are listed (default: GA AL)
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER=${DOCKER:-docker}
states=("${@:-GA AL}"); [ $# -eq 0 ] && states=(GA AL)
$DOCKER compose exec -T shiny Rscript /srv/transfuser/r/import/build_places.R counties > r/data/counties.csv
$DOCKER compose exec -T shiny Rscript /srv/transfuser/r/import/build_places.R places "${states[@]}" > r/data/places.csv
wc -l r/data/counties.csv r/data/places.csv
