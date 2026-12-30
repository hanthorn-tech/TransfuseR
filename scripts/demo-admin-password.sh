#!/usr/bin/env bash
# The password of the demo administrators (demo-admin, and any other demo account with the Admin role). It is kept apart from
# DEMO_PASSWORD, which every other demo account shares, so a demo login that is given out does not open the Admin account.
#   scripts/demo-admin-password.sh          apply DEMO_ADMIN_PASSWORD from .env to the running demo (made first if missing), and show it
#   scripts/demo-admin-password.sh reset    make a new one, apply it and show it
#   scripts/demo-admin-password.sh env      only make sure that .env has one (used by db/demo/load.sh)
# With an external OIDC provider the accounts belong to that provider, and nothing is applied.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ''|reset|env) ;; *) echo "usage: scripts/demo-admin-password.sh [reset|env]"; exit 2 ;; esac
[ -f .env ] || { echo "There is no .env yet: start TransfuseR first."; exit 1; }
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}

if [ "${1:-}" = "reset" ] || [ -z "${DEMO_ADMIN_PASSWORD:-}" ]; then
  DEMO_ADMIN_PASSWORD="Demo-Admin-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')-1!"
  { grep -v '^DEMO_ADMIN_PASSWORD=' .env > .env.tmp || true; }
  # A .env whose last line has no line break must not swallow the new setting.
  [ -z "$(tail -c 1 .env.tmp)" ] || echo >> .env.tmp
  echo "DEMO_ADMIN_PASSWORD=$DEMO_ADMIN_PASSWORD" >> .env.tmp
  chmod 600 .env.tmp && mv .env.tmp .env
fi
if [ "$DEMO_ADMIN_PASSWORD" = "${DEMO_PASSWORD:-}" ]; then
  echo "DEMO_ADMIN_PASSWORD must differ from DEMO_PASSWORD in .env"; exit 1
fi
[ "${1:-}" != "env" ] || exit 0
[ -z "${OIDC_ISSUER:-}" ] || { echo "Sign-in belongs to your OIDC provider: set the password there."; exit 0; }

# local_store_password is an owner-only function: the web application cannot call it.
names=$($DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v pw="$DEMO_ADMIN_PASSWORD" <<'SQL'
with admins as materialized (
  select u.id, u.username from transfuser.app_user u
  where u.is_demo and exists (select 1 from transfuser.user_grant g where g.user_id = u.id and g.role = 'admin'))
select username from admins, lateral (select transfuser.local_store_password(admins.id, :'pw', false, false)) set_password order by username;
SQL
)
[ -n "$names" ] || { echo "The demo data is not loaded: there is no demo administrator."; exit 1; }
echo "Demo administrator: $(echo $names)"
echo "Password:           $DEMO_ADMIN_PASSWORD"
echo "Someone who is already signed in stays signed in until their session ends."
