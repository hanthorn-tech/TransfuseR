#!/usr/bin/env bash
# Create the dummy demo data: DUMMY agencies, hospitals, users for every role, EMS responses with transfusions,
# hospital follow-up records and program forms. Running it again replaces the dummy data.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
export DOCKER

if [ "$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select count(*) from transfuser.agency where is_dummy")" != "0" ]; then
  echo "Dummy data is already loaded: removing it first."
  ./db/dummy/purge.sh >/dev/null
fi
echo "loading dummy data"
{ echo "begin;"; cat db/dummy/dummy_data.sql; echo "commit;"; } | $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null

# Sign-in users at the development OIDC provider, one for each dummy user in the database.
kc() { $DOCKER compose exec -T keycloak /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
kc config credentials --server http://localhost:8080 --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1
users=$($DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select username from transfuser.app_user where is_dummy order by username")
for u in $users; do
  kc create users -r transfuser -s "username=$u" -s enabled=true -s firstName=DUMMY -s "lastName=${u#dummy-}" \
    -s "email=$u@example.invalid" -s emailVerified=true >/dev/null 2>&1 || true
  kc set-password -r transfuser --username "$u" --new-password "$DUMMY_PASSWORD" >/dev/null 2>&1
done
$DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<'SQL'
select 'dummy data loaded: ' || (select count(*) from transfuser.agency where is_dummy) || ' agencies, '
  || (select count(*) from transfuser.facility where is_dummy) || ' hospitals, '
  || (select count(*) from transfuser.app_user where is_dummy) || ' users, '
  || (select count(*) from transfuser.ems_response where is_dummy) || ' EMS responses, '
  || (select count(*) from transfuser.transfusion where is_dummy) || ' transfusions, '
  || (select count(*) from transfuser.hospital_encounter where is_dummy) || ' follow-ups, '
  || (select count(*) from transfuser.agency_monthly_report where is_dummy) || ' monthly reports';
SQL
