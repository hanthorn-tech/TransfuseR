#!/usr/bin/env bash
# Start the development stack: database first, then the sign-in service, the web application and the dashboard.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/init-env.sh
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER
$DOCKER compose up -d db
./scripts/wait.sh db
# Keycloak's own database, separate from the TransfuseR database.
if [ "$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select count(*) from pg_database where datname = 'keycloak'")" = "0" ]; then
  $DOCKER compose exec -T db psql -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "create database keycloak"
fi
./db/migrate.sh
$DOCKER compose up -d --build "$@"
./scripts/wait.sh
