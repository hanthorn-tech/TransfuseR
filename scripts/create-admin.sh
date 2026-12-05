#!/usr/bin/env bash
# First administrator. When no real (non-demo) Admin exists, create the account "admin" with a generated
# temporary password and give it the Admin role. The password is shown once and must be changed at first sign-in.
#   scripts/create-admin.sh          create the first administrator if there is none
#   scripts/create-admin.sh reset    give "admin" a new temporary password
# With an external OIDC provider (OIDC_ISSUER set in .env) the accounts belong to that provider and this script does nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
[ -z "${OIDC_ISSUER:-}" ] || exit 0
sql() { $DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$1"; }
password() { echo "Tf-$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 10)-$(( RANDOM % 90 + 10 ))!"; }

if [ "${1:-}" != "reset" ] && [ "$(sql "select count(*) from transfuser.user_grant where role = 'admin' and not is_demo")" != "0" ]; then
  exit 0
fi
pw=$(password)
sql "select transfuser.local_bootstrap_admin('admin', '$pw')" >/dev/null
cat <<INFO

First administrator
-------------------
  Username:            admin
  Temporary password:  $pw
  You will be asked to choose a new password at the first sign-in. This password is not stored anywhere:
  write it down now. To get a new one later, run: scripts/create-admin.sh reset

INFO
