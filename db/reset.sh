#!/usr/bin/env bash
# Development only: drop the TransfuseR schemas and rebuild them from db/migrations.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
$DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  -c "drop schema if exists transfuser cascade; drop schema if exists transfuser_phi cascade;"
exec ./db/migrate.sh
