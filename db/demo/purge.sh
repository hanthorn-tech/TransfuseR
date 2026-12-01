#!/usr/bin/env bash
# Remove every demo row (is_demo = true) and the DEMO Keycloak test users.
# Safe to run when the demo data was only partly loaded, and safe to run twice.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
tables=$(grep -v '^\s*$' db/demo/purge_order.txt)

{
  echo "begin;"
  echo "create temporary table purge_count (ord serial, tbl text, before_rows bigint, after_rows bigint) on commit drop;"
  for t in $tables; do echo "insert into purge_count (tbl, before_rows) select '$t', count(*) from $t where is_demo;"; done
  for t in $tables; do echo "delete from $t where is_demo;"; done
  # Removing the demo users is itself written to the audit log: remove those rows too.
  echo "delete from transfuser.audit_log where is_demo;"
  for t in $tables; do echo "update purge_count set after_rows = (select count(*) from $t where is_demo) where tbl = '$t';"; done
  echo "\\echo 'Demo rows per table (before -> after):'"
  echo "select rpad(tbl, 44) || lpad(before_rows::text, 7) || ' -> ' || after_rows from purge_count order by ord;"
  echo "select 'TOTAL' || repeat(' ', 39) || lpad(sum(before_rows)::text, 7) || ' -> ' || sum(after_rows) from purge_count;"
  echo "select case when sum(after_rows) = 0 then 'PURGE_OK' else 'PURGE_INCOMPLETE' end from purge_count;"
  echo "commit;"
} | $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" | tee /tmp/transfuser-purge.$$ | grep -v "^PURGE_"
grep -q PURGE_OK /tmp/transfuser-purge.$$ || { rm -f /tmp/transfuser-purge.$$; echo "Some demo rows were not removed."; exit 1; }
rm -f /tmp/transfuser-purge.$$

# Keycloak test users
kc() { $DOCKER compose exec -T keycloak /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
if kc config credentials --server "http://localhost:8080${KEYCLOAK_PATH:-}" --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1; then
  ids=$(kc get users -r transfuser -q search='demo-*' -q max=500 --fields id,username --format csv --noquotes 2>/dev/null | awk -F, '$2 ~ /^demo-/ {print $1}')
  n=0
  for id in $ids; do kc delete "users/$id" -r transfuser >/dev/null 2>&1 && n=$((n + 1)); done
  left=$(kc get users -r transfuser -q search='demo-*' -q max=500 --fields username --format csv --noquotes 2>/dev/null | grep -c '^demo-' || true)
  echo "DEMO sign-in users removed: $n (left: $left)"
  account_id=$(kc get clients -r transfuser -q clientId=account --fields id --format csv --noquotes 2>/dev/null | tr -d '\r' | head -1)
  [ -n "$account_id" ] && { kc update "clients/$account_id" -r transfuser -s enabled=true >/dev/null 2>&1 || true; }
  kc update realms/transfuser -s 'displayNameHtml=' >/dev/null 2>&1 || true      # the demo notice of the sign-in form
  [ "$left" = "0" ] || { echo "Some DEMO sign-in users were not removed."; exit 1; }
else
  echo "Sign-in service not reachable: DEMO sign-in users were not removed. Start the stack and run this again."
  exit 1
fi
echo "All demo data removed."
