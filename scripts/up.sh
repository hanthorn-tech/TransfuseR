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
sed -i '/^TRANSFUSER_BUILD=/d' .env
echo "TRANSFUSER_BUILD=\"$(cat VERSION 2>/dev/null || echo development)\"" >> .env
$DOCKER compose up -d db
./scripts/wait.sh db
./db/migrate.sh
$DOCKER compose up -d --build "$@"
./scripts/wait.sh
# The first administrator. With an external OIDC provider (OIDC_ISSUER set in .env) the accounts belong to that provider.
./scripts/create-admin.sh
