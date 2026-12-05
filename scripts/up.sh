#!/usr/bin/env bash
# Start the development stack: database first, then the web application and the dashboard.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/init-env.sh
# Free ports: any default port that another program uses is replaced by the next free one in .env.
./scripts/ports.sh
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER
# The build shown in the web footer and on the dashboard. Kept in .env so Compose reads it however Docker is run.
{ grep -v '^TRANSFUSER_BUILD=' .env > .env.tmp || true; } && mv .env.tmp .env && chmod 600 .env
echo "TRANSFUSER_BUILD=\"$(cat VERSION 2>/dev/null || echo development)\"" >> .env
$DOCKER compose up -d db
./scripts/wait.sh db
./db/migrate.sh
# From a source checkout the web and dashboard images are built here; the Docker package (no web/ folder) pulls the published ones.
BUILD=--build; [ -f web/Dockerfile ] || BUILD=
$DOCKER compose up -d $BUILD "$@"
./scripts/wait.sh
# The first administrator. With an external OIDC provider (OIDC_ISSUER set in .env) the accounts belong to that provider.
./scripts/create-admin.sh
