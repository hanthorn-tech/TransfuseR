#!/usr/bin/env bash
# Sign in through the browser flow (OIDC authorization code) with curl, then load a page.
# usage: tests/browser-login.sh <username> [path]     prints the HTTP status and saves the page to /tmp
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
user=${1:?username}; path=${2:-/}
web="${PUBLIC_WEB_URL:-http://${PUBLIC_HOST}:${WEB_PORT}}"
jar=$(mktemp); trap 'rm -f "$jar"' EXIT
csrf=$(curl -s -c "$jar" -b "$jar" "$web/api/auth/csrf" | sed -E 's/.*"csrfToken":"([^"]+)".*/\1/')
auth_url=$(curl -s -c "$jar" -b "$jar" -o /dev/null -w '%{redirect_url}' --data-urlencode "csrfToken=$csrf" --data-urlencode "callbackUrl=$web$path" "$web/api/auth/signin/oidc")
form=$(curl -s -c "$jar" -b "$jar" "$auth_url" | grep -o 'action="[^"]*"' | head -1 | sed -e 's/action="//' -e 's/"$//' -e 's/&amp;/\&/g')
callback=$(curl -s -c "$jar" -b "$jar" -o /dev/null -w '%{redirect_url}' --data-urlencode "username=$user" --data-urlencode "password=$DEMO_PASSWORD" "$form")
curl -s -c "$jar" -b "$jar" -o /dev/null "$callback"
out=/tmp/transfuser-page-$user.html
status=$(curl -s -c "$jar" -b "$jar" -o "$out" -w '%{http_code}' "$web$path")
echo "$user $path -> HTTP $status ($(wc -c < "$out") bytes, saved to $out)"
