#!/usr/bin/env bash
# Rebuild and restart the web application and the dashboard, and show the current build (VERSION) in their footers.
# Use this after pulling or changing code on a running stack: `docker compose up -d --build` alone leaves the old build in the footer.
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER=${DOCKER:-docker}
{ grep -v '^TRANSFUSER_BUILD=' .env > .env.tmp || true; } && mv .env.tmp .env && chmod 600 .env
echo "TRANSFUSER_BUILD=\"$(cat VERSION)\"" >> .env
$DOCKER compose up -d --build web shiny importer
./scripts/wait.sh
echo "running build: $(cat VERSION)"
