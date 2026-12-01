#!/usr/bin/env bash
# Wait until the development services answer.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
wait_for() { # name, command...
  local name=$1; shift
  printf 'waiting for %s ' "$name"
  for _ in $(seq 1 120); do
    if "$@" >/dev/null 2>&1; then echo ok; return 0; fi
    printf '.'; sleep 2
  done
  echo " timed out"; return 1
}
wait_for database $DOCKER compose exec -T db pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"
case "${1:-all}" in
  db) exit 0 ;;
esac
wait_for "sign-in service" curl -sf "http://localhost:${KEYCLOAK_PORT}${KEYCLOAK_PATH:-}/realms/transfuser/.well-known/openid-configuration"
wait_for "web application" curl -sf -o /dev/null "http://localhost:${WEB_PORT}/login"
wait_for dashboard curl -sf -o /dev/null "http://localhost:${SHINY_PORT}/"
