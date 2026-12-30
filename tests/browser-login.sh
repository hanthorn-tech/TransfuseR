#!/usr/bin/env bash
# Sign in with curl (local sign-in), then load a page.
# usage: tests/browser-login.sh <username> [path]     prints the HTTP status and saves the page to /tmp
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
user=${1:?username}; path=${2:-/}
password=$DEMO_PASSWORD; [ "$user" != demo-admin ] || password=$DEMO_ADMIN_PASSWORD
web="${PUBLIC_WEB_URL:-http://${PUBLIC_HOST}:${WEB_PORT}}"
jar=$(mktemp); trap 'rm -f "$jar"' EXIT
csrf=$(curl -s -c "$jar" -b "$jar" "$web/api/auth/csrf" | sed -E 's/.*"csrfToken":"([^"]+)".*/\1/')
curl -s -c "$jar" -b "$jar" -o /dev/null --data-urlencode "csrfToken=$csrf" --data-urlencode "username=$user" --data-urlencode "password=$password" --data-urlencode "json=true" "$web/api/auth/callback/local"
out=/tmp/transfuser-page-$user.html
status=$(curl -s -c "$jar" -b "$jar" -o "$out" -w '%{http_code}' "$web$path")
echo "$user $path -> HTTP $status ($(wc -c < "$out") bytes, saved to $out)"
