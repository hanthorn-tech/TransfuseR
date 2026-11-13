#!/usr/bin/env bash
# Apply db/migrations/*.sql, in order, to the development database. Each file runs once, in one transaction.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
psql() { $DOCKER compose exec -T db psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"; }

have_table=$(psql -At -c "select to_regclass('transfuser.schema_migration') is not null")
for file in db/migrations/*.sql; do
  name=$(basename "$file")
  if [ "$have_table" = "t" ] && [ "$(psql -At -c "select count(*) from transfuser.schema_migration where filename = '$name'")" != "0" ]; then
    continue
  fi
  echo "applying $name"
  { echo "begin;"; cat "$file"; echo "insert into transfuser.schema_migration (filename) values ('$name'); commit;"; } | psql
  have_table=t
done
# Login passwords come from .env, never from the repository.
psql -v app_pw="$APP_DB_PASSWORD" -v report_pw="$REPORT_DB_PASSWORD" -v owner="$POSTGRES_USER" -v owner_pw="$POSTGRES_PASSWORD" <<'SQL'
alter role transfuser_app login password :'app_pw';
alter role transfuser_report login password :'report_pw';
alter role :"owner" password :'owner_pw';
SQL
echo "database is up to date"
