#!/usr/bin/env bash
# Run an importer inside the dashboard container (plain R, no AI). The files are copied in for the run and removed after.
#   scripts/import.sh pcr   <folder> --user <username> [--source "Name of the ePCR"] [--dry-run]   (eso: the same, source ESO)
#   scripts/import.sh lists <agencies.csv> <facilities.csv> --user <username> [--state GA] [--dry-run]
# --demo marks what is imported as demo data (used by the tests). Add --dry-run first: it reports and changes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
what=${1:?"eso or lists"}; shift
tmp="/tmp/tf-import-$$"
$DOCKER compose exec -T shiny mkdir -p "$tmp"
trap '$DOCKER compose exec -T shiny rm -rf "$tmp"' EXIT
args=()
for a in "$@"; do
  if [ -e "$a" ]; then
    $DOCKER compose cp "$a" "shiny:$tmp/"; args+=("$tmp/$(basename "$a")")
  else args+=("$a"); fi
done
# The importer needs the owner role (the dashboard's own role is read-only).
$DOCKER compose exec -T -e PGUSER="$POSTGRES_USER" -e PGPASSWORD="$POSTGRES_PASSWORD" shiny \
  Rscript /srv/transfuser/r/import/run.R "$what" "${args[@]}"
