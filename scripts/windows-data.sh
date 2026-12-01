#!/usr/bin/env bash
# Make the encrypted data file for TransfuseR for Windows from this server's live data:
#   scripts/windows-data.sh <output.tfr> <passphrase file>
#
# Works on copies only. The live database is read once (pg_dump); everything else happens in throwaway containers:
#   - the real data, without any demo row (db/demo/purge_order.txt) and without dashboard tokens;
#   - the sign-in data (Keycloak) with the real users and their passwords, without the DEMO users and without saved
#     sign-in sessions, the web client set to the laptop's address, and a new password for the sign-in admin console;
#   - settings.json: the sign-in client and admin console credentials and the time zone. The laptop makes its own
#     database passwords at setup.
# The result is one file encrypted with the passphrase (PBKDF2-HMAC-SHA256, AES-256-CBC, HMAC-SHA256: see Open-DataFile in
# windows/TransfuseR.ps1). The passphrase file is read, never printed. Needs: docker, python3 with the cryptography package.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?"usage: scripts/windows-data.sh <output.tfr> <passphrase file>"}; passfile=${2:?"passphrase file"}
[ -s "$passfile" ] || { echo "The passphrase file is empty."; exit 1; }
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
P=tfrwinprep
drop() { $DOCKER rm -f $P-kc $P-db >/dev/null 2>&1 || true; $DOCKER network rm $P >/dev/null 2>&1 || true; }
drop
work=$(mktemp -d); chmod 700 "$work"
trap 'drop; rm -rf "$work"' EXIT

echo "1. Reading the live data (read only)"
live=$($DOCKER compose ps -q db)
$DOCKER exec "$live" pg_dump -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB" > "$work/live-transfuser.dump"
$DOCKER exec "$live" pg_dump -Fc -U "$POSTGRES_USER" -d keycloak > "$work/live-keycloak.dump"
build=$(head -1 VERSION)

echo "2. Loading a throwaway copy"
tmp_pw=$(head -c 18 /dev/urandom | od -An -tx1 | tr -d ' \n')
$DOCKER network create $P >/dev/null
$DOCKER run -d --name $P-db --network $P -e POSTGRES_USER="$POSTGRES_USER" -e POSTGRES_PASSWORD="$tmp_pw" -e POSTGRES_DB=transfuser postgres:16-alpine >/dev/null
for _ in $(seq 60); do $DOCKER exec $P-db pg_isready -U "$POSTGRES_USER" -d transfuser >/dev/null 2>&1 && break; sleep 1; done
sleep 2
psqlc() { $DOCKER exec -i $P-db psql -v ON_ERROR_STOP=1 -q -At -U "$POSTGRES_USER" "$@"; }
psqlc -d postgres -c "create database keycloak" -c "create role transfuser_app login" -c "create role transfuser_report login" >/dev/null
$DOCKER exec -i $P-db pg_restore -U "$POSTGRES_USER" -d transfuser --exit-on-error < "$work/live-transfuser.dump"
$DOCKER exec -i $P-db pg_restore -U "$POSTGRES_USER" -d keycloak --exit-on-error < "$work/live-keycloak.dump"

echo "3. Removing the demo data and the dashboard tokens"
{
  echo "begin;"
  grep -v '^\s*$' db/demo/purge_order.txt | while read -r t; do echo "delete from $t where is_demo;"; done
  echo "delete from transfuser.audit_log where is_demo;"
  echo "delete from transfuser.report_token;"
  echo "commit;"
} | psqlc -d transfuser
left=$(grep -v '^\s*$' db/demo/purge_order.txt | while read -r t; do echo "select count(*) from $t where is_demo;"; done | psqlc -d transfuser | awk '{s+=$1} END {print s+0}')
[ "$left" = "0" ] || { echo "Demo rows are left ($left)."; exit 1; }

echo "4. Preparing the sign-in data"
$DOCKER run -d --name $P-kc --network $P -e KC_DB=postgres -e KC_DB_URL=jdbc:postgresql://$P-db:5432/keycloak \
  -e KC_DB_USERNAME="$POSTGRES_USER" -e KC_DB_PASSWORD="$tmp_pw" -e KC_HOSTNAME=http://localhost:8080 -e KC_HTTP_ENABLED=true \
  quay.io/keycloak/keycloak:26.0 start-dev >/dev/null
for _ in $(seq 120); do $DOCKER exec $P-kc bash -c 'exec 3<>/dev/tcp/127.0.0.1/8080' 2>/dev/null && break; sleep 2; done
kc() { $DOCKER exec $P-kc /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
for _ in $(seq 30); do kc config credentials --server http://localhost:8080 --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1 && break; sleep 2; done
ids=$(kc get users -r transfuser -q max=1000 --fields id,username --format csv --noquotes | awk -F, '$2 ~ /^demo-/ {print $1}')
for id in $ids; do kc delete "users/$id" -r transfuser; done
left=$(kc get users -r transfuser -q max=1000 --fields username --format csv --noquotes | grep -c '^demo-' || true)
[ "$left" = "0" ] || { echo "DEMO sign-in users are left."; exit 1; }
cid=$(kc get clients -r transfuser -q clientId="$OIDC_CLIENT_ID" --fields id --format csv --noquotes)
kc update "clients/$cid" -r transfuser -s 'redirectUris=["http://127.0.0.1:3101/*"]' -s 'webOrigins=["http://127.0.0.1:3101"]' \
  -s 'rootUrl=http://127.0.0.1:3101' -s 'baseUrl=http://127.0.0.1:3101' -s 'attributes."post.logout.redirect.uris"=http://127.0.0.1:3101/*'
kc_pw=$(head -c 18 /dev/urandom | od -An -tx1 | tr -d ' \n')
kc set-password -r master --username "$KEYCLOAK_ADMIN" --new-password "$kc_pw"
users=$(kc get users -r transfuser -q max=1000 --fields username --format csv --noquotes | wc -l)
$DOCKER rm -f $P-kc >/dev/null
psqlc -d keycloak -c "delete from offline_client_session" -c "delete from offline_user_session" >/dev/null

echo "5. Writing the data file"
mkdir -p "$work/pkg"
$DOCKER exec $P-db pg_dump -Fc -U "$POSTGRES_USER" -d transfuser > "$work/pkg/transfuser.dump"
$DOCKER exec $P-db pg_dump -Fc -U "$POSTGRES_USER" -d keycloak > "$work/pkg/keycloak.dump"
pcrs=$(psqlc -d transfuser -c "select count(*) from transfuser.ems_response")
active=$(psqlc -d transfuser -c "select count(*) from transfuser.app_user where active")
demo=$(psqlc -d transfuser -c "select count(*) from transfuser.ems_response where is_demo")
[ "$demo" = "0" ] || { echo "Demo PCRs are left."; exit 1; }
KC_NEW_PW="$kc_pw" python3 - "$work/pkg" "$build" "$pcrs" "$active" "$users" <<'PY'
import json, os, sys
d, build, pcrs, active, users = sys.argv[1:]
e = os.environ
json.dump({"db_owner": e["POSTGRES_USER"], "oidc_client_id": e["OIDC_CLIENT_ID"], "oidc_client_secret": e["OIDC_CLIENT_SECRET"],
           "keycloak_admin": e["KEYCLOAK_ADMIN"], "keycloak_admin_password": e["KC_NEW_PW"],
           "time_zone": e.get("TRANSFUSER_TIME_ZONE") or "America/New_York"}, open(os.path.join(d, "settings.json"), "w"))
PY
KC_NEW_PW= python3 - "$work/pkg" "$build" "$pcrs" "$active" "$users" "$out" "$passfile" <<'PY'
import hashlib, hmac, io, json, os, sys, time, zipfile
from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
from cryptography.hazmat.primitives import hashes
d, build, pcrs, active, users, out, passfile = sys.argv[1:]
files = ["transfuser.dump", "keycloak.dump", "settings.json"]
manifest = {"source_build": build, "prepared": time.strftime("%Y-%m-%d %H:%M", time.gmtime()),
            "counts": f"{pcrs} PCRs, {active} active users, {users} sign-in accounts",
            "files": {f: hashlib.sha256(open(os.path.join(d, f), "rb").read()).hexdigest() for f in files}}
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
    for f in files: z.write(os.path.join(d, f), f)
    z.writestr("manifest.json", json.dumps(manifest, indent=1))
plain = buf.getvalue()
passphrase = open(passfile, encoding="utf-8").read().strip().encode("utf-8")
salt, iv, it = os.urandom(16), os.urandom(16), 600000
keys = PBKDF2HMAC(algorithm=hashes.SHA256(), length=64, salt=salt, iterations=it).derive(passphrase)
p = padding.PKCS7(128).padder(); body = p.update(plain) + p.finalize()
enc = Cipher(algorithms.AES(keys[:32]), modes.CBC(iv)).encryptor()
head = b"TFRDATA1" + salt + iv + it.to_bytes(4, "big")
blob = head + enc.update(body) + enc.finalize()
blob += hmac.new(keys[32:], blob, hashlib.sha256).digest()
with open(out, "wb") as f: f.write(blob)
os.chmod(out, 0o600)
print(f"   {out}: {len(blob) // 1024} KB, {manifest['counts']}")
PY
echo "Done. The passphrase is in $passfile; it is not in the data file."
