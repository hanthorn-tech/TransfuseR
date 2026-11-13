#!/usr/bin/env bash
# Print where the demo runs and how to sign in.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
cat <<INFO

TransfuseR demo is running
--------------------------
  Web application   ${PUBLIC_WEB_URL:-http://${PUBLIC_HOST}:${WEB_PORT}}
  Dashboard         open it from the Reports page of the web application (${PUBLIC_DASHBOARD_URL:-http://${PUBLIC_HOST}:${SHINY_PORT}})
  Sign-in service   ${PUBLIC_AUTH_URL:-http://${PUBLIC_HOST}:${KEYCLOAK_PORT}}  (Keycloak, development realm "transfuser")

Test logins (all DEMO users have the same password)
  Password: ${DEMO_PASSWORD}

INFO
$DOCKER compose exec -T db psql -At -F '|' -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "
  select u.username, coalesce(string_agg(o.label || coalesce(' @ ' || a.name, '') || coalesce(' @ ' || f.name, ''), '; ' order by o.sort_order, a.name, f.name), 'no grants')
  from transfuser.app_user u
  left join transfuser.user_grant g on g.user_id = u.id
  left join transfuser.choice_option o on o.set_code = 'local.role' and o.code = g.role
  left join transfuser.agency a on a.id = g.agency_id
  left join transfuser.facility f on f.id = g.facility_id
  where u.is_demo group by u.username order by min(o.sort_order) nulls last, u.username" |
  awk -F'|' '{ printf "  %-22s %s\n", $1, $2 }'
cat <<INFO

Administrator
  The account "admin" is the first administrator. Its temporary password was shown when the stack first started.
  For a new one:  make admin-password

Remove every demo record with:  make demo-clean
INFO
