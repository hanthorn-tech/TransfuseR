#!/usr/bin/env bash
# Remove every demo row (is_demo = true), including the demo users and their sign-in accounts.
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
  # The copy that a demo without a password goes back to.
  echo "drop schema if exists transfuser_demo cascade;"
  echo "commit;"
} | $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" | tee /tmp/transfuser-purge.$$ | grep -v "^PURGE_"
grep -q PURGE_OK /tmp/transfuser-purge.$$ || { rm -f /tmp/transfuser-purge.$$; echo "Some demo rows were not removed."; exit 1; }
rm -f /tmp/transfuser-purge.$$

echo "All demo data removed."
