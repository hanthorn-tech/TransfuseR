#!/usr/bin/env bash
# Start the development stack: database first, then the sign-in service, the web application and the dashboard.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/init-env.sh
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER
# The build shown in the web footer and on the dashboard. Kept in .env so Compose reads it however Docker is run.
sed -i '/^TRANSFUSER_BUILD=/d' .env
echo "TRANSFUSER_BUILD=\"$(cat VERSION 2>/dev/null || echo development)\"" >> .env
$DOCKER compose up -d db
./scripts/wait.sh db
# Keycloak's own database, separate from the TransfuseR database.
if [ "$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select count(*) from pg_database where datname = 'keycloak'")" = "0" ]; then
  $DOCKER compose exec -T db psql -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "create database keycloak"
fi
./db/migrate.sh
$DOCKER compose up -d --build "$@"
./scripts/wait.sh
# The bundled Keycloak: password policy, user management, and the first administrator.
# With another OIDC provider (OIDC_ISSUER set in .env) those belong to that provider.
if [ -z "${OIDC_ISSUER:-}" ]; then
  ./scripts/keycloak-setup.sh
  ./scripts/create-admin.sh
fi
