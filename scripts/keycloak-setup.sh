#!/usr/bin/env bash
# Settings of the bundled Keycloak realm that the realm file does not carry. Safe to run again.
#   - the password policy for sign-in accounts
#   - permission for the web application to manage sign-in accounts (the user portal)
# With another OIDC provider this script is not used: accounts and password rules belong to that provider.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
kc() { $DOCKER compose exec -T keycloak /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config; }
kc config credentials --server "http://localhost:8080${KEYCLOAK_PATH:-}" --realm master --user "$KEYCLOAK_ADMIN" --password "$KEYCLOAK_ADMIN_PASSWORD" >/dev/null 2>&1

# At least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol;
# not one of the last 3 passwords; changed at least every 360 days.
kc update realms/transfuser -s 'passwordPolicy=length(12) and upperCase(1) and lowerCase(1) and digits(1) and specialChars(1) and passwordHistory(3) and forceExpiredPasswordChange(360)' >/dev/null

client=$(kc get clients -r transfuser -q "clientId=$OIDC_CLIENT_ID" --fields id --format csv --noquotes 2>/dev/null | head -1)
kc update "clients/$client" -r transfuser -s serviceAccountsEnabled=true >/dev/null
kc add-roles -r transfuser --uusername "service-account-$OIDC_CLIENT_ID" --cclientid realm-management \
  --rolename manage-users --rolename view-users --rolename query-users >/dev/null 2>&1
# The web application's address, for sign-in and sign-out redirects. Set again on every start, so a change of
# PUBLIC_WEB_URL or PUBLIC_HOST in .env takes effect.
web_url=${PUBLIC_WEB_URL:-http://${PUBLIC_HOST}:${WEB_PORT}}
kc update "clients/$client" -r transfuser -s "redirectUris=[\"$web_url/*\"]" -s "webOrigins=[\"$web_url\"]" \
  -s "attributes.\"post.logout.redirect.uris\"=$web_url/*" >/dev/null
echo "sign-in service: password policy and user management are set"
