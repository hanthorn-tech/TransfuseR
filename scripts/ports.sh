#!/usr/bin/env bash
# Pick free ports. For each port in .env (WEB_PORT, SHINY_PORT, IMPORT_PORT, DB_PORT) that another program on this
# computer is already using, choose the next free one and write it back to .env, so a second copy of TransfuseR, or any
# other program on the default ports, never stops the stack from starting. Ports that this stack's own containers
# already hold are kept, so addresses stay the same from one start to the next.
# When PUBLIC_WEB_URL or PUBLIC_DASHBOARD_URL is set (a reverse proxy), the port behind it is kept and a busy port is reported.
#   scripts/ports.sh            check and fix .env
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || exit 0
DOCKER=${DOCKER:-docker}

in_use() { # true when something is listening on the port
  local p=$1
  if command -v ss >/dev/null 2>&1; then ss -ltn 2>/dev/null | awk -v p=":$p" '$4 ~ p"$" {found=1} END {exit !found}' && return 0; fi
  if command -v lsof >/dev/null 2>&1; then lsof -iTCP:"$p" -sTCP:LISTEN -Pn >/dev/null 2>&1 && return 0; fi
  (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null && return 0
  return 1
}
ours() { # true when this stack's own container for the service is running
  [ -n "$($DOCKER compose ps --status running -q "$1" 2>/dev/null || true)" ]
}
get() { sed -n "s/^$1=//p" .env | tail -1; }
put() {
  if grep -q "^$1=" .env; then sed -i.bak "s|^$1=.*|$1=$2|" .env && rm -f .env.bak; else echo "$1=$2" >> .env; fi
}

chosen=' '   # ports handed out in this run (a plain string: macOS ships bash 3.2, which has no associative arrays)
pick() { # variable, service, default, fixed (1 when a public URL pins the port)
  local var=$1 svc=$2 def=$3 fixed=${4:-0} cur
  cur=$(get "$var"); cur=${cur:-$def}
  if ! in_use "$cur" || ours "$svc"; then chosen="$chosen$cur "; return 0; fi
  if [ "$fixed" = 1 ]; then echo "port $cur ($var) is in use, and a public address is set that points at it: free the port or change the address" >&2; chosen="$chosen$cur "; return 0; fi
  local p=$cur
  while in_use "$p" || [[ "$chosen" == *" $p "* ]]; do p=$((p + 1)); [ "$p" -lt 65000 ] || { echo "no free port found near $cur" >&2; exit 1; }; done
  put "$var" "$p"; chosen="$chosen$p "
  echo "port $cur is in use: $var is now $p"
}
web_fixed=0; [ -z "$(get PUBLIC_WEB_URL)" ] || web_fixed=1
dash_fixed=0; [ -z "$(get PUBLIC_DASHBOARD_URL)" ] || dash_fixed=1
pick WEB_PORT web 3100 "$web_fixed"
pick SHINY_PORT shiny 3939 "$dash_fixed"
pick IMPORT_PORT importer 3840
pick DB_PORT db 5544
