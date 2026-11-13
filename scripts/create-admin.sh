#!/usr/bin/env bash
# First administrator. When no real (non-demo) Admin exists, create the account "admin" with a generated
# temporary password and give it the Admin role. The password is shown once and must be changed at first sign-in.
#   scripts/create-admin.sh          create the first administrator if there is none
#   scripts/create-admin.sh reset    give "admin" a new temporary password
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
sql() { $DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$1"; }
kc() { $DOCKER compose exec -T keycloak /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
password() { echo "Tf-$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 10)-$(( RANDOM % 90 + 10 ))!"; }

if [ "${1:-}" != "reset" ] && [ "$(sql "select count(*) from transfuser.user_grant where role = 'admin' and not is_demo")" != "0" ]; then
  exit 0
fi
kc config credentials --server "http://localhost:8080${KEYCLOAK_PATH:-}" --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1
pw=$(password)
kc create users -r transfuser -s username=admin -s enabled=true -s firstName=System -s lastName=Administrator >/dev/null 2>&1 || true
kc set-password -r transfuser --username admin --new-password "$pw" --temporary >/dev/null
sql "insert into transfuser.app_user (username, first_name, last_name, display_name) values ('admin', 'System', 'Administrator', 'System Administrator') on conflict (username) do nothing" >/dev/null
sql "insert into transfuser.user_grant (user_id, role) select id, 'admin' from transfuser.app_user where username = 'admin' on conflict do nothing" >/dev/null
cat <<INFO

First administrator
-------------------
  Username:            admin
  Temporary password:  $pw
  You will be asked to choose a new password at the first sign-in. This password is not stored anywhere:
  write it down now. To get a new one later, run: scripts/create-admin.sh reset

INFO
