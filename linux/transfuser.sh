#!/usr/bin/env bash
# TransfuseR for Linux desktop (stand-alone). Runs everything on this computer, for this user, with no Docker and no
# administrator rights: PostgreSQL, the sign-in service (Keycloak on a bundled Java), the web application (bundled
# Node.js), and the dashboard, reports and import service on the R already installed on this computer.
#
#   transfuser.sh setup    install (or update) into ~/.local/share/TransfuseR and load the data file (run from the package folder)
#   transfuser.sh start    start everything and open the browser
#   transfuser.sh stop     stop everything
#   transfuser.sh status   show what is running
#
# Every service listens on 127.0.0.1 only. Ports can be changed with TFR_PORT_DB, TFR_PORT_SIGNIN, TFR_PORT_WEB,
# TFR_PORT_DASH and TFR_PORT_IMPORT. Secrets (database passwords, sign-in client secret) are kept in settings.env with
# permissions 600, readable only by this user.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DEST=${TFR_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/TransfuseR}
APP=$DEST/app
TOOLS=$DEST/tools
DATA=$DEST/data
PGDATA=$DATA/pgdata
RUN=$DATA/run
LOGS=$DATA/logs
RLIB=$DATA/Rlib
SETTINGS=$DATA/settings.env
PGBIN=$TOOLS/pgsql/usr/lib/postgresql/16/bin
PGBUNDLE=$TOOLS/pgsql/usr/lib/x86_64-linux-gnu-bundle
PORT_DB=${TFR_PORT_DB:-5433}
PORT_SIGNIN=${TFR_PORT_SIGNIN:-8180}
PORT_WEB=${TFR_PORT_WEB:-3101}
PORT_DASH=${TFR_PORT_DASH:-3939}
PORT_IMPORT=${TFR_PORT_IMPORT:-3840}
WEB_URL="http://127.0.0.1:$PORT_WEB"
RPKGS="shiny bslib ggplot2 plotly DT DBI RPostgres jsonlite openssl httpuv htmltools knitr rmarkdown png curl tinytex"

say()  { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
fail() { printf '\n%s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------ helpers
port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
wait_url() {   # url, seconds, what
  local deadline=$((SECONDS + $2)) code
  while [ "$SECONDS" -lt "$deadline" ]; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$1" || true)
    if [ -n "$code" ] && [ "$code" != "000" ] && [ "$code" -lt 500 ]; then return 0; fi
    sleep 2
  done
  fail "$3 did not start within $2 seconds. See the logs in $LOGS."
}
rscript_path() {
  if [ -n "${TFR_RSCRIPT:-}" ] && [ -x "$TFR_RSCRIPT" ]; then printf '%s' "$TFR_RSCRIPT"; return; fi
  command -v Rscript || true
}
new_secret() { openssl rand -hex "${1:-24}"; }
write_libpq_pc() {   # pkg-config description of the bundled libpq, with the rpath the compiled R packages need
  local pc=$TOOLS/pgsql/usr/lib/pkgconfig
  mkdir -p "$pc"
  cat > "$pc/libpq.pc" <<EOF
prefix=$TOOLS/pgsql/usr
includedir=\${prefix}/include/postgresql
libdir=\${prefix}/lib/x86_64-linux-gnu-bundle

Name: libpq
Description: PostgreSQL client library (bundled with TransfuseR)
Version: 16.15
Cflags: -I\${includedir}
Libs: -L\${libdir} -Wl,-rpath,\${libdir} -lpq
EOF
  ln -sf libpq.so.5 "$TOOLS/pgsql/usr/lib/x86_64-linux-gnu-bundle/libpq.so"
}
pgx() {   # run a PostgreSQL client or server tool from the bundle (its own libraries only)
  local exe=$1; shift
  LD_LIBRARY_PATH="$PGBUNDLE" "$PGBIN/$exe" "$@"
}
read_settings() {
  [ -f "$SETTINGS" ] || fail 'TransfuseR is not set up yet. Run "transfuser.sh setup" from the package folder first.'
  # shellcheck disable=SC1090
  . "$SETTINGS"
}
save_settings() {   # writes every variable named in the list, values are plain text, file mode 600
  umask 077
  : > "$SETTINGS.new"
  local k
  for k in "$@"; do printf "%s='%s'\n" "$k" "${!k}" >> "$SETTINGS.new"; done
  mv "$SETTINGS.new" "$SETTINGS"; chmod 600 "$SETTINGS"
}
launch() {   # name, working dir, command...   (output in the logs; the process ID is remembered)
  local name=$1 dir=$2; shift 2
  mkdir -p "$LOGS"
  ( cd "$dir" || exit 1; nohup "$@" >> "$LOGS/$name.log" 2>> "$LOGS/$name.err.log" </dev/null & echo $! > "$DATA/$name.pid" )
}
stop_named() {
  local f="$DATA/$1.pid" pid
  [ -f "$f" ] || return 0
  pid=$(tr -d '[:space:]' < "$f")
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 15); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$f"
}

# ------------------------------------------------------------------ the encrypted data file
# Format (scripts/windows-data.sh): "TFRDATA1" | salt (16) | iv (16) | iterations (4, big endian) | AES-256-CBC ciphertext |
# HMAC-SHA256 (32) over everything before it. Keys: PBKDF2-HMAC-SHA256(passphrase, salt, iterations) -> 64 bytes;
# the first 32 encrypt, the last 32 authenticate. A wrong passphrase fails the HMAC before anything is decrypted.
open_data_file() {   # data file, passphrase, output zip
  local in=$1 pass=$2 out=$3 size magic salt iv iter keyhex mac calc
  size=$(stat -c %s "$in")
  magic=$(head -c 8 "$in")
  [ "$magic" = "TFRDATA1" ] || fail "$in is not a TransfuseR data file."
  salt=$(dd if="$in" bs=1 skip=8 count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
  iv=$(dd if="$in" bs=1 skip=24 count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
  iter=$(dd if="$in" bs=1 skip=40 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
  iter=$((16#$iter))
  keyhex=$(OPENSSL_CONF=/dev/null openssl kdf -keylen 64 -kdfopt digest:SHA256 -kdfopt "pass:$pass" \
           -kdfopt "hexsalt:$salt" -kdfopt "iter:$iter" PBKDF2)
  keyhex=$(printf '%s' "$keyhex" | tr -d ':[:space:]')
  mac=$(tail -c 32 "$in" | od -An -tx1 | tr -d ' \n')
  calc=$(head -c $((size - 32)) "$in" | openssl dgst -sha256 -mac HMAC -macopt "hexkey:${keyhex:64:64}" | awk '{print $NF}')
  [ "$calc" = "$mac" ] || fail 'The passphrase is not right, or the data file is damaged.'
  tail -c +45 "$in" | head -c $((size - 44 - 32)) \
    | openssl enc -d -aes-256-cbc -K "${keyhex:0:64}" -iv "$iv" -out "$out"
}

# ------------------------------------------------------------------ start / stop / status
start_db() {
  port_open "$PORT_DB" && return 0
  mkdir -p "$RUN" && chmod 700 "$RUN"
  pgx pg_ctl -D "$PGDATA" -l "$LOGS/postgres.log" -w -t 60 start > /dev/null || fail "The database did not start. See $LOGS/postgres.log."
}

start_all() {
  read_settings
  local rs; rs=$(rscript_path)
  [ -n "$rs" ] || rs=${rscript:-}
  [ -n "$rs" ] && [ -x "$rs" ] || fail 'R was not found. Install R (https://cran.r-project.org) and run setup again.'
  mkdir -p "$LOGS"
  local common="PGHOST=127.0.0.1 PGPORT=$PORT_DB PGDATABASE=transfuser R_LIBS_USER=$RLIB R_LIBS=$RLIB \
TRANSFUSER_BUILD=$build TRANSFUSER_TIME_ZONE=$time_zone TRANSFUSER_R_DIR=$APP/r/R TRANSFUSER_IMPORT_DIR=$APP/r/import \
TRANSFUSER_TILE_CACHE=$DATA/tiles RSTUDIO_PANDOC=$TOOLS/pandoc/bin \
PATH=$TOOLS/pandoc/bin:$TOOLS/TinyTeX/bin/x86_64-linux:$PATH"
  local rscript=$rs

  step 'Starting the database'
  start_db

  if ! port_open "$PORT_SIGNIN"; then
    step 'Starting the sign-in service (the first start takes a minute or two)'
    launch signin "$TOOLS/keycloak" env JAVA_HOME="$TOOLS/jre" KC_DB=postgres \
      KC_DB_URL="jdbc:postgresql://127.0.0.1:$PORT_DB/keycloak" KC_DB_USERNAME="$db_owner" KC_DB_PASSWORD="$db_owner_password" \
      KC_HOSTNAME="http://127.0.0.1:$PORT_SIGNIN" KC_HTTP_HOST=127.0.0.1 KC_HTTP_PORT="$PORT_SIGNIN" KC_HTTP_ENABLED=true \
      KC_HOSTNAME_BACKCHANNEL_DYNAMIC=true "$TOOLS/keycloak/bin/kc.sh" start-dev
  fi
  wait_url "http://127.0.0.1:$PORT_SIGNIN/realms/transfuser/.well-known/openid-configuration" 300 'The sign-in service'

  if ! port_open "$PORT_IMPORT"; then
    step 'Starting the import service'
    launch import "$APP/r/import" env $common PGUSER="$db_owner" PGPASSWORD="$db_owner_password" \
      IMPORT_TOKEN="$import_token" IMPORT_HOST=127.0.0.1 IMPORT_PORT="$PORT_IMPORT" TRANSFUSER_UPLOAD_DIR="$DATA/uploads" \
      "$rscript" --vanilla "$APP/r/import/service.R"
  fi
  if ! port_open "$PORT_DASH"; then
    step 'Starting the dashboard'
    launch dashboard "$APP/shiny" env $common PGUSER=transfuser_report PGPASSWORD="$db_report_password" \
      TRANSFUSER_WEB_URL="$WEB_URL" \
      "$rscript" --vanilla -e "shiny::runApp('$APP/shiny', host = '127.0.0.1', port = $PORT_DASH, launch.browser = FALSE)"
  fi
  if ! port_open "$PORT_WEB"; then
    step 'Starting the web application'
    launch web "$APP/web" env NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT="$PORT_WEB" HOSTNAME=127.0.0.1 \
      DATABASE_URL="postgres://transfuser_app:$db_app_password@127.0.0.1:$PORT_DB/transfuser" \
      OIDC_ISSUER="http://127.0.0.1:$PORT_SIGNIN/realms/transfuser" OIDC_CLIENT_ID="$oidc_client_id" \
      OIDC_CLIENT_SECRET="$oidc_client_secret" NEXTAUTH_URL="$WEB_URL" NEXTAUTH_SECRET="$nextauth_secret" \
      DASHBOARD_URL="http://127.0.0.1:$PORT_DASH" IDP_MANAGEMENT=keycloak IDP_ADMIN_URL= BOOTSTRAP_ADMIN_USERNAME= \
      TRANSFUSER_BUILD="$build" IMPORT_URL="http://127.0.0.1:$PORT_IMPORT" IMPORT_TOKEN="$import_token" \
      "$TOOLS/node/bin/node" server.js
  fi
  wait_url "http://127.0.0.1:$PORT_IMPORT/" 120 'The import service'
  wait_url "http://127.0.0.1:$PORT_DASH/" 180 'The dashboard'
  wait_url "$WEB_URL/login" 120 'The web application'
  step "TransfuseR is running: $WEB_URL"
  if [ "${NOBROWSER:-0}" != 1 ] && command -v xdg-open >/dev/null 2>&1; then xdg-open "$WEB_URL" >/dev/null 2>&1 || true; fi
}

stop_all() {
  step 'Stopping TransfuseR'
  local n
  for n in web dashboard import signin; do stop_named "$n"; done
  if [ -f "$PGDATA/postmaster.pid" ]; then pgx pg_ctl -D "$PGDATA" -m fast -w stop > /dev/null || true; fi
  say 'TransfuseR is stopped. Your data is kept.'
}

show_status() {
  say "TransfuseR in $DEST"
  local name port
  for name in db:"$PORT_DB" signin:"$PORT_SIGNIN" web:"$PORT_WEB" dashboard:"$PORT_DASH" import:"$PORT_IMPORT"; do
    port=${name#*:}; name=${name%%:*}
    if port_open "$port"; then state=running; else state=stopped; fi
    printf '  %-10s 127.0.0.1:%-5s %s\n' "$name" "$port" "$state"
  done
  if [ -f "$SETTINGS" ]; then read_settings; say "  version    $build"; fi
  say "  logs       $LOGS"
}

# ------------------------------------------------------------------ setup
load_data() {   # rscript build
  local rscript=$1 build=$2 datafile=${TFR_DATA_FILE:-} pass work zip src manifest counts pwfile sum
  if [ -z "$datafile" ]; then datafile=$(ls "$HERE"/data/*.tfr 2>/dev/null | head -1 || true); fi
  [ -n "$datafile" ] && [ -f "$datafile" ] || fail 'The data file (data/*.tfr) was not found in the package.'
  step "Opening the data file $(basename "$datafile")"
  if [ -n "${TFR_PASSPHRASE_FILE:-}" ]; then pass=$(head -n1 "$TFR_PASSPHRASE_FILE"); else
    read -r -s -p 'Passphrase of the data file: ' pass; echo; fi
  work=$DATA/setup-tmp; rm -rf "$work"; mkdir -p "$work"; chmod 700 "$work"
  trap 'rm -rf "$work"' RETURN
  zip=$work/data.zip
  open_data_file "$datafile" "$pass" "$zip"; pass=
  unzip -q "$zip" -d "$work"; rm -f "$zip"
  manifest=$work/manifest.json
  counts=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['counts'])" "$manifest")
  say "  data from $(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['source_build'])" "$manifest"): $counts"
  while read -r f h; do
    sum=$(sha256sum "$work/$f" | cut -d' ' -f1)
    [ "$sum" = "$h" ] || fail "The data file is damaged ($f does not match its checksum)."
  done < <(python3 -c "import json,sys;[print(k,v) for k,v in json.load(open(sys.argv[1]))['files'].items()]" "$manifest")
  src=$work/settings.json
  step 'Creating the database'
  rm -rf "$PGDATA"; mkdir -p "$PGDATA" "$RUN" "$LOGS"; chmod 700 "$PGDATA" "$RUN"
  pwfile=$work/pw.txt; db_owner=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['db_owner'])" "$src")
  db_owner_password=$(new_secret 24); printf '%s' "$db_owner_password" > "$pwfile"
  pgx initdb -D "$PGDATA" -U "$db_owner" --pwfile="$pwfile" -E UTF8 --no-locale --auth=scram-sha-256 > "$LOGS/initdb.log" 2>&1 \
    || fail "The database could not be created. See $LOGS/initdb.log."
  rm -f "$pwfile"
  {
    echo "listen_addresses = '127.0.0.1'"
    echo "port = $PORT_DB"
    echo "unix_socket_directories = '$RUN'"
  } >> "$PGDATA/postgresql.conf"
  db_app_password=$(new_secret 24); db_report_password=$(new_secret 24)
  start_db
  export PGPASSWORD=$db_owner_password
  local psql_args=(-h 127.0.0.1 -p "$PORT_DB" -U "$db_owner" -v ON_ERROR_STOP=1 -q)
  pgx psql "${psql_args[@]}" -d postgres \
    -c "create database transfuser" -c "create database keycloak" \
    -c "create role transfuser_app login password '$db_app_password'" \
    -c "create role transfuser_report login password '$db_report_password'" > /dev/null \
    || fail 'The databases could not be created.'
  step 'Loading your data'
  local db
  for db in transfuser keycloak; do
    pgx pg_restore -h 127.0.0.1 -p "$PORT_DB" -U "$db_owner" -d "$db" --exit-on-error "$work/$db.dump" \
      || fail "The $db data could not be loaded."
  done
  local pcrs active
  pcrs=$(pgx psql "${psql_args[@]}" -At -d transfuser -c "select count(*) from transfuser.ems_response")
  active=$(pgx psql "${psql_args[@]}" -At -d transfuser -c "select count(*) from transfuser.app_user where active")
  say "  PCRs: $pcrs; active users: $active"
  unset PGPASSWORD
  time_zone=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get('time_zone') or 'America/New_York')" "$src")
  oidc_client_id=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['oidc_client_id'])" "$src")
  oidc_client_secret=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['oidc_client_secret'])" "$src")
  nextauth_secret=$(new_secret 32); import_token=$(new_secret 24)
  source_build=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['source_build'])" "$manifest")
  rm -rf "$work"
  save_settings build rscript time_zone source_build db_owner db_owner_password db_app_password db_report_password \
    oidc_client_id oidc_client_secret nextauth_secret import_token
  trap - RETURN
}

setup() {
  step 'Checking this computer'
  [ "$(uname -m)" = x86_64 ] || fail 'TransfuseR needs 64-bit (x86-64) Linux.'
  local f
  for f in openssl curl unzip python3 sha256sum; do command -v "$f" >/dev/null || fail "Install $f (for example: sudo apt install $f) and run setup again."; done
  [ -f "$HERE/payload/app.tar.gz" ] && [ -f "$HERE/payload/tools.tar.gz" ] \
    || fail 'Run setup from the unzipped TransfuseR package folder (payload/ was not found next to this script).'
  local rscript_found; rscript_found=$(rscript_path)
  [ -n "$rscript_found" ] || fail 'R was not found. Install R from https://cran.r-project.org (or your distribution) and run setup again.'
  local rscript=$rscript_found
  local rver; rver=$("$rscript" --vanilla -e 'cat(as.character(getRversion()))' 2>/dev/null)
  say "  R $rver ($rscript)"
  if [ "$(printf '%s\n4.3.0\n' "$rver" | sort -V | head -1)" != 4.3.0 ]; then fail "TransfuseR needs R 4.3 or later; this computer has R $rver."; fi
  local free_kb; free_kb=$(df -Pk "$(dirname "$DEST" 2>/dev/null || echo "$HOME")" 2>/dev/null | awk 'NR==2{print $4}')
  if [ -n "$free_kb" ] && [ "$free_kb" -lt $((4 * 1024 * 1024)) ]; then fail 'TransfuseR needs about 4 GB of free disk space.'; fi

  local have_data=0
  [ -f "$PGDATA/PG_VERSION" ] && have_data=1
  if [ -f "$SETTINGS" ] && port_open "$PORT_WEB"; then stop_all; fi
  for p in "$PORT_DB" "$PORT_SIGNIN" "$PORT_WEB" "$PORT_DASH" "$PORT_IMPORT"; do
    if port_open "$p"; then fail "Port $p on this computer is already in use by another program; TransfuseR needs it. Set TFR_PORT_... to other ports to change them."; fi
  done

  step "Installing into $DEST"
  mkdir -p "$DEST" "$DATA" "$LOGS" "$RLIB"
  rm -rf "$APP" "$TOOLS"
  tar -xzf "$HERE/payload/app.tar.gz" -C "$DEST"
  tar -xzf "$HERE/payload/tools.tar.gz" -C "$DEST"
  cp -f "$HERE/transfuser.sh" "$DEST/transfuser.sh"; chmod 755 "$DEST/transfuser.sh"
  cp -f "$HERE/README.txt" "$DEST/README.txt"
  build=$(head -n1 "$APP/VERSION" | sed 's/[[:space:]]*$//')
  say "  build $build"

  step 'Installing the R packages for the dashboard and reports (from CRAN, once)'
  # The PostgreSQL client library bundled with TransfuseR is used to compile RPostgres (headers and libpq only).
  write_libpq_pc
  local pk; pk=$(printf "'%s'," $RPKGS); pk=${pk%,}
  local codename; codename=$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-}")
  local repo='https://cloud.r-project.org'
  case "$codename" in noble|jammy) repo="https://packagemanager.posit.co/cran/__linux__/$codename/latest" ;; esac
  # Every package the dashboard needs, with all of its dependencies, goes into TransfuseR's own library. Otherwise R
  # would load an older copy from the system library, which does not match this R.
  PKG_CONFIG_PATH="$TOOLS/pgsql/usr/lib/pkgconfig" "$rscript" --vanilla -e "lib <- '$RLIB'; .libPaths(c(lib, .libPaths())); \
    options(repos = c(CRAN = '$repo'), Ncpus = max(1L, parallel::detectCores() - 1L)); \
    unlink(list.files(lib, '^00LOCK', full.names = TRUE), recursive = TRUE); \
    need <- c($pk); av <- available.packages(); \
    deps <- tools::package_dependencies(need, db = av, which = c('Depends', 'Imports', 'LinkingTo'), recursive = TRUE); \
    all <- unique(c(need, unlist(deps))); base <- rownames(installed.packages(priority = 'base')); \
    all <- setdiff(all[!is.na(all)], base); all <- all[!dir.exists(file.path(lib, all))]; \
    if (length(all)) install.packages(all, lib = lib, dependencies = FALSE); \
    bad <- need[!dir.exists(file.path(lib, need))]; \
    if (length(bad)) { cat('MISSING:', bad, '\n'); quit(status = 1) }; cat('R packages ready\n')" \
    || fail 'Some R packages could not be installed. Check the internet connection to cloud.r-project.org and run setup again.'

  if [ "$have_data" = 1 ] && [ -f "$SETTINGS" ] && [ "${TFR_REPLACE_DATA:-0}" != 1 ]; then
    read_settings
    say '  TransfuseR is already set up here: the programs are updated and your data is kept.'
    rscript=$rscript_found; build=$build
    save_settings build rscript time_zone source_build db_owner db_owner_password db_app_password db_report_password \
      oidc_client_id oidc_client_secret nextauth_secret import_token
  else
    rscript=$rscript_found
    load_data "$rscript" "$build"
  fi
  make_launcher_entries
  step 'Setup is finished'
  start_all
}

make_launcher_entries() {
  local dir=$HOME/.local/share/applications
  mkdir -p "$dir"
  cat > "$dir/transfuser.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=TransfuseR
Comment=Start TransfuseR (alpha)
Exec=$DEST/transfuser.sh start
Terminal=false
Categories=Medical;Science;
EOF
  if [ -d "$HOME/Desktop" ]; then cp -f "$dir/transfuser.desktop" "$HOME/Desktop/TransfuseR.desktop"; chmod 755 "$HOME/Desktop/TransfuseR.desktop"; fi
}

case "${1:-start}" in
  setup)  setup ;;
  start)  read_settings; start_all ;;
  stop)   stop_all ;;
  status) show_status ;;
  *) fail "Usage: transfuser.sh setup | start | stop | status" ;;
esac
