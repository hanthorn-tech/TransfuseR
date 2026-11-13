#!/usr/bin/env bash
# Create the demo data: DEMO agencies, hospitals, users for every role, EMS responses with transfusions,
# hospital follow-up records and program forms. Running it again replaces the demo data.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER

if [ "$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select count(*) from transfuser.agency where is_demo")" != "0" ]; then
  echo "Demo data is already loaded: removing it first."
  ./db/demo/purge.sh >/dev/null
fi
echo "loading demo data"
{ echo "begin;"; cat db/demo/demo_data.sql; echo "commit;"; } | $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null

# Sign-in users at the development OIDC provider, one for each demo user in the database.
kc() { $DOCKER compose exec -T keycloak /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
kc config credentials --server "http://localhost:8080${KEYCLOAK_PATH:-}" --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1
# Sign-in users left from an earlier load are removed first: setting the same password again would break the
# rule against reusing a password.
for id in $(kc get users -r transfuser -q search='demo-*' -q max=500 --fields id,username --format csv --noquotes 2>/dev/null | awk -F, '$2 ~ /^demo-/ {print $1}'); do
  kc delete "users/$id" -r transfuser >/dev/null 2>&1 || true
done
# The demo password may be short and simple so it is easy to share. The password rules of the sign-in service are meant
# for real accounts, so they are lifted while the demo users are made and put back after (scripts/keycloak-setup.sh).
kc update realms/transfuser -s passwordPolicy= >/dev/null 2>&1
trap './scripts/keycloak-setup.sh >/dev/null 2>&1' EXIT
$DOCKER compose exec -T db psql -At -F '|' -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -c "select username, coalesce(first_name, 'DEMO'), coalesce(last_name, username), email from transfuser.app_user where is_demo order by username" |
while IFS='|' read -r u first last email; do
  kc create users -r transfuser -s "username=$u" -s enabled=true -s "firstName=$first" -s "lastName=$last" \
    -s "email=$email" -s emailVerified=true >/dev/null 2>&1 </dev/null || true
  kc set-password -r transfuser --username "$u" --new-password "$DEMO_PASSWORD" >/dev/null 2>&1 </dev/null \
    || { echo "could not set the password of $u"; exit 1; }
done
$DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<'SQL'
select 'demo data loaded: ' || (select count(*) from transfuser.agency where is_demo) || ' agencies, '
  || (select count(*) from transfuser.facility where is_demo) || ' hospitals, '
  || (select count(*) from transfuser.app_user where is_demo) || ' users, '
  || (select count(*) from transfuser.ems_response where is_demo) || ' EMS responses, '
  || (select count(*) from transfuser.transfusion where is_demo) || ' transfusions, '
  || (select count(*) from transfuser.hospital_encounter where is_demo) || ' follow-ups, '
  || (select count(*) from transfuser.agency_monthly_report where is_demo) || ' monthly reports';
SQL
