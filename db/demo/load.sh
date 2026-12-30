#!/usr/bin/env bash
# Create the demo data: DEMO agencies, hospitals, users for every role, EMS responses with transfusions,
# hospital follow-up records and program forms. Running it again replaces the demo data.
set -euo pipefail
cd "$(dirname "$0")/../.."
./scripts/demo-admin-password.sh env   # an .env from an earlier version has no DEMO_ADMIN_PASSWORD yet
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER

if [ "$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select count(*) from transfuser.agency where is_demo")" != "0" ]; then
  echo "Demo data is already loaded: removing it first."
  ./db/demo/purge.sh >/dev/null
fi
# DEMO_SET=statewide (default): fictional agencies, hospitals and suppliers across Georgia, October 2024 to October 2026.
# DEMO_SET=henry: the small Henry County set of the first release (last 12 months, three agencies).
demo_file="db/demo/demo_data_${DEMO_SET:-statewide}.sql"
[ -f "$demo_file" ] || { echo "No demo data set at $demo_file"; exit 1; }
echo "loading demo data ($demo_file)"
{ echo "begin;"; cat "$demo_file"; echo "commit;"; } | $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null

# The demo accounts share DEMO_PASSWORD, except the demo administrator, who has DEMO_ADMIN_PASSWORD. The demo has no password tools.
# One transaction: the administrator never has the shared password.
[ -n "${DEMO_PASSWORD:-}" ] || { echo "DEMO_PASSWORD is not set in .env"; exit 1; }
$DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  -c "select 'demo sign-in accounts: ' || transfuser.local_set_demo_passwords('$DEMO_PASSWORD');
      select transfuser.local_store_password(u.id, '$DEMO_ADMIN_PASSWORD', false, false) from transfuser.app_user u
      where u.is_demo and exists (select 1 from transfuser.user_grant g where g.user_id = u.id and g.role = 'admin')"
# The copy that a demo without a password (DEMO_NO_PASSWORD=1) goes back to at every sign-out.
$DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select transfuser.demo_snapshot()" >/dev/null
$DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<'SQL'
select 'demo data loaded: ' || (select count(*) from transfuser.agency where is_demo) || ' agencies, '
  || (select count(*) from transfuser.facility where is_demo) || ' hospitals, '
  || (select count(*) from transfuser.app_user where is_demo) || ' users, '
  || (select count(*) from transfuser.ems_response where is_demo) || ' EMS responses, '
  || (select count(*) from transfuser.transfusion where is_demo) || ' transfusions, '
  || (select count(*) from transfuser.hospital_encounter where is_demo) || ' follow-ups, '
  || (select count(*) from transfuser.agency_monthly_report where is_demo) || ' monthly reports';
SQL
